import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/live/live_dm_info/data.dart';
import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/pages/live_room/controller_mixin/dm_request_epoch.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/tcp/live.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';
import 'power_isolation.dart';

class RecordingLiveController extends LiveRoomController {
  RecordingLiveController() : super('fixture');
  final tokens = <String>[];
  final requests = <int>[];
  final replies = <Completer<LoadingState<LiveDmInfoData>>>[];
  @override
  Future<LoadingState<LiveDmInfoData>> fetchLiveDmToken(int targetRoomId) {
    requests.add(targetRoomId);
    final gate = Completer<LoadingState<LiveDmInfoData>>();
    replies.add(gate);
    return gate.future;
  }

  @override
  // Suppress actual room initialization: the fixture isolates the token request.
  // ignore: must_call_super
  void onInit() {}
  @override
  void onClose() => stopLiveMsgStream();
  @override
  Future<void> initDm(LiveDmInfoData info) async {
    tokens.add(info.token);
  }

  Future<void> initActualDm(LiveDmInfoData info) => super.initDm(info);
}

class ProbeLiveStream extends LiveMessageStream {
  ProbeLiveStream(String token, {required this.failConnection})
    : super(streamToken: token, roomId: 123, uid: 0, servers: const []);
  final bool failConnection;
  @override
  Future<void> init() async {
    if (failConnection) close();
  }
}

class RetryingLiveController extends RecordingLiveController {
  final streams = <ProbeLiveStream>[];
  @override
  LiveMessageStream createLiveDmStream(LiveDmInfoData info, int targetRoom) {
    final stream = ProbeLiveStream(info.token, failConnection: streams.isEmpty);
    streams.add(stream);
    return stream;
  }

  @override
  Future<void> initDm(LiveDmInfoData info) => initActualDm(info);
}

void main() {
  OfflineHttp(anonymous: true);
  RecordingLiveController? active;
  setUp(() async {
    isolatePowerControls();
    await GStorage.localCache.putAll({
      LocalCacheKey.timeStamp: DateTime.now().millisecondsSinceEpoch,
      LocalCacheKey.mixinKey: 'a' * 32,
    });
  });
  tearDown(() async {
    Get.reset();
    if (PlPlayerController.instanceExists()) {
      active?.plPlayerController.dispose();
    }
    active = null;
    await Future<void>.delayed(Duration.zero);
  });
  Future<RecordingLiveController> mount(
    WidgetTester t, {
    bool retrying = false,
  }) async {
    await t.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(body: Text('root')),
        getPages: [
          GetPage(
            name: '/live-test',
            page: () {
              active = Get.put<RecordingLiveController>(
                retrying ? RetryingLiveController() : RecordingLiveController(),
              );
              active!.messages.add(Object());
              return const Scaffold(body: Text('live'));
            },
          ),
        ],
      ),
    );
    Get.toNamed('/live-test', arguments: 123);
    await t.pumpAndSettle();
    return active!;
  }

  void reply(int index, String token, {bool failure = false}) {
    active!.replies[index].complete(
      failure
          ? const Error('fixture error')
          : Success(
              LiveDmInfoData.fromJson({
                'token': token,
                'host_list': [
                  {'host': 'fixture.invalid', 'wss_port': 443},
                ],
              }),
            ),
    );
  }

  Future<void> tick(WidgetTester t) async {
    await t.pump();
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pump(const Duration(milliseconds: 50));
  }

  testWidgets('duplicate starts issue only one token request', (t) async {
    final c = await mount(t);
    c
      ..startLiveMsgStream()
      ..startLiveMsgStream();
    await tick(t);
    expect(c.requests, hasLength(1));
    reply(0, 'fixture-one');
    await tick(t);
    expect(c.tokens, ['fixture-one']);
  });
  testWidgets('stop blocks token response and cached metadata', (t) async {
    final c = await mount(t);
    c.startLiveMsgStream();
    await tick(t);
    c.stopLiveMsgStream();
    reply(0, 'fixture-old');
    await tick(t);
    expect(c.tokens, isEmpty);
    expect(c.dmInfo, isNull);
  });
  testWidgets('old completion cannot affect restarted request', (t) async {
    final c = await mount(t);
    c.startLiveMsgStream();
    await tick(t);
    c
      ..stopLiveMsgStream()
      ..startLiveMsgStream();
    await tick(t);
    expect(c.requests, hasLength(2));
    reply(0, 'fixture-old');
    await tick(t);
    c.startLiveMsgStream();
    await tick(t);
    expect(c.requests, hasLength(2));
    reply(1, 'fixture-new');
    await tick(t);
    expect(c.tokens, ['fixture-new']);
  });
  testWidgets('room identity change rejects prior token', (t) async {
    final c = await mount(t);
    c.startLiveMsgStream();
    await tick(t);
    c.roomId = 456;
    reply(0, 'fixture-old');
    await tick(t);
    expect(c.tokens, isEmpty);
    expect(c.dmInfo, isNull);
    c.startLiveMsgStream();
    await tick(t);
    expect(c.requests, hasLength(2));
    reply(1, 'fixture-new');
    await tick(t);
    expect(c.tokens, ['fixture-new']);
  });
  testWidgets('failed token request permits clean retry', (t) async {
    final c = await mount(t);
    c.startLiveMsgStream();
    await tick(t);
    reply(0, '', failure: true);
    await tick(t);
    c.startLiveMsgStream();
    await tick(t);
    expect(c.requests, hasLength(2));
    reply(1, 'fixture-new');
    await tick(t);
    expect(c.tokens, ['fixture-new']);
  });
  testWidgets('closed controller never starts or accepts a late token', (
    t,
  ) async {
    final c = await mount(t);
    c.startLiveMsgStream();
    await tick(t);
    expect(c.requests, [123]);
    c.onDelete();
    expect(c.isClosed, isTrue);
    c.startLiveMsgStream();
    reply(0, 'fixture-old');
    await tick(t);
    expect(c.requests, [123]);
    expect(c.tokens, isEmpty);
    expect(c.dmInfo, isNull);
  });
  testWidgets('thrown transport failure releases pending request', (t) async {
    final c = await mount(t);
    c.startLiveMsgStream();
    await tick(t);
    c.replies[0].completeError(StateError('fixture transport'));
    await tick(t);
    c.startLiveMsgStream();
    await tick(t);
    expect(c.requests, [123, 123]);
    reply(1, 'fixture-new');
    await tick(t);
    expect(c.tokens, ['fixture-new']);
  });
  test('epoch late finish never clears a newer request', () {
    final epoch = LiveDmRequestEpoch();
    final old = epoch.begin()!;
    expect(epoch.begin(), isNull);
    expect(epoch.isCurrent(old), isTrue);
    epoch.invalidate();
    final fresh = epoch.begin()!;
    expect(fresh, greaterThan(old));
    expect(epoch.isCurrent(old), isFalse);
    expect(epoch.finish(old), isFalse);
    expect(epoch.isCurrent(fresh), isTrue);
    expect(epoch.finish(fresh), isTrue);
    expect(epoch.isInFlight, isFalse);
    expect(epoch.begin(), greaterThan(fresh));
  });
  testWidgets(
    'failed connection and later disconnect allow a new token and stream',
    (t) async {
      final c = (await mount(t, retrying: true) as RetryingLiveController)
        ..startLiveMsgStream();
      await tick(t);
      reply(0, 'fixture-first');
      await tick(t);
      expect(c.streams.single.active, isFalse);
      expect(c.msgStream, isNull);
      expect(c.dmInfo, isNull);
      c.startLiveMsgStream();
      await tick(t);
      expect(c.requests, hasLength(2));
      reply(1, 'fixture-second');
      await tick(t);
      expect(c.msgStream, same(c.streams[1]));
      expect(c.msgStream!.active, isTrue);
      c
        ..msgStream!.close()
        ..startLiveMsgStream();
      await tick(t);
      expect(c.requests, hasLength(3));
      reply(2, 'fixture-third');
      await tick(t);
      expect(c.msgStream, same(c.streams[2]));
      expect(c.msgStream!.active, isTrue);
    },
  );
}
