import 'dart:convert';
import 'dart:io';

enum TaskState {
  ready('待安排'),
  active('进行中'),
  wait('等待中'),
  done('已完成');

  final String label;
  const TaskState(this.label);
}

const museUrl = 'https://muse.ai/';
const defaultTitles = ['视频制作', '游戏开发', '深度研究', '日常任务', '备用空间'];
const defaultPurposes = [
  '分镜、素材与视频创作',
  '原型、开发与试玩',
  '资料收集与深度阅读',
  '日程、写作与随手事',
  '留给下一个想法',
];
String two(int id) => id.toString().padLeft(2, '0');

class Slot {
  final int id;
  final String name, purpose, note;
  final TaskState state;
  const Slot(this.id, this.name, this.purpose, this.note, this.state);
  factory Slot.initial(int id) => Slot(
    id,
    defaultTitles[id - 1],
    defaultPurposes[id - 1],
    '',
    TaskState.ready,
  );
  Slot edited({
    required String name,
    required String purpose,
    required String note,
    required TaskState state,
  }) => Slot(id, name.trim(), purpose.trim(), note.trim(), state);
  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'purpose': purpose,
    'note': note,
    'state': state.name,
  };
  factory Slot.fromJson(dynamic value, int expected) {
    if (value is! Map ||
        value['id'] != expected ||
        value['name'] is! String ||
        (value['name'] as String).trim().isEmpty ||
        value['purpose'] is! String ||
        value['note'] is! String ||
        !TaskState.values.any((s) => s.name == value['state'])) {
      throw const FormatException('Invalid workspace');
    }
    return Slot(
      expected,
      value['name'],
      value['purpose'],
      value['note'],
      TaskState.values.byName(value['state']),
    );
  }
}

abstract class DeckService {
  Future<List<Slot>> load();
  Future<List<Slot>> save(Slot slot);
  Future<void> launch(int id, {required bool appWindow});
}

class LaunchIssue implements Exception {
  final String message;
  const LaunchIssue(this.message);
  @override
  String toString() => message;
}

class DiskDeck implements DeckService {
  final Directory root;
  final Future<String?> Function() locate;
  final Future<void> Function(String, List<String>) spawn;
  DiskDeck(this.root, {required this.locate, required this.spawn});
  factory DiskDeck.mac() {
    final home = Platform.environment['HOME'] ?? '';
    if (!Platform.isMacOS || home.isEmpty) {
      throw const LaunchIssue('请在 macOS 上运行。');
    }
    return DiskDeck(
      Directory('$home/Library/Application Support/Muse Deck'),
      locate: () async {
        for (final prefix in ['/Applications', '$home/Applications']) {
          final executable =
              '$prefix/Google Chrome.app/Contents/MacOS/Google Chrome';
          if (await File(executable).exists()) return executable;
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
  File get _metadata => File('${root.path}/workspaces.json');
  Future<void> _init() async {
    await root.create(recursive: true);
  }

  Future<List<Slot>> _read() async {
    if (!await _metadata.exists())
      return List.generate(5, (i) => Slot.initial(i + 1));
    final object = jsonDecode(await _metadata.readAsString());
    if (object is! Map ||
        object['version'] != 1 ||
        object['slots'] is! List ||
        (object['slots'] as List).length != 5) {
      throw const FormatException('Unsupported workspace file');
    }
    return List.generate(5, (i) => Slot.fromJson(object['slots'][i], i + 1));
  }

  @override
  Future<List<Slot>> load() => _read();
  @override
  Future<List<Slot>> save(Slot slot) async {
    if (slot.id < 1 ||
        slot.id > 5 ||
        slot.name.trim().isEmpty ||
        slot.name.runes.length > 32 ||
        slot.purpose.runes.length > 100 ||
        slot.note.runes.length > 1500)
      throw const FormatException('Invalid workspace');
    await _init();
    final lock = await File('${root.path}/workspaces.lock')
        .open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive);
      final slots = await _read();
      slots[slot.id - 1] = slot;
      final tmp = File('${root.path}/workspaces.$pid.tmp');
      await tmp.writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'version': 1,
          'slots': slots.map((s) => s.toJson()).toList(),
        }),
        flush: true,
      );
      await tmp.rename(_metadata.path);
      return slots;
    } finally {
      await lock.close();
    }
  }

  Directory _profile(int id) {
    if (id < 1 || id > 5) throw ArgumentError('Invalid slot');
    return Directory('${root.path}/ChromeWorkspaces/workspace-${two(id)}');
  }

  @override
  Future<void> launch(int id, {required bool appWindow}) async {
    final profile = _profile(id);
    final chrome = await locate();
    if (chrome == null)
      throw const LaunchIssue(
        '未找到 Google Chrome。请将稳定版 Google Chrome 放入“应用程序”，再重试。',
      );
    await profile.create(recursive: true);
    // Separate user-data roots, never point at the user's existing Chrome data.
    // Use a fixed URL and literal argument list; names/notes never become CLI args.
    final args = [
      '--user-data-dir=${profile.path}',
      '--no-first-run',
      '--no-default-browser-check',
      if (appWindow) '--app=$museUrl' else ...['--new-window', museUrl],
    ];
    try {
      await spawn(chrome, args);
    } on ProcessException {
      throw const LaunchIssue('无法启动 Google Chrome，请检查浏览器是否已安装且可打开。');
    }
  }
}
