import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse_deck/workspace.dart';
import 'package:muse_deck/workspace_catalog.dart';

void main() {
  late Directory temp;
  late List<List<String>> launches;
  DynamicDiskDeck make() => DynamicDiskDeck(temp,
      locate: () async =>
          '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
      spawn: (p, args) async => launches.add(args));
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('muse-catalog-test');
    launches = [];
  });
  tearDown(() async => temp.delete(recursive: true));
  test('Migration preserves five original UUIDs, names, metadata and old JSON',
      () async {
    final old =
        DiskDeck(temp, locate: () async => null, spawn: (_, __) async {});
    final slot = (await old.load()).first;
    await old.save(slot.edited(
        name: '原工作区', purpose: '原用途', note: '原手记', state: TaskState.active));
    final legacy = File('${temp.path}/workspaces.json'),
        prior = await legacy.readAsString();
    final service = make();
    final initial = await service.load();
    expect(initial.map((e) => e.webId),
        List.generate(5, (i) => legacyWebId(i + 1)));
    expect(initial.first.slot.name, '原工作区');
    expect(initial.first.slot.note, '原手记');
    for (int i = 0; i < 11; i++) await service.add();
    final entries = await service.load();
    expect(entries.length, 16);
    expect(entries.map((e) => e.webId).toSet().length, 16);
    expect(entries.map((e) => e.id).toSet().length, 16);
    final desired = entries.reversed.map((e) => e.webId).toList();
    await service.reorder(desired);
    expect((await make().load()).map((e) => e.webId), desired);
    expect(await legacy.readAsString(), prior);
  });
  test(
      'Added item has stable UUID and Chrome profile despite renaming and reordering',
      () async {
    final service = make(), result = await service.add(), id = result.webId;
    final newEntry = result.entries.last;
    await service.save(
        id,
        newEntry.slot.edited(
            name: '第六个', purpose: '新用途', note: '笔记', state: TaskState.wait));
    await service.reorder([id, ...result.entries.take(5).map((e) => e.webId)]);
    final recovered = await make().load();
    expect(recovered.first.webId, id);
    expect(recovered.first.id, 6);
    expect(recovered.first.slot.name, '第六个');
    await make().launchChrome(id);
    expect(launches.single.first,
        '--user-data-dir=${temp.path}/ChromeWorkspaces/workspace-06');
    expect(launches.single.last, museUrl);
    expect(launches.single, contains('--new-window'));
  });
  test('Duplicate, removed and forged identifiers rejected without overwrite',
      () async {
    final service = make();
    final a = await service.add();
    final before = await service.manifest.readAsString();
    await expectLater(
        service.reorder(a.entries.take(5).map((e) => e.webId).toList()),
        throwsFormatException);
    expect(await service.manifest.readAsString(), before);
    final bad = jsonDecode(before) as Map;
    bad['workspaces'][0]['webId'] = freshWebId();
    final corrupted = jsonEncode(bad);
    await service.manifest.writeAsString(corrupted);
    await expectLater(service.load(), throwsFormatException);
    await expectLater(service.add(), throwsFormatException);
    expect(await service.manifest.readAsString(), corrupted);
  });
}
