import 'dart:async';
import 'dart:ffi';

import 'package:PiliPlus/plugin/pl_player/widgets/mpv_convert_webp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/ffi/src/allocation.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as generated;

class FixtureOps implements MpvConvertOps {
  final handle = Pointer<generated.mpv_handle>.fromAddress(1234);
  final entered = Completer<void>();
  final configured = Completer<void>();
  final pending = Completer<WebpHandle>();
  final commands = <String>[];
  late FutureOr<void> Function(WebpEvent) callback;
  int creates = 0, configures = 0, detaches = 0, destroys = 0;
  bool failConfigure = false, failFirstDetach = false, failLoad = false;
  @override
  Future<WebpHandle> create(
    FutureOr<void> Function(WebpEvent) cb,
    Map<String, String> options,
  ) {
    creates++;
    callback = cb;
    entered.complete();
    return pending.future;
  }

  @override
  void configure(WebpHandle handle, {required bool observeProgress}) {
    expect(handle, this.handle);
    configures++;
    if (failConfigure) throw StateError('synthetic configure failure');
    configured.complete();
  }

  @override
  void command(WebpHandle handle, List<String> args) {
    expect(handle, this.handle);
    commands.add(args.first);
    if (failLoad && args.first == 'loadfile') {
      throw StateError('synthetic command failure');
    }
  }

  @override
  void detach(WebpHandle handle) {
    expect(handle, this.handle);
    detaches++;
    if (failFirstDetach && detaches == 1) {
      throw StateError('synthetic detach failure');
    }
  }

  @override
  void destroy(WebpHandle handle) {
    expect(handle, this.handle);
    destroys++;
  }

  void event(int id) {
    final pointer = calloc<generated.mpv_event>();
    try {
      pointer.ref.event_id = id;
      callback(pointer);
    } finally {
      calloc.free(pointer);
    }
  }
}

void main() {
  late FixtureOps ops;
  late List<void Function()> scheduled;
  late MpvConvertWebp convert;
  setUp(() {
    ops = FixtureOps();
    scheduled = [];
    convert = MpvConvertWebp(
      'https://fixture.invalid/media',
      'fixture.webp',
      1,
      2,
      ops: ops,
      scheduleRelease: scheduled.add,
      optionsProvider: () => {},
    );
  });
  void releaseAll() {
    while (scheduled.isNotEmpty) {
      scheduled.removeAt(0)();
    }
  }

  test(
    'dispose before convert is safe and never creates native handle',
    () async {
      convert
        ..dispose()
        ..dispose();
      expect(await convert.convert(), isFalse);
      expect(ops.creates, 0);
      expect(ops.destroys, 0);
    },
  );
  test(
    'cancel during initialization releases late native handle exactly once',
    () async {
      final future = convert.convert();
      await ops.entered.future;
      convert.dispose();
      expect(await future, isFalse);
      ops.pending.complete(ops.handle);
      await Future<void>.delayed(Duration.zero);
      expect(ops.configures, 0);
      expect(ops.commands, isNot(contains('loadfile')));
      expect(ops.detaches, 1);
      expect(ops.destroys, 0);
      convert.dispose();
      releaseAll();
      expect(ops.destroys, 1);
      expect(ops.detaches, 1);
    },
  );
  test(
    'successful shutdown and later dispose complete and release exactly once',
    () async {
      final future = convert.convert();
      expect(identical(convert.convert(), future), isTrue);
      await ops.entered.future;
      ops.pending.complete(ops.handle);
      await ops.configured.future;
      expect(ops.commands, contains('loadfile'));
      ops
        ..event(generated.mpv_event_id.MPV_EVENT_FILE_LOADED)
        ..event(generated.mpv_event_id.MPV_EVENT_SHUTDOWN);
      expect(await future, isTrue);
      // Native callback might already be queued while the handle detaches.
      ops.callback(nullptr);
      convert.dispose();
      releaseAll();
      expect(ops.detaches, 1);
      expect(ops.destroys, 1);
      expect(ops.commands, isNot(contains('quit')));
    },
  );
  test('configure error settles false and releases acquired handle', () async {
    ops.failConfigure = true;
    final future = convert.convert();
    await ops.entered.future;
    ops.pending.complete(ops.handle);
    expect(await future, isFalse);
    releaseAll();
    expect(ops.detaches, 1);
    expect(ops.destroys, 1);
    expect(ops.commands, isNot(contains('loadfile')));
  });
  test('load command failure releases handle and a late callback cannot finish again', () async {
    ops.failLoad = true;
    final future = convert.convert();
    await ops.entered.future;
    ops.pending.complete(ops.handle);
    expect(await future, isFalse);
    ops.event(generated.mpv_event_id.MPV_EVENT_SHUTDOWN);
    releaseAll();
    expect(ops.detaches, 1);
    expect(ops.destroys, 1);
  });
  test('detach failure retries before any native destroy', () async {
    ops.failFirstDetach = true;
    final future = convert.convert();
    await ops.entered.future;
    ops.pending.complete(ops.handle);
    await ops.configured.future;
    convert.dispose();
    expect(await future, isFalse);
    expect(ops.detaches, 1);
    expect(ops.destroys, 0);
    scheduled.removeAt(0)();
    expect(ops.detaches, 2);
    expect(ops.destroys, 0);
    releaseAll();
    expect(ops.destroys, 1);
  });
}
