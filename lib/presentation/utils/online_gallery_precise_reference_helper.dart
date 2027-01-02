import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/cache/online_gallery_image_cache_manager.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/image/image_params.dart';
import '../providers/image_generation_provider.dart';
import '../router/app_routes.dart';
import '../widgets/common/app_toast.dart';
import '../widgets/common/precise_reference_type_dialog.dart';

typedef OnlineGalleryImageBytesLoader = Future<Uint8List> Function(String url);

/// Test hook for overriding online gallery image loading without touching
/// network or cache storage.
@visibleForTesting
OnlineGalleryImageBytesLoader? debugOnlineGalleryPreciseReferenceImageLoader;

Future<Uint8List> _loadOnlineGalleryImageBytes(String url) async {
  final override = debugOnlineGalleryPreciseReferenceImageLoader;
  if (override != null) return override(url);
  final file = await OnlineGalleryImageCacheManager.instance.getSingleFile(
    url,
    key: onlineGalleryImageCacheKeyForUrl(url),
    headers: onlineGalleryImageHeadersForUrl(url),
  );
  return file.readAsBytes();
}

/// Sends an online gallery image URL to Precise Reference after choosing the
/// reference type, then navigates to the generation screen.
///
/// When invoked from a detail modal, pass [dialogContext] so the type picker
/// and error feedback stay scoped to the modal, and the modal closes only on
/// success.
Future<bool> sendOnlineGalleryImageToPreciseReference({
  required BuildContext context,
  required WidgetRef ref,
  required String imageUrl,
  BuildContext? dialogContext,
  OnlineGalleryImageBytesLoader? loadImageBytes,
}) async {
  final feedbackContext = dialogContext ?? context;
  final trimmedUrl = imageUrl.trim();
  if (trimmedUrl.isEmpty) {
    if (feedbackContext.mounted) {
      AppToast.warning(
        feedbackContext,
        feedbackContext.l10n.onlineGallery_noImageUrl,
      );
    }
    return false;
  }

  final supportsOutfit = ref
      .read(generationParamsNotifierProvider)
      .capabilities
      .preciseReference
      .supportsOutfit;
  final paramsNotifier = ref.read(generationParamsNotifierProvider.notifier);

  final selectedType = await PreciseReferenceTypeDialog.show(
    feedbackContext,
    outfit: supportsOutfit,
  );
  if (selectedType == null) return false;
  if (!context.mounted) return false;
  if (dialogContext != null && !dialogContext.mounted) return false;

  try {
    final bytes = await (loadImageBytes ?? _loadOnlineGalleryImageBytes)(
      trimmedUrl,
    );
    if (!context.mounted) return false;
    if (dialogContext != null && !dialogContext.mounted) return false;

    unawaited(
      paramsNotifier.addPreciseReferenceFromImage(
        bytes,
        type: selectedType,
        strength: 1.0,
        fidelity: 1.0,
      ),
    );
    if (dialogContext != null && dialogContext.mounted) {
      Navigator.of(dialogContext, rootNavigator: true).pop();
    }
    if (!context.mounted) return true;
    context.go(AppRoutes.home);
    AppToast.success(context, context.l10n.drop_addedToCharacterRef);
    return true;
  } catch (error, stackTrace) {
    AppLogger.w(
      'Failed to send online gallery image to precise reference: $error',
      'OnlineGallery',
    );
    AppLogger.d('$stackTrace', 'OnlineGallery');
    if (feedbackContext.mounted) {
      AppToast.error(
        feedbackContext,
        feedbackContext.l10n.localGallery_sendFailed('$error'),
      );
    }
    return false;
  }
}
