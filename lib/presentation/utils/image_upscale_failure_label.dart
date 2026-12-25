import '../../l10n/app_localizations.dart';
import '../providers/generation/image_upscale_coordinator.dart';

/// 放大没能进行的原因；已由任务状态或登录弹窗呈现的情况返回 null。
String? imageUpscaleFailureLabel(
  AppLocalizations l10n,
  ImageUpscaleFailure reason,
) => switch (reason) {
  ImageUpscaleFailure.engineUnavailable ||
  ImageUpscaleFailure.nativeVaeUnavailable =>
    l10n.img2img_seedvr2EngineUnavailable,
  ImageUpscaleFailure.regularModelUnavailable =>
    l10n.img2img_noAvailableRegularUpscaleModel,
  ImageUpscaleFailure.seedVr2ModelUnavailable =>
    l10n.img2img_noAvailableSeedvr2Model,
  ImageUpscaleFailure.sourceDecodeFailed => l10n.img2img_decodeSourceFailed,
  ImageUpscaleFailure.sourceMissing ||
  ImageUpscaleFailure.noResult ||
  ImageUpscaleFailure.busy ||
  ImageUpscaleFailure.authenticationRequired ||
  ImageUpscaleFailure.requestFailed => null,
};
