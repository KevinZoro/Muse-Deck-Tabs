import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'workspace.dart';
import 'workspace_catalog.dart';

const bg = Color(0xff131418),
    panel = Color(0xff191b21),
    raised = Color(0xff24262e),
    line = Color(0xff30323b),
    ink = Color(0xfff1f1f4),
    muted = Color(0xff9da0ad),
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
Color colorFor(WorkspaceEntry e) => tones[(e.id - 1) % tones.length];

class PaneState {
  final String storeId, url, error, notice;
  final bool loading, canBack, canForward;
  final int popupCount;
  final Set<String> startedIds, readyIds, failedIds;
  const PaneState({
    this.storeId = '',
    this.url = '',
    this.error = '',
    this.notice = '',
    this.loading = false,
    this.canBack = false,
    this.canForward = false,
    this.popupCount = 0,
    this.startedIds = const {},
    this.readyIds = const {},
    this.failedIds = const {},
  });
  factory PaneState.decode(Map m) => PaneState(
    storeId: m['storeId'] as String? ?? '',
    url: m['url'] as String? ?? '',
    error: m['error'] as String? ?? '',
    notice: m['notice'] as String? ?? '',
    loading: m['loading'] == true,
    canBack: m['canBack'] == true,
    canForward: m['canForward'] == true,
    popupCount: m['popupCount'] as int? ?? 0,
    startedIds: (m['startedIds'] as List? ?? const [])
        .whereType<String>()
        .toSet(),
    readyIds: (m['readyIds'] as List? ?? const []).whereType<String>().toSet(),
    failedIds: (m['failedIds'] as List? ?? const [])
        .whereType<String>()
        .toSet(),
  );
}

abstract class CatalogBrowser extends ChangeNotifier {
  PaneState get state;
  String get engineName => 'WebKit';
  String get versionLabel => '2.2.4';
  String get engineHelp => '内嵌的是 macOS WebKit，不是 Chrome。';
  bool get supportsDownloadSettings => false;
  Widget surface(VoidCallback ready);
  Future<void> action(String method, [Object? args]);
}

class NativeCatalogBrowser extends CatalogBrowser {
  static const channel = MethodChannel('dev.ttplayai.musedeck/browser21');
  PaneState _state = const PaneState();
  bool disposed = false;
  @override
  PaneState get state => _state;
  @override
  bool get supportsDownloadSettings => true;
  NativeCatalogBrowser() {
    channel.setMethodCallHandler((call) async {
      if (!disposed && call.method == 'changed' && call.arguments is Map) {
        _state = PaneState.decode(call.arguments as Map);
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
    final data = await channel.invokeMapMethod<String, dynamic>(method, args);
    if (!disposed && data != null) {
      _state = PaneState.decode(data);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    disposed = true;
    channel.setMethodCallHandler(null);
    super.dispose();
  }
}

class WorkspaceApp extends StatelessWidget {
  final WorkspaceCatalog catalog;
  final CatalogBrowser browser;
  final String? previewFont;
  const WorkspaceApp({
    super.key,
    required this.catalog,
    required this.browser,
    this.previewFont,
  });
  @override
  Widget build(BuildContext c) => MaterialApp(
    title: 'Muse Deck Tabs',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: previewFont,
      scaffoldBackgroundColor: bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
        surface: panel,
      ).copyWith(primary: accent, onPrimary: bg, outline: line),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: bg,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: line),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 450),
      ),
    ),
    home: _Home(catalog: catalog, browser: browser),
  );
}

class _Home extends StatefulWidget {
  final WorkspaceCatalog catalog;
  final CatalogBrowser browser;
  const _Home({required this.catalog, required this.browser});
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  List<WorkspaceEntry> entries = [];
  String? selected;
  bool nativeReady = false,
      loaded = false,
      initialSynced = false,
      busy = false,
      collapsed = false,
      openingChrome = false;
  int panelMode = 0;
  String message = '', dataError = '', lastDownloadNotice = '';
  final address = TextEditingController(text: museUrl);
  final addressFocus = FocusNode();
  final railScroll = ScrollController();
  final renameText = TextEditingController();
  final renameFocus = FocusNode();
  // Uncommitted editor values are kept per workspace, never applied to another tab.
  final editorDrafts = <String, Slot>{};
  String? renameId, lastNameTapId;
  DateTime? lastNameTapAt;
  bool get renaming => renameId != null;
  late final Widget webSurface;
  PaneState get pane => widget.browser.state;
  WorkspaceEntry? get current =>
      entries.where((e) => e.webId == selected).firstOrNull;
  bool get editing => panelMode == 1;
  @override
  void initState() {
    super.initState();
    widget.browser.addListener(_changed);
    webSurface = widget.browser.surface(() {
      if (!mounted) return;
      setState(() => nativeReady = true);
      _initialize();
    });
    _load();
  }

  Future<void> _load() async {
    try {
      final records = await widget.catalog.load();
      if (!mounted) return;
      setState(() {
        entries = records;
        selected = records.first.webId;
        loaded = true;
        dataError = '';
      });
      _initialize();
    } catch (_) {
      if (mounted)
        setState(() {
          loaded = false;
          dataError = '无法读取工作区清单，原资料未覆盖。';
        });
    }
  }

  Future<void> _initialize() async {
    if (!nativeReady || !loaded || initialSynced) return;
    initialSynced = true;
    try {
      await _configure();
      await widget.browser.action('selectStore', selected);
    } catch (_) {
      if (mounted)
        setState(() {
          initialSynced = false;
          message = '无法初始化网页分区，请重试。';
        });
    }
  }

  Future<void> _configure() =>
      widget.browser.action('configure', entries.map((e) => e.webId).toList());
  void _changed() {
    if (!mounted) return;
    if (pane.storeId == selected && pane.notice != lastDownloadNotice) {
      lastDownloadNotice = pane.notice;
      if (pane.notice.isNotEmpty) message = '';
    }
    if (!addressFocus.hasFocus &&
        pane.storeId == selected &&
        pane.url.isNotEmpty)
      address.text = pane.url;
    setState(() {});
  }

  Future<void> _act(String method, [Object? args]) async {
    if (!initialSynced) return;
    try {
      if (mounted) setState(() => message = '');
      await widget.browser.action(method, args);
    } catch (_) {
      if (mounted) setState(() => message = '网页暂时无法响应，请重试或使用完整 Chrome。');
    }
  }

  void _select(WorkspaceEntry e) {
    lastNameTapId = null;
    lastNameTapAt = null;
    if (!loaded || busy) return;
    if (renameId == e.webId) return;
    _cancelRename();
    addressFocus.unfocus();
    setState(() {
      if (editing && selected != e.webId) panelMode = 0;
      selected = e.webId;
      address.text = museUrl;
      message = '';
    });
    _act('selectStore', e.webId);
  }

  void _nameTap(WorkspaceEntry entry) {
    final now = DateTime.now();
    final doubleClick =
        lastNameTapId == entry.webId &&
        lastNameTapAt != null &&
        now.difference(lastNameTapAt!) <= const Duration(milliseconds: 350);
    if (doubleClick && !busy && !editing && !renaming) {
      _beginRename(entry);
      return;
    }
    _select(entry);
    lastNameTapId = entry.webId;
    lastNameTapAt = now;
  }

  void _beginRename(WorkspaceEntry entry) {
    if (busy || editing || !loaded || renaming) return;
    lastNameTapId = null;
    lastNameTapAt = null;
    renameText.text = entry.slot.name;
    renameText.selection = TextSelection(
      baseOffset: 0,
      extentOffset: renameText.text.length,
    );
    setState(() {
      renameId = entry.webId;
      message = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && renameId == entry.webId) renameFocus.requestFocus();
    });
  }

  void _cancelRename() {
    if (!renaming || busy) return;
    renameFocus.unfocus();
    setState(() {
      renameId = null;
      message = '';
    });
  }

  Future<void> _commitRename(WorkspaceEntry entry) async {
    if (busy || renameId != entry.webId) return;
    final name = renameText.text.trim();
    if (name.isEmpty || name.runes.length > 32) {
      setState(() => message = '请输入 1–32 个字符的工作区名称。');
      renameFocus.requestFocus();
      return;
    }
    if (name == entry.slot.name) {
      _cancelRename();
      return;
    }
    setState(() => busy = true);
    try {
      final slot = entry.slot;
      final records = await widget.catalog.save(
        entry.webId,
        Slot(slot.id, name, slot.purpose, slot.note, slot.state),
      );
      if (!mounted) return;
      renameFocus.unfocus();
      setState(() {
        entries = records;
        final draft = editorDrafts[entry.webId];
        if (draft != null) {
          editorDrafts[entry.webId] = Slot(
            draft.id,
            name,
            draft.purpose,
            draft.note,
            draft.state,
          );
        }
        renameId = null;
        message = '名称已保存，登录会话保持不变。';
      });
    } catch (_) {
      if (mounted) setState(() => message = '改名失败，原资料已保留。请重试。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _add() async {
    if (busy || renaming || !loaded || !initialSynced) return;
    setState(() => busy = true);
    try {
      final result = await widget.catalog.add();
      if (!mounted) return;
      addressFocus.unfocus();
      setState(() {
        entries = result.entries;
        selected = result.webId;
        panelMode = 0;
        address.text = museUrl;
        message = '新建工作区，首次打开需手动登录。';
      });
      await _configure();
      await widget.browser.action('selectStore', result.webId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && railScroll.hasClients)
          railScroll.animateTo(
            railScroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
      });
    } catch (_) {
      if (mounted) setState(() => message = '新增操作未完整完成，请重启应用恢复已保存清单。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save(Slot slot) async {
    if (selected == null || busy) return;
    final id = selected!;
    setState(() => busy = true);
    try {
      final records = await widget.catalog.save(id, slot);
      if (mounted)
        setState(() {
          entries = records;
          editorDrafts.remove(id);
          panelMode = 0;
          message = '工作区资料已保存。';
        });
    } catch (_) {
      if (mounted) setState(() => message = '保存失败，原资料已保留。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    if (busy || renaming || !loaded) return;
    if (oldIndex < 0 ||
        oldIndex >= entries.length ||
        newIndex < 0 ||
        newIndex > entries.length)
      return;
    if (newIndex > oldIndex) newIndex--;
    if (oldIndex == newIndex) return;
    final previous = entries;
    final next = List.of(entries);
    next.insert(newIndex, next.removeAt(oldIndex));
    setState(() {
      busy = true;
      entries = next;
    });
    bool persisted = false;
    try {
      final saved = await widget.catalog.reorder(
        next.map((e) => e.webId).toList(),
      );
      persisted = true;
      if (!mounted) return;
      setState(() {
        entries = saved;
        message = '顺序已保存，登录会话保持不变。';
      });
      await _configure(); // only the UUID catalog's ordering changes; no WebView reload.
    } catch (_) {
      if (mounted)
        setState(() {
          if (!persisted) entries = previous;
          message = persisted ? '顺序已保存，网页状态暂时未同步。' : '排序保存失败。';
        });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _chrome() async {
    if (openingChrome || selected == null || !loaded) return;
    setState(() => openingChrome = true);
    try {
      await widget.catalog.launchChrome(selected!);
      if (mounted)
        setState(
          () => message =
              '已打开独立 Chrome；与内嵌 ${widget.browser.engineName} 登录资料不互通。',
        );
    } on LaunchIssue catch (e) {
      if (mounted) setState(() => message = e.message);
    } catch (_) {
      if (mounted) setState(() => message = 'Chrome 启动失败。');
    } finally {
      if (mounted) setState(() => openingChrome = false);
    }
  }

  @override
  void dispose() {
    widget.browser.removeListener(_changed);
    widget.browser.dispose();
    addressFocus.dispose();
    address.dispose();
    railScroll.dispose();
    renameText.dispose();
    renameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final e = current,
        local = pane.storeId == selected,
        nav = initialSynced && loaded && local,
        useMeta = Theme.of(c).platform == TargetPlatform.macOS;
    return Scaffold(
      body: CallbackShortcuts(
        bindings: {
          for (int i = 0; i < 9; i++)
            SingleActivator(
              [
                LogicalKeyboardKey.digit1,
                LogicalKeyboardKey.digit2,
                LogicalKeyboardKey.digit3,
                LogicalKeyboardKey.digit4,
                LogicalKeyboardKey.digit5,
                LogicalKeyboardKey.digit6,
                LogicalKeyboardKey.digit7,
                LogicalKeyboardKey.digit8,
                LogicalKeyboardKey.digit9,
              ][i],
              meta: useMeta,
              control: !useMeta,
            ): () {
              if (i < entries.length) _select(entries[i]);
            },
          SingleActivator(
            LogicalKeyboardKey.keyL,
            meta: useMeta,
            control: !useMeta,
          ): () =>
              addressFocus.requestFocus(),
          SingleActivator(
            LogicalKeyboardKey.keyR,
            meta: useMeta,
            control: !useMeta,
          ): () =>
              _act('reload'),
        },
        child: Focus(
          autofocus: true,
          child: SafeArea(
            child: LayoutBuilder(
              builder: (c, b) {
                final compact = collapsed || b.maxWidth < 820;
                if (compact && renaming && !busy) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && renaming && !busy) _cancelRename();
                  });
                }
                return Row(
                  children: [
                    SizedBox(
                      width: compact ? 66 : 232,
                      child: _sidebar(compact),
                    ),
                    Container(width: 1, color: line),
                    Expanded(
                      child: Column(
                        children: [
                          Container(
                            height: 49,
                            color: panel,
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            child: Row(
                              children: [
                                if (e != null) ...[
                                  _avatar(e, size: 29),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          e.slot.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: ink,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          'SPACE ${two(e.id)} · ${e.slot.state.label}',
                                          style: const TextStyle(
                                            color: muted,
                                            fontSize: 10,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ] else
                                  const Expanded(child: Text('Muse Deck Tabs')),
                                _button(
                                  Icons.tune_rounded,
                                  '编辑工作区',
                                  e != null && loaded && !busy && !renaming
                                      ? () => setState(
                                          () => panelMode = editing ? 0 : 1,
                                        )
                                      : null,
                                  key: const ValueKey('edit-workspace'),
                                ),
                                if (widget.browser.supportsDownloadSettings)
                                  _button(
                                    Icons.folder_open_outlined,
                                    '下载目录',
                                    initialSynced
                                        ? () => _act('downloadSettings')
                                        : null,
                                    key: const ValueKey('download-settings'),
                                  ),
                                _button(
                                  Icons.help_outline,
                                  '使用指南',
                                  () => setState(
                                    () => panelMode = panelMode == 2 ? 0 : 2,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Tooltip(
                                  message: '完整 Chrome 是单独浏览器，需要单独登录',
                                  child: OutlinedButton.icon(
                                    key: const ValueKey('chrome-fallback'),
                                    onPressed:
                                        e != null && loaded && !openingChrome
                                        ? _chrome
                                        : null,
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 31),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                      ),
                                      foregroundColor: ink,
                                      side: const BorderSide(color: line),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.open_in_new_rounded,
                                      size: 14,
                                    ),
                                    label: const Text(
                                      'Chrome',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            height: 45,
                            color: raised,
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            child: Row(
                              children: [
                                _button(
                                  Icons.arrow_back_rounded,
                                  '后退',
                                  nav && (pane.canBack || pane.popupCount > 0)
                                      ? () => _act('back')
                                      : null,
                                ),
                                _button(
                                  Icons.arrow_forward_rounded,
                                  '前进',
                                  nav && pane.canForward
                                      ? () => _act('forward')
                                      : null,
                                ),
                                _button(
                                  Icons.refresh_rounded,
                                  '刷新',
                                  nav ? () => _act('reload') : null,
                                ),
                                _button(
                                  Icons.home_outlined,
                                  '返回 Muse',
                                  nav ? () => _act('home') : null,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: SizedBox(
                                    height: 33,
                                    child: TextField(
                                      key: const ValueKey('address'),
                                      controller: address,
                                      focusNode: addressFocus,
                                      enabled: nav,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: ink,
                                      ),
                                      decoration: const InputDecoration(
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 7,
                                        ),
                                        prefixIcon: Icon(
                                          Icons.language,
                                          size: 15,
                                          color: muted,
                                        ),
                                        prefixIconConstraints: BoxConstraints(
                                          minWidth: 28,
                                        ),
                                      ),
                                      onSubmitted: (value) {
                                        addressFocus.unfocus();
                                        _act('navigate', value);
                                      },
                                    ),
                                  ),
                                ),
                                if (nav && pane.popupCount > 0)
                                  _button(
                                    Icons.close,
                                    '关闭当前弹窗',
                                    () => _act('closePopup'),
                                  ),
                              ],
                            ),
                          ),
                          SizedBox(
                            height: 2,
                            child: nav && pane.loading
                                ? const LinearProgressIndicator(
                                    minHeight: 2,
                                    color: accent,
                                    backgroundColor: line,
                                  )
                                : const ColoredBox(color: line),
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(
                                  child: webSurface,
                                ), // one AppKit host; UUID-owned WebViews remain resident
                                if (panelMode != 0)
                                  Container(
                                    width: 285,
                                    decoration: const BoxDecoration(
                                      color: panel,
                                      border: Border(
                                        left: BorderSide(color: line),
                                      ),
                                    ),
                                    child: editing && e != null
                                        ? _Editor(
                                            key: ValueKey('editor-$selected'),
                                            entry: e,
                                            draft: editorDrafts[e.webId],
                                            onDraft: (slot) =>
                                                editorDrafts[e.webId] = slot,
                                            save: _save,
                                            close: () => setState(() {
                                              editorDrafts.remove(e.webId);
                                              panelMode = 0;
                                            }),
                                            busy: busy,
                                            moveUp: entries.indexOf(e) > 0
                                                ? () => _reorder(
                                                    entries.indexOf(e),
                                                    entries.indexOf(e) - 1,
                                                  )
                                                : null,
                                            moveDown:
                                                entries.indexOf(e) <
                                                    entries.length - 1
                                                ? () => _reorder(
                                                    entries.indexOf(e),
                                                    entries.indexOf(e) + 2,
                                                  )
                                                : null,
                                          )
                                        : _help(),
                                  ),
                              ],
                            ),
                          ),
                          Container(
                            height: 28,
                            color: panel,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    message.isNotEmpty
                                        ? message
                                        : dataError.isNotEmpty
                                        ? dataError
                                        : nav && pane.error.isNotEmpty
                                        ? pane.error
                                        : nav && pane.notice.isNotEmpty
                                        ? pane.notice
                                        : '${widget.browser.engineName} · 独立会话 · 本机存储',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${pane.startedIds.length}/${entries.length} 已打开',
                                  style: const TextStyle(
                                    color: muted,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _sidebar(bool compact) => ColoredBox(
    color: panel,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 54,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 13),
            child: Row(
              mainAxisAlignment: compact
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.layers_outlined, color: bg, size: 19),
                ),
                if (!compact) ...[
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Muse Deck',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.5,
                          ),
                        ),
                        Text(
                          'TABS / ${widget.browser.versionLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            color: muted,
                            letterSpacing: .9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _button(
                    Icons.keyboard_double_arrow_left,
                    '折叠侧栏',
                    busy
                        ? null
                        : () {
                            _cancelRename();
                            setState(() => collapsed = true);
                          },
                    key: const ValueKey('collapse'),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (compact)
          Center(
            child: _button(
              Icons.keyboard_double_arrow_right,
              '展开侧栏',
              () => setState(() => collapsed = false),
              key: const ValueKey('expand'),
            ),
          ),
        const Divider(height: 1, color: line),
        SizedBox(
          height: 48,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 12),
            child: Row(
              children: [
                if (!compact) ...[
                  Expanded(
                    child: Text(
                      '工作区 · ${entries.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                Expanded(
                  flex: compact ? 1 : 0,
                  child: Tooltip(
                    message: '新增独立工作区',
                    child: FilledButton(
                      key: const ValueKey('add-workspace'),
                      onPressed: loaded && initialSynced && !busy && !renaming
                          ? _add
                          : null,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 0 : 10,
                        ),
                        minimumSize: Size(compact ? 42 : 60, 31),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(7),
                        ),
                        backgroundColor: accent,
                        foregroundColor: bg,
                      ),
                      child: compact
                          ? const Icon(Icons.add_rounded, size: 18)
                          : const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.add_rounded, size: 15),
                                SizedBox(width: 4),
                                Text(
                                  '新增',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: dataError.isNotEmpty
              ? Center(
                  child: TextButton(onPressed: _load, child: const Text('重试')),
                )
              : !loaded
              ? const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Scrollbar(
                  controller: railScroll,
                  child: ReorderableListView.builder(
                    key: const ValueKey('workspace-list'),
                    scrollController: railScroll,
                    padding: EdgeInsets.fromLTRB(
                      compact ? 7 : 9,
                      0,
                      compact ? 7 : 9,
                      10,
                    ),
                    buildDefaultDragHandles: false,
                    itemCount: entries.length,
                    onReorder: _reorder,
                    proxyDecorator: (child, index, animation) => Material(
                      elevation: 5,
                      color: raised,
                      borderRadius: BorderRadius.circular(8),
                      child: child,
                    ),
                    itemBuilder: (c, i) => _row(entries[i], i, compact),
                  ),
                ),
        ),
        const Divider(height: 1, color: line),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 12,
            vertical: 12,
          ),
          child: compact
              ? Center(
                  child: Tooltip(
                    message: '每个空间使用独立持久化资料',
                    child: const Icon(
                      Icons.shield_outlined,
                      color: muted,
                      size: 17,
                    ),
                  ),
                )
              : const Row(
                  children: [
                    Icon(Icons.shield_outlined, size: 15, color: muted),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '双击改名 · 拖拽排序',
                        style: TextStyle(color: muted, fontSize: 10),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    ),
  );
  Widget _row(WorkspaceEntry e, int index, bool compact) {
    final active = e.webId == selected,
        opened = pane.startedIds.contains(e.webId),
        ready = pane.readyIds.contains(e.webId),
        failed = pane.failedIds.contains(e.webId),
        editingName = renameId == e.webId,
        tone = colorFor(e);
    final statusLabel = failed
        ? '加载失败'
        : ready
        ? '已打开'
        : opened
        ? '加载中'
        : e.slot.state.label;
    final statusColor = failed
        ? const Color(0xfff28a91)
        : ready
        ? const Color(0xff57d59a)
        : opened
        ? const Color(0xffe7ba82)
        : muted;
    final statusHint = failed
        ? '网页加载失败'
        : ready
        ? '网页已打开（不代表账户登录状态）'
        : opened
        ? '正在加载网页'
        : '网页未打开';
    return Padding(
      key: ValueKey('row-${e.id}'),
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: active ? raised : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('workspace-${e.id}'),
          onTap: busy ? null : () => _select(e),
          child: Container(
            height: compact ? 48 : 58,
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: active ? tone : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              compact ? 6 : 8,
              3,
              compact ? 6 : 4,
              3,
            ),
            child: compact
                ? Tooltip(
                    message: '${two(e.id)} · ${e.slot.name} · $statusHint',
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _avatar(e, size: 25),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                two(e.id),
                                style: TextStyle(
                                  color: tone,
                                  fontSize: 9,
                                  height: 1.05,
                                ),
                              ),
                              const SizedBox(width: 3),
                              _statusDot(e, statusColor, statusHint),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : Row(
                    children: [
                      _avatar(e, size: 34),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (editingName)
                              CallbackShortcuts(
                                bindings: {
                                  const SingleActivator(
                                    LogicalKeyboardKey.escape,
                                  ): _cancelRename,
                                },
                                child: TextField(
                                  key: ValueKey('rename-input-${e.id}'),
                                  controller: renameText,
                                  focusNode: renameFocus,
                                  enabled: !busy,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: ink,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 3,
                                    ),
                                  ),
                                  onSubmitted: (_) => _commitRename(e),
                                ),
                              )
                            else
                              Tooltip(
                                message: '双击名称改名',
                                child: GestureDetector(
                                  key: ValueKey('workspace-title-${e.id}'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: busy ? null : () => _nameTap(e),
                                  child: Text(
                                    e.slot.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: active ? ink : muted,
                                      fontWeight: active
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Text(
                                  two(e.id),
                                  style: TextStyle(
                                    color: tone,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    statusLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (editingName) ...[
                        _rowButton(
                          Icons.check_rounded,
                          '保存名称',
                          busy ? null : () => _commitRename(e),
                          ValueKey('rename-save-${e.id}'),
                        ),
                        _rowButton(
                          Icons.close_rounded,
                          '取消改名',
                          busy ? null : _cancelRename,
                          ValueKey('rename-cancel-${e.id}'),
                        ),
                      ] else ...[
                        _rowButton(
                          Icons.edit_outlined,
                          '重命名',
                          busy || editing || renaming
                              ? null
                              : () => _beginRename(e),
                          ValueKey('rename-${e.id}'),
                        ),
                        _statusDot(e, statusColor, statusHint),
                        const SizedBox(width: 3),
                        ReorderableDragStartListener(
                          key: ValueKey('drag-${e.id}'),
                          index: index,
                          enabled: !busy && !renaming,
                          child: const Padding(
                            padding: EdgeInsets.all(5),
                            child: Icon(
                              Icons.drag_indicator,
                              size: 15,
                              color: muted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _statusDot(WorkspaceEntry e, Color color, String hint) => Tooltip(
    message: hint,
    child: Container(
      key: ValueKey('status-dot-${e.id}'),
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );

  Widget _rowButton(
    IconData icon,
    String hint,
    VoidCallback? action,
    Key key,
  ) => Tooltip(
    message: hint,
    child: IconButton(
      key: key,
      onPressed: action,
      icon: Icon(icon, size: 13),
      constraints: const BoxConstraints.tightFor(width: 22, height: 26),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        foregroundColor: muted,
        disabledForegroundColor: line,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
  );

  Widget _avatar(WorkspaceEntry e, {required double size}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: colorFor(e).withAlpha(25),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: colorFor(e).withAlpha(42)),
    ),
    child: Icon(
      e.id <= 5 ? glyphs[e.id - 1] : Icons.layers_outlined,
      size: size * .5,
      color: colorFor(e),
    ),
  );
  Widget _button(
    IconData icon,
    String tooltip,
    VoidCallback? action, {
    Key? key,
  }) => IconButton(
    key: key,
    tooltip: tooltip,
    onPressed: action,
    style: IconButton.styleFrom(
      foregroundColor: ink,
      disabledForegroundColor: line,
      minimumSize: const Size(32, 32),
      padding: const EdgeInsets.all(7),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: Icon(icon, size: 17),
  );
  Widget _help() => SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '使用指南',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            _button(Icons.close, '关闭帮助', () => setState(() => panelMode = 0)),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          '01 / 在左侧切换工作区',
          style: TextStyle(color: accent, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text('每个工作区第一次打开时手动登录对应账号。切换不主动刷新。'),
        const SizedBox(height: 18),
        const Text(
          '02 / 随时新增与排序',
          style: TextStyle(color: accent, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text(
          '点新增建立独立会话。拖动右侧把手调整顺序；编辑资料中也能上下移动。双击左侧名称或点铅笔可直接改名，Enter 保存、Esc 取消。名称或顺序不会改变登录分区。绿点表示网页已成功加载，不代表账户登录状态。',
        ),
        const SizedBox(height: 18),
        const Text(
          '03 / Chrome 备用',
          style: TextStyle(color: accent, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          '${widget.browser.engineHelp}若网站拒绝内嵌登录，请使用完整 Chrome，需要独立登录。不会搬运 Cookie，也不会绕过网站限制。',
        ),
        const SizedBox(height: 18),
        const Text(
          '04 / 本机资料',
          style: TextStyle(color: accent, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text('任务手记和状态由你手动管理。应用不会读取密码，也不会自动删除工作区。'),
      ],
    ),
  );
}

class _Editor extends StatefulWidget {
  final WorkspaceEntry entry;
  final Slot? draft;
  final ValueChanged<Slot> onDraft;
  final ValueChanged<Slot> save;
  final VoidCallback close;
  final VoidCallback? moveUp, moveDown;
  final bool busy;
  const _Editor({
    super.key,
    required this.entry,
    required this.draft,
    required this.onDraft,
    required this.save,
    required this.close,
    required this.busy,
    this.moveUp,
    this.moveDown,
  });
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  Slot get initial => widget.draft ?? widget.entry.slot;
  late final name = TextEditingController(text: initial.name);
  late final purpose = TextEditingController(text: initial.purpose);
  late final note = TextEditingController(text: initial.note);
  late TaskState state = initial.state;
  void recordDraft() => widget.onDraft(
    Slot(widget.entry.id, name.text, purpose.text, note.text, state),
  );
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
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '工作区 ${two(widget.entry.id)}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              tooltip: '取消编辑',
              onPressed: widget.busy ? null : widget.close,
              icon: const Icon(Icons.close, size: 16),
            ),
          ],
        ),
        const SizedBox(height: 7),
        TextField(
          key: const ValueKey('workspace-name'),
          controller: name,
          onChanged: (_) => recordDraft(),
          maxLength: 32,
          decoration: InputDecoration(labelText: '名称', errorText: error),
        ),
        const SizedBox(height: 5),
        TextField(
          controller: purpose,
          onChanged: (_) => recordDraft(),
          maxLength: 100,
          decoration: const InputDecoration(labelText: '用途'),
        ),
        const SizedBox(height: 12),
        const Text('任务状态（手动）', style: TextStyle(fontSize: 12, color: muted)),
        const SizedBox(height: 7),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final item in TaskState.values)
              ChoiceChip(
                label: Text(item.label),
                selected: state == item,
                onSelected: (_) {
                  setState(() => state = item);
                  recordDraft();
                },
              ),
          ],
        ),
        const SizedBox(height: 13),
        TextField(
          key: const ValueKey('workspace-note'),
          controller: note,
          onChanged: (_) => recordDraft(),
          maxLines: 3,
          maxLength: 1500,
          decoration: const InputDecoration(
            labelText: '任务手记',
            hintText: '不要填写密码。',
          ),
        ),
        const SizedBox(height: 9),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('workspace-save'),
            onPressed: widget.busy
                ? null
                : () {
                    if (name.text.trim().isEmpty) {
                      setState(() => error = '请输入名称');
                      return;
                    }
                    widget.save(
                      widget.entry.slot.edited(
                        name: name.text,
                        purpose: purpose.text,
                        note: note.text,
                        state: state,
                      ),
                    );
                  },
            child: const Text('保存'),
          ),
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('move-up'),
                onPressed: widget.busy ? null : widget.moveUp,
                icon: const Icon(Icons.arrow_upward, size: 14),
                label: const Text('上移'),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('move-down'),
                onPressed: widget.busy ? null : widget.moveDown,
                icon: const Icon(Icons.arrow_downward, size: 14),
                label: const Text('下移'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          '可随时切换工作区，未保存编辑暂存在本次应用会话中。保存后写入资料，取消则舍弃草稿。名称和排序不会改变登录分区。',
          style: TextStyle(fontSize: 11, color: muted, height: 1.5),
        ),
      ],
    ),
  );
}
