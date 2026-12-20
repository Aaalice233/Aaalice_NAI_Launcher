import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:nai_launcher/core/utils/localization_extension.dart';
import '../../../../core/platform/platform_capabilities.dart';
import '../../../../core/shortcuts/default_shortcuts.dart';
import '../../../../data/models/queue/replication_task.dart';
import '../../../providers/character_prompt_provider.dart';
import '../../../providers/generation/preview_selection_provider.dart';
import '../../../providers/image_generation_provider.dart';
import '../../../providers/krita/krita_bridge_notifier.dart';
import '../../../providers/replication_queue_provider.dart';
import '../../../router/app_routes.dart';
import '../../../services/image_workflow_launcher.dart';
import '../../../widgets/common/app_toast.dart';
import 'generation_action_handlers.dart';

/// Builds the shared keyboard shortcut map for desktop and web-style generation
/// layouts while delegating [ShortcutIds.togglePromptMode] to each layout's
/// distinct toggle semantics (maximize prompt vs switch positive/negative).
Map<String, VoidCallback> buildGenerationWorkspaceShortcuts({
  required BuildContext context,
  required WidgetRef ref,
  required VoidCallback onTogglePromptMode,
}) {
  bool isBusy() {
    final isKritaGenerating =
        PlatformCapabilities.current.supportsKritaBridge &&
        ref.read(kritaBridgeNotifierProvider).isBridgeGenerating;
    // 提交后到开跑之间同样不能再次触发，否则快捷键会被静默吞掉。
    return ref.read(imageGenerationNotifierProvider).isBusy ||
        isKritaGenerating;
  }

  return <String, VoidCallback>{
    // 生成图像
    ShortcutIds.generateImage: () {
      if (!isBusy() && !ref.read(generationCooldownProvider).isActive) {
        unawaited(generateWithProtection(context, ref));
      }
    },
    // 取消生成
    ShortcutIds.cancelGeneration: () {
      if (ref.read(imageGenerationNotifierProvider).isGenerating) {
        ref.read(imageGenerationNotifierProvider.notifier).cancel();
      } else if (ref.read(generationPreviewSelectionProvider) != null) {
        ref.read(generationPreviewSelectionProvider.notifier).clear();
      }
    },
    // 加入队列
    ShortcutIds.addToQueue: () {
      final currentParams = ref.read(generationParamsNotifierProvider);
      if (currentParams.prompt.isNotEmpty) {
        final task = ReplicationTask.create(prompt: currentParams.prompt);
        ref.read(replicationQueueNotifierProvider.notifier).add(task);
        AppToast.success(context, context.l10n.queue_taskAdded);
      }
    },
    // 随机提示词
    ShortcutIds.randomPrompt: () {
      if (ref.read(randomPromptToolsVisibilityProvider)) {
        ref.read(randomPromptModeProvider.notifier).toggle();
      } else {
        AppToast.info(context, context.l10n.randomPromptToolsHiddenHint);
      }
    },
    // 清空提示词
    ShortcutIds.clearPrompt: () {
      ref.read(generationParamsNotifierProvider.notifier).updatePrompt('');
      ref
          .read(generationParamsNotifierProvider.notifier)
          .updateNegativePrompt('');
      ref.read(characterPromptNotifierProvider.notifier).clearAll();
    },
    // 布局专属切换（桌面最大化提示词 vs 官网式切换正/负面）
    ShortcutIds.togglePromptMode: onTogglePromptMode,
    // 打开词库
    ShortcutIds.openTagLibrary: () {
      context.go(AppRoutes.tagLibraryPage);
    },
    // 放大图像
    ShortcutIds.upscaleImage: () {
      final displayImages = ref
          .read(imageGenerationNotifierProvider)
          .displayImages;
      if (displayImages.isNotEmpty) {
        ImageWorkflowLauncher.openUpscale(ref, displayImages.first.bytes);
        AppToast.info(context, context.l10n.img2img_upscalePanelOpened);
      }
    },
    // 已移除 Space 全屏预览快捷键，避免在提示词输入时误触发预览
  };
}
