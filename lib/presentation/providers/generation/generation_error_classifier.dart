import 'package:dio/dio.dart';

import '../../../core/network/request_builders/precise_reference_limit_exception.dart';
import '../../../core/utils/focused_inpaint_input_exception.dart';
import '../../../core/utils/inpaint_mask/empty_inpaint_mask_exception.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../prompt_config_provider.dart';

/// Written instead of the exception text when a run fails inside the launcher.
const generationInternalErrorCode = 'GENERATION_ERROR_INTERNAL';

/// Rejected locally from the same inputs, so retrying only delays the error.
bool isDeterministicGenerationError(Object? error) {
  if (error == null) return false;
  if (EmptyInpaintMaskException.matches(error) ||
      PreciseReferenceLimitException.matches(error)) {
    return true;
  }
  final message = error.toString();
  return message.contains(FocusedInpaintInputException.invalidCropCode) ||
      message.contains(FocusedInpaintInputException.decodeFailedCode) ||
      message.contains(NaiGenerationResolutionIssue.errorCodePrefix) ||
      message.contains(UnsupportedRandomPromptModelException.errorCode);
}

/// A 429 from NovelAI: resending on its own gets the account restricted.
bool isGenerationRateLimitError(Object? error) {
  if (error == null) return false;
  if (error is DioException) return error.response?.statusCode == 429;
  final message = error.toString();
  return message.contains('API_ERROR_429') || message.contains(' 429');
}
