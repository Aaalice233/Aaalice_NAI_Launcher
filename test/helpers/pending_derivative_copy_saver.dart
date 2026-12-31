import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/save_naming/image_save_naming.dart';
import 'package:nai_launcher/core/save_naming/save_name_context.dart';
import 'package:nai_launcher/core/services/system_gallery_publisher.dart';
import 'package:nai_launcher/data/models/gallery/gallery_index_admission.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_saver.dart';
import 'package:path/path.dart' as p;

/// 写入之后的每一步都挂起，直到用例逐一放行；
/// [holdGalleryRoot]、[holdWrites] 时取图库目录与写入本身也要等 [resolvingRoot]、[writing] 放行。
class PendingDerivativeCopySaver {
  PendingDerivativeCopySaver({
    this.holdGalleryRoot = false,
    this.holdWrites = false,
    this.galleryRootPath = galleryRoot,
  });

  static const galleryRoot = 'gallery-root';

  final bool holdGalleryRoot;
  final bool holdWrites;
  final String? galleryRootPath;

  /// 非空时写入以此失败。
  Object? writeError;
  final resolvingRoot = Completer<void>();
  final writing = Completer<void>();
  final registering = Completer<void>();
  final copyingUsage = Completer<void>();
  final publishing = Completer<void>();
  final indexing = Completer<GalleryIndexAdmission>();
  final writeRequests = <String>[];
  final writes = <String>[];
  final admissions = <List<String>>[];
  final registrations = <(String, String, Set<DerivativeKind>)>[];

  late final DerivativeCopySaver saver = DerivativeCopySaver(
    resolveGalleryRootPath: () async {
      if (holdGalleryRoot) await resolvingRoot.future;
      return galleryRootPath;
    },
    resolveNaming: () => ImageSaveNaming.standard,
    resolveSystemGallery: () => SystemGalleryPublisher(
      syncEnabled: true,
      capabilities: PlatformCapabilities.forPlatform(TargetPlatform.android),
      writeFile: (sourcePath, fileName, mimeType) => publishing.future,
    ),
    registerDerivative:
        ({required outputPath, required sourcePath, required kinds}) {
          registrations.add((outputPath, sourcePath, kinds));
          return registering.future;
        },
    copyFixedTagUsage: ({required sourceBytes, required outputBytes}) =>
        copyingUsage.future,
    addGalleryImages: (filePaths) {
      admissions.add(filePaths);
      return indexing.future;
    },
    writeToGallery: _write,
  );

  String outputPathFor(String fileName) => p.join(galleryRoot, fileName);

  /// 用例结束前把仍未放行的步骤按成功收尾，不留下挂起的 Future。
  void releaseAll() {
    if (!resolvingRoot.isCompleted) resolvingRoot.complete();
    if (!writing.isCompleted) writing.complete();
    if (!registering.isCompleted) registering.complete();
    if (!copyingUsage.isCompleted) copyingUsage.complete();
    if (!publishing.isCompleted) publishing.complete();
    if (!indexing.isCompleted) indexing.complete(GalleryIndexAdmission.added);
  }

  Future<String> _write({
    required String rootPath,
    required Uint8List bytes,
    required ImageSaveNaming naming,
    required SaveNameContext context,
    String? preferredFileName,
  }) async {
    final path = p.join(
      rootPath,
      preferredFileName ?? 'copy${context.fileNameSuffix}',
    );
    writeRequests.add(path);
    if (holdWrites) await writing.future;
    if (writeError case final error?) throw error;
    writes.add(path);
    return path;
  }
}
