import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart'
    show ChannelController, InternalChannelController;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:muse_deck/workspace.dart';
import 'package:muse_deck/workspace_app.dart';
import 'profile_paths.dart';

class _View {
  final int serial;
  final int? popupId;
  InAppWebViewController? controller;
  Timer? creationTimer;
  bool loading = true, ready = false, back = false, forward = false;
  String url = '', error = '';
  int revision = 0;
  _View(this.serial, {this.popupId});
}

class _Space {
  final String id;
  WebViewEnvironment? environment;
  Future<void>? opening;
  String startupError = '';
  final List<_View> views = [];
  _Space(this.id);
  _View? get top => views.isEmpty ? null : views.last;
}

/// Windows-only browser adapter. Each permanent workspace UUID receives its
/// own WebView2 user data folder; views remain mounted when hidden.
class WindowsCatalogBrowser extends CatalogBrowser {
  final Directory root;
  final String initialUrl;
  final List<WebViewEnvironment> _environments = [];
  final Map<String, _Space> _spaces = {};
  List<String> _ids = [];
  String _selected = '';
  int _serial = 0;
  bool _disposed = false;
  final _cleanupDone = Completer<List<Object>>();
  Future<List<Object>> get cleanupErrors => _cleanupDone.future;

  // In flutter_inappwebview_windows 0.6.0, create() registers the Dart
  // environment channel using the factory's id instead of the new env.id.
  // Native WebView2 uses env.id (including disposal), so bind the actual
  // per-environment channel before a view is created. Remove this shim when
  // the pinned upstream plugin corrects create().
  void _bindEnvironmentChannel(WebViewEnvironment environment) {
    final platform = environment.platform as ChannelController;
    final name =
        'com.pichillilorenzo/flutter_webview_environment_${environment.id}';
    if (platform.channel?.name == name) return;
    platform.channel?.setMethodCallHandler(null);
    platform.channel = MethodChannel(name);
    platform.initMethodCallHandler();
  }

  WindowsCatalogBrowser({required this.root, this.initialUrl = museUrl});

  @override
  String get engineName => 'WebView2';
  @override
  String get versionLabel => '2.3';
  @override
  String get engineHelp => '内嵌的是 Microsoft Edge WebView2，不是完整 Chrome。';
  _Space? get _current => _spaces[_selected];

  @override
  PaneState get state {
    final space = _current, view = space?.top;
    final started = _spaces.keys.toSet();
    final ready = _spaces.values
        .where((s) =>
            s.top?.ready == true &&
            s.top?.loading == false &&
            s.top?.error.isEmpty == true &&
            s.startupError.isEmpty)
        .map((s) => s.id)
        .toSet();
    final failed = _spaces.values
        .where((s) =>
            s.startupError.isNotEmpty || (s.top?.error.isNotEmpty ?? false))
        .map((s) => s.id)
        .toSet();
    return PaneState(
        storeId: _selected,
        url: view?.url ?? '',
        loading: space?.opening != null || (view?.loading ?? false),
        error: view?.error.isNotEmpty == true
            ? view!.error
            : space?.startupError ?? '',
        canBack: view?.back ?? false,
        canForward: view?.forward ?? false,
        popupCount: ((space?.views.length ?? 1) - 1).clamp(0, 3).toInt(),
        startedIds: started,
        readyIds: ready,
        failedIds: failed);
  }

  void _publish() {
    if (!_disposed) notifyListeners();
  }

  @override
  Widget surface(VoidCallback ready) => _Surface(browser: this, ready: ready);

  Future<void> _open(_Space space) async {
    if (space.environment != null) return;
    if (space.opening != null) {
      await space.opening;
      return;
    }
    space.startupError = '';
    final future = () async {
      try {
        final folder = webViewDataDirectory(root, space.id);
        await folder.create(recursive: true);
        final environment = await WebViewEnvironment.create(
            settings: WebViewEnvironmentSettings(userDataFolder: folder.path));
        _bindEnvironmentChannel(environment);
        if (_disposed) {
          await environment.dispose();
          return;
        }
        _environments.add(environment);
        space.environment = environment;
        final view = _View(++_serial);
        space.views.add(view);
        _watchCreation(space, view);
      } catch (_) {
        space.startupError = '无法初始化独立 WebView2 分区，请重试或使用完整 Chrome。';
      }
    }();
    space.opening = future;
    _publish();
    await future;
    space.opening = null;
    _publish();
  }

  void _watchCreation(_Space space, _View view) {
    view.creationTimer = Timer(const Duration(seconds: 30), () {
      if (_alive(space, view) && view.controller == null) {
        _failed(space, view, 'WebView2 初始化超时，请刷新重试。');
      }
    });
  }

  bool _alive(_Space space, _View view) =>
      !_disposed && space.views.contains(view);

  void _start(_Space space, _View view, WebUri? url) {
    if (!_alive(space, view)) return;
    view.revision++;
    view.loading = true;
    view.ready = false;
    view.error = '';
    view.url = visibleAddress(url?.uriValue);
    _publish();
  }

  void _failed(_Space space, _View view, String message) {
    if (!_alive(space, view)) return;
    view.revision++;
    view.loading = false;
    view.ready = false;
    view.error = message;
    _publish();
  }

  Future<void> _navigationState(
      _Space space, _View view, InAppWebViewController c) async {
    final revision = view.revision;
    try {
      final back = await c.canGoBack(), forward = await c.canGoForward();
      if (_alive(space, view) &&
          view.revision == revision &&
          identical(view.controller, c)) {
        view.back = back;
        view.forward = forward;
        _publish();
      }
    } catch (_) {/* A closed or navigating view may no longer answer. */}
  }

  Widget _widget(_Space space, _View view) => InAppWebView(
        key: ValueKey('native-${space.id}-${view.serial}'),
        webViewEnvironment: space.environment,
        windowId: view.popupId,
        // Navigate only after the native channel is registered, so initial load events cannot be lost.
        initialSettings: InAppWebViewSettings(
          useShouldOverrideUrlLoading: true,
          supportMultipleWindows: true,
          javaScriptCanOpenWindowsAutomatically: false,
          isInspectable: false,
        ),
        onWebViewCreated: (c) async {
          if (!_alive(space, view)) return;
          view.creationTimer?.cancel();
          view.controller = c;
          _publish();
          if (view.popupId == null) {
            try {
              await c.loadUrl(urlRequest: URLRequest(url: WebUri(initialUrl)));
            } catch (_) {
              _failed(space, view, '网页初始化失败，请刷新。');
            }
          }
        },
        onLoadStart: (c, url) => _start(space, view, url),
        onLoadStop: (c, url) async {
          if (!_alive(space, view)) return;
          view.url = visibleAddress(url?.uriValue);
          view.loading = false;
          view.ready = view.error.isEmpty && view.url.isNotEmpty;
          _publish();
          await _navigationState(space, view, c);
        },
        onUpdateVisitedHistory: (c, url, _) async {
          if (!_alive(space, view)) return;
          view.url = visibleAddress(url?.uriValue);
          _publish();
          await _navigationState(space, view, c);
        },
        onReceivedError: (c, req, error) {
          if (req.isForMainFrame != false)
            _failed(space, view, '网页加载失败，请检查网络或刷新。');
        },
        onReceivedHttpError: (c, req, response) {
          if (req.isForMainFrame != false &&
              (response.statusCode ?? 0) >= 400) {
            _failed(space, view, '网页返回 HTTP ${response.statusCode}，请重试。');
          }
        },
        shouldOverrideUrlLoading: (c, action) async {
          final url = action.request.url;
          if (url == null ||
              !['http', 'https', 'about', 'blob', 'data']
                  .contains(url.scheme) ||
              url.userInfo.isNotEmpty) {
            return NavigationActionPolicy.CANCEL;
          }
          return NavigationActionPolicy.ALLOW;
        },
        // Keep user-requested popups in the exact same isolated environment.
        onCreateWindow: (c, action) async {
          if (!_alive(space, view) || space.views.length >= 4) return false;
          final url = action.request.url;
          if (url != null &&
              (!['http', 'https', 'about'].contains(url.scheme) ||
                  url.userInfo.isNotEmpty)) return false;
          final popup = _View(++_serial, popupId: action.windowId);
          space.views.add(popup);
          _watchCreation(space, popup);
          _publish();
          return true;
        },
        onCloseWindow: (_) {
          if (_alive(space, view) && view.popupId != null) {
            view.creationTimer?.cancel();
            space.views.remove(view);
            _publish();
          }
        },
        onPermissionRequest: (c, request) async => PermissionResponse(
            resources: request.resources,
            action: PermissionResponseAction.DENY),
      );

  Widget _buildSurface() {
    final records = [
      for (final space in _spaces.values)
        for (final view in space.views) (space, view)
    ];
    final selected = records.indexWhere(
        (r) => identical(r.$1, _current) && identical(r.$2, _current?.top));
    return Stack(fit: StackFit.expand, children: [
      if (records.isNotEmpty)
        IndexedStack(
          sizing: StackFit.expand,
          index: selected < 0 ? null : selected,
          children: [
            for (final r in records)
              KeyedSubtree(
                  key: ValueKey('surface-${r.$1.id}-${r.$2.serial}'),
                  child: _widget(r.$1, r.$2))
          ],
        ),
      if (selected >= 0 &&
          _current?.top?.controller == null &&
          state.error.isNotEmpty)
        ColoredBox(
            color: bg,
            child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(state.error),
              TextButton(
                  onPressed: () => action('reload'), child: const Text('重试')),
            ]))),
      if (selected < 0)
        ColoredBox(
            color: bg,
            child: Center(
                child: state.error.isEmpty
                    ? const CircularProgressIndicator(strokeWidth: 2)
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(state.error, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          TextButton(
                              onPressed: () => action('reload'),
                              child: const Text('重试')),
                        ])))),
    ]);
  }

  @override
  Future<void> action(String method, [Object? args]) async {
    if (_disposed) return;
    switch (method) {
      case 'configure':
        _ids = validateWindowsCatalog(_ids, List<String>.from(args as List));
        _publish();
        return;
      case 'selectStore':
        if (args is! String || !_ids.contains(args))
          throw const FormatException('Unknown workspace');
        _selected = args;
        final space = _spaces.putIfAbsent(args, () => _Space(args));
        _publish();
        await _open(space);
        return;
    }
    final space = _current;
    if (space == null) return;
    if (method == 'reload' && space.environment == null) {
      await _open(space);
      return;
    }
    final view = space.top, c = view?.controller;
    if (method == 'closePopup') {
      if (view != null && view.popupId != null) {
        view.creationTimer?.cancel();
        space.views.remove(view);
        _publish();
      }
      return;
    }
    if (view == null) return;
    if (c == null) {
      if (method == 'reload' && view.error.isNotEmpty && view.popupId == null) {
        view.creationTimer?.cancel();
        space.views.remove(view);
        final replacement = _View(++_serial);
        space.views.insert(0, replacement);
        _watchCreation(space, replacement);
        _publish();
      }
      return;
    }
    switch (method) {
      case 'navigate':
      case 'home':
        final url = method == 'home'
            ? parseBrowserAddress(initialUrl)
            : parseBrowserAddress(args as String);
        if (url == null) {
          _failed(space, view, '请输入有效的 HTTP 或 HTTPS 地址。');
          return;
        }
        await c.loadUrl(urlRequest: URLRequest(url: WebUri(url.toString())));
        return;
      case 'reload':
        if (view.url.isEmpty) {
          await c.loadUrl(urlRequest: URLRequest(url: WebUri(initialUrl)));
        } else {
          await c.reload();
        }
        return;
      case 'back':
        if (await c.canGoBack()) {
          await c.goBack();
        } else if (view.popupId != null) {
          view.creationTimer?.cancel();
          space.views.remove(view);
          _publish();
        }
        return;
      case 'forward':
        if (await c.canGoForward()) await c.goForward();
        return;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final space in _spaces.values) {
      for (final view in space.views) {
        view.creationTimer?.cancel();
      }
    }
    // Release environments only after their mounted Flutter views have been disposed.
    final environments = List.of(_environments);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final errors = <Object>[];
      for (final env in environments) {
        try {
          await env.dispose();
        } catch (error) {
          errors.add(error);
          debugPrint(
              'WebView2 environment cleanup failed: ${error.runtimeType}');
        }
      }
      _cleanupDone.complete(errors);
    });
    super.dispose();
  }
}

class _Surface extends StatefulWidget {
  final WindowsCatalogBrowser browser;
  final VoidCallback ready;
  const _Surface({required this.browser, required this.ready});
  @override
  State<_Surface> createState() => _SurfaceState();
}

class _SurfaceState extends State<_Surface> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.ready();
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.browser,
      builder: (context, _) => widget.browser._buildSurface());
}
