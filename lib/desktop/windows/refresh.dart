import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

/// One command per route. Keep-alive pages may all be mounted at once.
/// An ambiguous or temporarily empty selection must never fall back to "all".
class WindowsRefreshCommand {
  final _targets = <_WindowsRefreshTargetState>{};

  Future<void> run() async {
    final active = _targets.where((target) => target.active).singleOrNull;
    if (active != null) await active.invoke();
  }
}

class WindowsRefreshScope extends InheritedWidget {
  const WindowsRefreshScope({
    super.key,
    required this.command,
    required super.child,
  }) : _path = const [];

  WindowsRefreshScope._tab(
    WindowsRefreshScope parent,
    TabController controller,
    int index,
    Widget child,
  ) : command = parent.command,
      _path = [...parent._path, (controller, index)],
      super(child: child);

  final WindowsRefreshCommand command;
  final List<(TabController, int)> _path;
  bool get _active => _path.every((entry) {
    final (controller, index) = entry;
    return controller.animation != null &&
        !controller.indexIsChanging &&
        controller.index == index &&
        controller.offset.abs() < 0.001;
  });

  /// Read the full tab path at dispatch time, including nested PGC/note tabs.
  /// Outside a Windows frame keep the original widgets and controller behavior.
  static List<Widget> tabs(
    BuildContext context,
    TabController controller,
    List<Widget> children,
  ) {
    final parent = context
        .dependOnInheritedWidgetOfExactType<WindowsRefreshScope>();
    if (parent == null) return children;
    return [
      for (final (index, child) in children.indexed)
        WindowsRefreshScope._tab(parent, controller, index, child),
    ];
  }

  @override
  bool updateShouldNotify(WindowsRefreshScope oldWidget) =>
      command != oldWidget.command || !listEquals(_path, oldWidget._path);
}

class WindowsRefreshTarget extends StatefulWidget {
  const WindowsRefreshTarget({
    super.key,
    required this.onRefresh,
    required this.child,
  });
  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  State<WindowsRefreshTarget> createState() => _WindowsRefreshTargetState();
}

class _WindowsRefreshTargetState extends State<WindowsRefreshTarget> {
  WindowsRefreshScope? _scope;
  ModalRoute<dynamic>? _route;
  bool _busy = false;

  Future<void> invoke() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get active =>
      _route?.isCurrent == true &&
      _route?.popDisposition != RoutePopDisposition.doNotPop &&
      _scope?._active == true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _scope?.command._targets.remove(this);
    _scope = context.dependOnInheritedWidgetOfExactType<WindowsRefreshScope>();
    _scope?.command._targets.add(this);
  }

  @override
  void deactivate() {
    _scope?.command._targets.remove(this);
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      widget.child,
      if (_busy)
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: LinearProgressIndicator(
              minHeight: 2,
              semanticsLabel: '正在刷新',
            ),
          ),
        ),
    ],
  );
}
