import 'package:PiliPlus/utils/login_utils.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

/// Fail closed instead of letting a null profile create a default WebView2
/// user-data folder beside the executable.
class WindowsWebFrame extends StatefulWidget {
  const WindowsWebFrame({
    super.key,
    required this.builder,
    required this.close,
  });

  final Widget Function(WebViewEnvironment) builder;
  final VoidCallback close;

  @override
  State<WindowsWebFrame> createState() => _WindowsWebFrameState();
}

class _WindowsWebFrameState extends State<WindowsWebFrame> {
  late Future<WebViewEnvironment> _profile;

  @override
  void initState() {
    super.initState();
    _profile = LoginUtils.windowsWeb.open();
    LoginUtils.windowsWeb.revision.addListener(_accountChanged);
  }

  void _accountChanged() {
    if (mounted) setState(() => _profile = LoginUtils.windowsWeb.open());
  }

  @override
  void dispose() {
    LoginUtils.windowsWeb.revision.removeListener(_accountChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<WebViewEnvironment>(
      future: _profile,
      builder: (_, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData) {
          return widget.builder(snapshot.requireData);
        }
        return Material(
          child: Center(
            child:
                snapshot.connectionState == ConnectionState.done &&
                    snapshot.hasError
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('无法打开内置网页，请检查 WebView2 运行时。'),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        children: [
                          TextButton(
                            onPressed: widget.close,
                            child: const Text('关闭'),
                          ),
                          FilledButton(
                            onPressed: () => setState(() {
                              _profile = LoginUtils.windowsWeb.open();
                            }),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ],
                  )
                : const CircularProgressIndicator(),
          ),
        );
      },
    );
  }
}
