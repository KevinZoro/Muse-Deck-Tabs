import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'workspace.dart';

const _bg = Color(0xff131418),
    _panel = Color(0xff191b21),
    _raised = Color(0xff22242b),
    _line = Color(0xff33353d),
    _ink = Color(0xfff1f1f4),
    _muted = Color(0xff9da0ad),
    _accent = Color(0xffb0a2ff);
const _tones = [
  Color(0xffb8a8ff),
  Color(0xff80baff),
  Color(0xff8dd8c2),
  Color(0xffe7bd85),
  Color(0xffdea3ce)
];
const _statusColors = [
  Color(0xffafb2bc),
  Color(0xff8cd4ad),
  Color(0xffe7ba82),
  Color(0xffb0a2ff)
];
const _glyphs = [
  Icons.movie_creation_outlined,
  Icons.sports_esports_outlined,
  Icons.travel_explore,
  Icons.calendar_today_outlined,
  Icons.layers_outlined
];

class BrowserState {
  final int index, popupCount;
  final String url, title, error;
  final bool loading, canBack, canForward;
  final List<bool> started;
  const BrowserState(
      {this.index = 0,
      this.popupCount = 0,
      this.url = '',
      this.title = '',
      this.error = '',
      this.loading = false,
      this.canBack = false,
      this.canForward = false,
      this.started = const [false, false, false, false, false]});
  factory BrowserState.decode(Map value) => BrowserState(
      index: value['index'] as int? ?? 0,
      popupCount: value['popupCount'] as int? ?? 0,
      url: value['url'] as String? ?? '',
      title: value['title'] as String? ?? '',
      error: value['error'] as String? ?? '',
      loading: value['loading'] == true,
      canBack: value['canBack'] == true,
      canForward: value['canForward'] == true,
      started: (value['started'] as List?)?.map((v) => v == true).toList() ??
          const [false, false, false, false, false]);
}

abstract class BrowserBridge extends ChangeNotifier {
  BrowserState get state;
  Widget surface(VoidCallback ready);
  Future<void> action(String method, [Object? args]);
}

class NativeBrowserBridge extends BrowserBridge {
  static const _channel = MethodChannel('dev.ttplayai.musedeck/browser2');
  BrowserState _state = const BrowserState();
  bool _disposed = false;
  @override
  BrowserState get state => _state;
  NativeBrowserBridge() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed' && call.arguments is Map && !_disposed) {
        _state = BrowserState.decode(call.arguments as Map);
        notifyListeners();
      }
    });
  }
  @override
  Widget surface(VoidCallback ready) => AppKitView(
        viewType: 'dev.ttplayai.musedeck/webkit',
        onPlatformViewCreated: (_) => ready(),
      );
  @override
  Future<void> action(String method, [Object? args]) async {
    final result =
        await _channel.invokeMapMethod<String, dynamic>(method, args);
    if (result != null && !_disposed) {
      _state = BrowserState.decode(result);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}

class BrowserDeck extends StatelessWidget {
  final DeckService service;
  final BrowserBridge bridge;
  final String? previewFont;
  const BrowserDeck(
      {super.key,
      required this.service,
      required this.bridge,
      this.previewFont});
  @override
  Widget build(BuildContext c) => MaterialApp(
        title: 'Muse Deck Tabs',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          fontFamily: previewFont,
          scaffoldBackgroundColor: _bg,
          colorScheme: ColorScheme.fromSeed(
                  seedColor: _accent,
                  brightness: Brightness.dark,
                  surface: _panel)
              .copyWith(primary: _accent, onPrimary: _bg, outline: _line),
          inputDecorationTheme: InputDecorationTheme(
              isDense: true,
              filled: true,
              fillColor: _bg,
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: _line)),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(8))),
          tooltipTheme:
              const TooltipThemeData(waitDuration: Duration(milliseconds: 450)),
        ),
        home: _BrowserHome(service: service, bridge: bridge),
      );
}

class _BrowserHome extends StatefulWidget {
  final DeckService service;
  final BrowserBridge bridge;
  const _BrowserHome({required this.service, required this.bridge});
  @override
  State<_BrowserHome> createState() => _BrowserHomeState();
}

class _BrowserHomeState extends State<_BrowserHome> {
  List<Slot> slots = List.generate(5, (i) => Slot.initial(i + 1));
  int selected = 0;
  bool ready = false, metadataOK = false, launching = false;
  // 0 = closed, 1 = workspace editor, 2 = help.
  int panelMode = 0;
  String notice = '', metaError = '';
  final address = TextEditingController(text: museUrl);
  final addressFocus = FocusNode();
  late final Widget webSurface;
  BrowserState get browser => widget.bridge.state;
  @override
  void initState() {
    super.initState();
    widget.bridge.addListener(_changed);
    webSurface = widget.bridge.surface(() {
      if (!mounted) return;
      setState(() => ready = true);
      act('select', selected);
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await widget.service.load();
      if (mounted)
        setState(() {
          slots = value;
          metadataOK = true;
          metaError = '';
        });
    } catch (_) {
      if (mounted)
        setState(() {
          metadataOK = false;
          metaError = '工作区名称资料读取失败，原文件未覆盖。';
        });
    }
  }

  void _changed() {
    if (!mounted) return;
    if (!addressFocus.hasFocus &&
        browser.index == selected &&
        browser.url.isNotEmpty) address.text = browser.url;
    setState(() {});
  }

  Future<void> act(String method, [Object? args]) async {
    if (!ready) return;
    try {
      if (mounted) setState(() => notice = '');
      await widget.bridge.action(method, args);
    } catch (_) {
      if (mounted) setState(() => notice = '内嵌网页区域暂时无法响应，请重试或使用完整 Chrome。');
    }
  }

  void select(int i) {
    if (panelMode == 1 && selected != i)
      return; // finish or cancel explicit edits first
    addressFocus.unfocus();
    setState(() {
      selected = i;
      address.text = museUrl;
      notice = '';
    });
    act('select', i);
  }

  Future<void> save(Slot slot) async {
    if (!metadataOK) return;
    try {
      final data = await widget.service.save(slot);
      if (mounted)
        setState(() {
          slots = data;
          panelMode = 0;
          notice = '工作区资料已保存';
        });
    } catch (_) {
      if (mounted) setState(() => notice = '保存失败，原资料已保留。');
    }
  }

  Future<void> chrome() async {
    if (launching) return;
    setState(() => launching = true);
    try {
      await widget.service.launch(selected + 1, appWindow: false);
      if (mounted)
        setState(() => notice =
            '已请求打开工作区 ${two(selected + 1)} 的独立 Chrome 窗口。两种浏览器登录资料不会互通。');
    } on LaunchIssue catch (e) {
      if (mounted) setState(() => notice = e.message);
    } catch (_) {
      if (mounted) setState(() => notice = '无法打开 Chrome。');
    } finally {
      if (mounted) setState(() => launching = false);
    }
  }

  @override
  void dispose() {
    widget.bridge.removeListener(_changed);
    widget.bridge.dispose();
    addressFocus.dispose();
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final local = browser.index == selected;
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
                  LogicalKeyboardKey.digit5
                ][i],
                meta: true): () => select(i),
          const SingleActivator(LogicalKeyboardKey.keyL, meta: true): () =>
              addressFocus.requestFocus(),
          const SingleActivator(LogicalKeyboardKey.keyR, meta: true): () =>
              act('reload'),
        },
            child: Focus(
                autofocus: true,
                child: SafeArea(
                    child: Column(children: [
                  Container(
                      height: 49,
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      color: _panel,
                      child: Row(children: [
                        Container(
                            width: 27,
                            height: 27,
                            decoration: BoxDecoration(
                                color: _accent,
                                borderRadius: BorderRadius.circular(7)),
                            child: const Icon(Icons.layers_outlined,
                                size: 17, color: _bg)),
                        const SizedBox(width: 8),
                        const Text('Muse Deck',
                            style: TextStyle(
                                color: _ink,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                letterSpacing: -.5)),
                        const SizedBox(width: 8),
                        const Text('TABS / 2.0',
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: _muted)),
                        const Spacer(),
                        const Icon(Icons.lock_outline, size: 14, color: _muted),
                        const SizedBox(width: 4),
                        const Text('5 个独立会话',
                            style: TextStyle(fontSize: 11, color: _muted)),
                        const SizedBox(width: 10),
                        _button(
                            Icons.help_outline,
                            '使用指南',
                            () => setState(
                                () => panelMode = panelMode == 2 ? 0 : 2)),
                      ])),
                  Container(
                      height: 54,
                      color: _panel,
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                      child: Row(children: [
                        for (int i = 0; i < 5; i++) Expanded(child: _tab(i)),
                      ])),
                  Container(
                      height: 49,
                      color: _raised,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      child: Row(children: [
                        _button(
                            Icons.arrow_back_rounded,
                            '后退',
                            ready &&
                                    local &&
                                    (browser.canBack || browser.popupCount > 0)
                                ? () => act('back')
                                : null),
                        _button(
                            Icons.arrow_forward_rounded,
                            '前进',
                            ready && local && browser.canForward
                                ? () => act('forward')
                                : null),
                        _button(Icons.refresh_rounded, '刷新',
                            ready ? () => act('reload') : null),
                        _button(Icons.home_outlined, '返回 Muse',
                            ready ? () => act('home') : null),
                        const SizedBox(width: 6),
                        Expanded(
                            child: SizedBox(
                                height: 35,
                                child: TextField(
                                  key: const ValueKey('address'),
                                  controller: address,
                                  focusNode: addressFocus,
                                  enabled: ready,
                                  style: const TextStyle(
                                      fontSize: 12, color: _ink),
                                  decoration: InputDecoration(
                                    contentPadding: const EdgeInsets.symmetric(
                                        vertical: 8, horizontal: 9),
                                    prefixIcon: const Icon(Icons.language,
                                        size: 15, color: _muted),
                                    prefixIconConstraints:
                                        const BoxConstraints(minWidth: 29),
                                    hintText: '请输入 HTTPS 地址',
                                    hintStyle: const TextStyle(
                                        color: _muted, fontSize: 12),
                                  ),
                                  onSubmitted: (v) {
                                    addressFocus.unfocus();
                                    act('navigate', v);
                                  },
                                ))),
                        if (local && browser.popupCount > 0) ...[
                          const SizedBox(width: 5),
                          _button(
                              Icons.close, '关闭当前弹窗', () => act('closePopup'))
                        ],
                        const SizedBox(width: 6),
                        _button(
                            Icons.tune_rounded,
                            '编辑工作区',
                            metadataOK
                                ? () => setState(
                                    () => panelMode = panelMode == 1 ? 0 : 1)
                                : null,
                            key: const ValueKey('edit')),
                        const SizedBox(width: 2),
                        Tooltip(
                            message: '打开独立完整 Chrome；需在 Chrome 中另行登录',
                            child: OutlinedButton.icon(
                              key: const ValueKey('chrome-fallback'),
                              onPressed: launching ? null : chrome,
                              style: OutlinedButton.styleFrom(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 9),
                                  minimumSize: const Size(0, 32),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(7)),
                                  side: const BorderSide(color: _line),
                                  foregroundColor: _ink),
                              icon: const Icon(Icons.open_in_new_rounded,
                                  size: 14),
                              label: const Text('Chrome',
                                  style: TextStyle(fontSize: 11)),
                            )),
                      ])),
                  SizedBox(
                      height: 2,
                      child: ready && local && browser.loading
                          ? const LinearProgressIndicator(
                              color: _accent,
                              backgroundColor: _line,
                              minHeight: 2)
                          : const ColoredBox(color: _line)),
                  Expanded(
                      child: Row(children: [
                    // Keep exactly one platform view alive here. WebKit panes are hidden,
                    // never destroyed or rebuilt when switching accounts or opening the editor.
                    Expanded(child: webSurface),
                    if (panelMode != 0)
                      Container(
                        width: 285,
                        decoration: const BoxDecoration(
                            color: _panel,
                            border: Border(left: BorderSide(color: _line))),
                        child: panelMode == 1
                            ? _DetailsEditor(
                                key: ValueKey('editor-$selected'),
                                slot: slots[selected],
                                save: save,
                                close: () => setState(() => panelMode = 0))
                            : _help(),
                      ),
                  ])),
                  Container(
                      height: 29,
                      color: _panel,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(children: [
                        Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                                color: ready ? _accent : _muted,
                                shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Expanded(
                            child: Text(
                                notice.isNotEmpty
                                    ? notice
                                    : metaError.isNotEmpty
                                        ? metaError
                                        : local && browser.error.isNotEmpty
                                            ? browser.error
                                            : ready
                                                ? 'WebKit · 工作区 ${two(selected + 1)} · 内嵌浏览器'
                                                : '正在启动网页工作区…',
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: const TextStyle(
                                    fontSize: 10, color: _muted))),
                        const SizedBox(width: 8),
                        Text('${browser.started.where((x) => x).length}/5 已打开',
                            style:
                                const TextStyle(fontSize: 10, color: _muted)),
                      ])),
                ])))));
  }

  Widget _button(IconData icon, String tooltip, VoidCallback? action,
          {Key? key}) =>
      IconButton(
          key: key,
          tooltip: tooltip,
          onPressed: action,
          style: IconButton.styleFrom(
              foregroundColor: _ink,
              disabledForegroundColor: _line,
              minimumSize: const Size(32, 32),
              padding: const EdgeInsets.all(7),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
          icon: Icon(icon, size: 17));
  Widget _tab(int i) {
    final slot = slots[i],
        active = i == selected,
        started = browser.started.length > i && browser.started[i];
    final tone = _tones[i];
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Tooltip(
            message: slot.name + ' · ' + slot.state.label,
            child: Material(
              color: active ? _raised : Colors.transparent,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(9)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                  key: ValueKey('tab-${i + 1}'),
                  onTap:
                      panelMode == 1 && selected != i ? null : () => select(i),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(9, 0, 8, 0),
                    decoration: BoxDecoration(
                        border: Border(
                            top: BorderSide(
                                color: active ? tone : Colors.transparent,
                                width: 2))),
                    child: Row(children: [
                      Icon(_glyphs[i], size: active ? 17 : 15, color: tone),
                      const SizedBox(width: 7),
                      Expanded(
                          child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(slot.name,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: TextStyle(
                                    color: active ? _ink : _muted,
                                    fontSize: 12,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500)),
                            Text(
                                'SPACE ${two(i + 1)}' +
                                    (started ? ' · 已打开' : ''),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: tone,
                                    fontSize: 9,
                                    letterSpacing: .3)),
                          ])),
                      Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                              color: _statusColors[slot.state.index],
                              shape: BoxShape.circle)),
                    ]),
                  )),
            )));
  }

  Widget _help() => SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
              child: Text('第一次使用',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          _button(Icons.close, '关闭帮助', () => setState(() => panelMode = 0))
        ]),
        const SizedBox(height: 10),
        const Text('01 / 选择工作区',
            style: TextStyle(color: _accent, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('点击顶部任一卡片，网页直接在本窗口打开。每个工作区首次打开时手动登录自己的 Muse 账号。'),
        const SizedBox(height: 19),
        const Text('02 / 会话隔离',
            style: TextStyle(color: _accent, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('切换标签不会主动刷新网页；持久化浏览资料彼此独立。站点会话过期时需手动重新登录。'),
        const SizedBox(height: 19),
        const Text('03 / Chrome 备用',
            style: TextStyle(color: _accent, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text(
            '本应用内嵌的是 macOS WebKit，不是 Chrome。若网站或登录提供商不支持内嵌浏览器，点 Chrome 使用完整浏览器，需要另行登录。两者不搬运登录信息，也不绕过网站限制。'),
        const SizedBox(height: 19),
        const Text('04 / 工作资料',
            style: TextStyle(color: _accent, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('点工具栏调整图标编辑标签名、用途、状态与手记。请勿将密码或验证码写入手记。'),
      ]));
}

class _DetailsEditor extends StatefulWidget {
  final Slot slot;
  final ValueChanged<Slot> save;
  final VoidCallback close;
  const _DetailsEditor(
      {super.key, required this.slot, required this.save, required this.close});
  @override
  State<_DetailsEditor> createState() => _DetailsEditorState();
}

class _DetailsEditorState extends State<_DetailsEditor> {
  late final name = TextEditingController(text: widget.slot.name);
  late final purpose = TextEditingController(text: widget.slot.purpose);
  late final note = TextEditingController(text: widget.slot.note);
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
  Widget build(BuildContext c) => SingleChildScrollView(
      padding: const EdgeInsets.all(15),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text('工作区 ${two(widget.slot.id)}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700))),
          IconButton(
              tooltip: '取消编辑',
              onPressed: widget.close,
              icon: const Icon(Icons.close, size: 17))
        ]),
        const SizedBox(height: 8),
        TextField(
            key: const ValueKey('name'),
            controller: name,
            maxLength: 32,
            decoration: InputDecoration(labelText: '名称', errorText: error)),
        const SizedBox(height: 5),
        TextField(
            controller: purpose,
            maxLength: 100,
            decoration: const InputDecoration(labelText: '用途')),
        const SizedBox(height: 12),
        const Text('任务状态（手动）', style: TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 7),
        Wrap(spacing: 5, runSpacing: 5, children: [
          for (final item in TaskState.values)
            ChoiceChip(
                label: Text(item.label),
                selected: state == item,
                onSelected: (_) => setState(() => state = item)),
        ]),
        const SizedBox(height: 13),
        TextField(
            key: const ValueKey('note'),
            controller: note,
            maxLines: 4,
            maxLength: 1500,
            decoration: const InputDecoration(
                labelText: '任务手记', hintText: '只写任务，不要记录密码。')),
        const SizedBox(height: 10),
        SizedBox(
            width: double.infinity,
            child: FilledButton(
                key: const ValueKey('save'),
                onPressed: () {
                  if (name.text.trim().isEmpty) {
                    setState(() => error = '请输入名称');
                    return;
                  }
                  widget.save(widget.slot.edited(
                      name: name.text,
                      purpose: purpose.text,
                      note: note.text,
                      state: state));
                },
                child: const Text('保存'))),
        const SizedBox(height: 10),
        const Text('保存只修改本地任务资料，不影响网页会话。编辑完成前请先保存或取消。',
            style: TextStyle(fontSize: 11, color: _muted)),
      ]));
}
