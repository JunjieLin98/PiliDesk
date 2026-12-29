import 'package:flutter/gestures.dart';

/// Delay desktop mouse fullscreen until a confirmed second release, without
/// changing touch/mobile timing or modifying Flutter's gesture recognizer.
DoubleTapGestureRecognizer createPlayerDoubleTapRecognizer({
  required bool isDesktop,
  required GestureTapDownCallback onDoubleTapDown,
}) {
  TapDownDetails? pendingMouse;
  return DoubleTapGestureRecognizer()
    ..onDoubleTapDown = ((details) {
      pendingMouse = null;
      if (isDesktop && details.kind == PointerDeviceKind.mouse) {
        pendingMouse = details;
      } else {
        onDoubleTapDown(details);
      }
    })
    ..onDoubleTap = (() {
      final details = pendingMouse;
      pendingMouse = null;
      if (details != null) onDoubleTapDown(details);
    })
    ..onDoubleTapCancel = (() => pendingMouse = null);
}
