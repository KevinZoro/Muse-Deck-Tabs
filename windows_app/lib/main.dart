import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:muse_deck/workspace_app.dart';
import 'package:muse_deck/workspace_catalog.dart';
import 'windows_browser.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (!Platform.isWindows) throw StateError('请在 Windows 上运行此版本。');
    if (await WebViewEnvironment.getAvailableVersion() == null) {
      throw StateError(
          '缺少 Microsoft Edge WebView2 Runtime。请从微软官网下载并安装 Evergreen Runtime 后重新打开。');
    }
    final catalog = DynamicDiskDeck.windows();
    runApp(WorkspaceApp(
      catalog: catalog,
      browser: WindowsCatalogBrowser(root: catalog.root),
    ));
  } catch (_) {
    runApp(MaterialApp(
      title: 'Muse Deck Tabs',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const Scaffold(
          body: Center(
              child: Padding(
        padding: EdgeInsets.all(24),
        child: SelectableText(
            '无法初始化 Windows 浏览器。请确认 Windows 10/11、Microsoft Edge WebView2 Evergreen Runtime 及本机应用数据目录可用。\n运行库： https://developer.microsoft.com/microsoft-edge/webview2/'),
      ))),
    ));
  }
}
