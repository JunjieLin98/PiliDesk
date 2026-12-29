import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/common/widgets/route_aware_mixin.dart'
    show routeObserver;
import 'package:PiliPlus/common/widgets/selection_text.dart';
import 'package:PiliPlus/desktop/windows/web_frame.dart';
import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/models/common/webview_menu_type.dart';
import 'package:PiliPlus/plugin/linux_webview.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/string_ext.dart';
import 'package:PiliPlus/utils/linux_cookie_manager.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:PiliPlus/utils/web_navigation_policy.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_all_linux/webview_all_linux.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart'
    hide WebResourceResponse;

class WebviewPage extends StatefulWidget {
  const WebviewPage({
    super.key,
    this.url,
    this.oid,
    this.title,
  });

  // note
  final int? oid;
  final String? title;
  final String? url;

  @override
  State<WebviewPage> createState() => _WebviewPageState();
}

class _WebviewPageState extends State<WebviewPage> with RouteAware {
  late String _currentUrl;
  late final String userAgent;
  late final RxString _title;
  final RxDouble _progress = 1.0.obs;
  bool _inApp = false;
  bool _off = false;

  InAppWebViewController? _webViewController;
  LinuxWebViewController? _linuxController;

  @override
  void initState() {
    super.initState();
    final parameters = Get.parameters;
    _currentUrl =
        WebNavigationPolicy.webUri(
          (widget.url ?? parameters['url']).http2https,
        )?.toString() ??
        '';
    _title = _currentUrl.obs;
    userAgent = switch (parameters['uaType']) {
      'pc' => BrowserUa.pc,
      'mob' => BrowserUa.mob,
      _ => BrowserUa.platform,
    };
    if (Get.arguments case final Map map) {
      _inApp = map['inApp'] ?? false;
      _off = map['off'] ?? false;
    }

    if (Platform.isAndroid) {
      routeObserver.subscribe(this, Get.routing.route as GetPageRoute);
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) routeObserver.unsubscribe(this);
    _linuxController = null;
    _webViewController = null;
    super.dispose();
  }

  bool _isPop = false;
  @override
  void didPop() {
    setState(() {
      _webViewController = null;
      _isPop = true;
    });
    super.didPop();
  }

  List<Widget> get _actions {
    return [
      PopupMenuButton<WebviewMenuItem>(
        onSelected: _handleMenuItem,
        itemBuilder: (context) => <PopupMenuEntry<WebviewMenuItem>>[
          ...WebviewMenuItem.values
              .take(WebviewMenuItem.values.length - 1)
              .map(
                (item) => PopupMenuItem(
                  value: item,
                  child: Text(item.title),
                ),
              ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: WebviewMenuItem.goBack,
            child: Text(
              WebviewMenuItem.goBack.title,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> get _linuxActions => [
    _LinuxContextMenuButton(onSelected: _handleMenuItem),
  ];

  Future<void> _handleMenuItem(WebviewMenuItem item) async {
    switch (item) {
      case WebviewMenuItem.refresh:
        if (Platform.isLinux) {
          _linuxController?.reload();
        } else {
          _webViewController?.reload();
        }
        break;
      case WebviewMenuItem.copy:
        if (Platform.isLinux) {
          Utils.copyText(_currentUrl);
        } else {
          WebUri? uri = await _webViewController?.getUrl();
          if (uri != null) {
            Utils.copyText(uri.toString());
          }
        }
        break;
      case WebviewMenuItem.openInBrowser:
        final current = Platform.isLinux
            ? _currentUrl
            : (await _webViewController?.getUrl())?.toString();
        final uri = WebNavigationPolicy.webUri(current);
        if (uri != null) PageUtils.launchURL(uri.toString());
        break;
      case WebviewMenuItem.clearCache:
        try {
          if (Platform.isLinux) {
            await LinuxCookieManager.clearAllWebsiteData();
            _linuxController?.reload();
            SmartDialog.showToast('已清理缓存并刷新', alignment: Alignment.topCenter);
          } else {
            await InAppWebViewController.clearAllCache();
            await _webViewController?.clearHistory();
            SmartDialog.showToast('已清理');
          }
        } catch (e) {
          SmartDialog.showToast(e.toString());
        }
        break;
      case WebviewMenuItem.goBack:
        if (Platform.isLinux) {
          _linuxController?.goBack();
        } else {
          if (await _webViewController?.canGoBack() == true) {
            _webViewController?.goBack();
          } else {
            Get.back();
          }
        }
        break;
      case WebviewMenuItem.resetCookie:
        if (Platform.isLinux) {
          try {
            final controller = _linuxController;
            if (controller == null ||
                !LinuxCookieManager.isBiliDomain(_currentUrl)) {
              break;
            }
            await LinuxCookieManager.setSessionCookies(controller, _currentUrl);
            if (mounted) controller.reload();
          } catch (_) {
            if (mounted) SmartDialog.showToast('Cookie 初始化失败');
          }
        } else {
          await LoginUtils.setWebCookie();
          SmartDialog.showToast('设置成功，刷新或重新打开网页');
        }
        break;
    }
  }

  List<WebViewUserScript> _getLinuxUserScripts() {
    final uri = WebNavigationPolicy.webUri(_currentUrl);
    return [
      if (WebNavigationPolicy.isNotePage(uri))
        const WebViewUserScript(
          source: """
document.addEventListener('click', function(e) {
  var finishBtn = e.target && e.target.closest ? e.target.closest('.finish-btn') : null;
  if (finishBtn) {
    window.PiliPlus.postMessage('finishButtonClicked');
    return;
  }
  var infoBar = e.target && e.target.closest ? e.target.closest('.info-bar') : null;
  if (infoBar) {
    window.PiliPlus.postMessage('infoBarClicked');
    return;
  }
}, true);
""",
          forMainFrameOnly: true,
        ),
      if (WebNavigationPolicy.isBiliHttps(uri) &&
          uri!.host == 'live.bilibili.com')
        const WebViewUserScript(
          source: """
(function() {
  function injectStyle() {
    if (document.getElementById('pili-live-style')) return;
    var s = document.createElement('style');
    s.id = 'pili-live-style';
    s.textContent = 'div.open-app-btn.bili-btn-warp {display:none !important;} #app__display-area > div.control-panel {display:none !important;}';
    (document.head || document.documentElement).appendChild(s);
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', injectStyle);
  } else {
    injectStyle();
  }
})();
""",
          forMainFrameOnly: true,
        ),
    ];
  }

  Widget _buildLinuxView(BuildContext context) {
    return Scaffold(
      appBar: widget.url != null
          ? null
          : AppBar(
              title: Obx(
                () => Text(
                  _title.value.isNotEmpty ? _title.value : _currentUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              bottom: PreferredSize(
                preferredSize: Size.zero,
                child: Obx(
                  () => _progress.value < 1
                      ? LinearProgressIndicator(value: _progress.value)
                      : const SizedBox.shrink(),
                ),
              ),
              actions: _linuxActions,
            ),
      body: LinuxWebview(
        initialUrl: _currentUrl,
        userAgent: userAgent,
        userScripts: _getLinuxUserScripts(),
        onWebViewCreated: (ctr) {
          _linuxController = ctr;
        },
        beforeInitialLoad: (controller) =>
            LinuxCookieManager.setSessionCookies(controller, _currentUrl),
        onUrlChanged: (u) {
          final previousUrl = _currentUrl;
          _currentUrl = u;
          if (_title.value.isEmpty || _title.value == previousUrl) {
            _title.value = u;
          }
        },
        onTitleChanged: (t) {
          _title.value = t;
        },
        onProgress: (p) {
          _progress.value = p;
        },
        onWebMessageReceived: (msg) {
          if (!mounted ||
              !WebNavigationPolicy.isNotePage(
                WebNavigationPolicy.webUri(_currentUrl),
              )) {
            return;
          }
          final msgStr = msg.toString();
          if (msgStr == 'finishButtonClicked') {
            Get.back();
          } else if (msgStr == 'infoBarClicked') {
            final uri = WebNavigationPolicy.webUri(_currentUrl);
            final oid =
                int.tryParse(uri?.queryParameters['oid'] ?? '') ?? widget.oid;
            if (oid != null && oid > 0) PiliScheme.videoPush(oid, null);
          }
        },
        onNavigationRequest: (request) async {
          final uri = Uri.tryParse(request.url);
          if (request.isMainFrame && !_inApp && uri?.scheme == 'bilibili') {
            await PiliScheme.routePush(uri!, selfHandle: true, off: _off);
            return NavigationDecision.prevent;
          }
          return WebNavigationPolicy.allowNavigation(
                uri,
                isMainFrame: request.isMainFrame,
              )
              ? NavigationDecision.navigate
              : NavigationDecision.prevent;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_currentUrl.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('不支持此链接')),
      );
    }
    if (Platform.isLinux) {
      return _buildLinuxView(context);
    }
    if (Platform.isWindows) {
      return WindowsWebFrame(
        builder: (profile) => _buildBrowser(context, profile),
        close: Get.back,
      );
    }
    return _buildBrowser(context, null);
  }

  Widget _buildBrowser(
    BuildContext context,
    WebViewEnvironment? webViewEnvironment,
  ) {
    return Scaffold(
      appBar: widget.url != null
          ? null
          : AppBar(
              title: Obx(
                () => Text(
                  _title.value.isNotEmpty ? _title.value : _currentUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              bottom: PreferredSize(
                preferredSize: Size.zero,
                child: Obx(
                  () => _progress.value < 1
                      ? LinearProgressIndicator(value: _progress.value)
                      : const SizedBox.shrink(),
                ),
              ),
              actions: _isPop ? null : _actions,
            ),
      body: _isPop
          ? null
          : SafeArea(
              child: InAppWebView(
                webViewEnvironment: webViewEnvironment,
                initialSettings: InAppWebViewSettings(
                  clearCache: true,
                  javaScriptEnabled: true,
                  forceDark: ForceDark.AUTO,
                  useHybridComposition: true,
                  algorithmicDarkeningAllowed: true,
                  useShouldOverrideUrlLoading: true,
                  userAgent: userAgent,
                  mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
                ),
                initialUrlRequest: URLRequest(
                  url: WebUri.uri(Uri.tryParse(_currentUrl) ?? Uri()),
                ),
                onWebViewCreated: (InAppWebViewController controller) {
                  _webViewController = controller;
                  if (WebNavigationPolicy.isNotePage(
                    WebNavigationPolicy.webUri(_currentUrl),
                  )) {
                    controller
                      ..addJavaScriptHandler(
                        handlerName: 'finishButtonClicked',
                        callback: (args) async {
                          final uri = (await controller.getUrl())?.uriValue;
                          if (mounted && WebNavigationPolicy.isNotePage(uri)) {
                            Get.back();
                          }
                        },
                      )
                      ..addJavaScriptHandler(
                        handlerName: 'infoBarClicked',
                        callback: (args) async {
                          final uri = (await controller.getUrl())?.uriValue;
                          if (!mounted ||
                              !WebNavigationPolicy.isNotePage(uri)) {
                            return;
                          }
                          final oid =
                              int.tryParse(uri!.queryParameters['oid'] ?? '') ??
                              widget.oid;
                          if (oid != null && oid > 0) {
                            PiliScheme.videoPush(oid, null);
                          }
                        },
                      );
                  }
                },
                onProgressChanged: (controller, progress) {
                  _progress.value = progress / 100;
                },
                onTitleChanged: (controller, title) {
                  _title.value = title ?? '';
                },
                onCloseWindow: (controller) {
                  if (mounted) Get.back();
                },
                onLoadStop: (controller, uri) {
                  final current = uri?.uriValue;
                  if (WebNavigationPolicy.isNotePage(current)) {
                    controller
                      ..evaluateJavascript(
                        source: """
document.querySelector('.finish-btn')?.addEventListener('click', function() {
    window.flutter_inappwebview.callHandler('finishButtonClicked');
});
""",
                      )
                      ..evaluateJavascript(
                        source: """
document.querySelector('.info-bar')?.addEventListener('click', function() {
    window.flutter_inappwebview.callHandler('infoBarClicked');
});
""",
                      );
                  } else if (WebNavigationPolicy.isBiliHttps(current) &&
                      current!.host == 'live.bilibili.com') {
                    controller.evaluateJavascript(
                      source: '''
document.styleSheets[0].insertRule('div.open-app-btn.bili-btn-warp {display:none;}', 0);
document.styleSheets[0].insertRule('#app__display-area > div.control-panel {display:none;}', 0);
                  ''',
                    );
                  }
                  // _webViewController?.evaluateJavascript(
                  //   source: '''
                  //     document.querySelector('#internationalHeader').remove();
                  //     document.querySelector('#message-navbar').remove();
                  //   ''',
                  // );
                },
                onDownloadStartRequest: Platform.isAndroid
                    ? (controller, request) {
                        final target = WebNavigationPolicy.webUri(
                          request.url.toString(),
                        );
                        if (target == null || !mounted) return;
                        showDialog(
                          context: context,
                          builder: (context) {
                            String suggestedFilename = request.suggestedFilename
                                .toString();
                            final fileSize = request.contentLength.formatSize;
                            try {
                              suggestedFilename = Uri.decodeComponent(
                                suggestedFilename,
                              );
                            } catch (e) {
                              if (kDebugMode) debugPrint(e.toString());
                            }
                            final url = target.toString();
                            return AlertDialog(
                              title: Text(
                                '下载文件: $suggestedFilename ?',
                                style: const TextStyle(fontSize: 18),
                              ),
                              content: SelectionText(url),
                              actions: [
                                TextButton(
                                  onPressed: Get.back,
                                  child: Text(
                                    '取消',
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .outline,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    Get.back();
                                    PageUtils.launchURL(url);
                                  },
                                  child: Text('确定 ($fileSize)'),
                                ),
                              ],
                            );
                          },
                        );
                        _progress.value = 1;
                      }
                    : null,
                shouldInterceptAjaxRequest: (controller, ajaxRequest) async {
                  final raw = ajaxRequest.url.toString();
                  final uri = WebNavigationPolicy.webUri(
                    raw.startsWith('//') ? 'https:$raw' : raw,
                  );
                  if (WebNavigationPolicy.isNoteWrite(uri) &&
                      widget.title != null &&
                      ajaxRequest.data is String) {
                    return ajaxRequest
                      ..data = (ajaxRequest.data as String).replaceFirst(
                        '&title=--&',
                        '&title=${Uri.encodeQueryComponent(widget.title!)}&',
                      );
                  }
                  return null;
                },
                shouldInterceptRequest: (controller, request) async {
                  final uri = request.url.uriValue;
                  if (WebNavigationPolicy.isBiliHttps(uri) &&
                      uri.host == 'passport.bilibili.com' &&
                      (uri.path == '/x/passport-login/web' ||
                          uri.path.startsWith('/x/passport-login/web/'))) {
                    _progress.value = 1;
                    return WebResourceResponse();
                  }
                  return null;
                },
                shouldOverrideUrlLoading: (controller, navigationAction) async {
                  final uri = navigationAction.request.url?.uriValue;
                  final mainFrame = navigationAction.isForMainFrame;
                  if (mainFrame &&
                      !_inApp &&
                      uri != null &&
                      (WebNavigationPolicy.isWebUri(uri) ||
                          uri.scheme == 'bilibili')) {
                    if (await PiliScheme.routePush(
                      uri,
                      selfHandle: true,
                      off: _off,
                    )) {
                      _progress.value = 1;
                      return .CANCEL;
                    }
                  }
                  if (!WebNavigationPolicy.allowNavigation(
                    uri,
                    isMainFrame: mainFrame,
                  )) {
                    _progress.value = 1;
                    return .CANCEL;
                  }
                  return .ALLOW;
                },
              ),
            ),
    );
  }
}

/// Opens a GTK menu above the native WebView.
class _LinuxContextMenuButton extends StatefulWidget {
  const _LinuxContextMenuButton({required this.onSelected});

  final ValueChanged<WebviewMenuItem> onSelected;

  @override
  State<_LinuxContextMenuButton> createState() =>
      _LinuxContextMenuButtonState();
}

class _LinuxContextMenuButtonState extends State<_LinuxContextMenuButton> {
  static const _channel = MethodChannel(
    'com.example.piliplus/linux_context_menu',
  );
  static int _nextRequestId = 0;
  int? _requestId;

  Future<void> _show() async {
    if (_requestId != null) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    RenderObject? ancestor = box;
    while (ancestor != null && ancestor is! RenderView) {
      ancestor = ancestor.parent;
    }
    if (ancestor is! RenderView || ancestor.child == null) return;

    // Include the app's UI scaling, excluding the display's device pixel ratio.
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(ancestor.child),
      Offset.zero & box.size,
    );
    final scale =
        ancestor.configuration.devicePixelRatio /
        ancestor.flutterView.devicePixelRatio;
    final entries = <WebviewMenuItem?>[
      ...WebviewMenuItem.values.take(WebviewMenuItem.values.length - 1),
      null,
      WebviewMenuItem.goBack,
    ];
    final requestId = ++_nextRequestId;
    _requestId = requestId;
    final int? index;
    try {
      index = await _channel.invokeMethod<int>('show', {
        'requestId': requestId,
        'items': entries.map((entry) => entry?.title).toList(),
        'x': rect.left * scale,
        'y': rect.top * scale,
        'width': rect.width * scale,
        'height': rect.height * scale,
      });
    } catch (error) {
      debugPrint('LinuxContextMenu.show failed: $error');
      return;
    } finally {
      _requestId = null;
    }
    if (!mounted) return;
    final value = index != null && index >= 0 && index < entries.length
        ? entries[index]
        : null;
    if (value != null) widget.onSelected(value);
  }

  @override
  void dispose() {
    if (_requestId case final requestId?) {
      unawaited(
        _channel
            .invokeMethod<void>('dismiss', {
              'requestId': requestId,
            })
            .catchError((Object error) {
              debugPrint('LinuxContextMenu dismiss failed: $error');
            }),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.more_vert),
    tooltip: MaterialLocalizations.of(context).showMenuTooltip,
    onPressed: _show,
  );
}
