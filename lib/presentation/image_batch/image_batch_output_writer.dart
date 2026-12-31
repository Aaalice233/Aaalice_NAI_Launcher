import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/derivatives/derivative_render.dart';
import '../../core/utils/app_logger.dart';
import '../../data/models/image/image_params.dart';
import '../providers/image_generation_provider.dart';
import '../screens/derivatives/derivative_copy_saver.dart';
import '../screens/derivatives/derivative_source.dart';
import 'image_batch_job.dart';
import 'image_batch_operation.dart';

final imageBatchOutputWriterProvider = Provider(ImageBatchOutputWriter.new);

/// 批量结果的落点：总是写进图库，按需再加入生成历史。
class ImageBatchOutputWriter {
  ImageBatchOutputWriter(this._ref);

  static const _logTag = 'ImageBatch';

  final Ref _ref;

  /// 写入失败时抛出 [ImageBatchSaveException]；写入之后的步骤失败不影响返回。
  Future<({ImageBatchOutput output, DerivativeCopyFollowUp followUp})> save({
    required DerivativeRenderedCopy copy,
    required DerivativeSource source,
    required Uint8List sourceBytes,
    required bool addsToHistory,
  }) async {
    final saver = _ref.read(derivativeCopySaverProvider);
    final path = await _write(saver, copy);
    final followUp = saver.followUp(
      outputPath: path,
      copy: copy,
      sourceBytes: sourceBytes,
      originalPath: source.originalPath,
    );
    return (
      output: ImageBatchOutput(
        path: path,
        width: copy.width,
        height: copy.height,
        leftOutOfHistory:
            addsToHistory && !await _addToHistory(copy, sourceBytes, path),
      ),
      followUp: followUp,
    );
  }

  Future<String> _write(
    DerivativeCopySaver saver,
    DerivativeRenderedCopy copy,
  ) async {
    try {
      final rootPath = await saver.resolveGalleryRoot();
      if (rootPath == null) throw const ImageBatchSaveException();
      return await saver.write(rootPath: rootPath, copy: copy);
    } on ImageBatchSaveException {
      rethrow;
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(ImageBatchSaveException(error), stackTrace);
    }
  }

  // 结果已在图库里，历史登记失败只少一个入口
  Future<bool> _addToHistory(
    DerivativeRenderedCopy copy,
    Uint8List sourceBytes,
    String path,
  ) async {
    try {
      final generation = _ref.read(imageGenerationNotifierProvider.notifier);
      // 启动恢复完成前就写入，会把更早的历史挤掉
      await generation.ensureGenerationHistoryRestored();
      if (_wouldDropUnsavedImage) return false;
      final image = await generation.registerExternalImageEntry(
        copy.bytes,
        // 字节原样保留；参数只在没有元数据时用来起文件名
        params: const ImageParams(),
        comparisonSourceImage: sourceBytes,
        embedNaiMetadata: false,
        fileNameSuffix: copy.fileNameSuffix,
        filePath: path,
      );
      return image != null;
    } on Object catch (error, stackTrace) {
      AppLogger.e(
        'Batch result saved but not added to the generation history',
        error,
        stackTrace,
        _logTag,
      );
      return false;
    }
  }

  /// 历史装满时新条目会挤掉最旧的一张；它若还没保存，丢了就找不回来。
  bool get _wouldDropUnsavedImage {
    final history = _ref.read(imageGenerationNotifierProvider).history;
    return history.length >= GenerationResultLifecycleService.historyLimit &&
        history.last.canSave &&
        history.last.filePath == null;
  }
}
