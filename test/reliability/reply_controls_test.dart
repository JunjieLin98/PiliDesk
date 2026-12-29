import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/pages/video/reply/widgets/zan_grpc.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'offline_http.dart';

void main() {
  OfflineHttp(anonymous:true);
  for (final width in [280.0, 320.0, 360.0, 480.0]) {
    testWidgets('reply, translation, dialogue and votes at $width', (t) async {
      final item = ReplyInfo(
        id: Int64(42),
        dialog: Int64(3),
        like: Int64(1234567),
        content: Content(message: '评论正文'),
        replyControl: ReplyControl(
          translationSwitch:
              TranslationSwitch.TRANSLATION_SWITCH_SHOW_TRANSLATION,
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(width == 320 ? 1.25 : 1.0),
                ),
                child: SizedBox(
                  width: width,
                  child: ReplyItemGrpc(
                    replyLevel: 2,
                    replyItem: item,
                    onReply: (_) {},
                    dialogueCallback: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      expect(t.takeException(), isNull);
      for (final label in ['回复', '翻译', '查看对话']) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(
        t.getRect(find.byType(ZanButtonGrpc)).right,
        lessThanOrEqualTo(width),
      );
    });
  }
}
