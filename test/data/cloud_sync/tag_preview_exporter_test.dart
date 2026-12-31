import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/utils/isolate_pool.dart';
import 'package:nai_launcher/data/cloud_sync/best_effort_json_file.dart';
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
  TagPreviewExporter open([
    TagLibraryIOService? files,
    String decoder = TagLibraryThumbnailCompressor.decoder,
  ]) => TagPreviewExporter(
    files ?? TagLibraryIOService(),
    compressor,
    CompressedPreviewCache(root, VerifiedBlobStore(root), decoder: decoder),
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
    )).previews.entries)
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

  test('an original deleted while others are compressed is left out', () async {
    final paths = [
      for (var index = 0; index < 12; index++)
        await original('$index', 'original $index'),
    ];
    // As the app does once an entry has got another image.
    compressor.onCompressed = (count) {
      if (count == 1) File(paths.last).deleteSync();
    };

    final exported = await export(open(), paths);

    expect(exported.keys, unorderedEquals(paths.take(11)));
  });

  group('a damaged original', () {
    late String path;
    late String intact;

    setUp(() async {
      path = await original('a', 'broken');
      intact = await original('b', 'second');
    });

    Future<Set<String>> damaged([
      String decoder = TagLibraryThumbnailCompressor.decoder,
    ]) async => {
      ...(await open(null, decoder).export({path, intact})).damaged.keys,
    };

    test('is not decoded again, even after a restart', () async {
      expect(await damaged(), {path});
      expect(await damaged(), {path});

      expect(compressor.compressed, unorderedEquals(['broken', 'second']));
      expect(await open().isKnownDamaged(path), isTrue);
      expect(await open().isKnownDamaged(intact), isFalse);
    });

    test('is tried again once it was replaced', () async {
      await damaged();
      await original('a', 'repaired');

      expect(await open().isKnownDamaged(path), isFalse);
      expect(await damaged(), isEmpty);
    });

    test('is tried again with another decoder, but nothing else is', () async {
      await damaged('image 1');
      compressor.compressed.clear();

      expect(await damaged('image 2'), {path});
      expect(await damaged('image 2'), {path});

      expect(compressor.compressed, ['broken']);
    });

    test('is tried again if there was not enough memory', () async {
      compressor.ranOutOfMemory = true;
      final exporter = open();
      expect((await exporter.export({path})).damaged.keys, {path});
      expect(await exporter.isKnownDamaged(path), isTrue);
      expect(await open().isKnownDamaged(path), isFalse);
      await original('a', 'replaced');
      expect(await exporter.isKnownDamaged(path), isFalse);
      await original('a', 'broken');
      compressor.ranOutOfMemory = false;

      expect(await damaged(), {path});

      expect(
        compressor.compressed.where((content) => content == 'broken'),
        hasLength(2),
      );
    });
  });

  for (final (version, hasDecoder) in [(1, false), (3, true)]) {
    test('a list of version $version is only made again', () async {
      final path = await original('a', 'first');
      await export(open(), [path]);
      final file = File('${root.path}/compressed-previews.json');
      final content = (jsonDecode(file.readAsStringSync()) as Map)['content'];
      (content as Map)['version'] = version;
      if (!hasDecoder) content.remove('decoder');
      await BestEffortJsonFile(file, 'list').write(content);

      expect(await export(open(), [path]), {path: 'small first'});
      expect(await export(open(), [path]), {path: 'small first'});

      expect(compressor.compressed, ['first', 'first']);
    });
  }

  test('an original that cannot be opened is no damaged one', () async {
    final files = _Files({'a': (content: 'first', stamp: 'old')})
      ..beforeRead = (path) =>
          throw FileSystemException('Used by another process', path);

    await expectLater(
      open(files).export({'a'}),
      throwsA(isA<FileSystemException>()),
    );
  });

  for (final whileReading in [false, true]) {
    final moment = whileReading ? 'while it is read' : 'before its turn';
    test('an original replaced $moment is not taken for the old one', () async {
      final files = _Files({
        for (var index = 0; index < 12; index++)
          '$index': (content: 'original $index', stamp: 'old'),
      });
      void replace() => files.files['11'] = (content: 'new', stamp: 'new');
      if (whileReading) {
        files.beforeRead = (path) {
          if (path == '11') replace();
        };
      } else {
        compressor.onCompressed = (count) {
          if (count == 1) replace();
        };
      }

      final exported = await export(open(files), files.files.keys);
      expect(exported['11'], 'small new');

      files
        ..beforeRead = null
        ..files['11'] = (content: 'original 11', stamp: 'old');
      expect(await export(open(files), ['11']), {'11': 'small original 11'});
    });
  }

  test('results are saved while the others are still made', () async {
    final paths = [
      for (var index = 0; index < 40; index++)
        await original('$index', 'original $index'),
    ];
    final stuck = Completer<void>();
    final reached = Completer<void>();
    var waiting = 0;
    compressor.onCompressed = (count) async {
      if (count <= 20) return;
      // Once nothing else is running, the first results have been saved.
      if (++waiting == ComputeGate().maxConcurrentTasks) reached.complete();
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

/// Originals that can change at any moment.
class _Files extends TagLibraryIOService {
  _Files(this.files);

  final Map<String, ({String content, String stamp})> files;
  void Function(String path)? beforeRead;

  @override
  Future<String?> thumbnailStamp(String? filePath) async =>
      files[filePath]?.stamp;

  @override
  Future<Uint8List?> readThumbnail(String filePath) async {
    beforeRead?.call(filePath);
    return utf8.encode(files[filePath]!.content);
  }
}

class _CountingCompressor extends TagLibraryThumbnailCompressor {
  final List<String> compressed = [];
  FutureOr<void> Function(int count)? onCompressed;
  bool ranOutOfMemory = false;
  int mostAtOnce = 0;
  int _running = 0;

  @override
  Future<CompressedTagThumbnail> compress(Uint8List original) async {
    _running++;
    if (_running > mostAtOnce) mostAtOnce = _running;
    final content = utf8.decode(original);
    compressed.add(content);
    await onCompressed?.call(compressed.length);
    _running--;
    if (content == 'broken') {
      throw UndecodableThumbnailException(ranOutOfMemory: ranOutOfMemory);
    }
    return CompressedTagThumbnail(utf8.encode('small $content'));
  }
}
