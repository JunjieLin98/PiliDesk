/// Shared URL trust boundaries for app routing, embedded browsers and cookies.
abstract final class WebNavigationPolicy {
  static final _scheme = RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:');
  static final _barePort = RegExp(r'^[A-Za-z0-9.-]+:\d+(?:[/#?]|$)');
  static final _controls = RegExp(r'[\x00-\x1f\x7f]');

  static bool isWebUri(Uri? uri) =>
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.hasAuthority &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;

  static Uri? webUri(String? value) {
    if (value == null || _controls.hasMatch(value)) return null;
    final uri = Uri.tryParse(value);
    return isWebUri(uri) ? uri : null;
  }

  static Uri? routeUri(String value) {
    if (_controls.hasMatch(value)) return null;
    var normalized = value.trim();
    if (normalized.startsWith('//')) {
      normalized = 'https:$normalized';
    } else if (!_scheme.hasMatch(normalized) ||
        _barePort.hasMatch(normalized)) {
      normalized = 'https://$normalized';
    }
    final uri = Uri.tryParse(normalized);
    if (isWebUri(uri)) return uri;
    if (uri != null &&
        uri.scheme == 'bilibili' &&
        uri.hasAuthority &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty) {
      return uri;
    }
    return null;
  }

  static final _biliHost = RegExp(
    r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)*bilibili\.com$',
    caseSensitive: false,
  );

  static bool isBiliHost(String host) => _biliHost.hasMatch(host);

  static bool isBiliHttps(Uri? uri) =>
      isWebUri(uri) && uri!.scheme == 'https' && isBiliHost(uri.host);

  static bool isNotePage(Uri? uri) =>
      isBiliHttps(uri) &&
      uri!.host == 'www.bilibili.com' &&
      (uri.path == '/h5/note-app' || uri.path.startsWith('/h5/note-app/'));

  static bool isNoteWrite(Uri? uri) =>
      isBiliHttps(uri) &&
      uri!.host == 'api.bilibili.com' &&
      uri.path == '/x/note/add';

  static bool isShortHost(String host) =>
      host == 'b23.tv' || host == 'bili2233.cn';

  // Only allow web documents and ordinary web-owned subframes. An embedded
  // page must never hand arbitrary local/custom schemes to WebView or the OS.
  static bool allowNavigation(Uri? uri, {required bool isMainFrame}) {
    if (isWebUri(uri)) return true;
    if (uri == null) return false;
    if (uri.toString() == 'about:blank') return true;
    return !isMainFrame && (uri.scheme == 'data' || uri.scheme == 'blob');
  }
}
