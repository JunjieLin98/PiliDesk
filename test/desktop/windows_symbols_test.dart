import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/badge_number.dart';
import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
// The fixture measures the actual bundled SDK glyphs.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _actions = <IconData>[
  CustomIcons.ai_circle,
  CustomIcons.dm_off,
  CustomIcons.dm_on,
  CustomIcons.dm_settings,
  CustomIcons.download,
  CustomIcons.flip_rotate_90,
  CustomIcons.folderDownloadOutline,
  CustomIcons.history,
  CustomIcons.identifier_circle,
  CustomIcons.live_reserve,
  CustomIcons.motion_photos_on,
  CustomIcons.motion_photos_on_outlined,
  CustomIcons.open_in_full_rotate_45,
  CustomIcons.player_dm_tip_back,
  CustomIcons.player_dm_tip_copy,
  CustomIcons.player_dm_tip_like,
  CustomIcons.player_dm_tip_like_solid,
  CustomIcons.player_dm_tip_recall,
  CustomIcons.repeat_rounded_rotate_90,
  CustomIcons.replay_rounded,
  CustomIcons.share_node,
  CustomIcons.shield_play_arrow,
  CustomIcons.shield_published,
  CustomIcons.shield_reply,
  CustomIcons.shopping_bag_not_interested,
  CustomIcons.splitscreen_rotate_90,
  CustomIcons.star_favorite_line,
  CustomIcons.star_favorite_solid,
  CustomIcons.subscriptions_outlined,
  CustomIcons.topic_tag,
  CustomIcons.touch_app_rotate_270,
  CustomIcons.view_headline_rotate_90,
  CustomIcons.watch_later_outlined,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Every action uses a concrete SDK glyph', () {
    expect(_actions.map((i) => i.fontFamily).toSet(), {'MaterialIcons'});
    expect(_actions.map((i) => i.codePoint).toSet(), hasLength(33));
    expect(_actions.every((i) => i.fontPackage == null), isTrue);
  });

  test('Keep action pairs, moderation and axis hints distinct', () {
    expect(CustomIcons.player_dm_tip_back, Icons.outlined_flag_rounded);
    expect(CustomIcons.player_dm_tip_recall, Icons.undo_rounded);
    expect(CustomIcons.dm_on, Icons.speaker_notes_rounded);
    expect(CustomIcons.dm_off, Icons.speaker_notes_off_rounded);
    expect(CustomIcons.dm_settings, Icons.display_settings_rounded);
    expect(CustomIcons.open_in_full_rotate_45, Icons.swap_horiz_rounded);
    expect(CustomIcons.flip_rotate_90, Icons.swap_vert_rounded);
    expect(
      CustomIcons.player_dm_tip_like,
      isNot(CustomIcons.player_dm_tip_like_solid),
    );
    expect(
      CustomIcons.star_favorite_line,
      isNot(CustomIcons.star_favorite_solid),
    );
    expect(
      CustomIcons.motion_photos_on,
      isNot(CustomIcons.motion_photos_on_outlined),
    );
  });

  test('A badge number stays readable in the actual bundled face', () async {
    expect(Assets.digitalNum, 'PiliDeskNumbers');
    final loader = FontLoader(Assets.digitalNum)
      ..addFont(rootBundle.load('assets/typography/Roboto-Bold.ttf'));
    await loader.load();
    for (final scale in [1.0, 1.5, 2.0]) {
      for (final style in [
        BadgeNumberStyle.reply,
        BadgeNumberStyle.author,
        BadgeNumberStyle.member,
      ]) {
        final size = style.fontSize!;
        expect(style.fontWeight, FontWeight.w700);
        expect(style.fontFamily, Assets.digitalNum);
        final label = TextPainter(
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(scale),
          text: TextSpan(text: '0123456789', style: style),
        )..layout();
        final width = label.width;
        expect(width, inInclusiveRange(6 * size * scale, 7.6 * size * scale));
        expect(label.computeLineMetrics(), hasLength(1));
        label
          ..text = TextSpan(text: '9999999999', style: style)
          ..layout();
        expect(label.width, closeTo(width, 0.1));
        label
          ..text = TextSpan(text: 'NO.\n001234', style: style)
          ..layout();
        expect(label.computeLineMetrics(), hasLength(2));
        label.dispose();
      }
    }
  });
}
