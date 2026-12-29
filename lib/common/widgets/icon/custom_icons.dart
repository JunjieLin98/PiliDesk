// ignore_for_file: constant_identifier_names

// Keep these concrete glyphs tied to the bundled Flutter SDK font.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show IconData, Icons;

/// Preserve the action names used by the existing controls. Use concrete SDK
/// constants so the release icon tree shaker can retain only the needed glyphs.
abstract final class CustomIcons {
  static const IconData ai_circle = Icons.auto_awesome_rounded;
  static const IconData dm_off = Icons.speaker_notes_off_rounded;
  static const IconData dm_on = Icons.speaker_notes_rounded;
  static const IconData dm_settings = Icons.display_settings_rounded;
  static const IconData download = Icons.download_rounded;
  static const IconData flip_rotate_90 = Icons.swap_vert_rounded;
  static const IconData folderDownloadOutline = Icons.folder_open_rounded;
  static const IconData history = Icons.history_rounded;
  static const IconData identifier_circle = Icons.pin_outlined;
  static const IconData live_reserve = Icons.event_available_rounded;
  static const IconData motion_photos_on = Icons.motion_photos_on;
  static const IconData motion_photos_on_outlined =
      Icons.motion_photos_on_outlined;
  static const IconData open_in_full_rotate_45 = Icons.swap_horiz_rounded;
  // Both video and live use this control to report a comment.
  static const IconData player_dm_tip_back = Icons.outlined_flag_rounded;
  static const IconData player_dm_tip_copy = Icons.content_copy_rounded;
  static const IconData player_dm_tip_like = Icons.thumb_up_alt_outlined;
  static const IconData player_dm_tip_like_solid = Icons.thumb_up_alt_rounded;
  static const IconData player_dm_tip_recall = Icons.undo_rounded;
  static const IconData repeat_rounded_rotate_90 = Icons.sync_alt_rounded;
  static const IconData replay_rounded = Icons.replay_rounded;
  static const IconData share_node = Icons.share_rounded;
  static const IconData shield_play_arrow = Icons.smart_display_outlined;
  static const IconData shield_published = Icons.verified_user_outlined;
  static const IconData shield_reply = Icons.fact_check_outlined;
  static const IconData shopping_bag_not_interested =
      Icons.remove_shopping_cart_outlined;
  static const IconData splitscreen_rotate_90 = Icons.vertical_split_rounded;
  static const IconData star_favorite_line = Icons.star_border_rounded;
  static const IconData star_favorite_solid = Icons.star_rounded;
  static const IconData subscriptions_outlined = Icons.subscriptions_outlined;
  static const IconData topic_tag = Icons.tag_rounded;
  static const IconData touch_app_rotate_270 = Icons.swipe_right_rounded;
  static const IconData view_headline_rotate_90 = Icons.view_week_rounded;
  static const IconData watch_later_outlined = Icons.watch_later_outlined;
}
