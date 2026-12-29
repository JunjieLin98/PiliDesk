import 'package:PiliPlus/desktop/windows/shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final scale in [1.0, 1.1]) {
    testWidgets(
      'expanded navigation fits critical window widths at text scale $scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final search = TextEditingController();
        final focus = FocusNode();
        addTearDown(search.dispose);
        addTearDown(focus.dispose);
        final child = GlobalKey();
        for (final width in [1240.0, 1259.0, 1260.0, 1280.0, 1380.0, 1440.0]) {
          tester.view.physicalSize = Size(width, 720);
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, body) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: body!,
              ),
              home: WindowsShell(
                selected: 0,
                startCompact: false,
                initialExpanded: true,
                pages: [
                  (label: '首页', icon: const Icon(Icons.home), onTap: () {}),
                  (label: '动态', icon: const Icon(Icons.favorite), onTap: () {}),
                  (label: '我的', icon: const Icon(Icons.person), onTap: () {}),
                ],
                library: [
                  (
                    label: '稍后再看',
                    icon: const Icon(Icons.watch_later),
                    onTap: () {},
                  ),
                ],
                openSettings: () {},
                search: search,
                searchFocus: focus,
                refresh: () {},
                submit: () {},
                account: const SizedBox(width: 84),
                child: SizedBox.expand(key: child),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'width=$width scale=$scale',
          );
          expect(find.byType(TextField), findsOneWidget);
        }
      },
    );
  }
}
