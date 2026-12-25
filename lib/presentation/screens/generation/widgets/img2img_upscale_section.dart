import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../widgets/common/image_viewport_surface.dart';
import '../../../../core/comfyui/comfyui_models.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../providers/comfyui/comfyui_provider.dart';
import '../../../providers/generation/image_upscale_coordinator.dart';
import '../../../providers/generation/image_workflow_controller.dart';
import '../../../providers/generation/novel_ai_upscale_task_provider.dart';
import '../../../providers/image_generation_provider.dart';
import '../../../utils/image_upscale_failure_label.dart';
import '../../../widgets/common/anlas_cost_badge.dart';
import '../../../widgets/common/app_toast.dart';
import 'upscale_settings_fields.dart';

class Img2ImgUpscaleSection extends ConsumerStatefulWidget {
  const Img2ImgUpscaleSection({super.key, required this.workflow});
  final ImageWorkflowState workflow;

  @override
  ConsumerState<Img2ImgUpscaleSection> createState() =>
      _Img2ImgUpscaleSectionState();
}

class _Img2ImgUpscaleSectionState extends ConsumerState<Img2ImgUpscaleSection> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = widget.workflow.upscale;
    final comfyEnabled = ref.watch(
      comfyUISettingsProvider.select((value) => value.enabled),
    );
    final task = ref.watch(comfyUITaskProvider);
    final taskError = task.localizedError(context.l10n);
    final naiTask = ref.watch(novelAiUpscaleTaskProvider);
    final hasSource = ref.watch(
      generationParamsNotifierProvider.select(
        (value) => value.sourceImage != null,
      ),
    );
    final isNai = settings.backend == UpscaleBackend.novelai;
    final target = resolveComfyUpscaleTarget(
      settings,
      availableModels: ref.watch(comfyUISeedvr2ModelsProvider),
      capabilities: ref
          .read(comfyUISeedvr2ModelsProvider.notifier)
          .capabilities,
    );
    final canStart = isNai
        ? hasSource && !naiTask.isRunning
        : comfyEnabled &&
              hasSource &&
              !task.isRunning &&
              (settings.comfyModule == ComfyUpscaleModule.rtx ||
                  target.model != null);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.l10n.image_upscale,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          const UpscaleSettingsFields(),
          if (!isNai && comfyEnabled) ...[
            if (task.isRunning) ...[
              const SizedBox(height: 8),
              if (task.hasPreview) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ImageViewportSurface(
                    child: Image.memory(
                      task.previewImage!,
                      height: 120,
                      width: double.infinity,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              const LinearProgressIndicator(),
            ] else if (task.status == ComfyUITaskStatus.failed &&
                taskError != null)
              Text(
                taskError,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
          ],
          if (naiTask.isRunning) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ] else if (isNai &&
              naiTask.announces &&
              naiTask.status == NovelAiUpscaleTaskStatus.failed &&
              naiTask.errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              naiTask.errorMessage!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: canStart ? _run : null,
            icon: const Icon(Icons.play_arrow, size: 20),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.l10n.img2img_startUpscale),
                if (isNai)
                  AnlasCostBadge(
                    key: const ValueKey('upscale_anlas_cost_badge'),
                    isGenerating: naiTask.isRunning,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _run() async {
    final result = await ref
        .read(imageUpscaleCoordinatorProvider)
        .runFromGenerationPage();
    if (!mounted ||
        result is ImageUpscaleSuccess &&
            result.kind == ImageUpscaleKind.novelAi) {
      return;
    }
    if (result case ImageUpscaleSuccess(
      :final kind,
      :final width,
      :final height,
    )) {
      final message = switch (kind) {
        ImageUpscaleKind.regular => context.l10n.img2img_regularUpscaleComplete(
          width!,
          height!,
        ),
        ImageUpscaleKind.rtx => context.l10n.img2img_rtxUpscaleComplete(
          width!,
          height!,
        ),
        _ => context.l10n.img2img_upscaleComplete(width!, height!),
      };
      AppToast.success(context, message);
    } else if (result case ImageUpscaleRejected(:final reason)) {
      final message = imageUpscaleFailureLabel(context.l10n, reason);
      if (message != null) AppToast.error(context, message);
    }
  }
}
