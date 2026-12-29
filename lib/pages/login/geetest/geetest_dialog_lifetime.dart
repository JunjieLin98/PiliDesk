import 'dart:async';
import 'dart:convert';

/// A JS string literal that is also safe inside an inline HTML script element.
String geetestJsLiteral(String value) =>
    jsonEncode(value)
        .replaceAll('<', r'\u003c')
        .replaceAll('>', r'\u003e')
        .replaceAll('&', r'\u0026')
        .replaceAll('\u2028', r'\u2028')
        .replaceAll('\u2029', r'\u2029');

String geetestConfigPrefix(String endpoint, String gt) =>
    '$endpoint?gt=${Uri.encodeQueryComponent(gt)}&callback=geetest_';

String geetestHtmlAttribute(String value) =>
    const HtmlEscape(HtmlEscapeMode.attribute).convert(value);

/// Owns timers and generations of the user-operated verification dialog.
/// The browser itself is supplied by the widget; no verification is performed
/// here. Only the latest generation can process a probe or finish the dialog.
class GeetestDialogLifetime {
  Timer? _poll, _fallback;
  int _generation = 0;
  bool _done = false;
  bool get done => _done;

  bool Function() start({
    required Future<void> Function(bool Function()) probe,
    required Future<void> Function(bool Function()) fallback,
  }) {
    _cancelTimers();
    final generation = ++_generation;
    bool current() => !_done && _generation == generation;
    if (!current()) return current;
    bool probing = false;
    _poll = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!current() || probing) return;
      probing = true;
      unawaited(() async {
        try {
          await probe(current);
        } catch (_) {
          // A retired or temporarily unavailable browser cannot resurrect
          // a verification dialog through its outstanding Future.
        } finally {
          probing = false;
        }
      }());
    });
    _fallback = Timer(const Duration(seconds: 5), () {
      if (!current()) return;
      unawaited(() async {
        try {
          await fallback(current);
        } catch (_) {
          // A failed fallback is not an unhandled asynchronous UI error.
        }
      }());
    });
    return current;
  }

  bool finish() {
    if (_done) return false;
    _done = true;
    _generation++;
    _cancelTimers();
    return true;
  }

  void _cancelTimers() {
    _poll?.cancel();
    _fallback?.cancel();
    _poll = null;
    _fallback = null;
  }
}
