import 'dart:convert';

import 'package:PiliPlus/http/reply.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart';
import 'package:PiliPlus/pages/common/publish/common_rich_text_pub_page.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'offline_http.dart';

class _Page extends CommonRichTextPubPage {
  const _Page() : super(autofocus: false);

  @override
  _PageState createState() => _PageState();
}

class _PageState extends CommonRichTextPubPageState<_Page> {
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();

  @override
  Future<void> onCustomPublish({List? pictures}) async {}
}

void main() {
  final http = OfflineHttp();
  test(
    'guest HTTP reply cursor preserves all JSON string characters',
    () async {
      const offset = 'a\\b"c\n\t';
      http.respond = (options) {
        expect(
          jsonDecode(options.queryParameters['pagination_str'] as String),
          {'offset': offset},
        );
        return Response(requestOptions: options, data: {'code': 0, 'data': {}});
      };
      final result = await ReplyHttp.replyList(
        isLogin: false,
        oid: 123,
        nextOffset: offset,
        type: 1,
        page: 1,
      );
      expect(result.isSuccess, isTrue);
    },
  );

  testWidgets('mention selection at start preserves existing text', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: _Page()));
    final state = tester.state<_PageState>(find.byType(_Page));
    state.editController.value = const TextEditingValue(
      text: 'existing',
      selection: TextSelection.collapsed(offset: 0),
    );
    state.onInsertText(
      '@Name ',
      RichTextType.at,
      rawText: 'Name',
      id: '1',
      fromClick: false,
    );
    expect(state.editController.text, '@Name existing');
    expect(state.editController.selection.baseOffset, 6);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stale mention selection does not erase preceding non-at text', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: _Page()));
    final state = tester.state<_PageState>(find.byType(_Page));
    state.editController.value = const TextEditingValue(
      text: 'ab',
      selection: TextSelection.collapsed(offset: 1),
    );
    state.onInsertText(
      '@Name ',
      RichTextType.at,
      rawText: 'Name',
      id: '1',
      fromClick: false,
    );
    expect(state.editController.text, 'a@Name b');
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('typed at sign is replaced exactly once', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Page()));
    final state = tester.state<_PageState>(find.byType(_Page));
    state.editController.value = const TextEditingValue(
      text: 'a@b',
      selection: TextSelection.collapsed(offset: 2),
    );
    state.onInsertText(
      '@Name ',
      RichTextType.at,
      rawText: 'Name',
      id: '1',
      fromClick: false,
    );
    expect(state.editController.text, 'a@Name b');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
