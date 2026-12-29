import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_deck/main.dart';
import 'package:muse_deck/workspace.dart';

void main() {
  late Directory temp;
  late List<(String, List<String>)> calls;
  late DiskDeck service;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('muse-deck-tests-');
    calls = [];
    service = DiskDeck(
      temp,
      locate: () async =>
          '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      spawn: (p, a) async {
        calls.add((p, a));
      },
    );
  });
  tearDown(() async {
    await temp.delete(recursive: true);
  });
  test('Five stable slots, no launch on load', () async {
    expect((await service.load()).map((s) => s.id), [1, 2, 3, 4, 5]);
    expect(calls, isEmpty);
  });
  test('Edit and restart preserves task, not browser data', () async {
    final s = (await service.load())[2];
    await service.save(
      s.edited(name: '读书', purpose: '资料', note: '第二章', state: TaskState.active),
    );
    final ret = await service.load();
    expect(ret[2].name, '读书');
    expect(ret[2].note, '第二章');
    expect(ret[2].state, TaskState.active);
    expect(ret[4].name, defaultTitles[4]);
  });
  test('Corrupt or unknown schema must not be overwritten', () async {
    final f = File('${temp.path}/workspaces.json');
    for (final value in [
      'broken-json',
      '{"version":2,"slots":[]}',
      '{"version":1,"slots":[0,1,2,3,4]}',
    ]) {
      await f.writeAsString(value);
      await expectLater(service.save(Slot.initial(2)), throwsFormatException);
      expect(await f.readAsString(), value);
    }
  });
  test('Changing labels never changes launch paths or commands', () async {
    await service.save(
      const Slot(1, '../; open x', 'test', r'$(echo test)', TaskState.ready),
    );
    await service.launch(1, appWindow: true);
    await service.launch(2, appWindow: true);
    await service.launch(1, appWindow: false);
    expect(calls.length, 3);
    expect(calls[0].$2.first, calls[2].$2.first);
    expect(calls[1].$2.first, isNot(calls[0].$2.first));
    expect(calls[0].$2, [
      '--user-data-dir=${temp.path}/ChromeWorkspaces/workspace-01',
      '--no-first-run',
      '--no-default-browser-check',
      '--app=https://muse.ai/',
    ]);
    expect(calls[2].$2.last, 'https://muse.ai/');
    expect(calls[2].$2, contains('--new-window'));
  });
  test('Invalid slot fails without opening Chrome', () async {
    await expectLater(service.launch(0, appWindow: false), throwsArgumentError);
    expect(calls, isEmpty);
  });
  test('Chrome missing is explained without creating a profile', () async {
    final absent = DiskDeck(
      temp,
      locate: () async => null,
      spawn: (p, a) async => fail('unexpected'),
    );
    await expectLater(
      absent.launch(1, appWindow: true),
      throwsA(isA<LaunchIssue>()),
    );
    expect(await Directory('${temp.path}/ChromeWorkspaces').exists(), false);
  });
  test('Expired browser binary reports error', () async {
    final bad = DiskDeck(
      temp,
      locate: () async => '/not-here',
      spawn: (p, a) async => throw ProcessException(p, a),
    );
    await expectLater(
      bad.launch(1, appWindow: true),
      throwsA(isA<LaunchIssue>()),
    );
  });
  testWidgets(
    'Desktop start → select → edit → launch exactly the chosen workspace',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1080, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final fake = MemoryDeck();
      await t.pumpWidget(DeckApp(service: fake));
      await t.pumpAndSettle();
      expect(fake.opens, isEmpty);
      await t.tap(find.byKey(const ValueKey('slot-3')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('edit')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('name')), '  研究空间  ');
      await t.enterText(find.byKey(const ValueKey('note')), '明天继续');
      await t.tap(find.byKey(const ValueKey('save')));
      await t.pumpAndSettle();
      expect(fake.slots[2].name, '研究空间');
      expect(find.text('明天继续'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('launch')));
      await t.pumpAndSettle();
      expect(fake.opens, [(3, true)]);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Five tiles visible and quick open launches just one', (t) async {
    await t.binding.setSurfaceSize(const Size(1160, 740));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final fake = MemoryDeck();
    await t.pumpWidget(DeckApp(service: fake));
    await t.pumpAndSettle();
    for (int i = 1; i <= 5; i++) {
      expect(find.byKey(ValueKey('slot-$i')), findsOneWidget);
      expect(find.byKey(ValueKey('quick-$i')).hitTestable(), findsOneWidget);
    }
    await t.tap(find.byKey(const ValueKey('quick-5')));
    await t.pumpAndSettle();
    expect(fake.opens, [(5, true)]);
    expect(t.takeException(), isNull);
  });
  testWidgets('Manual state and long labels fit multiple window sizes',
      (t) async {
    final fake = MemoryDeck();
    fake.slots[0] = fake.slots[0].edited(
        name: '超长标题用于界面布局测试不得挤出卡片超长超长超长',
        purpose: '用途文字用于界面测试用途文字用于界面测试用途文字用于界面测试用途文字用于界面测试',
        note: '手记',
        state: TaskState.active);
    addTearDown(() => t.binding.setSurfaceSize(null));
    for (final size in [
      const Size(550, 480),
      const Size(780, 620),
      const Size(930, 640),
      const Size(1600, 900)
    ]) {
      await t.binding.setSurfaceSize(size);
      await t.pumpWidget(DeckApp(service: fake));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'Window $size');
      expect(fake.opens, isEmpty);
      expect(find.text('进行中'), findsAtLeast(1));
    }
  });
  testWidgets('Narrow window, full-browser option and guidance', (t) async {
    await t.binding.setSurfaceSize(const Size(580, 620));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final fake = MemoryDeck();
    await t.pumpWidget(DeckApp(service: fake));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('其他打开方式'));
    await t.pumpAndSettle();
    await t.tap(find.text('用完整 Chrome 窗口打开'));
    await t.pumpAndSettle();
    expect(fake.opens, [(1, false)]);
    await t.tap(find.byTooltip('使用指南'));
    await t.pumpAndSettle();
    expect(find.text('第一次使用'), findsOneWidget);
    await t.tap(find.text('知道了'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}

class MemoryDeck implements DeckService {
  List<Slot> slots = List.generate(5, (i) => Slot.initial(i + 1));
  List<(int, bool)> opens = [];
  @override
  Future<List<Slot>> load() async => List.of(slots);
  @override
  Future<List<Slot>> save(Slot s) async {
    slots[s.id - 1] = s;
    return List.of(slots);
  }

  @override
  Future<void> launch(int id, {required bool appWindow}) async {
    opens.add((id, appWindow));
  }
}
