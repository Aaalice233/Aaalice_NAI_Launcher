import 'package:flutter/material.dart';

import '../../../core/platform/platform_capabilities.dart';
import '../../../core/utils/file_explorer_utils.dart';
import '../../../core/utils/localization_extension.dart';
import '../../widgets/common/app_toast.dart';
import '../image_batch_job.dart';
import '../image_batch_labels.dart';
import '../image_batch_operation.dart';
import 'image_batch_thumbnail.dart';

/// 任务里的一张图：文件名、进展或失败原因，存好后可在文件夹中定位。
class ImageBatchItemTile extends StatelessWidget {
  const ImageBatchItemTile({
    super.key,
    required this.operation,
    required this.item,
  });

  final ImageBatchOperation operation;
  final ImageBatchItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failed = item.status == ImageBatchItemStatus.failed;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(
        spacing: 12,
        children: [
          ImageBatchThumbnail(source: item.source, extent: 44),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.source.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
                Text(
                  _statusText(context),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: failed
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SizedBox.square(
            dimension: kMinInteractiveDimension,
            child: Center(child: _buildTrailing(context)),
          ),
        ],
      ),
    );
  }

  String _statusText(BuildContext context) {
    final l10n = context.l10n;
    return switch (item.status) {
      ImageBatchItemStatus.pending => l10n.imageBatch_statusPending,
      ImageBatchItemStatus.running => l10n.imageBatch_statusRunning,
      ImageBatchItemStatus.saved => l10n.imageBatch_statusSaved(
        item.output!.width,
        item.output!.height,
      ),
      ImageBatchItemStatus.failed => operation.errorLabel(context, item.error!),
    };
  }

  Widget _buildTrailing(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return switch (item.status) {
      ImageBatchItemStatus.pending => const SizedBox.shrink(),
      ImageBatchItemStatus.running => const SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      ImageBatchItemStatus.saved =>
        PlatformCapabilities.current.supportsOpenFolder
            ? IconButton(
                onPressed: () => _reveal(context),
                tooltip: context.l10n.localGallery_showInFolder,
                icon: const Icon(Icons.folder_open, size: 20),
              )
            : Icon(Icons.check_rounded, size: 20, color: colors.primary),
      ImageBatchItemStatus.failed => Icon(
        Icons.error_outline,
        size: 20,
        color: colors.error,
      ),
    };
  }

  Future<void> _reveal(BuildContext context) async {
    try {
      await FileExplorerUtils.revealFile(item.output!.path);
    } on Object catch (error) {
      if (context.mounted) {
        AppToast.error(
          context,
          context.l10n.localGallery_cannotOpenFolder('$error'),
        );
      }
    }
  }
}
