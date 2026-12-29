import 'package:PiliPlus/pages/video/reply/widgets/reply_layout.dart';
// Keep the existing SDK widget harness for the layout regression.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _root = ValueKey('reply');
const _header = ValueKey('header');
const _message = ValueKey('message');
const _actions = ValueKey('actions');
const _first = ValueKey('first');
const _last = ValueKey('last');
const _nested = ValueKey('nested');

Future<void> pump(
  WidgetTester t,
  double w, {
  bool? pad,
  VoidCallback? first,
  VoidCallback? last,
}) async {
  const header = SizedBox(
    key: _header,
    width: double.infinity,
    height: 34,
  );
  const message = SizedBox(
    key: _message,
    width: double.infinity,
    child: Text(
      '长评论内容，long wrapping text that must stay inside its parent. 长评论内容。',
      softWrap: true,
    ),
  );
  final actions = Row(
    key: _actions,
    children: [
      GestureDetector(
        key: _first,
        behavior: HitTestBehavior.opaque,
        onTap: first,
        child: const SizedBox(width: 48, height: 32),
      ),
      const Spacer(),
      GestureDetector(
        key: _last,
        behavior: HitTestBehavior.opaque,
        onTap: last,
        child: const SizedBox(width: 48, height: 32),
      ),
    ],
  );
  const nested = SizedBox(
    key: _nested,
    width: double.infinity,
    child: Text('nested response'),
  );
  final layout = pad == null
      ? ReplyLayout(
          key: _root,
          header: header,
          vote: null,
          message: message,
          pictures: null,
          actions: actions,
          replies: nested,
          divider: null,
        )
      : ReplyLayout(
          key: _root,
          pad: pad,
          header: header,
          vote: null,
          message: message,
          pictures: null,
          actions: actions,
          replies: nested,
          divider: null,
        );
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: w, child: layout),
        ),
      ),
    ),
  );
  await t.pump();
  expect(t.takeException(), isNull);
}

void main() {
  for (final w in [280.0, 320.0, 360.0, 361.0, 480.0]) {
    testWidgets('default pad preserves indentation at width $w', (t) async {
      await pump(t, w);
      final root = t.getRect(find.byKey(_root));
      final msg = t.getRect(find.byKey(_message));
      final actions = t.getRect(find.byKey(_actions));
      final nested = t.getRect(find.byKey(_nested));
      expect(t.getRect(find.byKey(_header)).left - root.left, 12);
      expect(msg.left - root.left, 57);
      expect(msg.width, w - 71);
      expect(actions.left - root.left, 50);
      expect(actions.width, w - 59);
      expect(actions.height, 32);
      expect(nested.left, msg.left);
      expect(msg.right, lessThanOrEqualTo(root.right));
      expect(actions.right, lessThanOrEqualTo(root.right));
      expect(nested.bottom, lessThanOrEqualTo(root.bottom));
    });
    testWidgets('pad=false preserves nested layout at width $w', (t) async {
      await pump(t, w, pad: false);
      final root = t.getRect(find.byKey(_root));
      final msg = t.getRect(find.byKey(_message));
      final actions = t.getRect(find.byKey(_actions));
      expect(msg.left - root.left, 12);
      expect(msg.width, w - 26);
      expect(actions.left - root.left, 4);
      expect(actions.width, w - 12);
    });
  }
  testWidgets('actions hit test respects gutter and dynamic pad', (t) async {
    int first = 0, last = 0;
    await pump(t, 280, pad: true, first: () => first++, last: () => last++);
    await t.tap(find.byKey(_first));
    await t.tap(find.byKey(_last));
    expect([first, last], [1, 1]);
    final root = t.getRect(find.byKey(_root));
    final y = t.getRect(find.byKey(_actions)).center.dy;
    await t.tapAt(Offset(root.left + 10, y));
    expect([first, last], [1, 1]);
    await pump(t, 280, pad: false, first: () => first++, last: () => last++);
    await t.tapAt(
      Offset(root.left + 10, t.getRect(find.byKey(_actions)).center.dy),
    );
    expect([first, last], [2, 1]);
  });
}
