import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_deck/browser_app.dart';
import 'package:muse_deck/workspace.dart';

class FakeDeck implements DeckService {
  final slots = List.generate(5, (i) => Slot.initial(i + 1));
  final launches = <int>[];
  @override
  Future<List<Slot>> load() async => List.of(slots);
  @override
  Future<List<Slot>> save(Slot s) async {
    slots[s.id - 1] = s;
    return List.of(slots);
  }

  @override
  Future<void> launch(int id, {required bool appWindow}) async {
    expect(appWindow, isFalse);
    launches.add(id);
  }
}

class FakeBrowser extends BrowserBridge {
  BrowserState _state = const BrowserState();
  final calls = <String>[];
  final started = List.filled(5, false);
  int surfaceCreates = 0;
  @override
  BrowserState get state => _state;
  @override
  Widget surface(VoidCallback ready) {
    surfaceCreates++;
    WidgetsBinding.instance.addPostFrameCallback((_) => ready());
    return const ColoredBox(
        key: ValueKey('embedded-fixture'),
        color: Color(0xfff4f4f5),
        child: Center(
            child: Text('测试网页区域', style: TextStyle(color: Colors.black))));
  }

  @override
  Future<void> action(String method, [Object? arg]) async {
    calls.add('$method:$arg');
    var i = _state.index;
    var url = _state.url;
    if (method == 'select') {
      i = arg as int;
      started[i] = true;
      url = 'https://muse.ai/';
    }
    if (method == 'navigate') url = arg as String;
    _state = BrowserState(index: i, url: url, started: List.of(started));
    notifyListeners();
  }
}

void main() {
  testWidgets(
      'All five tabs in one persistent viewport; no implicit Chrome launch',
      (t) async {
    await t.binding.setSurfaceSize(const Size(1250, 760));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final deck = FakeDeck(), bridge = FakeBrowser();
    await t.pumpWidget(BrowserDeck(service: deck, bridge: bridge));
    await t.pumpAndSettle();
    expect(bridge.calls, ['select:0']);
    for (var i = 1; i <= 5; i++) {
      await t.tap(find.byKey(ValueKey('tab-$i')));
      await t.pumpAndSettle();
    }
    expect(bridge.started, [true, true, true, true, true]);
    expect(bridge.surfaceCreates, 1);
    expect(deck.launches, isEmpty);
    await t.tap(find.byKey(const ValueKey('tab-2')));
    await t.pumpAndSettle();
    expect(bridge.calls.last, 'select:1');
    expect(bridge.calls.where((c) => c.startsWith('reload')), isEmpty);
    await t.tap(find.byKey(const ValueKey('chrome-fallback')));
    await t.pumpAndSettle();
    expect(deck.launches, [2]);
    expect(t.takeException(), isNull);
  });
  testWidgets(
      'Editor persists slot metadata and navigation does not destroy the surface',
      (t) async {
    await t.binding.setSurfaceSize(const Size(1100, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final deck = FakeDeck(), bridge = FakeBrowser();
    await t.pumpWidget(BrowserDeck(service: deck, bridge: bridge));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tab-3')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('edit')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('name')), '研究窗口');
    await t.enterText(find.byKey(const ValueKey('note')), '测试手记');
    await t.ensureVisible(find.byKey(const ValueKey('save')));
    await t.tap(find.byKey(const ValueKey('save')));
    await t.pumpAndSettle();
    expect(deck.slots[2].name, '研究窗口');
    expect(deck.slots[2].note, '测试手记');
    await t.enterText(
        find.byKey(const ValueKey('address')), 'https://muse.ai/');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(bridge.calls.last, 'navigate:https://muse.ai/');
    expect(bridge.surfaceCreates, 1);
    expect(t.takeException(), isNull);
  });
}
