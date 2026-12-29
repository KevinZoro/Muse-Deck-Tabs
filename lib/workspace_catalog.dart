import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'workspace.dart';

String legacyWebId(int id) =>
    '4d555345-4445-434b-8000-${id.toString().padLeft(12, '0')}';
final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
String freshWebId() {
  final random = Random.secure();
  final parts = List.generate(16, (_) => random.nextInt(256));
  parts[6] = (parts[6] & 0x0f) | 0x40;
  parts[8] = (parts[8] & 0x3f) | 0x80;
  final chars = parts.map((t) => t.toRadixString(16).padLeft(2, '0')).join();
  return '${chars.substring(0, 8)}-${chars.substring(8, 12)}-${chars.substring(12, 16)}-${chars.substring(16, 20)}-${chars.substring(20)}';
}

class WorkspaceEntry {
  final Slot slot;
  final String webId;
  const WorkspaceEntry(this.slot, this.webId);
  int get id => slot.id;
  Map<String, Object> toJson() => {...slot.toJson(), 'webId': webId};
  factory WorkspaceEntry.fromJson(dynamic value) {
    if (value is! Map ||
        value['id'] is! int ||
        value['id'] < 1 ||
        value['id'] > 0x7fffffff ||
        value['webId'] is! String ||
        !_uuidPattern.hasMatch(value['webId']))
      throw const FormatException('Invalid workspace identity');
    final id = value['id'] as int;
    final webId = value['webId'] as String;
    if (id <= 5 && webId != legacyWebId(id))
      throw const FormatException(
        'Original profile identifiers must not change',
      );
    final slot = Slot.fromJson(value, id);
    if (slot.name.runes.length > 32 ||
        slot.purpose.runes.length > 100 ||
        slot.note.runes.length > 1500)
      throw const FormatException('Invalid workspace metadata');
    return WorkspaceEntry(slot, webId);
  }
}

class AddedWorkspace {
  final List<WorkspaceEntry> entries;
  final String webId;
  const AddedWorkspace(this.entries, this.webId);
}

abstract class WorkspaceCatalog {
  Future<List<WorkspaceEntry>> load();
  Future<AddedWorkspace> add();
  Future<List<WorkspaceEntry>> save(String webId, Slot edited);
  Future<List<WorkspaceEntry>> reorder(List<String> orderedIds);
  Future<void> launchChrome(String webId);
}

class DynamicDiskDeck implements WorkspaceCatalog {
  final Directory root;
  final Future<String?> Function() locate;
  final Future<void> Function(String, List<String>) spawn;
  DynamicDiskDeck(this.root, {required this.locate, required this.spawn});
  factory DynamicDiskDeck.mac() {
    final home = Platform.environment['HOME'] ?? '';
    if (!Platform.isMacOS || home.isEmpty)
      throw const LaunchIssue('请在 macOS 上运行。');
    return DynamicDiskDeck(
      Directory('$home/Library/Application Support/Muse Deck'),
      locate: () async {
        for (final prefix in ['/Applications', '$home/Applications']) {
          final p = '$prefix/Google Chrome.app/Contents/MacOS/Google Chrome';
          if (await File(p).exists()) return p;
        }
        return null;
      },
      spawn: (path, args) async {
        await Process.start(
          path,
          args,
          runInShell: false,
          mode: ProcessStartMode.detached,
        );
      },
    );
  }
  factory DynamicDiskDeck.windows() {
    final local = Platform.environment['LOCALAPPDATA'] ?? '';
    if (!Platform.isWindows || local.isEmpty) {
      throw const LaunchIssue('请在 Windows 上运行，并确认本机应用数据目录可用。');
    }
    return DynamicDiskDeck(
      Directory('$local/Muse Deck Tabs'),
      locate: () async {
        final env = Platform.environment;
        for (final prefix in [
          env['ProgramFiles'],
          env['ProgramFiles(x86)'],
          env['LOCALAPPDATA'],
        ]) {
          if (prefix == null || prefix.isEmpty) continue;
          final path = '$prefix/Google/Chrome/Application/chrome.exe';
          if (await File(path).exists()) return path;
        }
        return null;
      },
      spawn: (path, args) async {
        await Process.start(
          path,
          args,
          runInShell: false,
          mode: ProcessStartMode.detached,
        );
      },
    );
  }
  // A separate manifest preserves V1/V2 files. The original five identities
  // are copied verbatim, while new workspaces get permanent UUIDs.
  File get manifest => File('${root.path}/workspaces-tabs-v21.json');
  Future<List<WorkspaceEntry>> _read() async {
    if (!await manifest.exists()) {
      final legacy = await DiskDeck(root, locate: locate, spawn: spawn).load();
      return legacy.map((s) => WorkspaceEntry(s, legacyWebId(s.id))).toList();
    }
    final data = jsonDecode(await manifest.readAsString());
    if (data is! Map || data['version'] != 2 || data['workspaces'] is! List)
      throw const FormatException('Unsupported workspace manifest');
    final entries = (data['workspaces'] as List)
        .map(WorkspaceEntry.fromJson)
        .toList();
    if (entries.length < 5 ||
        entries.map((s) => s.id).toSet().length != entries.length ||
        entries.map((s) => s.webId).toSet().length != entries.length ||
        List.generate(
          5,
          (i) => i + 1,
        ).any((id) => entries.every((e) => e.id != id)))
      throw const FormatException('Duplicate or missing workspace identity');
    return entries;
  }

  @override
  Future<List<WorkspaceEntry>> load() => _read();

  // Each mutation takes a process-level file lock and installs an atomic new file.
  Future<T> _change<T>(T Function(List<WorkspaceEntry>) apply) async {
    await root.create(recursive: true);
    final lock = await File(
      '${root.path}/workspaces-tabs-v21.lock',
    ).open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive);
      final entries = await _read();
      final out = apply(entries);
      final temp = File(
        '${root.path}/workspaces-tabs-v21.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await temp.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'version': 2,
          'workspaces': entries.map((s) => s.toJson()).toList(),
        }),
        flush: true,
      );
      await temp.rename(manifest.path);
      return out;
    } finally {
      await lock.close();
    }
  }

  @override
  Future<AddedWorkspace> add() => _change((entries) {
    final id = entries.fold<int>(0, (a, e) => max(a, e.id)) + 1;
    if (id > 0x7fffffff) throw StateError('Workspace id exhausted');
    String uuid;
    do {
      uuid = freshWebId();
    } while (entries.any((e) => e.webId == uuid));
    entries.add(
      WorkspaceEntry(Slot(id, '工作区 ${two(id)}', '', '', TaskState.ready), uuid),
    );
    return AddedWorkspace(List.of(entries), uuid);
  });
  @override
  Future<List<WorkspaceEntry>> save(String webId, Slot edited) =>
      _change((entries) {
        final i = entries.indexWhere((e) => e.webId == webId);
        if (i < 0 || entries[i].id != edited.id)
          throw const FormatException('Workspace identity mismatch');
        if (edited.name.trim().isEmpty ||
            edited.name.runes.length > 32 ||
            edited.purpose.runes.length > 100 ||
            edited.note.runes.length > 1500)
          throw const FormatException('Invalid workspace metadata');
        entries[i] = WorkspaceEntry(edited, webId);
        return List.of(entries);
      });
  @override
  Future<List<WorkspaceEntry>> reorder(List<String> orderedIds) =>
      _change((entries) {
        final map = {for (final e in entries) e.webId: e};
        if (orderedIds.length != entries.length ||
            orderedIds.toSet().length != entries.length ||
            orderedIds.any((id) => !map.containsKey(id)))
          throw const FormatException('Invalid ordering');
        entries.setAll(0, orderedIds.map((id) => map[id]!));
        return List.of(entries);
      });
  @override
  Future<void> launchChrome(String webId) async {
    final records = await _read();
    final matches = records.where((e) => e.webId == webId);
    if (matches.length != 1) throw const LaunchIssue('找不到工作区。');
    final id = matches.single.id;
    final executable = await locate();
    if (executable == null)
      throw LaunchIssue(
        Platform.isWindows
            ? '未找到 Google Chrome，请先安装稳定版。'
            : '未找到 Google Chrome。请将稳定版放入“应用程序”。',
      );
    final profile = Directory(
      '${root.path}/ChromeWorkspaces/workspace-${two(id)}',
    );
    await profile.create(recursive: true);
    final args = [
      '--user-data-dir=${profile.path}',
      '--no-first-run',
      '--no-default-browser-check',
      '--new-window',
      museUrl,
    ];
    try {
      await spawn(executable, args);
    } on ProcessException {
      throw const LaunchIssue('Chrome 启动失败。');
    }
  }
}
