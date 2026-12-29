import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_deck/workspace.dart';
import 'package:muse_deck/workspace_catalog.dart';
import 'package:muse_deck/workspace_app.dart';

class DemoCatalog implements WorkspaceCatalog {
  final entries = List.generate(
      16,
      (i) => WorkspaceEntry(
          i < 5
              ? Slot.initial(i + 1)
              : Slot(i + 1, '工作区 ${two(i + 1)}', '', '', TaskState.ready),
          i < 5 ? legacyWebId(i + 1) : freshWebId()));
  @override
  Future<List<WorkspaceEntry>> load() async => List.of(entries);
  @override
  Future<AddedWorkspace> add() async => throw StateError('Preview');
  @override
  Future<List<WorkspaceEntry>> save(String id, Slot s) async =>
      throw StateError('Preview');
  @override
  Future<List<WorkspaceEntry>> reorder(List<String> ids) async =>
      throw StateError('Preview');
  @override
  Future<void> launchChrome(String id) async => throw StateError('Preview');
}

class DemoBrowser extends CatalogBrowser {
  PaneState _state = const PaneState();
  List<String> ids = [];
  @override
  PaneState get state => _state;
  @override
  Widget surface(VoidCallback ready) {
    WidgetsBinding.instance.addPostFrameCallback((_) => ready());
    return ColoredBox(
        color: const Color(0xfff2f3f7),
        child: Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Container(
                    margin: const EdgeInsets.all(18),
                    padding: const EdgeInsets.all(29),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: const Color(0xffd9dbe4)),
                        borderRadius: BorderRadius.circular(13)),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.web_asset_rounded,
                          size: 37, color: Color(0xff7664cb)),
                      const SizedBox(height: 12),
                      const Text('本地测试网页区域',
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: Color(0xff1a1c22))),
                      const SizedBox(height: 8),
                      const Text('演示 16 个工作区的布局，非真实 Muse 页面或账号内容。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: Color(0xff535666),
                              fontSize: 13,
                              height: 1.6)),
                      const SizedBox(height: 18),
                      Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                              color: const Color(0xffece9fa),
                              borderRadius: BorderRadius.circular(8)),
                          child: const Text('左侧切换 · 新增 · 拖拽排序',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Color(0xff5443a5),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600))),
                    ])))));
  }

  @override
  Future<void> action(String method, [Object? args]) async {
    if (method == 'configure') ids = List<String>.from(args as List);
    final selected = method == 'selectStore' ? args as String : _state.storeId;
    _state = PaneState(
        storeId: selected,
        url: museUrl,
        startedIds: ids.take(3).toSet(),
        readyIds: ids.take(3).toSet());
    notifyListeners();
  }
}

void main() {
  testWidgets('Real 2.2 Flutter sidebar, 16 sample workspaces, labeled fixture',
      (t) async {
    await t.binding.setSurfaceSize(const Size(1250, 760));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.runAsync(() async {
      final font = FontLoader('Preview Sans');
      font.addFont(File('/System/Library/Fonts/STHeiti Light.ttc')
          .readAsBytes()
          .then((v) => ByteData.sublistView(v)));
      font.addFont(File('/System/Library/Fonts/STHeiti Medium.ttc')
          .readAsBytes()
          .then((v) => ByteData.sublistView(v)));
      await font.load();
      final icons = FontLoader('MaterialIcons');
      icons.addFont(File(
              '${Platform.environment['HOME']}/development/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then((v) => ByteData.sublistView(v)));
      await icons.load();
    });
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
        key: key,
        child: WorkspaceApp(
            catalog: DemoCatalog(),
            browser: DemoBrowser(),
            previewFont: 'Preview Sans')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('workspace-3')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    Future<void> save(String path) async {
      final rb =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await rb.toImage(pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(path).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }

    await save('Muse-Deck-Tabs-2.2-preview.png');
    await t.tap(find.byKey(const ValueKey('rename-3')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await save('Muse-Deck-Tabs-2.2-rename.png');
  });
}
