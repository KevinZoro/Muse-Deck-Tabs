import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_deck/workspace.dart';
import 'package:muse_deck/workspace_app.dart';
import 'package:muse_deck/workspace_catalog.dart';

class MemoryCatalog implements WorkspaceCatalog {
  List<WorkspaceEntry> entries;
  final launches = <String>[];
  bool corrupt;
  MemoryCatalog({int count = 5, this.corrupt = false})
      : entries = List.generate(
          count,
          (i) => WorkspaceEntry(
            i < 5
                ? Slot.initial(i + 1)
                : Slot(i + 1, '工作区 ${two(i + 1)}', '', '', TaskState.ready),
            i < 5 ? legacyWebId(i + 1) : freshWebId(),
          ),
        );
  @override
  Future<List<WorkspaceEntry>> load() async {
    if (corrupt) throw const FormatException();
    return List.of(entries);
  }

  @override
  Future<AddedWorkspace> add() async {
    final id = entries.map((e) => e.id).reduce((a, b) => a > b ? a : b) + 1;
    final entry = WorkspaceEntry(
      Slot(id, '工作区 ${two(id)}', '', '', TaskState.ready),
      freshWebId(),
    );
    entries.add(entry);
    return AddedWorkspace(List.of(entries), entry.webId);
  }

  @override
  Future<List<WorkspaceEntry>> save(String webId, Slot s) async {
    final i = entries.indexWhere((e) => e.webId == webId);
    entries[i] = WorkspaceEntry(s, webId);
    return List.of(entries);
  }

  @override
  Future<List<WorkspaceEntry>> reorder(List<String> ids) async {
    entries =
        ids.map((id) => entries.firstWhere((e) => e.webId == id)).toList();
    return List.of(entries);
  }

  @override
  Future<void> launchChrome(String id) async => launches.add(id);
}

class MemoryBrowser extends CatalogBrowser {
  final bool downloadSettings;
  MemoryBrowser({this.downloadSettings = false});
  @override
  bool get supportsDownloadSettings => downloadSettings;
  PaneState _state = const PaneState();
  int surfaces = 0;
  final calls = <String>[], started = <String>{};
  List<String> ids = [];
  @override
  PaneState get state => _state;
  @override
  Widget surface(VoidCallback ready) {
    surfaces++;
    WidgetsBinding.instance.addPostFrameCallback((_) => ready());
    return const ColoredBox(key: ValueKey('fixture'), color: Colors.white);
  }

  @override
  Future<void> action(String method, [Object? args]) async {
    calls.add(method);
    if (method == 'configure') ids = List<String>.from(args as List);
    var selected = _state.storeId;
    if (method == 'selectStore') {
      selected = args as String;
      expect(ids, contains(selected));
      started.add(selected);
    }
    _state = PaneState(
      storeId: selected,
      url: 'https://muse.ai/',
      startedIds: Set.of(started),
      readyIds: Set.of(started),
    );
    notifyListeners();
  }

  void simulateStatus({
    required Set<String> ready,
    Set<String> failed = const {},
  }) {
    _state = PaneState(
      storeId: _state.storeId,
      url: _state.url,
      startedIds: Set.of(started),
      readyIds: ready,
      failedIds: failed,
    );
    notifyListeners();
  }
}

class MemoryWindowsBrowser extends MemoryBrowser {
  @override
  String get engineName => 'WebView2';
  @override
  String get versionLabel => '2.3';
  @override
  String get engineHelp => '内嵌的是 Microsoft Edge WebView2，不是完整 Chrome。';
}

void main() {
  testWidgets('Windows adapter retains engine identity and new-tab switching',
      (t) async {
    await t.binding.setSurfaceSize(const Size(1180, 750));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final catalog = MemoryCatalog(), browser = MemoryWindowsBrowser();
    await t.pumpWidget(WorkspaceApp(catalog: catalog, browser: browser));
    await t.pumpAndSettle();
    expect(find.text('TABS / 2.3'), findsOneWidget);
    expect(find.text('WebView2 · 独立会话 · 本机存储'), findsOneWidget);
    expect(find.byKey(const ValueKey('download-settings')), findsNothing);
    await t.tap(find.byKey(const ValueKey('add-workspace')));
    await t.pumpAndSettle();
    expect(browser.state.storeId, catalog.entries.last.webId);
    await t.tap(find.byKey(const ValueKey('workspace-1')));
    await t.pumpAndSettle();
    expect(browser.state.storeId, catalog.entries.first.webId);
    expect(browser.surfaces, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('Download directory action is available only where supported', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(720, 480));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final browser = MemoryBrowser(downloadSettings: true);
    await t.pumpWidget(
      WorkspaceApp(catalog: MemoryCatalog(), browser: browser),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('download-settings')));
    await t.pumpAndSettle();
    expect(browser.calls.last, 'downloadSettings');
    expect(browser.surfaces, 1);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Five default entries; add, rename, edit, move, switch without reload',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1180, 750));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = MemoryCatalog(), b = MemoryBrowser();
      await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
      await t.pumpAndSettle();
      expect(b.calls, ['configure', 'selectStore']);
      await t.tap(find.byKey(const ValueKey('add-workspace')));
      await t.pumpAndSettle();
      expect(c.entries.length, 6);
      final added = c.entries.last.webId;
      expect(b.state.storeId, added);
      expect(find.byKey(const ValueKey('workspace-name')), findsNothing);
      await t.ensureVisible(find.byKey(const ValueKey('workspace-1')));
      await t.tap(find.byKey(const ValueKey('workspace-1')));
      await t.pumpAndSettle();
      expect(b.state.storeId, c.entries.first.webId);
      await t.ensureVisible(find.byKey(const ValueKey('workspace-6')));
      await t.tap(find.byKey(const ValueKey('workspace-6')));
      await t.pumpAndSettle();
      expect(b.state.storeId, added);
      await t.tap(find.byKey(const ValueKey('edit-workspace')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('move-up')));
      await t.pumpAndSettle();
      expect(c.entries[4].id, 6);
      expect(b.state.storeId, added);
      await t.enterText(find.byKey(const ValueKey('workspace-name')), '新账户');
      await t.enterText(find.byKey(const ValueKey('workspace-note')), '保留');
      await t.ensureVisible(find.byKey(const ValueKey('workspace-save')));
      await t.tap(find.byKey(const ValueKey('workspace-save')));
      await t.pumpAndSettle();
      expect(c.entries[4].slot.name, '新账户');
      expect(c.entries[4].webId, added);
      await t.tap(find.byKey(const ValueKey('workspace-1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('workspace-6')));
      await t.pumpAndSettle();
      expect(b.state.storeId, added);
      expect(b.calls.where((s) => s == 'reload'), isEmpty);
      expect(b.surfaces, 1);
      expect(c.launches, isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Editing draft survives switching via row and title; cancel discards draft',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1180, 750));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = MemoryCatalog(), b = MemoryBrowser();
      await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
      await t.pumpAndSettle();
      final one = c.entries[0].webId, two = c.entries[1].webId;
      final edit = find.byKey(const ValueKey('edit-workspace'));
      final name = find.byKey(const ValueKey('workspace-name'));
      final note = find.byKey(const ValueKey('workspace-note'));
      await t.tap(edit);
      await t.pumpAndSettle();
      await t.enterText(name, '草稿名称');
      await t.enterText(note, '草稿手记');
      await t.tap(find.byKey(const ValueKey('workspace-title-2')));
      await t.pumpAndSettle();
      expect(b.state.storeId, two);
      expect(name, findsNothing);
      expect(c.entries[0].slot.name, Slot.initial(1).name);
      await t.tap(edit);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(name).controller!.text, Slot.initial(2).name);
      await t.tap(find.byKey(const ValueKey('workspace-1')));
      await t.pumpAndSettle();
      expect(b.state.storeId, one);
      await t.tap(edit);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(name).controller!.text, '草稿名称');
      expect(t.widget<TextField>(note).controller!.text, '草稿手记');
      await t.tap(find.byTooltip('取消编辑'));
      await t.pumpAndSettle();
      await t.tap(edit);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(name).controller!.text, Slot.initial(1).name);
      expect(b.calls.where((s) => s == 'reload'), isEmpty);
      expect(b.surfaces, 1);
    },
  );
  testWidgets(
    'Can add consecutive new workspaces even from editor and switch back',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1180, 750));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = MemoryCatalog(), b = MemoryBrowser();
      await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
      await t.pumpAndSettle();
      final first = c.entries.first.webId;
      await t.tap(find.byKey(const ValueKey('edit-workspace')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('workspace-name')), '原工作区草稿');
      for (var i = 6; i <= 7; i++) {
        await t.tap(find.byKey(const ValueKey('add-workspace')));
        await t.pumpAndSettle();
        expect(c.entries.length, i);
        expect(b.state.storeId, c.entries.last.webId);
        expect(find.byKey(const ValueKey('workspace-name')), findsNothing);
      }
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('workspace-1')),
        -220,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('workspace-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.tap(find.byKey(const ValueKey('workspace-1')));
      await t.pumpAndSettle();
      expect(b.state.storeId, first);
      await t.tap(find.byKey(const ValueKey('edit-workspace')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('workspace-name')))
            .controller!
            .text,
        '原工作区草稿',
      );
      expect(b.surfaces, 1);
    },
  );
  testWidgets(
    'Sixteen entries scroll, collapse and select; reorder grip persists',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1100, 700));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = MemoryCatalog(count: 16), b = MemoryBrowser();
      await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
      await t.pumpAndSettle();
      final old = c.entries.map((e) => e.id).toList();
      await t.drag(find.byKey(const ValueKey('drag-2')), const Offset(0, 132));
      await t.pumpAndSettle();
      expect(c.entries.map((e) => e.id), isNot(old));
      final scrollable = find.descendant(
        of: find.byKey(const ValueKey('workspace-list')),
        matching: find.byType(Scrollable),
      );
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('workspace-16')),
        130,
        scrollable: scrollable.first,
      );
      await t.tap(find.byKey(const ValueKey('workspace-16')));
      await t.pumpAndSettle();
      expect(b.state.storeId, c.entries.firstWhere((e) => e.id == 16).webId);
      await t.tap(find.byKey(const ValueKey('collapse')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('expand')), findsOneWidget);
      expect(b.surfaces, 1);
      expect(t.takeException(), isNull);
      await t.binding.setSurfaceSize(const Size(720, 480));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Sidebar rename preserves identity and other metadata; escape cancels',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1180, 750));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = MemoryCatalog(), b = MemoryBrowser();
      await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
      await t.pumpAndSettle();
      final before = c.entries[1];
      final calls = List.of(b.calls);
      await t.tap(find.byKey(const ValueKey('rename-2')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('rename-input-2')),
        '  Kevin · 视频  ',
      );
      await t.tap(find.byKey(const ValueKey('rename-save-2')));
      await t.pumpAndSettle();
      expect(c.entries[1].slot.name, 'Kevin · 视频');
      expect(c.entries[1].webId, before.webId);
      expect(c.entries[1].slot.purpose, before.slot.purpose);
      expect(c.entries[1].slot.note, before.slot.note);
      expect(c.entries[1].slot.state, before.slot.state);
      expect(b.calls, calls);
      expect(find.text('Kevin · 视频'), findsOneWidget);
      // Double click the name, then escape without saving.
      final title = find.byKey(const ValueKey('workspace-title-2'));
      await t.tap(title);
      await t.pump(const Duration(milliseconds: 50));
      await t.tap(title);
      await t.pumpAndSettle();
      final field = find.byKey(const ValueKey('rename-input-2'));
      expect(field, findsOneWidget);
      await t.enterText(field, '取消的名字');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(field, findsNothing);
      expect(c.entries[1].slot.name, 'Kevin · 视频');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Green only after ready; unopened, loading and failure indicators differ',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1180, 750));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = MemoryCatalog(), b = MemoryBrowser();
      await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
      await t.pumpAndSettle();
      Color? dot(int id) => (t
              .widget<Container>(find.byKey(ValueKey('status-dot-$id')))
              .decoration as BoxDecoration)
          .color;
      expect(dot(1), const Color(0xff57d59a));
      expect(dot(2), muted);
      await t.tap(find.byKey(const ValueKey('workspace-2')));
      await t.pumpAndSettle();
      final first = c.entries[0].webId, second = c.entries[1].webId;
      expect(dot(1), const Color(0xff57d59a));
      expect(dot(2), const Color(0xff57d59a));
      b.simulateStatus(ready: {first});
      await t.pumpAndSettle();
      expect(dot(2), const Color(0xffe7ba82));
      b.simulateStatus(ready: {first}, failed: {second});
      await t.pumpAndSettle();
      expect(dot(2), const Color(0xfff28a91));
      b.simulateStatus(ready: {first, second});
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('collapse')));
      await t.pumpAndSettle();
      expect(dot(2), const Color(0xff57d59a));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Corrupt catalog never opens an unrelated browser partition', (
    t,
  ) async {
    final c = MemoryCatalog(corrupt: true), b = MemoryBrowser();
    await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
    await t.pumpAndSettle();
    expect(b.calls, isEmpty);
    expect(c.launches, isEmpty);
  });

  testWidgets(
    'Keyboard shortcuts adapt to Ctrl on Windows',
    (t) async {
      final c = MemoryCatalog(), b = MemoryBrowser();
      await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
      await t.pumpAndSettle();
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.digit2);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(b.state.storeId, c.entries[1].webId);
      final reloadsBefore = b.calls.where((e) => e == 'reload').length;
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyR);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(b.calls.where((e) => e == 'reload').length, reloadsBefore + 1);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
