import 'dart:async';

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/video/video_detail/data.dart';
import 'package:PiliPlus/models_new/video/video_detail/staff.dart';
import 'package:PiliPlus/pages/video/introduction/ugc/controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'offline_http.dart';

class FixtureIntro extends UgcIntroController {
  FixtureIntro() {
    heroTag = 'fixture';
  }
  String source = 'A';
  bool closed = false;
  int userQueries = 0;
  final pending = <Completer<LoadingState<VideoDetailData>>>[];
  @override
  String get bvid => source;
  @override
  RxInt get cid => 1.obs;
  @override
  bool get isClosed => closed;
  @override
  bool get isLogin => false;
  @override
  Future<void> queryVideoTags() async {}
  @override
  Future<void> queryUserStat(List<Staff>? staff) async {
    userQueries++;
  }

  @override
  Future<LoadingState<VideoDetailData>> fetchVideoIntro(String bvid) {
    final request = Completer<LoadingState<VideoDetailData>>();
    pending.add(request);
    return request.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp();
  VideoDetailData result(String title) => VideoDetailData(title: title, cid: 1);
  for (final switchSource in [false, true]) {
    test(
      'last requested intro wins even if earlier response arrives late: switch=$switchSource',
      () async {
        final c = FixtureIntro();
        final old = c.queryVideoIntro();
        if (switchSource) c.source = 'B';
        final latest = c.queryVideoIntro();
        c.pending[1].complete(Success(result('new')));
        await latest;
        c.pending[0].complete(
          Success(
            switchSource
                ? VideoDetailData(title: 'old', cid: 2)
                : result('old'),
          ),
        );
        await old;
        expect(c.videoDetail.value.title, 'new');
        expect(c.userQueries, 1);
      },
    );
  }
  test('closed intro ignores late successful response', () async {
    final c = FixtureIntro();
    final pending = c.queryVideoIntro();
    c.closed = true;
    c.pending.single.complete(Success(result('stale')));
    await pending;
    expect(c.videoDetail.value.title, isNull);
  });
}
