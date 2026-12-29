// ignore_for_file: implementation_imports

import 'dart:async';
import 'dart:ffi';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:get/get_rx/get_rx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/ffi/src/allocation.dart';
import 'package:media_kit/ffi/src/utf8.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as generated;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit/src/player/native/core/initializer.dart';

typedef WebpHandle = Pointer<generated.mpv_handle>;
typedef WebpEvent = Pointer<generated.mpv_event>;

/// Native boundary for deterministic lifecycle tests without loading libmpv.
abstract interface class MpvConvertOps {
  FutureOr<WebpHandle> create(
    FutureOr<void> Function(WebpEvent) callback,
    Map<String, String> options,
  );
  void configure(WebpHandle handle, {required bool observeProgress});
  void command(WebpHandle handle, List<String> args);
  void detach(WebpHandle handle);
  void destroy(WebpHandle handle);
}

class _NativeMpvConvertOps implements MpvConvertOps {
  final _mpv = NativePlayer.mpv;
  @override
  FutureOr<WebpHandle> create(
    FutureOr<void> Function(WebpEvent) callback,
    Map<String, String> options,
  ) => Initializer.create(_mpv, callback, options: options);

  @override
  void configure(WebpHandle handle, {required bool observeProgress}) {
    _mpv.mpv_request_event(
      handle,
      generated.mpv_event_id.MPV_EVENT_VIDEO_RECONFIG,
      0,
    );
    NativePlayer.setHeader(
      _mpv,
      handle,
      userAgent: BrowserUa.pc,
      referer: HttpString.baseUrl,
    );
    if (observeProgress) {
      final name = 'time-pos'.toNativeUtf8();
      try {
        _mpv.mpv_observe_property(
          handle,
          'time-pos'.hashCode,
          name,
          generated.mpv_format.MPV_FORMAT_DOUBLE,
        );
      } finally {
        calloc.free(name);
      }
    }
    final level = (kDebugMode ? 'info' : 'error').toNativeUtf8();
    try {
      _mpv.mpv_request_log_messages(handle, level);
    } finally {
      calloc.free(level);
    }
  }

  @override
  void command(WebpHandle handle, List<String> args) {
    final pointers = <Pointer<Uint8>>[];
    final arr = calloc<Pointer<Uint8>>(args.length + 1);
    try {
      for (var index = 0; index < args.length; index++) {
        final ptr = args[index].toNativeUtf8();
        pointers.add(ptr);
        arr[index] = ptr;
      }
      final status = _mpv.mpv_command(handle, arr);
      if (status < 0) throw StateError('mpv command failed: $status');
    } finally {
      calloc.free(arr);
      pointers.forEach(calloc.free);
    }
  }

  @override
  void detach(WebpHandle handle) => Initializer.dispose(handle);
  @override
  void destroy(WebpHandle handle) => _mpv.mpv_terminate_destroy(handle);
}

void _afterNativeGrace(VoidCallback callback) {
  // Match media_kit's own native player disposal: the isolate fallback
  // detaches asynchronously. Let the event consumer finish first.
  Timer(const Duration(seconds: 5), callback);
}

class MpvConvertWebp {
  final MpvConvertOps _ops;
  final void Function(VoidCallback) _scheduleRelease;
  final Map<String, String> Function()? optionsProvider;
  WebpHandle? _ctx;
  final _completer = Completer<bool>();
  bool _started = false;
  bool _closed = false;
  bool _stopRequested = false;
  bool _success = false;

  final String url;
  final String outFile;
  final double start;
  final double duration;
  final RxDouble? progress;
  final WebpPreset preset;

  MpvConvertWebp(
    this.url,
    this.outFile,
    this.start,
    double end, {
    this.progress,
    this.preset = WebpPreset.def,
    MpvConvertOps? ops,
    void Function(VoidCallback)? scheduleRelease,
    this.optionsProvider,
  }) : duration = end - start,
       _ops = ops ?? _NativeMpvConvertOps(),
       _scheduleRelease = scheduleRelease ?? _afterNativeGrace;

  Map<String, String> _options() {
    if (optionsProvider case final provider?) return provider();
    final enableHA = Pref.enableHA;
    return {
      'idle': 'once',
      'o': outFile,
      'start': start.toStringAsFixed(3),
      'end': (start + duration).toStringAsFixed(3),
      'of': 'webp',
      'ovc': 'libwebp_anim',
      'ofopts': 'loop=0',
      'ovcopts': 'preset=${preset.flag}',
      if (enableHA) 'vo': 'gpu',
      if (enableHA) 'hwdec': '${Pref.hardwareDecoding},auto-copy',
    };
  }

  Future<bool> convert() {
    if (_started || _closed) return _completer.future;
    _started = true;
    if (!start.isFinite ||
        start < 0 ||
        !duration.isFinite ||
        duration <= 0 ||
        !(start + duration).isFinite) {
      _finish(false, stop: true);
    } else {
      unawaited(_startConversion());
    }
    return _completer.future;
  }

  Future<void> _startConversion() async {
    try {
      final handle = await _ops.create(_onEvent, _options());
      if (_closed) {
        _release(handle, stop: _stopRequested);
        return;
      }
      _ctx = handle;
      _ops.configure(handle, observeProgress: progress != null);
      if (_closed) return;
      _ops.command(handle, ['loadfile', url]);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('WebpConvert startup failed: ${error.runtimeType}');
      }
      _finish(false, stop: true);
    }
  }

  void dispose() => _finish(false, stop: true);

  void _finish(bool success, {required bool stop, bool completed = false}) {
    if (_closed) return;
    _closed = true;
    _stopRequested = stop;
    final handle = _ctx;
    _ctx = null;
    final released = handle == null || _release(handle, stop: stop);
    if (completed) progress?.value = 1;
    if (!_completer.isCompleted) _completer.complete(success && released);
  }

  bool _release(WebpHandle handle, {required bool stop}) {
    if (stop) {
      try {
        _ops.command(handle, ['quit']);
      } catch (_) {}
    }

    void destroy() {
      try {
        _ops.destroy(handle);
      } catch (error) {
        debugPrint('WebpConvert native release failed: ${error.runtimeType}');
      }
    }

    // If detaching the callback fails, retry once before scheduling native
    // destruction. Never destroy a handle still owned by a live event loop.
    try {
      _ops.detach(handle);
    } catch (error) {
      debugPrint('WebpConvert event detach failed: ${error.runtimeType}');
      _scheduleRelease(() {
        try {
          _ops.detach(handle);
          _scheduleRelease(destroy);
        } catch (error) {
          debugPrint('WebpConvert release abandoned: ${error.runtimeType}');
        }
      });
      return false;
    }
    _scheduleRelease(destroy);
    return true;
  }

  Future<void>? _onEvent(WebpEvent event) {
    if (_closed || event == nullptr) return null;
    switch (event.ref.event_id) {
      case generated.mpv_event_id.MPV_EVENT_PROPERTY_CHANGE:
        if (progress == null || event.ref.data == nullptr) break;
        final prop = event.ref.data.cast<generated.mpv_event_property>().ref;
        if (prop.name != nullptr &&
            prop.name.toDartString() == 'time-pos' &&
            prop.format == generated.mpv_format.MPV_FORMAT_DOUBLE &&
            prop.data != nullptr) {
          final value = (prop.data.cast<Double>().value - start) / duration;
          if (value.isFinite) progress!.value = value.clamp(0.0, 1.0);
        }
        break;
      case generated.mpv_event_id.MPV_EVENT_FILE_LOADED:
        _success = true;
        break;
      case generated.mpv_event_id.MPV_EVENT_LOG_MESSAGE:
        if (event.ref.data == nullptr) break;
        final log = event.ref.data.cast<generated.mpv_event_log_message>().ref;
        final prefix = log.prefix.toDartString().trim();
        final level = log.level.toDartString().trim();
        final text = log.text.toDartString().trim();
        debugPrint('WebpConvert: $level $prefix : $text');
        if (kDebugMode) {
          if (level == 'error' || level == 'fatal') _success = false;
        } else {
          _success = false;
        }
        break;
      case generated.mpv_event_id.MPV_EVENT_SHUTDOWN:
        _finish(_success, stop: false, completed: true);
        break;
    }
    return null;
  }
}

enum WebpPreset {
  none('none', '无', '不使用预设'),
  def('default', '默认', '默认预设'),
  picture('picture', '图片', '数码照片，如人像、室内拍摄'),
  photo('photo', '照片', '户外摄影，自然光环境'),
  drawing('drawing', '绘图', '手绘或线稿，高对比度细节'),
  icon('icon', '图标', '小型彩色图像'),
  text('text', '文本', '文字类'),
  ;

  final String flag;
  final String name;
  final String desc;

  const WebpPreset(this.flag, this.name, this.desc);
}
