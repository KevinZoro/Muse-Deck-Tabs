import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'workspace.dart';
import 'workspace_app.dart';
import 'workspace_catalog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    WorkspaceApp(
      catalog: DynamicDiskDeck.mac(),
      browser: NativeCatalogBrowser(),
    ),
  );
}

// Quiet, high-contrast graphite with a single cool violet interaction color.
const paper = Color(0xff131418),
    panel = Color(0xff191b21),
    raised = Color(0xff21232a),
    border = Color(0xff30323b),
    ink = Color(0xfff1f1f4),
    muted = Color(0xff9da0ad),
    faint = Color(0xff747884),
    accent = Color(0xffb0a2ff);
const tones = [
  Color(0xffb8a8ff),
  Color(0xff80baff),
  Color(0xff8dd8c2),
  Color(0xffe7bd85),
  Color(0xffdea3ce),
];
const glyphs = [
  Icons.movie_creation_outlined,
  Icons.sports_esports_outlined,
  Icons.travel_explore,
  Icons.calendar_today_outlined,
  Icons.layers_outlined,
];
const stateTones = [
  Color(0xffafb2bc),
  Color(0xff8cd4ad),
  Color(0xffe7ba82),
  Color(0xffb0a2ff),
];

class DeckApp extends StatelessWidget {
  final DeckService service;
  final String? previewFont;
  const DeckApp({super.key, required this.service, this.previewFont});
  @override
  Widget build(BuildContext context) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
          surface: panel,
        ).copyWith(
          primary: accent,
          onPrimary: paper,
          surface: panel,
          onSurface: ink,
          outline: border,
        );
    return MaterialApp(
      title: 'Muse Deck',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: previewFont,
        brightness: Brightness.dark,
        colorScheme: scheme,
        scaffoldBackgroundColor: paper,
        dividerTheme: const DividerThemeData(color: border, thickness: 1),
        inputDecorationTheme: InputDecorationTheme(
          fillColor: paper,
          filled: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(9),
            borderSide: const BorderSide(color: border),
          ),
        ),
        textTheme: const TextTheme().apply(bodyColor: ink, displayColor: ink),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: raised,
          contentTextStyle: TextStyle(color: ink),
        ),
      ),
      home: Desk(service: service),
    );
  }
}

class Desk extends StatefulWidget {
  final DeckService service;
  const Desk({super.key, required this.service});
  @override
  State<Desk> createState() => _DeskState();
}

class _DeskState extends State<Desk> {
  List<Slot>? slots;
  bool error = false, opening = false, editing = false, guideOpen = false;
  int selected = 0;
  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final data = await widget.service.load();
      if (mounted)
        setState(() {
          slots = data;
          error = false;
        });
    } catch (_) {
      if (mounted) setState(() => error = true);
    }
  }

  void notice(String text) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
    );
  }

  Future<void> open({bool appWindow = true, int? workspaceID}) async {
    if (opening || slots == null) return;
    final id = workspaceID ?? slots![selected].id;
    setState(() {
      selected = id - 1;
      opening = true;
    });
    try {
      await widget.service.launch(id, appWindow: appWindow);
      notice('已向 Chrome 发送工作区 ${two(id)} 的打开请求。');
    } on LaunchIssue catch (e) {
      notice(e.message);
    } catch (_) {
      notice('工作区无法打开，请检查磁盘空间、文件权限和 Chrome。');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> edit() async {
    if (slots == null || editing) return;
    editing = true;
    final result = await showDialog<Slot>(
      context: context,
      builder: (_) => EditSheet(slot: slots![selected]),
    );
    try {
      if (result == null) return;
      final data = await widget.service.save(result);
      if (mounted) {
        setState(() => slots = data);
        notice('更改已保存在本机。');
      }
    } catch (_) {
      notice('保存失败，原记录未改动。请检查数据文件和磁盘空间。');
    } finally {
      editing = false;
    }
  }

  Future<void> help() async {
    if (guideOpen) return;
    guideOpen = true;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('第一次使用'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                guide(
                  '01',
                  '选一个工作区',
                  '点击「打开 Muse」，在打开的 Chrome 窗口里手动登录该工作区对应的 Muse 账号。不需要额外创建 Google 账号。',
                ),
                guide(
                  '02',
                  '下次从同一卡片进入',
                  '每个编号使用独立、固定的 Chrome 数据目录。名称改了，编号和登录资料不会换。登录过期时由你重新登录。',
                ),
                guide(
                  '03',
                  '把任务留在本机',
                  '可编辑名称、用途、状态和备注。状态由你手动维护，不代表账号是否可用，也不读取 Muse 任务或额度。',
                ),
                const Divider(),
                const Text(
                  '这是独立控制台，不是 Meta 官方应用。网页运行在已安装的 Google Chrome，而非内嵌浏览器。启动器不读取密码、Cookie 或聊天。备注以明文存于本机，请勿填密码、验证码或密钥。',
                ),
                const SizedBox(height: 12),
                const SelectableText(
                  '本地位置：~/Library/Application Support/Muse Deck/',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
    guideOpen = false;
  }

  Widget guide(String n, String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$n   $title',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(body, style: const TextStyle(fontSize: 13, color: muted)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = slots;
    return Scaffold(
      body: CallbackShortcuts(
        bindings: {
          for (int i = 0; i < 5; i++)
            SingleActivator(
              [
                LogicalKeyboardKey.digit1,
                LogicalKeyboardKey.digit2,
                LogicalKeyboardKey.digit3,
                LogicalKeyboardKey.digit4,
                LogicalKeyboardKey.digit5,
              ][i],
              meta: true,
            ): () {
              if (!editing && !guideOpen && s != null)
                setState(() => selected = i);
            },
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): () {
            if (!editing && !guideOpen) open();
          },
        },
        child: Focus(
          autofocus: true,
          child: SafeArea(
            child: Column(
              children: [
                _toolbar(),
                Expanded(
                  child: error
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.folder_off_outlined,
                                  color: accent,
                                  size: 38,
                                ),
                                const SizedBox(height: 12),
                                const Text('无法读取工作区，原数据未覆盖。'),
                                const Text(
                                  '请检查 workspaces.json 的格式和读取权限。',
                                  style: TextStyle(color: muted, fontSize: 12),
                                ),
                                TextButton(
                                  onPressed: reload,
                                  child: const Text('重新读取'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : s == null
                      ? const Center(child: CircularProgressIndicator())
                      : LayoutBuilder(
                          builder: (context, b) {
                            final wide = b.maxWidth >= 930;
                            final pad = b.maxWidth < 680 ? 18.0 : 26.0;
                            return SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(pad, 22, pad, 22),
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 1360,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          const Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '工作台',
                                                  style: TextStyle(
                                                    fontSize: 27,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: -1.0,
                                                    height: 1.1,
                                                  ),
                                                ),
                                                SizedBox(height: 6),
                                                Text(
                                                  '一个地方，五个独立的 Muse 空间。',
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    color: muted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (b.maxWidth >= 680)
                                            const _KeyboardHint(),
                                        ],
                                      ),
                                      if (wide) ...[
                                        const SizedBox(height: 20),
                                        _overview(s),
                                        const SizedBox(height: 20),
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(child: _grid(s)),
                                            const SizedBox(width: 18),
                                            SizedBox(
                                              width: 300,
                                              child: _inspector(s[selected]),
                                            ),
                                          ],
                                        ),
                                      ] else ...[
                                        const SizedBox(height: 18),
                                        _inspector(s[selected], compact: true),
                                        const SizedBox(height: 20),
                                        _overview(s),
                                        const SizedBox(height: 20),
                                        _grid(s),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                _footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toolbar() => Container(
    height: 60,
    color: panel,
    padding: const EdgeInsets.symmetric(horizontal: 22),
    child: Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xffd0c6ff), Color(0xff927be8)],
            ),
            borderRadius: BorderRadius.circular(9),
          ),
          child: const CustomPaint(painter: _DeckMark()),
        ),
        const SizedBox(width: 10),
        const Text(
          'Muse Deck',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: -.7,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: raised,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Text(
            '1.1',
            style: TextStyle(
              color: muted,
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const Spacer(),
        const Icon(Icons.shield_outlined, color: faint, size: 16),
        const SizedBox(width: 5),
        const Text('本机资料', style: TextStyle(color: muted, fontSize: 12)),
        const SizedBox(width: 12),
        Container(width: 1, height: 20, color: border),
        const SizedBox(width: 6),
        IconButton(
          tooltip: '使用指南',
          onPressed: help,
          icon: const Icon(Icons.help_outline, color: muted, size: 19),
        ),
      ],
    ),
  );

  Widget _overview(List<Slot> s) {
    final values = [
      s.length,
      s.where((e) => e.state == TaskState.active).length,
      s.where((e) => e.state == TaskState.wait).length,
      s.where((e) => e.state == TaskState.done).length,
    ];
    const labels = ['工作区', '进行中', '等待中', '已完成'];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 12),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          for (int i = 0; i < 4; i++) ...[
            if (i > 0) Container(width: 1, height: 32, color: border),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // The label and value remain legible even in narrow windows.
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            two(values[i]),
                            style: TextStyle(
                              color: i == 0 ? ink : stateTones[i],
                              fontSize: 23,
                              fontWeight: FontWeight.w600,
                              height: 1.02,
                              letterSpacing: -.7,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            labels[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: muted),
                          ),
                        ],
                      ),
                    ),
                    if (i == 0) ...[
                      const SizedBox(width: 8),
                      const Icon(Icons.layers_outlined, size: 15, color: faint),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _grid(List<Slot> s) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              '工作区',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
          const Text('手动任务状态', style: TextStyle(fontSize: 11, color: muted)),
        ],
      ),
      const SizedBox(height: 11),
      LayoutBuilder(
        builder: (context, b) {
          final columns = b.maxWidth >= 440 ? 2 : 1;
          final w = (b.maxWidth - (columns - 1) * 12) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final slot in s) SizedBox(width: w, child: _tile(slot)),
              if (columns == 2) SizedBox(width: w, child: _tip()),
            ],
          );
        },
      ),
    ],
  );

  Widget _tile(Slot slot) {
    final id = slot.id;
    final active = selected == id - 1;
    final color = tones[id - 1];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      height: 130,
      decoration: BoxDecoration(
        color: active ? const Color(0xff242334) : panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? accent : border,
          width: active ? 1.2 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('slot-$id'),
          onTap: () => setState(() => selected = id - 1),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _WorkspaceGlyph(id: id, size: 34),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'SPACE ${two(id)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: color,
                          letterSpacing: .7,
                        ),
                      ),
                    ),
                    _StatusBadge(state: slot.state, small: true),
                  ],
                ),
                const Spacer(),
                Text(
                  slot.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.3,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        slot.purpose.isEmpty ? '尚未设置用途' : slot.purpose,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: muted),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Tooltip(
                      message: '打开工作区 ${two(id)}',
                      child: Material(
                        color: active ? accent : raised,
                        borderRadius: BorderRadius.circular(7),
                        child: InkWell(
                          onTap: opening ? null : () => open(workspaceID: id),
                          key: ValueKey('quick-$id'),
                          borderRadius: BorderRadius.circular(7),
                          child: SizedBox(
                            width: 32,
                            height: 32,
                            child: Icon(
                              Icons.north_east_rounded,
                              size: 17,
                              color: active ? paper : ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tip() => Container(
    height: 130,
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: border),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff1c1e26), Color(0xff181a1f)],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.layers_outlined, size: 19, color: muted),
        const SizedBox(height: 9),
        const Text(
          '会话彼此独立',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 5),
        const Text(
          '第一次打开时登录对应账号。日后仍从同一个编号进入。',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: muted, fontSize: 11, height: 1.5),
        ),
      ],
    ),
  );

  Widget _inspector(Slot slot, {bool compact = false}) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: panel,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.tune_rounded, size: 16, color: muted),
            const SizedBox(width: 7),
            const Expanded(
              child: Text(
                '选中工作区',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: muted,
                ),
              ),
            ),
            Text(
              '${two(slot.id)} / 05',
              style: const TextStyle(
                fontSize: 10,
                color: faint,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _WorkspaceGlyph(id: slot.id, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    slot.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.4,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Chrome 工作区 ${two(slot.id)}',
                    style: const TextStyle(fontSize: 11, color: muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 43,
          child: FilledButton(
            key: const ValueKey('launch'),
            onPressed: opening ? null : () => open(),
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: accent,
              foregroundColor: paper,
            ),
            child: Row(
              children: [
                const Icon(Icons.north_east_rounded, size: 17),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '打开 Muse',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
                const Text(
                  '⌘ Enter',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: edit,
                key: const ValueKey('edit'),
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  foregroundColor: ink,
                  side: const BorderSide(color: border),
                  minimumSize: const Size(0, 36),
                ),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: const Text('编辑资料', style: TextStyle(fontSize: 12)),
              ),
            ),
            const SizedBox(width: 7),
            PopupMenuButton<String>(
              tooltip: '其他打开方式',
              onSelected: (_) => open(appWindow: false),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'full',
                  child: Text('用完整 Chrome 窗口打开'),
                ),
              ],
              style: IconButton.styleFrom(
                backgroundColor: raised,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.more_horiz, size: 19, color: muted),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Divider(height: 1),
        const SizedBox(height: 15),
        Row(
          children: [
            const Expanded(
              child: Text('任务状态', style: TextStyle(fontSize: 12, color: muted)),
            ),
            _StatusBadge(state: slot.state),
          ],
        ),
        const SizedBox(height: 15),
        const Text(
          '任务手记',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          constraints: BoxConstraints(
            minHeight: compact ? 62 : 72,
            maxHeight: compact ? 110 : 165,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: paper,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border),
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              slot.note.isEmpty ? '没有手记。编辑后，随时从上次进度接着做。' : slot.note,
              style: TextStyle(
                color: slot.note.isEmpty ? muted : ink,
                fontSize: 12,
                height: 1.65,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Divider(height: 1),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.shield_outlined, color: faint, size: 16),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '独立资料目录',
                    style: TextStyle(
                      fontSize: 11,
                      color: ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    'workspace-${two(slot.id)}',
                    style: const TextStyle(fontSize: 11, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _footer() => Container(
    height: 31,
    decoration: const BoxDecoration(
      color: panel,
      border: Border(top: BorderSide(color: border)),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 22),
    child: Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(
            color: Color(0xff8dd8c2),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        const Expanded(
          child: Text(
            'LOCAL WORKSPACES',
            style: TextStyle(
              fontSize: 9,
              letterSpacing: 1.3,
              color: muted,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const Text(
          'Chrome · 独立会话 · 本机存储',
          style: TextStyle(color: muted, fontSize: 10),
        ),
      ],
    ),
  );
}

class _KeyboardHint extends StatelessWidget {
  const _KeyboardHint();
  @override
  Widget build(BuildContext c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text('快速切换', style: TextStyle(color: muted, fontSize: 11)),
      const SizedBox(width: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(5),
          color: panel,
        ),
        child: const Text(
          '⌘ 1–5',
          style: TextStyle(
            color: ink,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

class _WorkspaceGlyph extends StatelessWidget {
  final int id;
  final double size;
  const _WorkspaceGlyph({required this.id, required this.size});
  @override
  Widget build(BuildContext context) {
    final tone = tones[id - 1];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tone.withAlpha(43), tone.withAlpha(16)],
        ),
        border: Border.all(color: tone.withAlpha(48)),
        borderRadius: BorderRadius.circular(size * .26),
      ),
      child: Icon(glyphs[id - 1], color: tone, size: size * .54),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final TaskState state;
  final bool small;
  const _StatusBadge({required this.state, this.small = false});
  @override
  Widget build(BuildContext context) {
    final color = stateTones[state.index];
    return Container(
      decoration: BoxDecoration(
        color: color.withAlpha(18),
        borderRadius: BorderRadius.circular(5),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: small ? 6 : 8,
        vertical: small ? 4 : 5,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            state.label,
            style: TextStyle(
              fontSize: small ? 10 : 11,
              color: color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeckMark extends CustomPainter {
  const _DeckMark();
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = const Color(0xff211b38)
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final k = s.width / 32;
    c.save();
    c.scale(k);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(8, 8, 24, 24),
        const Radius.circular(3.5),
      ),
      p,
    );
    c.drawLine(const Offset(13, 12), const Offset(13, 20), p);
    c.drawLine(const Offset(19, 12), const Offset(19, 20), p);
    c.drawLine(const Offset(13, 16), const Offset(19, 16), p);
    c.restore();
  }

  @override
  bool shouldRepaint(covariant _DeckMark oldDelegate) => false;
}

class EditSheet extends StatefulWidget {
  final Slot slot;
  const EditSheet({super.key, required this.slot});
  @override
  State<EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<EditSheet> {
  late final name = TextEditingController(text: widget.slot.name),
      purpose = TextEditingController(text: widget.slot.purpose),
      note = TextEditingController(text: widget.slot.note);
  late TaskState state = widget.slot.state;
  String? error;
  @override
  void dispose() {
    name.dispose();
    purpose.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('编辑工作区 ${two(widget.slot.id)}'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('name'),
              controller: name,
              maxLength: 32,
              decoration: InputDecoration(labelText: '名称', errorText: error),
            ),
            TextField(
              key: const ValueKey('purpose'),
              controller: purpose,
              maxLength: 100,
              decoration: const InputDecoration(labelText: '用途'),
            ),
            const SizedBox(height: 4),
            InputDecorator(
              decoration: const InputDecoration(labelText: '任务状态（手动）'),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<TaskState>(
                  isDense: true,
                  value: state,
                  isExpanded: true,
                  items: [
                    for (final st in TaskState.values)
                      DropdownMenuItem(value: st, child: Text(st.label)),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => state = v);
                  },
                ),
              ),
            ),
            const SizedBox(height: 15),
            TextField(
              key: const ValueKey('note'),
              controller: note,
              minLines: 2,
              maxLines: 4,
              maxLength: 1500,
              decoration: const InputDecoration(
                labelText: '任务手记',
                hintText: '只写任务，不要填写密码或验证码。',
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        key: const ValueKey('save'),
        onPressed: () {
          if (name.text.trim().isEmpty) {
            setState(() => error = '请输入名称');
            return;
          }
          Navigator.pop(
            context,
            widget.slot.edited(
              name: name.text,
              purpose: purpose.text,
              note: note.text,
              state: state,
            ),
          );
        },
        child: const Text('保存'),
      ),
    ],
  );
}
