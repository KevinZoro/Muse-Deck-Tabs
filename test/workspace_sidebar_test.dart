import 'package:flutter/material.dart';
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
                i < 5 ? legacyWebId(i + 1) : freshWebId()));
  @override
  Future<List<WorkspaceEntry>> load() async {
    if (corrupt) throw const FormatException();
    return List.of(entries);
  }

  @override
  Future<AddedWorkspace> add() async {
    final id = entries.map((e) => e.id).reduce((a, b) => a > b ? a : b) + 1;
    final entry = WorkspaceEntry(
        Slot(id, '工作区 ${two(id)}', '', '', TaskState.ready), freshWebId());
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
        startedIds: Set.of(started));
    notifyListeners();
  }
}

void main() {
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
  });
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
        matching: find.byType(Scrollable));
    await t.scrollUntilVisible(find.byKey(const ValueKey('workspace-16')), 130,
        scrollable: scrollable.first);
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
  });
  testWidgets('Corrupt catalog never opens an unrelated browser partition',
      (t) async {
    final c = MemoryCatalog(corrupt: true), b = MemoryBrowser();
    await t.pumpWidget(WorkspaceApp(catalog: c, browser: b));
    await t.pumpAndSettle();
    expect(b.calls, isEmpty);
    expect(c.launches, isEmpty);
  });
}
