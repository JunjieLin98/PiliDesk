import 'package:PiliPlus/pages/video/reply/widgets/reply_header_layout.dart'
    show kReplyAvatarSize;
import 'package:PiliPlus/pages/video/reply/widgets/reply_layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _kTestWidths = <double>[280.0, 320.0, 360.0, 361.0, 480.0];

const _kHeaderKey = Key('reply_header');
const _kVoteKey = Key('reply_vote');
const _kMessageKey = Key('reply_message');
const _kPicturesKey = Key('reply_pictures');
const _kActionsKey = Key('reply_actions');
const _kRepliesKey = Key('reply_replies');
const _kDividerKey = Key('reply_divider');

const _kVoteHeight = 20.0;
const _kMessageHeight = 40.0;
const _kPicturesHeight = 30.0;
const _kActionHeight = 32.0;
const _kRepliesHeight = 24.0;
const _kDividerHeight = 0.3;

// Vertical layout checkpoints from ReplyLayout constants:
// top=14, header=34, headerBottom=10 => voteTop=58
// vote=20 => messageTop=78, message=40 => picturesTop=118
// pictures=30, picBottom=4, actionTop=4 => actionsTop=156
// action=32, repliesTop=5 => repliesTop=193
// replies=24, repliesBottom=12 => dividerTop=229, divider=0.3 => total=229.3
const _kHeaderTop = 14.0;
const _kVoteTop = 58.0;
const _kMessageTop = 78.0;
const _kPicturesTop = 118.0;
const _kActionsTop = 156.0;
const _kRepliesTop = 193.0;
const _kDividerTop = 229.0;
const _kFullTotalHeight = 229.3;

// When optional slots (vote/pictures/actions/replies/divider) are null:
// header ends at dy=58, message=40 => 98, bottomPadding=5 => total=103.0
const _kMinimalMessageTop = 58.0;
const _kMinimalTotalHeight = 103.0;

class _ReplyLayoutHarness extends StatelessWidget {
  const _ReplyLayoutHarness({
    required this.width,
    required this.pad,
    required this.onTap,
    this.includeOptionalSlots = true,
  });

  final double width;
  final bool? pad;
  final void Function(String slot) onTap;
  final bool includeOptionalSlots;

  @override
  Widget build(BuildContext context) {
    final header = GestureDetector(
      key: _kHeaderKey,
      behavior: HitTestBehavior.opaque,
      onTap: () => onTap('header'),
      child: const SizedBox.expand(),
    );
    final vote = includeOptionalSlots
        ? GestureDetector(
            key: _kVoteKey,
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap('vote'),
            child: const SizedBox(
              width: double.infinity,
              height: _kVoteHeight,
            ),
          )
        : null;
    final message = GestureDetector(
      key: _kMessageKey,
      behavior: HitTestBehavior.opaque,
      onTap: () => onTap('message'),
      child: const SizedBox(
        width: double.infinity,
        height: _kMessageHeight,
      ),
    );
    final pictures = includeOptionalSlots
        ? GestureDetector(
            key: _kPicturesKey,
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap('pictures'),
            child: const SizedBox(
              width: double.infinity,
              height: _kPicturesHeight,
            ),
          )
        : null;
    final actions = includeOptionalSlots
        ? GestureDetector(
            key: _kActionsKey,
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap('actions'),
            child: const SizedBox.expand(),
          )
        : null;
    final replies = includeOptionalSlots
        ? GestureDetector(
            key: _kRepliesKey,
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap('replies'),
            child: const SizedBox(
              width: double.infinity,
              height: _kRepliesHeight,
            ),
          )
        : null;
    final divider = includeOptionalSlots
        ? const SizedBox.expand(key: _kDividerKey)
        : null;

    final replyLayout = pad == null
        ? ReplyLayout(
            header: header,
            vote: vote,
            message: message,
            pictures: pictures,
            actions: actions,
            replies: replies,
            divider: divider,
          )
        : ReplyLayout(
            pad: pad!,
            header: header,
            vote: vote,
            message: message,
            pictures: pictures,
            actions: actions,
            replies: replies,
            divider: divider,
          );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: replyLayout,
        ),
      ),
    );
  }
}

void _expectFullGeometryAndConstraints(
  WidgetTester tester, {
  required double width,
  required bool pad,
}) {
  expect(kReplyAvatarSize, 34.0);

  final layoutRect = tester.getRect(find.byType(ReplyLayout));
  final origin = layoutRect.topLeft;

  expect(layoutRect.width, width);
  expect(layoutRect.height, closeTo(_kFullTotalHeight, 1e-6));

  final expectedContentDx = pad ? 57.0 : 12.0;
  final expectedContentWidth = pad ? width - 71.0 : width - 26.0;
  final expectedContentConstraints = BoxConstraints(
    maxWidth: expectedContentWidth,
  );

  final expectedActionDx = pad ? 50.0 : 4.0;
  final expectedActionWidth = pad ? width - 59.0 : width - 12.0;

  // Header: x=12, y=14, width=W-20, height=34
  expect(
    tester.getRect(find.byKey(_kHeaderKey)).shift(-origin),
    Rect.fromLTWH(12.0, _kHeaderTop, width - 20.0, kReplyAvatarSize),
  );
  expect(
    tester.renderObject<RenderBox>(find.byKey(_kHeaderKey)).constraints,
    BoxConstraints.tightFor(width: width - 20.0, height: kReplyAvatarSize),
  );

  // Vote
  expect(
    tester.getRect(find.byKey(_kVoteKey)).shift(-origin),
    Rect.fromLTWH(
      expectedContentDx,
      _kVoteTop,
      expectedContentWidth,
      _kVoteHeight,
    ),
  );
  expect(
    tester.renderObject<RenderBox>(find.byKey(_kVoteKey)).constraints,
    expectedContentConstraints,
  );

  // Message: padded x=57 / W-71; unpadded x=12 / W-26
  expect(
    tester.getRect(find.byKey(_kMessageKey)).shift(-origin),
    Rect.fromLTWH(
      expectedContentDx,
      _kMessageTop,
      expectedContentWidth,
      _kMessageHeight,
    ),
  );
  expect(
    tester.renderObject<RenderBox>(find.byKey(_kMessageKey)).constraints,
    expectedContentConstraints,
  );

  // Pictures
  expect(
    tester.getRect(find.byKey(_kPicturesKey)).shift(-origin),
    Rect.fromLTWH(
      expectedContentDx,
      _kPicturesTop,
      expectedContentWidth,
      _kPicturesHeight,
    ),
  );
  expect(
    tester.renderObject<RenderBox>(find.byKey(_kPicturesKey)).constraints,
    expectedContentConstraints,
  );

  // Actions: padded x=50 / W-59; unpadded x=4 / W-12; height=32
  expect(
    tester.getRect(find.byKey(_kActionsKey)).shift(-origin),
    Rect.fromLTWH(
      expectedActionDx,
      _kActionsTop,
      expectedActionWidth,
      _kActionHeight,
    ),
  );
  expect(
    tester.renderObject<RenderBox>(find.byKey(_kActionsKey)).constraints,
    BoxConstraints.tight(Size(expectedActionWidth, _kActionHeight)),
  );

  // Replies
  expect(
    tester.getRect(find.byKey(_kRepliesKey)).shift(-origin),
    Rect.fromLTWH(
      expectedContentDx,
      _kRepliesTop,
      expectedContentWidth,
      _kRepliesHeight,
    ),
  );
  expect(
    tester.renderObject<RenderBox>(find.byKey(_kRepliesKey)).constraints,
    expectedContentConstraints,
  );

  // Divider
  final dividerRect = tester.getRect(find.byKey(_kDividerKey)).shift(-origin);
  expect(dividerRect.left, expectedContentDx);
  expect(dividerRect.top, _kDividerTop);
  expect(dividerRect.width, expectedContentWidth);
  expect(dividerRect.height, closeTo(_kDividerHeight, 1e-6));
  expect(
    tester.renderObject<RenderBox>(find.byKey(_kDividerKey)).constraints,
    BoxConstraints.tightFor(
      width: expectedContentWidth,
      height: _kDividerHeight,
    ),
  );
}

Future<void> _expectFullHitTests(
  WidgetTester tester, {
  required double width,
  required bool pad,
  required Map<String, int> tapCounts,
}) async {
  tapCounts.clear();
  final origin = tester.getTopLeft(find.byType(ReplyLayout));

  Future<void> tapLocal(double dx, double dy) async {
    await tester.tapAt(origin + Offset(dx, dy));
    await tester.pump();
  }

  final expectedContentDx = pad ? 57.0 : 12.0;
  final expectedContentRight = width - 14.0;
  final expectedActionDx = pad ? 50.0 : 4.0;
  final expectedActionRight = pad ? width - 9.0 : width - 8.0;

  // Header: x in [12, W - 8), y in [14, 48)
  const headerCy = _kHeaderTop + kReplyAvatarSize / 2;
  await tapLocal(6.0, headerCy); // outer left margin -> miss
  await tapLocal(13.0, headerCy); // inside left -> hit
  await tapLocal(width - 9.0, headerCy); // inside right -> hit
  await tapLocal(width - 7.0, headerCy); // outer right margin -> miss

  // Vote: x in [contentDx, W - 14), y in [58, 78)
  const voteCy = _kVoteTop + _kVoteHeight / 2;
  await tapLocal(56.0, voteCy); // 1px left of 57 -> miss if padded, hit if not
  await tapLocal(expectedContentDx + 1.0, voteCy); // inside -> hit

  // Message: x in [contentDx, W - 14), y in [78, 118)
  const messageCy = _kMessageTop + _kMessageHeight / 2;
  await tapLocal(6.0, messageCy); // left of 12 -> always miss
  await tapLocal(
    56.0,
    messageCy,
  ); // 1px left of 57 -> miss if padded, hit if not
  await tapLocal(expectedContentDx + 1.0, messageCy); // inside left -> hit
  await tapLocal(expectedContentRight - 1.0, messageCy); // inside right -> hit
  await tapLocal(expectedContentRight + 1.0, messageCy); // right margin -> miss

  // Pictures: x in [contentDx, W - 14), y in [118, 148)
  const picturesCy = _kPicturesTop + _kPicturesHeight / 2;
  await tapLocal(
    56.0,
    picturesCy,
  ); // 1px left of 57 -> miss if padded, hit if not
  await tapLocal(expectedContentDx + 1.0, picturesCy); // inside -> hit

  // Actions: padded [50, W - 9), unpadded [4, W - 8), y in [156, 188)
  const actionsCy = _kActionsTop + _kActionHeight / 2;
  await tapLocal(2.0, actionsCy); // left of 4 -> always miss
  await tapLocal(
    49.0,
    actionsCy,
  ); // 1px left of 50 -> miss if padded, hit if not
  await tapLocal(expectedActionDx + 1.0, actionsCy); // inside left -> hit
  await tapLocal(expectedActionRight - 1.0, actionsCy); // inside right -> hit
  await tapLocal(expectedActionRight + 1.0, actionsCy); // right margin -> miss

  // Replies: x in [contentDx, W - 14), y in [193, 217)
  const repliesCy = _kRepliesTop + _kRepliesHeight / 2;
  await tapLocal(
    56.0,
    repliesCy,
  ); // 1px left of 57 -> miss if padded, hit if not
  await tapLocal(expectedContentDx + 1.0, repliesCy); // inside -> hit

  expect(
    tapCounts,
    equals(<String, int>{
      'header': 2,
      'vote': pad ? 1 : 2,
      'message': pad ? 2 : 3,
      'pictures': pad ? 1 : 2,
      'actions': pad ? 2 : 3,
      'replies': pad ? 1 : 2,
    }),
  );
}

void main() {
  group('ReplyLayout geometry and hit-test regression (#3796/#3808)', () {
    for (final width in _kTestWidths) {
      for (final pad in const <bool>[true, false]) {
        testWidgets(
          'honors pad=$pad layout and hit-test at width=$width',
          (tester) async {
            final tapCounts = <String, int>{};

            await tester.pumpWidget(
              _ReplyLayoutHarness(
                width: width,
                pad: pad,
                onTap: (slot) => tapCounts[slot] = (tapCounts[slot] ?? 0) + 1,
              ),
            );

            _expectFullGeometryAndConstraints(
              tester,
              width: width,
              pad: pad,
            );
            await _expectFullHitTests(
              tester,
              width: width,
              pad: pad,
              tapCounts: tapCounts,
            );
          },
        );
      }

      testWidgets(
        'dynamically toggling pad updates existing RenderObject at width=$width',
        (tester) async {
          final tapCounts = <String, int>{};
          void recordTap(String slot) =>
              tapCounts[slot] = (tapCounts[slot] ?? 0) + 1;

          await tester.pumpWidget(
            _ReplyLayoutHarness(width: width, pad: true, onTap: recordTap),
          );
          final renderObject = tester.renderObject<RenderBox>(
            find.byType(ReplyLayout),
          );

          _expectFullGeometryAndConstraints(tester, width: width, pad: true);
          await _expectFullHitTests(
            tester,
            width: width,
            pad: true,
            tapCounts: tapCounts,
          );

          // true -> false via updateRenderObject
          await tester.pumpWidget(
            _ReplyLayoutHarness(width: width, pad: false, onTap: recordTap),
          );
          expect(
            tester.renderObject<RenderBox>(find.byType(ReplyLayout)),
            same(renderObject),
          );
          _expectFullGeometryAndConstraints(tester, width: width, pad: false);
          await _expectFullHitTests(
            tester,
            width: width,
            pad: false,
            tapCounts: tapCounts,
          );

          // false -> true via updateRenderObject
          await tester.pumpWidget(
            _ReplyLayoutHarness(width: width, pad: true, onTap: recordTap),
          );
          expect(
            tester.renderObject<RenderBox>(find.byType(ReplyLayout)),
            same(renderObject),
          );
          _expectFullGeometryAndConstraints(tester, width: width, pad: true);
          await _expectFullHitTests(
            tester,
            width: width,
            pad: true,
            tapCounts: tapCounts,
          );
        },
      );
    }

    testWidgets(
      'keeps pad=true across dynamic width resizes crossing 360.0',
      (tester) async {
        final tapCounts = <String, int>{};
        void recordTap(String slot) =>
            tapCounts[slot] = (tapCounts[slot] ?? 0) + 1;

        const resizeSequence = <double>[
          480.0,
          361.0,
          360.0,
          320.0,
          280.0,
          480.0,
        ];
        RenderBox? renderObject;

        for (final width in resizeSequence) {
          await tester.pumpWidget(
            _ReplyLayoutHarness(width: width, pad: true, onTap: recordTap),
          );
          final current = tester.renderObject<RenderBox>(
            find.byType(ReplyLayout),
          );
          renderObject ??= current;
          expect(current, same(renderObject));

          _expectFullGeometryAndConstraints(tester, width: width, pad: true);
          await _expectFullHitTests(
            tester,
            width: width,
            pad: true,
            tapCounts: tapCounts,
          );
        }
      },
    );

    testWidgets(
      'default pad=true works with optional slots omitted at narrow widths',
      (tester) async {
        for (final width in const <double>[280.0, 360.0]) {
          final tapCounts = <String, int>{};

          await tester.pumpWidget(
            _ReplyLayoutHarness(
              width: width,
              pad: null, // uses ReplyLayout default (pad = true)
              includeOptionalSlots: false,
              onTap: (slot) => tapCounts[slot] = (tapCounts[slot] ?? 0) + 1,
            ),
          );

          final layoutRect = tester.getRect(find.byType(ReplyLayout));
          final origin = layoutRect.topLeft;

          expect(layoutRect.size, Size(width, _kMinimalTotalHeight));
          expect(
            tester.getRect(find.byKey(_kHeaderKey)).shift(-origin),
            Rect.fromLTWH(12.0, _kHeaderTop, width - 20.0, kReplyAvatarSize),
          );
          expect(
            tester.getRect(find.byKey(_kMessageKey)).shift(-origin),
            Rect.fromLTWH(
              57.0,
              _kMinimalMessageTop,
              width - 71.0,
              _kMessageHeight,
            ),
          );

          const messageCy = _kMinimalMessageTop + _kMessageHeight / 2;
          await tester.tapAt(origin + const Offset(56.0, messageCy));
          await tester.pump();
          expect(tapCounts, isEmpty);

          await tester.tapAt(origin + const Offset(58.0, messageCy));
          await tester.pump();
          expect(tapCounts, equals(const <String, int>{'message': 1}));
        }
      },
    );
  });
}
