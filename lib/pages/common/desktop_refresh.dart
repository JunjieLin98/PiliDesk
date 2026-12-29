import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/desktop/windows/refresh.dart';
import 'package:PiliPlus/pages/common/common_controller.dart';
import 'package:PiliPlus/pages/common/multi_select/base.dart';
import 'package:material_ui/material_ui.dart';

/// The list already owns the tagged controller, including search and nested
/// favorites. Never create a controller or guess a tag in response to a key.
Widget refreshableList(
  CommonController controller, {
  required Widget child,
}) {
  final list = refreshIndicator(onRefresh: controller.onRefresh, child: child);
  if (!Platform.isWindows) return list;
  return WindowsRefreshTarget(
    onRefresh: () => refreshDesktopController(controller),
    child: list,
  );
}

Future<void> refreshDesktopController(CommonController controller) async {
  // onRefresh resets page/cursor *before* queryData checks isLoading.
  if (controller.isClosed || controller.isLoading) return;
  if (controller case MultiSelectBase(:final enableMultiSelect)
      when enableMultiSelect.value) {
    return;
  }
  await controller.onRefresh();
}
