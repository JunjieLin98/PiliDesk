import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

/// No release feed is trusted for this independent project yet.
abstract final class Update {
  static const unavailable = 'PiliDesk 尚未启用独立更新源，自动与手动检查均已关闭。';

  static void showStatus() {
    SmartDialog.showToast(unavailable);
  }
}
