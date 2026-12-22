import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/utils/image_share_sanitizer.dart';
import 'package:nai_launcher/core/utils/zip_utils.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';

import '../../helpers/damaged_zip.dart';
import '../../helpers/shared_compute_gate.dart';

void main() {
  late Directory tempDirectory;
  late File sourceFile;
  late Uint8List sourceBytes;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('zip_utils_test_');
    final baseImage = Uint8List.fromList(
      img.encodePng(img.Image(width: 4, height: 4, numChannels: 4)),
    );
    sourceBytes = UnifiedMetadataParser.embedTextChunkOnly(
      baseImage,
      'Comment',
      '{"prompt":"private prompt"}',
    );
    sourceFile = File('${tempDirectory.path}/source.png');
    await sourceFile.writeAsBytes(sourceBytes);
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('createZipFromImages preserves original bytes by default', () async {
    final output = File('${tempDirectory.path}/original.zip');

    final success = await ZipUtils.createZipFromImages([
      sourceFile.path,
    ], output.path);

    expect(success, isTrue);
    expect(
      _firstArchiveFileBytes(output),
      completion(orderedEquals(sourceBytes)),
    );
  });

  test('metadata stripping only sanitizes the archived copy', () async {
    final output = File('${tempDirectory.path}/sanitized.zip');
    final expected = await ImageShareSanitizer.sanitizeForShare(
      sourceBytes,
      fileName: 'source.png',
    );

    final success = await ZipUtils.createZipFromImages(
      [sourceFile.path],
      output.path,
      stripMetadata: true,
    );

    expect(success, isTrue);
    expect(
      _firstArchiveFileBytes(output),
      completion(orderedEquals(expected.bytes)),
    );
    expect(await sourceFile.readAsBytes(), orderedEquals(sourceBytes));
  });

  test('assigns deterministic unique names to duplicate basenames', () async {
    final firstDirectory = Directory('${tempDirectory.path}/first')
      ..createSync();
    final secondDirectory = Directory('${tempDirectory.path}/second')
      ..createSync();
    final first = File('${firstDirectory.path}/same.png')
      ..writeAsBytesSync(sourceBytes);
    final second = File('${secondDirectory.path}/SAME.PNG')
      ..writeAsBytesSync(sourceBytes);
    final output = File('${tempDirectory.path}/duplicates.zip');

    final result = await ZipUtils.createZipFromImagesDetailed([
      first.path,
      second.path,
    ], output.path);

    expect(result.succeeded, isTrue);
    expect(result.exportedCount, 2);
    expect(await _archiveNames(output), ['same.png', 'SAME (2).PNG']);
  });

  test(
    'reports missing files as partial success with monotonic progress',
    () async {
      final output = File('${tempDirectory.path}/partial.zip');
      final progress = <ZipCreationProgress>[];

      final result = await ZipUtils.createZipFromImagesDetailed(
        [sourceFile.path, '${tempDirectory.path}/missing.png'],
        output.path,
        onProgress: progress.add,
      );

      expect(result.succeeded, isTrue);
      expect(result.isPartial, isTrue);
      expect(result.exportedCount, 1);
      expect(result.failures.single.path, endsWith('missing.png'));
      expect(progress.map((item) => item.current), [1, 2]);
      expect(progress.every((item) => item.total == 2), isTrue);
    },
  );

  test('failed strict export preserves an existing destination', () async {
    final output = File('${tempDirectory.path}/existing.zip');
    final originalOutput = Uint8List.fromList([1, 2, 3, 4]);
    await output.writeAsBytes(originalOutput);
    final invalidImage = File('${tempDirectory.path}/invalid.png');
    await invalidImage.writeAsBytes([1, 2, 3, 4]);

    final result = await ZipUtils.createZipFromImagesDetailed(
      [invalidImage.path],
      output.path,
      stripMetadata: true,
    );

    expect(result.succeeded, isFalse);
    expect(result.exportedCount, 0);
    expect(await output.readAsBytes(), orderedEquals(originalOutput));
    expect(
      tempDirectory.listSync().whereType<File>().where(
        (file) => file.path.endsWith('.part'),
      ),
      isEmpty,
    );
  });

  group('extractAllImagesAsync', () {
    test('matches the sync extraction behind the shared gate', () async {
      final archive = Archive()
        ..addFile(ArchiveFile('image_1.png', 3, [1, 2, 3]))
        ..addFile(ArchiveFile('notes.txt', 2, [9, 9]))
        ..addFile(ArchiveFile('image_0.JPG', 4, [4, 5, 6, 7]))
        ..addFile(ArchiveFile('image_2.jpeg', 2, [8, 8]));
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));

      final images = await expectQueuedBehindSharedComputeGate(
        () => ZipUtils.extractAllImagesAsync(zipBytes),
      );

      final expected = ZipUtils.extractAllImages(zipBytes);
      expect(images, hasLength(3));
      for (var index = 0; index < expected.length; index++) {
        expect(images[index], orderedEquals(expected[index]));
      }
      expect(images.first, orderedEquals([1, 2, 3]));
    });

    test('returns an empty list for bytes that are not a zip', () async {
      expect(
        await ZipUtils.extractAllImagesAsync(Uint8List.fromList([0x50, 1, 2])),
        isEmpty,
      );
    });

    test('rejects the whole archive when one image is damaged', () async {
      final archive = Archive()
        ..addFile(ArchiveFile.noCompress('image_0.png', 3, [1, 2, 3]))
        ..addFile(ArchiveFile.noCompress('image_1.png', 3, [4, 5, 6]));
      final intact = Uint8List.fromList(ZipEncoder().encode(archive));
      expect(ZipUtils.extractAllImages(intact), hasLength(2));

      final damaged = {
        'local header': zipWithBrokenLocalHeader(intact, 'image_1.png'),
        'content': zipWithFlippedContent(intact, 'image_1.png'),
        'truncated': intact.sublist(0, intact.length - 30),
      };
      for (final MapEntry(key: name, value: bytes) in damaged.entries) {
        expect(
          () => ZipUtils.extractAllImages(bytes),
          throwsFormatException,
          reason: name,
        );
        await expectLater(
          ZipUtils.extractAllImagesAsync(bytes),
          throwsFormatException,
          reason: name,
        );
      }
    });

    test('rejects zero-byte images', () {
      final archive = Archive()
        ..addFile(ArchiveFile('image_0.png', 3, [1, 2, 3]))
        ..addFile(ArchiveFile('image_1.png', 0, []));

      expect(
        () => ZipUtils.extractAllImages(
          Uint8List.fromList(ZipEncoder().encode(archive)),
        ),
        throwsFormatException,
      );
    });
  });

  group('archive 4.x interoperability (archive#421)', () {
    test(
      'ZipEncoder writes consistent general-purpose bit 3 in local and central headers',
      () {
        final payloadA = Uint8List.fromList(List.generate(512, (i) => i & 0xff));
        final payloadB = Uint8List.fromList('hello-archive-4'.codeUnits);

        for (final streamed in [false, true]) {
          final archive = Archive()
            ..addFile(ArchiveFile('dir/a.bin', payloadA.length, payloadA))
            ..addFile(ArchiveFile('b.txt', payloadB.length, payloadB));
          final zipBytes = Uint8List.fromList(
            ZipEncoder(streamed: streamed).encode(archive),
          );

          final headers = _readZipFlagPairs(zipBytes);
          expect(headers, hasLength(2));
          for (final entry in headers) {
            const bit3 = 0x0008;
            expect(
              entry.localFlags & bit3,
              equals(entry.centralFlags & bit3),
              reason:
                  'streamed=$streamed entry=${entry.name} localFlags=${entry.localFlags} centralFlags=${entry.centralFlags}',
            );
            if (streamed) {
              expect(
                entry.centralFlags & bit3,
                equals(bit3),
                reason: 'streamed entry=${entry.name} should set bit 3',
              );
            }
          }
        }
      },
    );

    test(
      'ZipEncoder output extracts cleanly via Windows Expand-Archive and ZipFile',
      () async {
        if (!Platform.isWindows) return;

        final payloadA = Uint8List.fromList(List.generate(512, (i) => i & 0xff));
        final payloadB = Uint8List.fromList('windows-interop-check'.codeUnits);

        for (final (label, streamed) in [
          ('buffered', false),
          ('streamed', true),
        ]) {
          final archive = Archive()
            ..addFile(ArchiveFile('nested/a.bin', payloadA.length, payloadA))
            ..addFile(ArchiveFile('b.txt', payloadB.length, payloadB));
          final zipBytes = Uint8List.fromList(
            ZipEncoder(streamed: streamed).encode(archive),
          );
          final zipFile = File('${tempDirectory.path}/interop_$label.zip');
          await zipFile.writeAsBytes(zipBytes);

          final expandDest = Directory(
            '${tempDirectory.path}/expand_$label',
          );
          final expandResult = await Process.run('pwsh', [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            'Expand-Archive -LiteralPath "${zipFile.path}" -DestinationPath "${expandDest.path}" -Force',
          ]);
          expect(
            expandResult.exitCode,
            0,
            reason:
                'Expand-Archive ($label) failed: ${expandResult.stdout} ${expandResult.stderr}',
          );
          expect(
            await File('${expandDest.path}/nested/a.bin').readAsBytes(),
            orderedEquals(payloadA),
          );
          expect(
            await File('${expandDest.path}/b.txt').readAsBytes(),
            orderedEquals(payloadB),
          );

          final dotnetDest = Directory(
            '${tempDirectory.path}/dotnet_$label',
          );
          final dotnetResult = await Process.run('pwsh', [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            'Add-Type -AssemblyName System.IO.Compression.FileSystem; '
                '[System.IO.Compression.ZipFile]::ExtractToDirectory("${zipFile.path}", "${dotnetDest.path}")',
          ]);
          expect(
            dotnetResult.exitCode,
            0,
            reason:
                'System.IO.Compression.ZipFile ($label) failed: ${dotnetResult.stdout} ${dotnetResult.stderr}',
          );
          expect(
            await File('${dotnetDest.path}/nested/a.bin').readAsBytes(),
            orderedEquals(payloadA),
          );
          expect(
            await File('${dotnetDest.path}/b.txt').readAsBytes(),
            orderedEquals(payloadB),
          );
        }
      },
    );
  });
}

List<({String name, int localFlags, int centralFlags})> _readZipFlagPairs(
  Uint8List zipBytes,
) {
  final data = ByteData.sublistView(zipBytes);
  var eocdOffset = zipBytes.length - 22;
  while (eocdOffset >= 0 &&
      data.getUint32(eocdOffset, Endian.little) != 0x06054b50) {
    eocdOffset--;
  }
  expect(eocdOffset, greaterThanOrEqualTo(0));

  final entryCount = data.getUint16(eocdOffset + 10, Endian.little);
  var cursor = data.getUint32(eocdOffset + 16, Endian.little);
  final result = <({String name, int localFlags, int centralFlags})>[];

  for (var i = 0; i < entryCount; i++) {
    expect(data.getUint32(cursor, Endian.little), equals(0x02014b50));
    final centralFlags = data.getUint16(cursor + 8, Endian.little);
    final nameLen = data.getUint16(cursor + 28, Endian.little);
    final extraLen = data.getUint16(cursor + 30, Endian.little);
    final commentLen = data.getUint16(cursor + 32, Endian.little);
    final localOffset = data.getUint32(cursor + 42, Endian.little);
    final name = String.fromCharCodes(
      zipBytes.sublist(cursor + 46, cursor + 46 + nameLen),
    );

    expect(data.getUint32(localOffset, Endian.little), equals(0x04034b50));
    final localFlags = data.getUint16(localOffset + 6, Endian.little);

    result.add((
      name: name,
      localFlags: localFlags,
      centralFlags: centralFlags,
    ));
    cursor += 46 + nameLen + extraLen + commentLen;
  }

  return result;
}

Future<List<String>> _archiveNames(File zipFile) async {
  final archive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
  return archive.files.map((file) => file.name).toList(growable: false);
}

Future<Uint8List> _firstArchiveFileBytes(File zipFile) async {
  final archive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
  final file = archive.files.single;
  return Uint8List.fromList(file.content as List<int>);
}
