import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/derivatives/derivative_render.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/save_naming/image_save_naming.dart';
import 'package:nai_launcher/core/save_naming/save_name_context.dart';
import 'package:nai_launcher/core/services/system_gallery_publisher.dart';
import 'package:nai_launcher/data/models/gallery/gallery_index_admission.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_saver.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory galleryRoot;
  late List<(String, String, Set<DerivativeKind>)> registrations;
  late List<(Uint8List, Uint8List)> usageCopies;
  late List<(String, String)> systemGalleryWrites;
  late List<List<String>> admissions;
  final sourceBytes = Uint8List.fromList([1, 2, 3]);
  final outputBytes = Uint8List.fromList([4, 5, 6, 7]);

  setUp(() async {
    galleryRoot = await Directory.systemTemp.createTemp(
      'derivative_copy_saver_root_',
    );
    registrations = [];
    usageCopies = [];
    systemGalleryWrites = [];
    admissions = [];
  });

  tearDown(() => galleryRoot.delete(recursive: true));

  DerivativeRenderedCopy copyOf(
    Uint8List bytes, {
    String fileName = 'out_watermarked.png',
    Set<DerivativeKind> kinds = const {DerivativeKind.watermark},
  }) => DerivativeRenderedCopy(
    bytes: bytes,
    fileName: fileName,
    kinds: kinds,
    width: 1,
    height: 1,
    metadataPreserved: false,
  );

  DerivativeCopySaver saver({
    String? Function()? rootPath,
    TargetPlatform platform = TargetPlatform.android,
    SystemGalleryFileWriter? writeSystemGalleryFile,
    DerivativeRegistration? registerDerivative,
    DerivativeFixedTagUsageCopier? copyFixedTagUsage,
    Future<GalleryIndexAdmission> Function(List<String> filePaths)?
    addGalleryImages,
    DerivativeGalleryWriter? writeToGallery,
  }) => DerivativeCopySaver(
    resolveGalleryRootPath: () async =>
        rootPath == null ? galleryRoot.path : rootPath(),
    resolveNaming: () => ImageSaveNaming.standard,
    resolveSystemGallery: () => SystemGalleryPublisher(
      syncEnabled: true,
      capabilities: PlatformCapabilities.forPlatform(platform),
      writeFile:
          writeSystemGalleryFile ??
          (sourcePath, fileName, _) async =>
              systemGalleryWrites.add((sourcePath, fileName)),
    ),
    registerDerivative:
        registerDerivative ??
        ({required outputPath, required sourcePath, required kinds}) async =>
            registrations.add((outputPath, sourcePath, kinds)),
    copyFixedTagUsage:
        copyFixedTagUsage ??
        ({required sourceBytes, required outputBytes}) async =>
            usageCopies.add((sourceBytes, outputBytes)),
    addGalleryImages:
        addGalleryImages ??
        (paths) async {
          admissions.add(paths);
          return GalleryIndexAdmission.added;
        },
    writeToGallery: writeToGallery,
  );

  DerivativeCopyFollowUp followUp(
    DerivativeCopySaver target, {
    String outputPath = 'out_watermarked.png',
    String? originalPath = 'source.png',
    Set<DerivativeKind> kinds = const {DerivativeKind.watermark},
  }) => target.followUp(
    outputPath: outputPath,
    copy: copyOf(outputBytes, kinds: kinds),
    sourceBytes: sourceBytes,
    originalPath: originalPath,
  );

  Future<void> settled(DerivativeCopyFollowUp steps) => Future.wait<Object?>([
    steps.registered,
    steps.fixedTagUsageCopied,
    steps.systemGallery,
    steps.galleryIndexed,
  ]);

  group('gallery root and write', () {
    test('missing or empty root means the gallery folder is not set', () async {
      expect(await saver(rootPath: () => null).resolveGalleryRoot(), isNull);
      expect(await saver(rootPath: () => '').resolveGalleryRoot(), isNull);
      expect(await saver().resolveGalleryRoot(), galleryRoot.path);
    });

    test('writes beside earlier copies without overwriting them', () async {
      final target = saver();
      final root = (await target.resolveGalleryRoot())!;

      final first = await target.write(
        rootPath: root,
        copy: copyOf(outputBytes, fileName: 'source_watermarked.png'),
      );
      final second = await target.write(
        rootPath: root,
        copy: copyOf(sourceBytes, fileName: 'source_watermarked.png'),
      );

      expect(p.isWithin(root, first), isTrue);
      expect(p.basename(first), 'source_watermarked.png');
      expect(p.basename(second), 'source_watermarked-2.png');
      expect(await File(first).readAsBytes(), outputBytes);
      expect(await File(second).readAsBytes(), sourceBytes);
    });

    test('protects the suffixes of every treatment on the copy', () async {
      final protectedSuffixes = <String>[];
      Future<String> spyWriter({
        required String rootPath,
        required Uint8List bytes,
        required ImageSaveNaming naming,
        required SaveNameContext context,
        String? preferredFileName,
      }) async {
        protectedSuffixes.add(context.fileNameSuffix);
        return p.join(rootPath, preferredFileName);
      }

      for (final kinds in [
        {DerivativeKind.watermark},
        {DerivativeKind.mosaic},
        DerivativeKind.values.toSet(),
      ]) {
        await saver(writeToGallery: spyWriter).write(
          rootPath: galleryRoot.path,
          copy: copyOf(outputBytes, fileName: 'copy.png', kinds: kinds),
        );
      }

      expect(protectedSuffixes, [
        '_watermarked',
        '_redacted',
        '_redacted_watermarked',
      ]);
    });
  });

  group('follow-up', () {
    test('admits only the new copy', () async {
      final steps = followUp(saver(), outputPath: 'a/out_watermarked.png');
      await settled(steps);

      expect(await steps.galleryIndexed, isTrue);
      expect(admissions, [
        ['a/out_watermarked.png'],
      ]);
      final (outputPath, sourcePath, kinds) = registrations.single;
      expect((outputPath, sourcePath), ('a/out_watermarked.png', 'source.png'));
      expect(kinds, {DerivativeKind.watermark});
      expect(usageCopies, [(sourceBytes, outputBytes)]);
      // 直接导出已写好的文件，不再另写一份
      expect(systemGalleryWrites, [
        ('a/out_watermarked.png', 'out_watermarked.png'),
      ]);
      expect(await steps.systemGallery, isA<SystemGalleryPublished>());
    });

    for (final admission in [
      GalleryIndexAdmission.alreadyIndexed,
      GalleryIndexAdmission.deferred,
    ]) {
      test('${admission.name} admission counts as indexed', () async {
        final steps = followUp(saver(addGalleryImages: (_) async => admission));

        expect(await steps.galleryIndexed, isTrue);
      });
    }

    test('failed admission marks indexing failed for this copy only', () async {
      final steps = followUp(
        saver(
          addGalleryImages: (paths) async {
            admissions.add(paths);
            return GalleryIndexAdmission.failed;
          },
        ),
        outputPath: 'a/out_watermarked.png',
      );

      expect(await steps.galleryIndexed, isFalse);
      expect(admissions, [
        ['a/out_watermarked.png'],
      ]);
    });

    test('a copy without a known original registers no source link', () async {
      await settled(followUp(saver(), originalPath: null));

      expect(registrations, isEmpty);
      expect(usageCopies, hasLength(1));
    });

    test('a stalled gallery index never holds back the other steps', () async {
      final indexing = Completer<GalleryIndexAdmission>();
      final steps = followUp(saver(addGalleryImages: (_) => indexing.future));

      await steps.registered;
      await steps.fixedTagUsageCopied;
      expect(await steps.systemGallery, isA<SystemGalleryPublished>());
      expect(registrations, hasLength(1));

      var indexed = false;
      unawaited(steps.galleryIndexed.then((_) => indexed = true));
      await Future<void>.delayed(Duration.zero);
      expect(indexed, isFalse);

      indexing.complete(GalleryIndexAdmission.added);
      expect(await steps.galleryIndexed, isTrue);
    });

    test('every step contains its own failure', () async {
      final steps = followUp(
        saver(
          registerDerivative:
              ({required outputPath, required sourcePath, required kinds}) =>
                  throw StateError('registry'),
          addGalleryImages: (_) => Future.error(StateError('index')),
          writeSystemGalleryFile: (sourcePath, fileName, mimeType) =>
              Future<void>.error(StateError('media store')),
        ),
      );

      await expectLater(settled(steps), completes);
      expect(await steps.galleryIndexed, isFalse);
      final outcome = await steps.systemGallery;
      expect(outcome, isA<SystemGalleryPublishFailed>());
      expect(
        (outcome as SystemGalleryPublishFailed).error,
        isA<StateError>().having((e) => e.message, 'message', 'media store'),
      );
    });

    test('platforms without a system gallery skip the export', () async {
      final steps = followUp(saver(platform: TargetPlatform.windows));

      expect(await steps.systemGallery, isA<SystemGalleryUnsupported>());
      expect(systemGalleryWrites, isEmpty);
    });
  });
}
