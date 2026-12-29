import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/models_new/download/bili_download_entry_info.dart';
import 'package:PiliPlus/utils/extension/file_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

class DownloadManager {
  final String url;
  final String path;
  final void Function(int, int)? onReceiveProgress;
  final void Function([Object? error]) onDone;
  // A directory can change hands while the CDN is resolving the request.
  final Future<void> Function()? beforeWrite;
  int? _completedBytes;

  void verifyCompletedFile() {
    if (_completedBytes == null || File(path).lengthSync() != _completedBytes) {
      throw const FileSystemException('Completed stream changed on disk');
    }
  }

  DownloadStatus _status = DownloadStatus.downloading;

  DownloadStatus get status => _status;
  final _cancelToken = CancelToken();
  CancelToken? _activeRequest;
  late Future<void> task;

  DownloadManager({
    required this.url,
    required this.path,
    required this.onReceiveProgress,
    required this.onDone,
    this.beforeWrite,
  }) {
    task = _start();
  }

  static final _contentRange = RegExp(r'^bytes ([0-9]+)-([0-9]+)/([0-9]+)$');
  static final _unsatisfiedRange = RegExp(r'^bytes \*/([0-9]+)$');
  static final _strongEtag = RegExp(r'^"[^"\r\n]*"$');

  Future<({String etag, int total})?> _readResume(
    File receipt,
    String uriDigest,
    int length,
  ) async {
    if (length <= 0 || !receipt.existsSync()) return null;
    try {
      final map = jsonDecode(await receipt.readAsString());
      final etag = map['etag'];
      final total = map['total'];
      if (map['uriDigest'] == uriDigest &&
          etag is String &&
          _strongEtag.hasMatch(etag) &&
          total is int &&
          total >= length) {
        return (etag: etag, total: total);
      }
    } catch (_) {
      // Missing or damaged receipts are unverified partial downloads.
    }
    return null;
  }

  void _checkCancelled() {
    if (_cancelToken.isCancelled) throw _cancelToken.cancelError!;
  }

  Future<void> _start() async {
    final file = File(path);
    // Never persist the signed media URL itself.
    final receipt = File('$path.pilidesk-range.json');
    final requestUrl = url.http2https;
    final uriDigest = sha256.convert(utf8.encode(requestUrl)).toString();
    IOSink? sink;
    ResponseBody? unconsumed;
    Object? failure;

    Future<void> discardUnconsumed() async {
      final body = unconsumed;
      unconsumed = null;
      // Dio 5.11 wraps the adapter stream; cancelling only the wrapper
      // subscription does not cancel the underlying response subscription.
      final request = _activeRequest;
      _activeRequest = null;
      if (request != null && !request.isCancelled) request.cancel();
      if (body != null) {
        await body.stream.listen(null, onError: (Object _) {}).cancel();
      }
    }

    try {
      final existing = file.existsSync() ? await file.length() : 0;
      var resume = await _readResume(receipt, uriDigest, existing);
      var start = resume == null ? 0 : existing;

      // One bounded full restart when a server does not establish continuity.
      for (var attempt = 0; attempt < 2; attempt++) {
        _checkCancelled();
        final requestToken = CancelToken();
        _activeRequest = requestToken;
        final response = await Request.http11Dio.get<ResponseBody>(
          requestUrl,
          options: Options(
            // CDN media does not need the logged-in API account. Retain only
            // the fixed public referer required by Bilibili playback hosts.
            extra: {'account': const NoAccount()},
            headers: {
              'referer': HttpString.baseUrl,
              'range': 'bytes=$start-',
              'accept-encoding': 'identity',
              if (resume != null) 'if-range': resume.etag,
            },
            responseType: ResponseType.stream,
            validateStatus: (status) =>
                status == 200 || status == 206 || status == 416,
          ),
          cancelToken: requestToken,
        );
        final body = response.data!;
        unconsumed = body;
        final etag = response.headers.value('etag');
        final range = response.headers.value('content-range') ?? '';
        final encoding = response.headers.value('content-encoding');
        final length = body.contentLength;
        final isPartial = response.statusCode == 206;
        final match = isPartial ? _contentRange.firstMatch(range) : null;
        final first = int.tryParse(match?.group(1) ?? '');
        final last = int.tryParse(match?.group(2) ?? '');
        final total = int.tryParse(match?.group(3) ?? '');
        final validPartial =
            first == start &&
            total != null &&
            last == total - 1 &&
            total > start &&
            (length < 0 || length == total - start);
        final sameRepresentation =
            resume != null &&
            etag == resume.etag &&
            (total == null || total == resume.total);

        if (encoding != null && encoding.toLowerCase() != 'identity') {
          await discardUnconsumed();
          throw const FormatException(
            'Unexpected content encoding for byte download',
          );
        }

        _checkCancelled();
        if (response.statusCode == 200 && (range.isNotEmpty || length == 0)) {
          throw const FormatException('Invalid full media response');
        }
        if (beforeWrite case final check?) {
          await check();
          _checkCancelled();
        }
        if (response.statusCode == 416) {
          final advertised = int.tryParse(
            _unsatisfiedRange.firstMatch(range)?.group(1) ?? '',
          );
          await discardUnconsumed();
          if (sameRepresentation &&
              advertised == existing &&
              advertised == resume.total &&
              await file.length() == existing) {
            _checkCancelled();
            await receipt.tryDel();
            _checkCancelled();
            onReceiveProgress?.call(existing, existing);
            _checkCancelled();
            _completedBytes = existing;
            _status = DownloadStatus.completed;
            break;
          }
          if (start > 0 && attempt == 0) {
            start = 0;
            resume = null;
            continue;
          }
          throw const FormatException('Unverified unsatisfied range');
        }

        if (isPartial &&
            (!validPartial || (start > 0 && !sameRepresentation))) {
          await discardUnconsumed();
          if (start > 0 && attempt == 0) {
            start = 0;
            resume = null;
            continue;
          }
          throw const FormatException('Invalid or unverified content range');
        }

        final append = isPartial && start > 0;
        var received = append ? start : 0;
        final expectedTotal = isPartial ? total! : (length < 0 ? null : length);
        // Do not replace existing bytes or their receipt until headers are valid.
        if (!append) {
          if (receipt.existsSync()) await receipt.delete();
          if (!file.existsSync()) await file.create(recursive: true);
          // Truncate first, before associating a new representation receipt.
          _checkCancelled();
          await file.writeAsBytes(const <int>[]);
          if (expectedTotal != null &&
              etag != null &&
              _strongEtag.hasMatch(etag)) {
            await receipt.writeAsString(
              jsonEncode({
                'uriDigest': uriDigest,
                'etag': etag,
                'total': expectedTotal,
              }),
              flush: true,
            );
          }
        } else if (await file.length() != received) {
          await discardUnconsumed();
          throw const FormatException('Partial file changed while resuming');
        }

        _checkCancelled();
        sink = file.openWrite(
          mode: append ? FileMode.writeOnlyAppend : FileMode.writeOnly,
        );
        // On a verified resume the first durable bytes already belong to
        // this representation, even before the server sends a new chunk.
        onReceiveProgress?.call(received, expectedTotal ?? 0);
        int? lastUpdate;
        unconsumed = null; // await-for owns and cancels the stream on failure.
        await for (final chunk in body.stream) {
          _checkCancelled();
          if (expectedTotal != null &&
              received + chunk.length > expectedTotal) {
            if (receipt.existsSync()) await receipt.delete();
            throw const FormatException('Response exceeds expected byte count');
          }
          sink.add(chunk);
          received += chunk.length;
          final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          if (lastUpdate != now) {
            lastUpdate = now;
            onReceiveProgress?.call(received, expectedTotal ?? 0);
          }
        }
        await sink.close();
        sink = null;
        _checkCancelled();
        if (received == 0 ||
            (expectedTotal != null && received != expectedTotal)) {
          throw const FormatException('Incomplete response body');
        }
        if (await file.length() != received) {
          throw const FormatException(
            'File byte count does not match response',
          );
        }
        if (receipt.existsSync()) await receipt.tryDel();
        _checkCancelled();
        if (expectedTotal == null) {
          onReceiveProgress?.call(0, received);
          _checkCancelled();
        }
        onReceiveProgress?.call(received, expectedTotal ?? received);
        _checkCancelled();
        _completedBytes = received;
        _status = DownloadStatus.completed;
        break;
      }

      if (_status != DownloadStatus.completed) {
        throw const FormatException('Download ended without completion');
      }
    } catch (e) {
      failure = e;
      try {
        await discardUnconsumed();
      } catch (_) {}
      try {
        await sink?.close();
      } catch (_) {}
      if (_status == DownloadStatus.downloading) {
        _status = DownloadStatus.failDownload;
      }
    }
    // A throwing downstream consumer must never invoke a second terminal callback.
    _activeRequest = null;
    onDone(failure);
  }

  Future<void> cancel({required bool isDelete}) {
    if (!isDelete && _status == DownloadStatus.downloading) {
      _status = DownloadStatus.pause;
    }
    if (!_cancelToken.isCancelled) {
      _cancelToken.cancel();
      _activeRequest?.cancel();
    }
    return task;
  }
}
