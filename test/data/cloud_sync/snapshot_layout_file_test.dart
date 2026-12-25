import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_layout.dart';
import 'package:nai_launcher/data/cloud_sync/snapshot_layout_file.dart';

void main() {
  late Directory root;
  late File file;
  late SnapshotLayoutFile store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('snapshot-layout-');
    file = File('${root.path}/provider/snapshot-layout.json');
    store = SnapshotLayoutFile(file);
  });
  tearDown(() => root.delete(recursive: true));

  const layout = SnapshotLayout(
    packs: {
      'pack-1': ['b', 'a'],
      'pack-2': ['c', 'd'],
    },
    singles: {'e'},
    pageStarts: {'record-1'},
  );

  test('the last written layout is read back', () async {
    expect(await store.read(), isNull);

    await store.write(const SnapshotLayout(singles: {'replaced'}));
    await store.write(layout);

    expect((await store.read())!.toJson(), layout.toJson());
  });

  for (final (description, damage) in <(String, String Function(String))>[
    ('that was cut off', (text) => text.substring(0, text.length ~/ 2)),
    ('with a changed id', (text) => text.replaceFirst('pack-1', 'pack-3')),
    ('of another shape', (_) => '{"packs":{}}'),
  ]) {
    test('a layout file $description counts as missing', () async {
      await store.write(layout);
      await file.writeAsString(damage(await file.readAsString()));

      expect(await store.read(), isNull);
      await store.write(layout);
      expect((await store.read())!.toJson(), layout.toJson());
    });
  }
}
