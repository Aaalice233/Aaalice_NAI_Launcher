import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/derivatives/derivative_render.dart';
import '../../../core/services/native_share_service.dart';
import '../../../core/utils/image_share_sanitizer.dart';
import '../../../core/utils/localization_extension.dart';
import '../../providers/share_image_settings_provider.dart';

/// 单张副本保存后告诉用户存到了哪里，并提供打开与分享。
class DerivativeCopySavedDialog extends ConsumerWidget {
  const DerivativeCopySavedDialog({
    super.key,
    required this.copy,
    required this.outputPath,
  });

  final DerivativeRenderedCopy copy;
  final String outputPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.derivative_saved),
      content: SelectableText(outputPath),
      actions: [
        TextButton.icon(
          onPressed: _open,
          icon: const Icon(Icons.open_in_new),
          label: Text(l10n.derivative_openCopy),
        ),
        TextButton.icon(
          onPressed: () => _share(ref),
          icon: const Icon(Icons.share_outlined),
          label: Text(l10n.common_share),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_close),
        ),
      ],
    );
  }

  Future<void> _open() => launchUrl(
    outputPath.contains('://') ? Uri.parse(outputPath) : Uri.file(outputPath),
    mode: LaunchMode.externalApplication,
  );

  Future<void> _share(WidgetRef ref) async {
    final prepared = await ImageShareSanitizer.prepareForCopyOrDragInBackground(
      copy.bytes,
      fileName: copy.fileName,
      stripMetadata: ref
          .read(shareImageSettingsProvider)
          .effectiveStripMetadataForCopyAndDrag,
    );
    await NativeShareService.shareImage(
      bytes: prepared.bytes,
      fileName: prepared.fileName,
      mimeType: prepared.mimeType,
    );
  }
}
