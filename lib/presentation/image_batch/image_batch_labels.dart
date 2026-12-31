import 'package:flutter/material.dart';

import '../../core/utils/localization_extension.dart';
import '../../l10n/app_localizations.dart';
import 'image_batch_operation.dart';

extension ImageBatchKindLabels on ImageBatchKind {
  String title(AppLocalizations l10n) => switch (this) {
    ImageBatchKind.upscale => l10n.imageBatch_upscaleTitle,
    ImageBatchKind.enhance => l10n.imageBatch_enhanceTitle,
    ImageBatchKind.watermarkMosaic => l10n.imageBatch_watermarkTitle,
  };

  IconData get icon => switch (this) {
    ImageBatchKind.upscale => Icons.zoom_out_map_rounded,
    ImageBatchKind.enhance => Icons.tonality_outlined,
    ImageBatchKind.watermarkMosaic => Icons.branding_watermark_outlined,
  };
}

/// 结果会存到哪里。
String imageBatchOutputHint(
  AppLocalizations l10n, {
  required bool addsToHistory,
}) =>
    addsToHistory ? l10n.imageBatch_outputWithHistory : l10n.imageBatch_output;

extension ImageBatchOperationLabels on ImageBatchOperation {
  String errorLabel(BuildContext context, Object error) => switch (error) {
    ImageBatchSourceException() => context.l10n.imageBatch_sourceUnreadable,
    ImageBatchSaveException(cause: null) =>
      context.l10n.localGallery_saveDirectoryNotSet,
    ImageBatchSaveException() => context.l10n.imageBatch_saveFailed,
    _ => describeError(context, error),
  };
}
