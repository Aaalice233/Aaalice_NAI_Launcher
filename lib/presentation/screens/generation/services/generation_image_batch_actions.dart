import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/derivatives/derivative_registry.dart';
import '../../../../core/platform/platform_capabilities.dart';
import '../../../../core/save_naming/save_name_context.dart';
import '../../../../core/services/file_export_service.dart';
import '../../../../core/storage/local_storage_service.dart';
import '../../../../core/utils/image_save_utils.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../../core/utils/zip_utils.dart';
import '../../../image_batch/image_batch_actions.dart';
import '../../../providers/generation/image_card_selection_provider.dart';
import '../../../providers/image_generation_provider.dart';
import '../../../providers/image_save_settings_provider.dart';
import '../../../utils/zip_export_progress.dart';
import '../../../widgets/common/app_toast.dart';
import '../../../widgets/common/image_card_action.dart';
import '../../derivatives/derivative_source.dart';
import 'generation_image_deletion.dart';

class GenerationImageBatchActions {
  GenerationImageBatchActions({
    required this.context,
    required this.ref,
    required this.images,
    required this.selection,
    required this.deletion,
    required this.saveImages,
    required this.saveImagesToFolder,
  });
  final BuildContext context;
  final WidgetRef ref;
  final List<GeneratedImage> images;
  final GenerationImageCardSelection selection;
  final GenerationImageDeletion deletion;

  /// 全部成功才返回 true。
  final Future<bool> Function(List<GeneratedImage> images) saveImages;

  /// 另存为到用户选择的文件夹，全部成功才返回 true。
  final Future<bool> Function(List<GeneratedImage> images) saveImagesToFolder;

  List<ImageCardAction> build() => [
    ImageCardAction(
      id: ImageCardActionId.export,
      icon: Icons.archive_outlined,
      label: context.l10n.common_pack,
      supportsBatch: true,
      invoke: _packSelectedImages,
    ),
    ImageCardAction(
      id: ImageCardActionId.save,
      icon: Icons.save_alt,
      label: context.l10n.image_save,
      supportsBatch: true,
      isPrimary: true,
      invoke: _saveSelectedImages,
    ),
    ImageCardAction(
      id: ImageCardActionId.saveAs,
      icon: Icons.save_as_outlined,
      label: context.l10n.image_saveAsToFolder,
      supportsBatch: true,
      invoke: _saveSelectedImagesToFolder,
    ),
    ...imageBatchActions(
      context: context,
      ref: ref,
      resolveSources: _resolveSources,
      addsToHistory: true,
      onStarted: _deselectImages,
    ),
    ImageCardAction(
      id: ImageCardActionId.delete,
      icon: Icons.delete_outline,
      label: context.l10n.common_delete,
      supportsBatch: true,
      isDanger: true,
      invoke: () => deletion.confirmAndDelete(images),
    ),
  ];

  void _deselectImages() =>
      selection.deselectAll(images.map((image) => image.id));

  /// 没保存过的图按保存命名规则起名，结果的文件名才看得出来自哪张。
  Future<List<DerivativeSource>> _resolveSources() async {
    final links = DerivativeLinks(ref.read(localStorageServiceProvider));
    final naming = ref.read(imageSaveSettingsNotifierProvider).naming;
    return [
      for (final (index, image) in images.indexed)
        if (image.filePath case final path?)
          DerivativeSource.file(path, links, bytes: image.bytes)
        else
          DerivativeSource.memory(
            bytes: image.bytes,
            fileName: await ImageSaveUtils.galleryFileName(
              bytes: image.bytes,
              naming: naming,
              context: SaveNameContext(
                createdAt: image.createdAt,
                metadata: image.metadata,
                imageId: image.id,
                index: index,
                width: image.width,
                height: image.height,
                fileNameSuffix: image.fileNameSuffix,
              ),
            ),
          ),
    ];
  }

  Future<void> _saveSelectedImages() async {
    if (images.isEmpty) return;
    // 部分失败时保留选择，重试会复用已保存的文件，不会重复落盘。
    if (await saveImages(images) && context.mounted) _deselectImages();
  }

  Future<void> _saveSelectedImagesToFolder() async {
    if (images.isEmpty) return;
    // 部分失败或取消时保留选择，方便重试。
    if (await saveImagesToFolder(images) && context.mounted) _deselectImages();
  }

  /// 打包选中的图片成压缩包
  Future<void> _packSelectedImages() async {
    if (images.isEmpty) return;

    final defaultName = 'images_${DateTime.now().millisecondsSinceEpoch}';
    final fileName = '$defaultName.zip';
    String? desktopOutputPath;
    if (!PlatformCapabilities.current.supportsDocumentFileExport) {
      final outputPath = await FilePicker.platform.saveFile(
        dialogTitle: context.l10n.localGallery_saveZipArchive,
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (outputPath == null || !context.mounted) return;
      desktopOutputPath = outputPath.endsWith('.zip')
          ? outputPath
          : '$outputPath.zip';
    }

    final progress = ZipExportProgress(context, images.length);

    Directory? tempDir;
    try {
      // 先将选中的图片保存到临时目录
      tempDir = await Directory.systemTemp.createTemp('nai_pack_');
      final imagePaths = <String>[];

      final selectedImages = images;

      final timestamp = DateTime.now().millisecondsSinceEpoch;
      for (int i = 0; i < selectedImages.length; i++) {
        final imageFileName = 'NAI_${timestamp}_${i + 1}.png';
        final file = File('${tempDir.path}/$imageFileName');
        await file.writeAsBytes(selectedImages[i].bytes);
        imagePaths.add(file.path);
      }

      late ZipCreationResult result;
      String? savedLocation;
      if (PlatformCapabilities.current.supportsDocumentFileExport) {
        savedLocation = await FileExportService.withTemporaryOutput(
          fileName: fileName,
          action: (temporaryPath) async {
            result = await ZipUtils.createZipFromImagesDetailed(
              imagePaths,
              temporaryPath,
              onProgress: progress.update,
            );
            if (!result.succeeded || !context.mounted) return null;
            return FileExportService.saveFileFromPath(
              sourcePath: temporaryPath,
              fileName: fileName,
              dialogTitle: context.l10n.localGallery_saveZipArchive,
              mimeType: 'application/zip',
              allowedExtensions: const ['zip'],
            );
          },
        );
      } else {
        result = await ZipUtils.createZipFromImagesDetailed(
          imagePaths,
          desktopOutputPath!,
          onProgress: progress.update,
        );
        savedLocation = desktopOutputPath;
      }

      if (context.mounted) {
        if (result.succeeded && savedLocation != null) {
          if (result.isPartial) {
            progress.controller.dismiss();
            AppToast.warning(
              context,
              context.l10n.localGallery_packedImagesWithFailures(
                result.exportedCount,
                result.failures.length,
              ),
            );
          } else {
            progress.controller.complete(
              message: context.l10n.localGallery_packedImages(
                result.exportedCount,
              ),
            );
          }
          if (!result.isPartial) _deselectImages();
        } else if (!result.succeeded) {
          progress.controller.fail(
            message: context.l10n.localGallery_packFailedWithDetails(
              result.error ?? context.l10n.localGallery_packFailed,
            ),
          );
        } else {
          progress.controller.dismiss();
        }
      } else {
        progress.controller.dismiss();
      }
    } catch (e) {
      progress.controller.dismiss();
      if (context.mounted) {
        AppToast.error(
          context,
          context.l10n.toast_packFailedWithError(e.toString()),
        );
      }
    } finally {
      if (tempDir != null && await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }
}
