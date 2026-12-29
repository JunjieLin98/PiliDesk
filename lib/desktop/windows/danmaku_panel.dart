import 'package:material_ui/material_ui.dart';

/// Snapshots the currently visible overlay without starting a second request.
class WindowsDanmakuPanel extends StatefulWidget {
  const WindowsDanmakuPanel({
    super.key,
    required this.readVisible,
    required this.send,
  });

  final List<String> Function() readVisible;
  final VoidCallback send;

  @override
  State<WindowsDanmakuPanel> createState() => _WindowsDanmakuPanelState();
}

class _WindowsDanmakuPanelState extends State<WindowsDanmakuPanel> {
  late List<String> _visible = widget.readVisible();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              const Expanded(child: Text('当前画面弹幕')),
              IconButton(
                tooltip: '刷新弹幕列表',
                icon: const Icon(Icons.refresh),
                onPressed: () =>
                    setState(() => _visible = widget.readVisible()),
              ),
              TextButton(onPressed: widget.send, child: const Text('发弹幕')),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _visible.isEmpty
              ? const Center(child: Text('当前没有弹幕，播放后可刷新'))
              : ListView.builder(
                  itemCount: _visible.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: SelectableText(_visible[index]),
                  ),
                ),
        ),
      ],
    );
  }
}
