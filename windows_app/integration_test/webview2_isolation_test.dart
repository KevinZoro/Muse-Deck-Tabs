import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:muse_deck/workspace_app.dart';
import 'package:muse_deck/workspace_catalog.dart';
import 'package:muse_deck_windows/windows_browser.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Native WebView2 profiles isolate cookies and localStorage',
      (t) async {
    if (!Platform.isWindows) return;
    final root = await Directory.systemTemp.createTemp('muse-deck-windows-qa-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final base = 'http://127.0.0.1:${server.port}';
    final reports = <String>[];
    server.listen((r) async {
      if (r.uri.path == '/report') {
        final cookie =
            r.cookies.where((x) => x.name == 'qa_slot').firstOrNull?.value ??
                'none';
        final storage = r.uri.queryParameters['storage'] ?? 'none';
        reports.add('$cookie|$storage');
        r.response.write('OK');
      } else {
        final slot = r.uri.queryParameters['slot'];
        r.response.headers.contentType = ContentType.html;
        r.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
        if (slot != null && ['1', '2'].contains(slot)) {
          r.response.cookies.add(Cookie('qa_slot', slot)
            ..path = '/'
            ..maxAge = 1800);
        }
        final script = slot != null && ['1', '2'].contains(slot)
            ? 'localStorage.setItem("qa_slot",${jsonEncode(slot)});'
            : '';
        r.response.write(
            '<!doctype html><title>Local QA only</title><script>$script fetch("/report?storage="+encodeURIComponent(localStorage.getItem("qa_slot")||"none"));</script>');
      }
      await r.response.close();
    });
    final browser = WindowsCatalogBrowser(root: root, initialUrl: '$base/home');
    final catalog = DynamicDiskDeck(root,
        locate: () async => null, spawn: (_, __) async {});
    Future<void> until(bool Function() condition, String message) async {
      for (var i = 0; i < 400; i++) {
        if (condition()) return;
        await t.pump(const Duration(milliseconds: 100));
      }
      fail(message);
    }

    Future<void> select(int n) async {
      await t.tap(find.byKey(ValueKey('workspace-$n')));
      await until(
          () =>
              browser.state.storeId == legacyWebId(n) &&
              browser.state.readyIds.contains(legacyWebId(n)),
          'Workspace $n did not become ready');
    }

    Future<void> navigateAndExpect(String path, String expected) async {
      final count = reports.length;
      await browser.action('navigate', '$base/$path');
      await until(
          () =>
              reports.length > count &&
              reports.last == expected &&
              browser.state.readyIds.contains(browser.state.storeId),
          'Expected isolated marker $expected; observed ${reports.skip(count).toList()}');
    }

    try {
      await t.pumpWidget(WorkspaceApp(catalog: catalog, browser: browser));
      await until(
          () =>
              browser.state.readyIds.contains(legacyWebId(1)) &&
              reports.isNotEmpty,
          'Initial WebView2 did not load');
      expect(reports.last, 'none|none');
      await navigateAndExpect('set?slot=1', '1|1');
      final count = reports.length;
      await select(2);
      await until(
          () => reports.length > count, 'Second profile did not report');
      expect(reports.last, 'none|none',
          reason: 'Second profile must not see first profile data');
      await navigateAndExpect('set?slot=2', '2|2');
      await select(1);
      await navigateAndExpect('home', '1|1');
      await select(2);
      await navigateAndExpect('home', '2|2');
      expect(browser.state.readyIds,
          containsAll([legacyWebId(1), legacyWebId(2)]));
    } finally {
      await t.pumpWidget(const SizedBox());
      await t.pump();
      final errors =
          await browser.cleanupErrors.timeout(const Duration(seconds: 15));
      await server.close(force: true);
      expect(errors, isEmpty,
          reason: 'All native environments must dispose successfully');
      await t.pumpAndSettle();
      // The random QA directory is intentionally not removed while WebView2
      // may still own files. It is under the OS temporary directory.
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
