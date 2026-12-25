import '../../providers/generation/generation_cooldown_provider.dart';
import '../../providers/generation/image_generation_selectors.dart';

class MobileGenerationViewData {
  const MobileGenerationViewData({
    required this.batchStatus,
    required this.cooldown,
    required this.isPromptMaximized,
    required this.isSelectionMode,
    required this.isFixedTagsOverlayVisible,
    required this.keyboardVisible,
    required this.isGenerating,
    required this.isLauncherGenerating,
    required this.cancelAllowed,
    required this.requiresLogin,
    required this.showRandomTools,
    required this.isUpscaleMode,
    required this.randomModeEnabled,
    required this.promptSummary,
    required this.enabledCharacterCount,
    required this.qualityEnabled,
    required this.negativePresetLabel,
    required this.fixedTagCount,
  });

  final GenerationButtonViewData batchStatus;
  final GenerationCooldownState cooldown;
  final bool isPromptMaximized;
  final bool isSelectionMode;
  final bool isFixedTagsOverlayVisible;
  final bool keyboardVisible;
  final bool isGenerating;
  final bool isLauncherGenerating;
  final bool cancelAllowed;
  final bool requiresLogin;
  final bool showRandomTools;
  final bool isUpscaleMode;
  final bool randomModeEnabled;
  final String promptSummary;
  final int enabledCharacterCount;
  final bool qualityEnabled;
  final String? negativePresetLabel;
  final int fixedTagCount;
}
