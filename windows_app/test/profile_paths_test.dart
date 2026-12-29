import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_deck/workspace_catalog.dart';
import 'package:muse_deck_windows/profile_paths.dart';

void main() {
  test('UUID directories are stable, unique, and reject path escapes', () {
    final root = Directory.systemTemp;
    final ids =
        List.generate(12, (i) => i < 5 ? legacyWebId(i + 1) : freshWebId());
    final paths = ids.map((id) => webViewDataDirectory(root, id).path).toSet();
    expect(paths.length, 12);
    expect(webViewDataDirectory(root, ids.first).path, contains(ids.first));
    expect(() => webViewDataDirectory(root, '../other'), throwsFormatException);
    expect(
        () => webViewDataDirectory(root, '../Default'), throwsFormatException);
    expect(validateWindowsCatalog(ids, ids.reversed.toList()),
        ids.reversed.toList());
    expect(() => validateWindowsCatalog(ids, ids.take(5).toList()),
        throwsFormatException);
    expect(() => validateWindowsCatalog(ids, [...ids, ids.first]),
        throwsFormatException);
  });
  test('Address bound to HTTP(S), visible URL hides private auth parameters',
      () {
    expect(parseBrowserAddress('muse.ai'), Uri.parse('https://muse.ai'));
    expect(parseBrowserAddress('file:///C:/Users/test'), isNull);
    expect(parseBrowserAddress('https://name:pass@muse.ai'), isNull);
    expect(visibleAddress(Uri.parse('https://muse.ai/auth?code=abc#secret')),
        'https://muse.ai/auth');
  });
}
