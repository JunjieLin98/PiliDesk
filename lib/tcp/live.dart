import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class PackageHeader {
  final int protocolVer;
  final int operationCode;
  final int seq;

  @override
  String toString() {
    return 'PackageHeader{protocolVer: $protocolVer, operationCode: $operationCode, seq: $seq}';
  }

  const PackageHeader({
    required this.protocolVer,
    required this.operationCode,
    required this.seq,
  });

  Uint8List toBytes(int contentSize) {
    final bytes = ByteData(0x10)
      ..setInt32(0, 0x10 + contentSize, Endian.big)
      ..setInt16(4, 0x10, Endian.big)
      ..setInt16(6, protocolVer, Endian.big)
      ..setInt32(8, operationCode, Endian.big)
      ..setInt32(12, seq, Endian.big);
    return bytes.buffer.asUint8List();
  }
}

class PackageHeaderRes extends PackageHeader {
  PackageHeaderRes({
    required this.totalSize,
    required this.headerSize,
    required super.protocolVer,
    required super.operationCode,
    required super.seq,
  });
  final int totalSize;
  final int headerSize;

  static PackageHeaderRes? fromBytesData(Uint8List data) {
    if (data.length < 16) return null;
    final byteData = ByteData.sublistView(data);

    final totalSize = byteData.getUint32(0, Endian.big);
    final headerSize = byteData.getUint16(4, Endian.big);
    // A header may arrive before its payload. Only the complete-frame
    // readers below require totalSize bytes to be present.
    if (headerSize < 16 || headerSize > data.length || totalSize < headerSize) {
      return null;
    }
    final protocolVer = byteData.getUint16(6, Endian.big);
    final operationCode = byteData.getUint32(8, Endian.big);
    final seq = byteData.getUint32(12, Endian.big);

    return PackageHeaderRes(
      totalSize: totalSize,
      headerSize: headerSize,
      protocolVer: protocolVer,
      operationCode: operationCode,
      seq: seq,
    );
  }

  @override
  String toString() {
    return 'PackageHeaderRes{totalSize: $totalSize, headerSize: $headerSize, protocolVer: $protocolVer, operationCode: $operationCode, seq: $seq}';
  }
}

abstract class Message {
  String toJsonStr();
}

class AuthMessage implements Message {
  int roomid;
  int uid;
  int protover;
  String platform;
  int type;
  String key;

  AuthMessage({
    required this.roomid,
    required this.uid,
    required this.protover,
    required this.platform,
    required this.type,
    required this.key,
  });

  @override
  String toJsonStr() {
    final message = {
      'roomid': roomid,
      'uid': uid,
      'protover': protover,
      'platform': platform,
      'type': type,
      'key': key,
    };
    return jsonEncode(message);
  }
}

abstract class AbstractPackage<T> {
  PackageHeader header;
  T body;
  Uint8List marshal();
  AbstractPackage({required this.header, required this.body});
}

//认证包
class AuthPackage extends AbstractPackage<Message> {
  AuthPackage({required super.header, required super.body});

  @override
  Uint8List marshal() {
    final json = utf8.encode(body.toJsonStr());
    final buffer = BytesBuilder()
      ..add(header.toBytes(json.length))
      ..add(json);
    return buffer.toBytes();
  }
}

//心跳包
class HeartbeatPackage extends AbstractPackage<dynamic> {
  HeartbeatPackage({required super.header, super.body});

  @override
  Uint8List marshal() {
    return header.toBytes(0);
  }
}

class LiveMessageStream {
  String streamToken;
  int roomId, uid;
  List<String> servers;
  final List<void Function(dynamic obj)> _eventListeners = [];
  LiveMessageStream({
    required this.streamToken,
    required this.roomId,
    required this.uid,
    required this.servers,
    WebSocketChannel Function(Uri)? channelFactory,
    void Function(String)? onConnectionError,
  }) : _channelFactory = channelFactory ?? WebSocketChannel.connect,
       _showConnectionError = onConnectionError ?? SmartDialog.showToast;

  final WebSocketChannel Function(Uri) _channelFactory;
  final void Function(String) _showConnectionError;

  static final _zlib = ZLibDecoder();

  bool _active = true;
  bool get active => _active;
  bool _initStarted = false;
  final _closed = Completer<void>();
  WebSocketChannel? _pendingChannel;
  WebSocketChannel? _channel;
  StreamSubscription? _socketSubscription;
  Timer? _timer;
  static const String logTag = "LiveStreamService";

  Future<void> init() async {
    if (!_active || _initStarted) return;
    _initStarted = true;
    final authPackage = AuthPackage(
      header: const PackageHeader(
        protocolVer: 1,
        operationCode: 7,
        seq: 1,
      ),
      body: AuthMessage(
        roomid: roomId,
        uid: uid,
        protover: 3,
        platform: 'web',
        type: 2,
        key: streamToken,
      ),
    );

    try {
      for (final server in servers) {
        if (!_active) return;
        WebSocketChannel? candidate;
        try {
          candidate = _channelFactory(Uri.parse(server));
          // A factory can synchronously stop this stream before returning.
          if (!_active) {
            candidate.ready.ignore();
            _closeChannel(candidate);
            return;
          }
          _pendingChannel = candidate;
          await Future.any<void>([
            candidate.ready,
            _closed.future,
          ]).timeout(const Duration(seconds: 10));
          if (!_active || !identical(_pendingChannel, candidate)) return;
          // Atomically transfer ownership of a ready candidate.
          _pendingChannel = null;
          _channel = candidate;
          break;
        } catch (_) {
          if (candidate != null && identical(_pendingChannel, candidate)) {
            _pendingChannel = null;
            _closeChannel(candidate);
          }
          if (!_active) return;
        }
      }
      if (!_active) return;
      final channel = _channel;
      if (channel == null) {
        close();
        _showConnectionError('弹幕地址连接失败');
        return;
      }
      final subscription = channel.stream.listen(
        (data) {
          if (_active && identical(_channel, channel)) onData(data);
        },
        onDone: () {
          if (identical(_channel, channel)) close();
        },
        onError: (_) {
          if (identical(_channel, channel)) close();
        },
      );
      if (!_active || !identical(_channel, channel)) {
        subscription.cancel().ignore();
        return;
      }
      _socketSubscription = subscription;
      channel.sink.add(authPackage.marshal());
    } catch (_) {
      if (!_active) return;
      close();
      _showConnectionError('弹幕地址连接失败');
    }
  }

  void _closeChannel(WebSocketChannel? channel) {
    if (channel == null) return;
    try {
      channel.sink.close().ignore();
    } catch (_) {}
  }

  // Iterate exact frame boundaries rather than recursively assuming the
  // remainder of a WebSocket message shares the first frame's protocol.
  Iterable<(PackageHeaderRes, Uint8List)> _frames(Uint8List data) sync* {
    var offset = 0;
    while (_active && offset < data.length) {
      final remaining = Uint8List.sublistView(data, offset);
      final header = PackageHeaderRes.fromBytesData(remaining);
      if (header == null || header.totalSize > remaining.length) return;
      yield (
        header,
        Uint8List.sublistView(
          remaining,
          header.headerSize,
          header.totalSize,
        ),
      );
      offset += header.totalSize;
    }
  }

  void _dispatchJson(Uint8List body) {
    if (!_active || _eventListeners.isEmpty) return;
    try {
      final message = jsonDecode(utf8.decode(body));
      for (final listener in List.of(_eventListeners)) {
        if (!_active) return;
        try {
          listener(message);
        } catch (_) {
          // A single consumer must not discard other listeners or frames.
        }
      }
    } catch (_) {
      // A corrupt JSON body does not invalidate the next bounded frame.
    }
  }

  void _processingData(Uint8List data) {
    for (final (header, body) in _frames(data)) {
      if (header.operationCode == 3) continue;
      if (header.operationCode == 8) _heartBeat();
      if (header.protocolVer == 0 || header.protocolVer == 1) {
        _dispatchJson(body);
      }
    }
  }

  Future<void> _heartBeat() async {
    if (!_active) {
      if (kDebugMode) logger.i("$logTag init heartBeat inactive $hashCode");
      close();
      return;
    }
    if (kDebugMode) logger.i("$logTag 直播间信息流认证成功 $hashCode");
    int heartBeatCount = 1;
    _timer ??= Timer.periodic(const Duration(seconds: 30), (timer) {
      if (!_active) {
        if (kDebugMode) logger.i("$logTag heartBeat inactive $hashCode");
        timer.cancel();
        close();
        return;
      }
      if (kDebugMode) logger.i("$logTag heartBeat $hashCode");
      final package = HeartbeatPackage(
        header: PackageHeader(
          protocolVer: 1,
          operationCode: 2,
          seq: heartBeatCount,
        ),
      );
      try {
        _channel?.sink.add(package.marshal());
      } catch (_) {
        timer.cancel();
      }
      heartBeatCount++;
    });
  }

  void addEventListener(void Function(dynamic) func) {
    _eventListeners.add(func);
  }

  @pragma('vm:notify-debugger-on-exception')
  void onData(dynamic data) {
    if (!_active || data is! Uint8List) return;
    for (final (header, body) in _frames(data)) {
      if (header.operationCode == 3) continue;
      if (header.operationCode == 8) _heartBeat();
      try {
        final List<int> decompressedData;
        switch (header.protocolVer) {
          case 0:
          case 1:
            _dispatchJson(body);
            continue;
          case 2:
            decompressedData = _zlib.convert(body);
            break;
          case 3:
            decompressedData = Request.brotli.convert(body);
            break;
          default:
            continue;
        }
        _processingData(
          decompressedData is Uint8List
              ? decompressedData
              : Uint8List.fromList(decompressedData),
        );
      } catch (_) {
        // A malformed compressed packet cannot discard later outer frames.
      }
    }
  }

  void close() {
    if (!_active) return;
    _active = false;
    _closed.complete();
    if (kDebugMode) logger.i("$logTag close $hashCode");
    _timer?.cancel();
    _timer = null;
    _eventListeners.clear();
    final subscription = _socketSubscription;
    _socketSubscription = null;
    final pending = _pendingChannel;
    _pendingChannel = null;
    final channel = _channel;
    _channel = null;
    subscription?.cancel().ignore();
    _closeChannel(pending);
    if (!identical(channel, pending)) _closeChannel(channel);
  }
}
