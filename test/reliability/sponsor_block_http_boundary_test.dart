import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

void main() {
  final http = OfflineHttp();
  setUp(
    () => GStorage.setting.put(
      SettingBoxKey.blockServer,
      'https://fixture.invalid',
    ),
  );

  test('malformed SponsorBlock user info is a typed failure', () async {
    for (final body in [
      'not a map',
      {'viewCount': 1, 'minutesSaved': 'bad'},
    ]) {
      http.respond = (options) => Response(requestOptions: options, data: body);
      final result = await SponsorBlock.userInfo([
        'viewCount',
      ], userId: 'fixture');
      expect(result.isSuccess, isFalse);
    }
  });

  test('malformed segment response does not throw into playback', () async {
    http.respond = (options) => Response(
      requestOptions: options,
      data: [
        {
          'category': 'sponsor',
          'UUID': 'fixture',
          'segment': ['bad', 3],
        },
      ],
    );
    final result = await SponsorBlock.getSkipSegments(bvid: 'fixture', cid: 1);
    expect(result.isSuccess, isFalse);
  });

  test('invalid server config never issues a request', () async {
    var requests = 0;
    http.respond = (options) {
      requests++;
      return Response(requestOptions: options, data: {});
    };
    for (final invalid in [
      'ftp://fixture.invalid',
      'relative-fixture',
      'https://fixture.invalid?unexpected=query',
      'https://who:secret@fixture.invalid',
    ]) {
      await GStorage.setting.put(SettingBoxKey.blockServer, invalid);
      expect((await SponsorBlock.ready()).isSuccess, isFalse);
    }
    expect(requests, 0);
  });

  test(
    'custom HTTP subpath remains supported without double separator',
    () async {
      await GStorage.setting.put(
        SettingBoxKey.blockServer,
        'http://fixture.invalid/sb/',
      );
      http.respond = (options) {
        expect(options.uri.scheme, 'http');
        expect(options.uri.path, '/sb/api/ready');
        return Response(requestOptions: options, data: {});
      };
      expect((await SponsorBlock.ready()).isSuccess, isTrue);
    },
  );
  test('valid empty and point segments are preserved; malformed bounds fail closed', () async {
    for (final interval in <List<num>>[
      [],
      [4],
      [4, 3],
      [-1, 2],
    ]) {
      http.respond = (options) => Response(
        requestOptions: options,
        data: [
          {'category': 'sponsor', 'UUID': 'fixture', 'segment': interval},
        ],
      );
      expect(
        (await SponsorBlock.getSkipSegments(bvid: 'fixture', cid: 1)).isSuccess,
        isFalse,
      );
    }
    http.respond = (options) => Response(requestOptions: options, data: []);
    expect(
      (await SponsorBlock.getSkipSegments(bvid: 'fixture', cid: 1)).data,
      isEmpty,
    );
    http.respond = (options) => Response(
      requestOptions: options,
      data: [
        {
          'category': 'highlight',
          'UUID': 'fixture',
          'segment': [1.5, 1.5],
          'videoDuration': 30,
        },
      ],
    );
    final result = await SponsorBlock.getSkipSegments(bvid: 'fixture', cid: 1);
    expect(result.isSuccess, isTrue);
    expect(result.data.single.segment, [1500, 1500]);
  });

  test(
    'valid user statistics and corrupt server preference are handled',
    () async {
      http.respond = (options) => Response(
        requestOptions: options,
        data: {
          'viewCount': 5,
          'minutesSaved': 2.5,
          'segmentCount': 1,
        },
      );
      final result = await SponsorBlock.userInfo([
        'viewCount',
      ], userId: 'fixture');
      expect(result.data.viewCount, 5);
      expect(result.data.minutesSaved, 2.5);
      await GStorage.setting.put(SettingBoxKey.blockServer, 123);
      var requests = 0;
      http.respond = (options) {
        requests++;
        return Response(requestOptions: options, data: {});
      };
      expect((await SponsorBlock.ready()).isSuccess, isFalse);
      expect(requests, 0);
    },
  );
}
