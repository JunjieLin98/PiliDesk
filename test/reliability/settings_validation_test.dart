import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/settings_validation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  OfflineHttp(anonymous: true);
  setUp(() async {
    await GStorage.setting.deleteAll([
      SettingBoxKey.tabBarSort,
      SettingBoxKey.springDescription,
      SettingBoxKey.banWordForReply,
      SettingBoxKey.blockSettings,
      SettingBoxKey.blockColor,
      SettingBoxKey.customColor,
    ]);
    await GStorage.video.deleteAll([
      VideoBoxKey.speedsList,
      VideoBoxKey.playSpeedDefault,
      VideoBoxKey.longPressSpeedDefault,
    ]);
  });

  test(
    'poisoned persisted spring parameters recover to finite valid defaults',
    () async {
      await GStorage.setting.put(SettingBoxKey.springDescription, [
        1.0,
        double.infinity,
        double.nan,
      ]);
      expect(
        Pref.springDescription,
        everyElement(predicate<double>((v) => v.isFinite && v > 0)),
      );
    },
  );

  test('zero and malformed spring vectors do not escape preferences', () async {
    await GStorage.setting.put(SettingBoxKey.springDescription, [1.0, 0.0]);
    expect(Pref.springDescription, hasLength(3));
    expect(
      Pref.springDescription,
      everyElement(predicate<double>((v) => v.isFinite && v > 0)),
    );
  });

  test(
    'only valid finite positive speeds remain from poisoned preferences',
    () async {
      await GStorage.video.put(VideoBoxKey.speedsList, [
        0.0,
        1.0,
        2.0,
        double.nan,
        double.infinity,
        20.0,
        -2.0,
        2.0,
      ]);
      await GStorage.video.put(VideoBoxKey.playSpeedDefault, 0.0);
      await GStorage.video.put(
        VideoBoxKey.longPressSpeedDefault,
        double.infinity,
      );
      expect(Pref.speedList, [1.0, 2.0]);
      expect(Pref.playSpeedDefault, 1.0);
      expect(Pref.longPressSpeedDefault, 3.0);
    },
  );

  test(
    'invalid stored regex cannot crash lazy reply filter initialization',
    () async {
      await GStorage.setting.put(SettingBoxKey.banWordForReply, '[');
      expect(() => RegExp(Pref.banWordForReply), returnsNormally);
      expect(Pref.banWordForReply, isEmpty);
    },
  );

  test(
    'invalid sponsor skip indexes and color elements fall back per record',
    () async {
      await GStorage.setting.put(SettingBoxKey.blockSettings, [
        999,
        'bad',
        SkipType.showOnly.index,
      ]);
      await GStorage.setting.put(
        SettingBoxKey.blockColor,
        List<Object>.filled(SegmentType.values.length, 42),
      );
      expect(Pref.blockSettings, hasLength(SegmentType.values.length));
      expect(Pref.blockSettings[0].second, SkipType.skipOnce);
      expect(Pref.blockSettings[2].second, SkipType.showOnly);
      expect(Pref.blockColor[0], SegmentType.values[0].color);
    },
  );

  test('spring conversion rejects zero, nonfinite and endpoint bounce; valid round-trips', () {
    expect(SettingsValidation.springFromTiming(0, .5), isNull);
    expect(SettingsValidation.springFromTiming(double.nan, 0), isNull);
    expect(SettingsValidation.springFromTiming(.3, -1), isNull);
    expect(SettingsValidation.springFromTiming(.3, 1), isNull);
    final physical = SettingsValidation.springFromTiming(.3, .25);
    expect(physical, isNotNull);
    final timing = SettingsValidation.springTiming(physical)!;
    expect(timing.duration, closeTo(.3, 1e-9));
    expect(timing.bounce, closeTo(.25, 1e-9));
  });
  test('literal filter keeps regex flags and OR semantics; skips disabled old pattern', () {
    final old = RegExp('hello', caseSensitive: false);
    final result = SettingsValidation.appendLiteral(old, '[(', enabled: true);
    expect(result.hasMatch('HELLO'), isTrue);
    expect(result.hasMatch('[('), isTrue);
    expect(result.hasMatch('else'), isFalse);
    final fresh = SettingsValidation.appendLiteral(old, 'a+b', enabled: false);
    expect(fresh.hasMatch('HELLO'), isFalse);
    expect(fresh.hasMatch('a+b'), isTrue);
    expect(fresh.hasMatch('aaab'), isFalse);
  });
  test('valid speed and order controls stay valid and preserve order', () {
    expect(SettingsValidation.speed(.1), .1);
    expect(SettingsValidation.speed(16), 16);
    expect(SettingsValidation.speed(0), isNull);
    expect(SettingsValidation.speed(16.1), isNull);
    expect(SettingsValidation.indices([3, 1, 3, 0, 'bad', 100], 4), [3, 1, 0]);
    expect(SettingsValidation.regexPattern('a|b'), 'a|b');
  });
}
