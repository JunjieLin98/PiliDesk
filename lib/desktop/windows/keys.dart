import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

/// Flutter TextField and PiliPlus's rich comment editor both implement
/// TextInputClient. Test the focused subtree so a hidden route's editor
/// cannot suppress shortcuts in the active window.
abstract final class WindowsKeys {
  static TextInputClient? get editor {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context is StatefulElement && context.state is TextInputClient) {
      return context.state as TextInputClient;
    }
    TextInputClient? input;
    context?.visitAncestorElements((e) {
      if (e is StatefulElement && e.state is TextInputClient) {
        input = e.state as TextInputClient;
        return false;
      }
      return true;
    });
    return input;
  }

  static bool get editing => editor != null;

  static bool get composing {
    final range = editor?.currentTextEditingValue?.composing;
    return range != null && range.isValid && !range.isCollapsed;
  }

  /// SmartDialog is an overlay, not always a Navigator route. Both kinds
  /// of modal UI must block commands on the underlying page.
  static bool routeActive(BuildContext context) =>
      context.mounted &&
      ModalRoute.isCurrentOf(context) != false &&
      !SmartDialog.checkExist();

  static KeyEventResult beforeFocus(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    final input = editor;
    if (input == null) {
      return event is KeyRepeatEvent
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    final composing = input.currentTextEditingValue?.composing;
    if (composing != null && composing.isValid && !composing.isCollapsed) {
      // Keep the native IME in control. Do not run Flutter's DismissIntent.
      return KeyEventResult.skipRemainingHandlers;
    }
    if (event is KeyDownEvent) {
      FocusManager.instance.primaryFocus?.unfocus(
        disposition: UnfocusDisposition.previouslyFocusedChild,
      );
    }
    return KeyEventResult.handled;
  }

  static KeyEventResult afterFocus(KeyEvent event, VoidCallback onBack) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    // Only a fresh press can pop. A held key cannot leave fullscreen and
    // immediately dismiss the video route on the same press.
    if (event is KeyDownEvent) onBack();
    return KeyEventResult.handled;
  }
}

/// Decline the shortcut itself rather than consuming the native IME's key.
/// The page's own search editor is allowed only outside composition.
class WindowsRouteShortcut extends SingleActivator {
  const WindowsRouteShortcut(
    super.trigger, {
    required this.routeActive,
    this.editorAllowed,
    super.control = false,
    super.alt = false,
  }) : super(includeRepeats: false);

  final bool Function() routeActive;
  final FocusNode? editorAllowed;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      super.accepts(event, state) &&
      routeActive() &&
      !WindowsKeys.composing &&
      (!WindowsKeys.editing || editorAllowed?.hasFocus == true);
}
