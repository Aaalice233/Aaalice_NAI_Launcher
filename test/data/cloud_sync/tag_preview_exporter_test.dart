import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/data/cloud_sync/compressed_preview_cache.dart';
import 'package:nai_launcher/data/cloud_sync/tag_library_thumbnail_compressor.dart';
import 'package:nai_launcher/data/cloud_sync/tag_preview_exporter.dart';
import 'package:nai_launcher/data/cloud_sync/verified_blob_store.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';

void main() {
  late Directory root;
  late _CountingCompressor compressor;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tag-previews-');
    compressor = _CountingCompressor();
  });
  tearDown(() => root.delete(recursive: true));

  /// Knows nothing but what earlier exports left on disk.
  TagPreviewExporter open() => TagPreviewExporter(
    TagLibraryIOService(),
    compressor,
    CompressedPreviewCache(root, VerifiedBlobStore(root)),
  );

  Future<String> original(String name, String content) async {
    final file = File('${root.path}/originals/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
    return file.path;
  }

  Future<Map<String, String>> export(
    TagPreviewExporter exporter,
    Iterable<String> paths,
  ) async => {
    for (final MapEntry(key: path, value: preview) in (await exporter.export(
      paths.toSet(),
    )).entries)
      path: utf8.decode(await preview.readBytes()),
  };

  test(
    'unchanged originals are compressed once, even after a restart',
    () async {
      final a = await original('a', 'first');
      final b = await original('b', 'second');
      final missing = '${root.path}/originals/missing.png';
      final expected = {a: 'small first', b: 'small second'};

      final exporter = open();
      expect(await export(exporter, [a, b, missing, '']), expected);
      expect(compressor.compressed, unorderedEquals(['first', 'second']));

      expect(await export(exporter, [a, b]), expected);
      expect(await export(open(), [b, a]), expected);
      expect(compressor.compressed, hasLength(2));
    },
  );

  test('a replaced original is compressed again', () async {
    final path = await original('a', 'first');
    await export(open(), [path]);
    await original('a', 'another');

    expect(await export(open(), [path]), {path: 'small another'});
    expect(compressor.compressed, ['first', 'another']);
  });

  test('lost results are only compressed again', () async {
    final path = await original('a', 'first');
    final list = File('${root.path}/compressed-previews.json');
    final blobs = Directory('${root.path}/blobs');
    for (final damage in <Future<Object?> Function()>[
      () => list.writeAsString('{broken'),
      () => list.delete(),
      () => blobs.delete(recursive: true),
    ]) {
      await export(open(), [path]);
      compressor.compressed.clear();
      await damage();

      expect(await export(open(), [path]), {path: 'small first'});
      expect(compressor.compressed, ['first']);
    }
  });

  test('originals that are gone are forgotten', () async {
    final kept = await original('kept', 'kept');
    final removed = await original('removed', 'removed');
    await export(open(), [kept, removed]);
    await export(open(), [kept]);

    await export(open(), [kept, removed]);

    expect(compressor.compressed, ['kept', 'removed', 'removed']);
  });

  test('a cancelled export stops soon and is continued later', () async {
    final paths = [
      for (var index = 0; index < 12; index++)
        await original('$index', 'original $index'),
    ];
    final token = OperationToken();
    compressor.onCompressed = (count) {
      if (count == 4) token.cancel();
    };

    await expectLater(
      token.runInScope(() => open().export(paths.toSet())),
      throwsA(isA<OperationCancelledException>()),
    );
    final done = compressor.compressed.length;
    expect(done, inInclusiveRange(4, 6));

    expect(await export(open(), paths), hasLength(paths.length));
    expect(compressor.compressed, hasLength(paths.length));
    expect(compressor.mostAtOnce, inInclusiveRange(1, 3));
  });

  test('results are saved while the others are still made', () async {
    final paths = [
      for (var index = 0; index < 40; index++)
        await original('$index', 'original $index'),
    ];
    final stuck = Completer<void>();
    final reached = Completer<void>();
    compressor.onCompressed = (count) async {
      if (count <= 20) return;
      if (!reached.isCompleted) reached.complete();
      await stuck.future;
    };
    // As if the app had been killed there.
    final killed = open().export(paths.toSet());
    await reached.future;

    compressor = _CountingCompressor();
    expect(await export(open(), paths), hasLength(paths.length));

    expect(compressor.compressed.length, lessThanOrEqualTo(40 - 16));
    stuck.complete();
    await killed;
  });
}

class _CountingCompressor extends TagLibraryThumbnailCompressor {
  final List<String> compressed = [];
  FutureOr<void> Function(int count)? onCompressed;
  int mostAtOnce = 0;
  int _running = 0;

  @override
  Future<CompressedTagThumbnail> compress(Stream<List<int>> source) async {
    _running++;
    if (_running > mostAtOnce) mostAtOnce = _running;
    final content = await source.map(utf8.decode).join();
    compressed.add(content);
    await onCompressed?.call(compressed.length);
    _running--;
    return CompressedTagThumbnail(utf8.encode('small $content'));
  }
}
