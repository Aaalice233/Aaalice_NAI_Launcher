import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/derivatives/derivative_kind.dart';
import '../../../core/derivatives/derivative_registry.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/localization_extension.dart';
import '../../adaptive/adaptive_presenter.dart';
import '../../providers/derivative_tools_settings_provider.dart';
import '../../providers/mosaic_settings_provider.dart';
import '../../providers/watermark_settings_provider.dart';
import 'derivative_copy_task.dart';
import 'derivative_editor_sample.dart';
import 'derivative_editor_screen.dart';
import 'derivative_source.dart';
import 'derivative_editor_state.dart';
import 'mosaic_region_geometry.dart';

enum _CopyChoice { continueOnCopy, redoFromOriginal }

/// 水印与打码编辑器的全部入口。
class DerivativeEditorLauncher {
  const DerivativeEditorLauncher._();

  /// 尚未收进图库的图片，直接以字节打开。
  static Future<void> open({
    required BuildContext context,
    required Uint8List sourceBytes,
    required String sourceFileName,
    String? originalPath,
  }) => openSources(
    context: context,
    sources: [
      DerivativeSource.memory(
        bytes: sourceBytes,
        fileName: sourceFileName,
        filePath: originalPath,
      ),
    ],
  );

  /// 文件已不在时，能用手上的 [fallbackBytes] 就直接打开，否则请用户另选一张。
  static Future<void> openForLocalPath({
    required BuildContext context,
    required String path,
    Uint8List? fallbackBytes,
  }) async {
    final links = _linksOf(context);
    final source = await _resolveSource(path, links, fallbackBytes);
    if (!context.mounted) return;
    if (source != null) {
      await openSingle(context: context, source: source);
      return;
    }
    if (!await _askForMissingSource(context)) return;
    final picked = await _pickSource(links);
    if (picked == null || !context.mounted) return;
    await openSources(context: context, sources: [picked]);
  }

  /// 打开的是已处理过的副本时先问清楚：绝不悄悄换回未打码的原图。
  ///
  /// 返回保存下来的副本路径，没有保存时为空。
  static Future<String?> openSingle({
    required BuildContext context,
    required DerivativeSource source,
  }) async {
    if (source.kinds.isEmpty) {
      return openSources(context: context, sources: [source]);
    }
    final links = _linksOf(context);
    final originalPath = source.linkedOriginalPath;
    final originalExists =
        originalPath != null && await File(originalPath).exists();
    if (!context.mounted) return null;
    final choice = await _askAboutCopy(
      context,
      source.kinds,
      originalExists: originalExists,
    );
    final chosen = switch (choice) {
      null => null,
      _CopyChoice.continueOnCopy => source,
      _CopyChoice.redoFromOriginal when originalExists => DerivativeSource.file(
        originalPath,
        links,
      ),
      _CopyChoice.redoFromOriginal => await _pickSource(links),
    };
    if (chosen == null || !context.mounted) return null;
    return openSources(context: context, sources: [chosen]);
  }

  /// 每张都以传入的文件本身为准；多张时编辑完经 [onSubmitBatch] 交给批量任务，
  /// 单张时返回保存下来的副本路径。
  static Future<String?> openSources({
    required BuildContext context,
    required List<DerivativeSource> sources,
    ValueChanged<List<DerivativeCopyTask>>? onSubmitBatch,
  }) async {
    if (sources.isEmpty) return null;
    final container = ProviderScope.containerOf(context, listen: false);
    final links = DerivativeLinks(container.read(localStorageServiceProvider));
    final isBatch = sources.length > 1;
    final tools = container.read(derivativeToolsSettingsProvider);
    final mosaic = container.read(mosaicSettingsProvider).configuration;
    final kinds = isBatch ? const <DerivativeKind>{} : sources.single.kinds;
    final addsWatermark =
        tools.addsWatermark && !kinds.contains(DerivativeKind.watermark);
    return _present(
      context,
      DerivativeEditorScreen(
        sources: sources,
        initialState: DerivativeEditorState(
          mosaic: mosaic,
          watermark: container.read(watermarkSettingsProvider).configuration,
          addsWatermark: addsWatermark,
          preservesMetadata: tools.preservesMetadata,
          images: [
            for (final source in sources)
              DerivativeImageEdits(
                invertsMask: mosaic.invertMask,
                skipsWatermark:
                    isBatch && source.kinds.contains(DerivativeKind.watermark),
              ),
          ],
        ),
        // 只用水印的人，以及要给打码副本补水印的人，不必先切一次页
        initialTool:
            addsWatermark &&
                (!mosaic.enabled || kinds.contains(DerivativeKind.mosaic))
            ? DerivativeEditorTool.watermark
            : DerivativeEditorTool.mosaic,
        onChooseSource: () => _pickSource(links),
        onSubmitBatch: onSubmitBatch,
      ),
    );
  }

  static List<DerivativeSource> sourcesOf(
    BuildContext context,
    Iterable<String> paths,
  ) {
    final links = _linksOf(context);
    return [for (final path in paths) DerivativeSource.file(path, links)];
  }

  /// 在示例图上调整默认样式；自带一个区域，效果一眼可见。
  static Future<void> editDefaults({required BuildContext context}) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final sample = await buildDerivativeSampleImage();
    if (!context.mounted) return;
    final mosaic = container.read(mosaicSettingsProvider).configuration;
    await _present(
      context,
      DerivativeEditorScreen(
        defaultsOnly: true,
        sources: [
          DerivativeSource.memory(bytes: sample, fileName: 'sample.png'),
        ],
        initialState: DerivativeEditorState(
          mosaic: mosaic,
          watermark: container.read(watermarkSettingsProvider).configuration,
          addsWatermark: true,
          preservesMetadata: container
              .read(derivativeToolsSettingsProvider)
              .preservesMetadata,
          images: [
            DerivativeImageEdits(
              regions: [
                createCenteredMosaicRegion(id: 'sample', settings: mosaic),
              ],
              invertsMask: mosaic.invertMask,
            ),
          ],
        ),
      ),
    );
  }

  static DerivativeLinks _linksOf(BuildContext context) => DerivativeLinks(
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(localStorageServiceProvider),
  );

  static Future<DerivativeSource?> _resolveSource(
    String path,
    DerivativeLinks links,
    Uint8List? fallbackBytes,
  ) async {
    if (await File(path).exists()) {
      return DerivativeSource.file(path, links);
    }
    if (fallbackBytes == null) return null;
    return DerivativeSource(
      fileName: p.basename(path),
      readBytes: () async => fallbackBytes,
      thumbnail: MemoryImage(fallbackBytes),
      linkedOriginalPath: links.find(path)?.sourcePath,
      kinds: links.kindsOf(path),
    );
  }

  static Future<_CopyChoice?> _askAboutCopy(
    BuildContext context,
    Set<DerivativeKind> kinds, {
    required bool originalExists,
  }) {
    final l10n = context.l10n;
    final applied = [
      if (kinds.contains(DerivativeKind.mosaic)) l10n.derivative_toolMosaic,
      if (kinds.contains(DerivativeKind.watermark))
        l10n.derivative_toolWatermark,
    ].join(' + ');
    return showDialog<_CopyChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.derivative_copyTitle),
        content: SingleChildScrollView(
          child: Text(
            [
              l10n.derivative_copyContent(applied),
              if (!originalExists) l10n.derivative_originalMissing,
            ].join('\n\n'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.common_cancel),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_CopyChoice.redoFromOriginal),
            child: Text(
              originalExists
                  ? l10n.derivative_redoFromOriginal
                  : l10n.derivative_chooseOriginal,
            ),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_CopyChoice.continueOnCopy),
            child: Text(l10n.derivative_continueOnCopy),
          ),
        ],
      ),
    );
  }

  static Future<bool> _askForMissingSource(BuildContext context) async {
    final l10n = context.l10n;
    final choosesAnother = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.derivative_sourceMissing),
        content: Text(l10n.derivative_sourceMissingHint),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.common_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.derivative_chooseOriginal),
          ),
        ],
      ),
    );
    return choosesAnother ?? false;
  }

  static Future<DerivativeSource?> _pickSource(DerivativeLinks links) async {
    final paths = await pickPaths(allowMultiple: false);
    return paths.isEmpty ? null : DerivativeSource.file(paths.single, links);
  }

  /// 取消选择时为空。
  static Future<List<String>> pickPaths({required bool allowMultiple}) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'bmp'],
      allowMultiple: allowMultiple,
      withData: false,
    );
    return [for (final file in picked?.files ?? const []) ?file.path];
  }

  static Future<String?> _present(
    BuildContext context,
    DerivativeEditorScreen screen,
  ) => AdaptivePresenter.showForm<String>(
    context: context,
    dialogWidth: 1320,
    maxCenteredHeight: 920,
    barrierDismissible: false,
    showHeader: false,
    builder: (context, scrollController) => screen,
  );
}
