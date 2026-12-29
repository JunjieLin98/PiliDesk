import 'dart:io';

import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/pages/webview/view.dart';
import 'package:PiliPlus/desktop/windows/web_frame.dart';
import 'package:PiliPlus/utils/linux_cookie_manager.dart';
import 'package:PiliPlus/utils/web_navigation_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

Widget testRoutes() => GetMaterialApp(
  home: const Scaffold(body: Text('safe-start')),
  getPages: [
    GetPage(
      name: '/webview',
      page: () => const Scaffold(body: Text('web-route')),
    ),
    GetPage(
      name: '/searchResult',
      page: () => const Scaffold(body: Text('search-route')),
    ),
  ],
);

void main() {
  testWidgets(
    'nested browser scheme rejects local file and other non-web URIs',
    (tester) async {
      await tester.pumpWidget(testRoutes());
      for (final target in [
        'file:///C:/SYNTHETIC.txt',
        'javascript:alert(1)',
        'ms-settings:',
        'data:text/html,<p>fixture</p>',
      ]) {
        final uri = Uri(
          scheme: 'bilibili',
          host: 'browser',
          queryParameters: {'url': target},
        );
        expect(await PiliScheme.routePush(uri), isFalse);
        await tester.pumpAndSettle();
        expect(find.text('safe-start'), findsOneWidget);
        expect(find.text('web-route'), findsNothing);
      }
    },
  );
  testWidgets('lookalike search host cannot enter trusted app search route', (
    tester,
  ) async {
    await tester.pumpWidget(testRoutes());
    expect(
      await PiliScheme.routePush(
        Uri.parse(
          'https://search.bilibili.com.fixture.invalid/?keyword=fixture',
        ),
        selfHandle: true,
      ),
      isFalse,
    );
    await tester.pumpAndSettle();
    expect(find.text('safe-start'), findsOneWidget);
    expect(find.text('search-route'), findsNothing);
  });
  testWidgets('real search host still opens the trusted internal route', (
    tester,
  ) async {
    await tester.pumpWidget(testRoutes());
    expect(
      await PiliScheme.routePush(
        Uri.parse('https://search.bilibili.com/?keyword=fixture'),
        selfHandle: true,
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.text('search-route'), findsOneWidget);
  });
  test('Linux cookie scope only accepts HTTPS Bilibili with no userinfo', () {
    for (final u in [
      'http://www.bilibili.com',
      'file://www.bilibili.com/fixture',
      'https://someone@www.bilibili.com/',
      'https://www.bilibili.com.fixture.invalid/',
    ]) {
      expect(LinuxCookieManager.isBiliDomain(u), isFalse, reason: u);
    }
    expect(LinuxCookieManager.isBiliDomain('https://www.bilibili.com'), isTrue);
  });
  test('navigation policy rejects local schemes and preserves web/subframe behavior', () {
    for (final value in [
      'file:/C:/synthetic.txt',
      'javascript:alert(1)',
      'ms-settings:',
      'data:text/html,test',
      'https://user@www.bilibili.com/',
      'https://',
    ]) {
      expect(WebNavigationPolicy.routeUri(value), isNull, reason: value);
      expect(
        WebNavigationPolicy.allowNavigation(
          Uri.tryParse(value),
          isMainFrame: true,
        ),
        isFalse,
        reason: value,
      );
    }
    expect(
      WebNavigationPolicy.routeUri('//www.bilibili.com/a')?.scheme,
      'https',
    );
    expect(
      WebNavigationPolicy.routeUri('example.invalid:8443/path')?.port,
      8443,
    );
    expect(
      WebNavigationPolicy.allowNavigation(
        Uri.parse('about:blank'),
        isMainFrame: true,
      ),
      isTrue,
    );
    expect(
      WebNavigationPolicy.allowNavigation(
        Uri.parse('blob:https://example.invalid/a'),
        isMainFrame: false,
      ),
      isTrue,
    );
    expect(WebNavigationPolicy.isShortHost('b23.tv.fixture.invalid'), isFalse);
    expect(WebNavigationPolicy.isShortHost('b23.tv'), isTrue);
  });
  testWidgets('invalid embedded entry never constructs a native web profile', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: WebviewPage(url: 'file:///synthetic.txt')),
    );
    expect(find.byType(WindowsWebFrame), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test(
    'note bridge and note write predicates reject host and path lookalikes',
    () {
      expect(
        WebNavigationPolicy.isNotePage(
          Uri.parse('https://www.bilibili.com/h5/note-app/view'),
        ),
        isTrue,
      );
      expect(
        WebNavigationPolicy.isNoteWrite(
          Uri.parse('https://api.bilibili.com/x/note/add'),
        ),
        isTrue,
      );
      for (final url in [
        'https://www.bilibili.com.fixture.invalid/h5/note-app/view',
        'https://www.bilibili.com/h5/note-application',
        'http://www.bilibili.com/h5/note-app/view',
        'https://user@www.bilibili.com/h5/note-app',
      ]) {
        expect(WebNavigationPolicy.isNotePage(Uri.parse(url)), isFalse);
      }
      expect(
        WebNavigationPolicy.isNoteWrite(
          Uri.parse('https://api.bilibili.com/x/note/add-other'),
        ),
        isFalse,
      );
      expect(
        WebNavigationPolicy.isNoteWrite(
          Uri.parse('https://api.bilibili.com.fixture.invalid/x/note/add'),
        ),
        isFalse,
      );
    },
  );

  test(
    'Linux native cookie conversion keeps secure narrow scope and HttpOnly',
    () {
      final session = Cookie('SESSDATA', 'SYNTHETIC_SESSION')
        ..domain = '.bilibili.com'
        ..path = '/';
      final csrf = Cookie('bili_jct', 'SYNTHETIC_CSRF')
        ..httpOnly = false
        ..domain = 'www.bilibili.com'
        ..path = '/note';
      final attacker = Cookie('SESSDATA', 'SYNTHETIC_BAD')
        ..domain = '.bilibili.com.fixture.invalid';
      final expired = Cookie('expired', 'SYNTHETIC_OLD')
        ..domain = '.bilibili.com'
        ..expires = DateTime.utc(2000);
      final badPath = Cookie('bad', 'SYNTHETIC_PATH')
        ..domain = '.bilibili.com'
        ..path = 'not-rooted';
      final cookies = LinuxCookieManager.scopedCookies(
        'https://www.bilibili.com/',
        [session, csrf, attacker, expired, badPath],
      );
      expect(cookies.map((c) => c.name), ['SESSDATA', 'bili_jct']);
      expect(cookies.first.isHttpOnly, isTrue);
      expect(cookies.first.isSecure, isTrue);
      expect(cookies.last.domain, 'www.bilibili.com');
      expect(cookies.last.path, '/note');
      expect(cookies.last.isHttpOnly, isFalse);
      expect(
        LinuxCookieManager.scopedCookies(
          'https://www.bilibili.com.fixture.invalid/',
          [session],
        ),
        isEmpty,
      );
      expect(
        LinuxCookieManager.scopedCookies('http://www.bilibili.com/', [session]),
        isEmpty,
      );
    },
  );
}
