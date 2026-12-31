import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/models/image_generation_artifact.dart';
import '../../../core/network/browser_multipart_body.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/critical_network_activity.dart';
import '../../../core/network/error_mappers/streaming_unsupported_error.dart';
import '../../../core/network/nai_api_endpoint_service.dart';
import '../../../core/network/request_builders/nai_image_request_builder.dart';
import '../../../core/utils/app_logger.dart';
import '../../models/image/image_params.dart';
import '../../models/image/image_stream_chunk.dart';
import 'nai_billing_error_classifier.dart';
import 'nai_generation_pacer.dart';
import 'nai_generation_response_processor.dart';
import 'nai_generation_transport.dart';
import 'nai_image_enhancement_api_service.dart';
import 'nai_image_upload_cache.dart';

part 'nai_image_generation_api_service.g.dart';

/// Compatibility facade for NovelAI image generation.
///
/// Request construction remains coordinated here while transport mechanics and
/// response decoding/composition live in dedicated collaborators.
class NAIImageGenerationApiService {
  NAIImageGenerationApiService(
    Dio dio,
    this._enhancementService,
    NaiApiEndpointService endpointService, [
    CriticalNetworkActivityCoordinator? networkActivity,
    NaiImageUploadCache? uploadCache,
    Duration orphanQuietPeriod = NaiGenerationTransport.orphanQuietPeriod,
    NaiGenerationPacer? pacer,
  ]) : _transport = NaiGenerationTransport(
         dio,
         endpointService,
         uploadCache,
         orphanQuietPeriod,
         pacer,
       ),
       _responseProcessor = NaiGenerationResponseProcessor(),
       _networkActivity =
           networkActivity ?? CriticalNetworkActivityCoordinator.instance;

  static final Object _cancellationLeaseZoneKey = Object();

  final NAIImageEnhancementApiService _enhancementService;
  final NaiGenerationTransport _transport;
  final NaiGenerationResponseProcessor _responseProcessor;
  final CriticalNetworkActivityCoordinator _networkActivity;
  var _legacyCancellationEpoch = 0;

  static T withCancellationLease<T>(
    NaiGenerationCancellationLease lease,
    T Function() action,
  ) => runZoned(
    action,
    zoneValues: <Object?, Object?>{_cancellationLeaseZoneKey: lease},
  );

  static NaiGenerationCancellationLease? _effectiveCancellationLease(
    NaiGenerationCancellationLease? explicitLease,
  ) =>
      explicitLease ??
      Zone.current[_cancellationLeaseZoneKey]
          as NaiGenerationCancellationLease?;

  /// Maps model-specific sampler compatibility exactly as the legacy service.
  @visibleForTesting
  static String mapSamplerForModel(String sampler, String model) {
    final mapped = Samplers.resolveForModel(sampler, model);
    if (mapped == sampler) return sampler;
    if (mapped == Samplers.kEulerAncestral) {
      AppLogger.w(
        'Model $model does not support DDIM sampler, falling back to Euler Ancestral',
        'ImgGen',
      );
    } else {
      AppLogger.i('Mapping DDIM to DDIM v3 for model: $model', 'ImgGen');
    }
    return mapped;
  }

  /// Retained for callers and tests that inspect the official multipart shape.
  @visibleForTesting
  static BrowserMultipartBody buildGenerationMultipart(
    Map<String, dynamic> requestData,
  ) {
    return NaiGenerationTransport.buildGenerationMultipart(requestData);
  }

  Future<(List<Uint8List>, Map<int, String>)> generateImage(
    ImageParams params, {
    void Function(int, int)? onProgress,
    bool focusedInpaintEnabled = false,
    double minimumContextMegaPixels = 88.0,
    Rect? focusedSelectionRect,
    Rect? focusedContextCrop,
    NaiGenerationCancellationLease? cancellationLease,
  }) async {
    final result = await _generateImageArtifacts(
      params,
      onProgress: onProgress,
      focusedInpaintEnabled: focusedInpaintEnabled,
      minimumContextMegaPixels: minimumContextMegaPixels,
      focusedSelectionRect: focusedSelectionRect,
      focusedContextCrop: focusedContextCrop,
      cancellationLease: cancellationLease,
    );
    return (
      result.$1
          .map((artifact) => artifact.displayImageBytes)
          .toList(growable: false),
      result.$2,
    );
  }

  Future<(List<Uint8List>, Map<int, String>)>
  generateImageWithEncodingsCancellable(
    ImageParams params, {
    void Function(int, int)? onProgress,
    bool focusedInpaintEnabled = false,
    double minimumContextMegaPixels = 88.0,
    Rect? focusedSelectionRect,
    Rect? focusedContextCrop,
    NaiGenerationCancellationLease? cancellationLease,
  }) {
    return generateImage(
      params,
      onProgress: onProgress,
      focusedInpaintEnabled: focusedInpaintEnabled,
      minimumContextMegaPixels: minimumContextMegaPixels,
      focusedSelectionRect: focusedSelectionRect,
      focusedContextCrop: focusedContextCrop,
      cancellationLease: cancellationLease,
    );
  }

  Future<List<Uint8List>> generateImageCancellable(
    ImageParams params, {
    void Function(int, int)? onProgress,
    bool focusedInpaintEnabled = false,
    double minimumContextMegaPixels = 88.0,
    Rect? focusedSelectionRect,
    Rect? focusedContextCrop,
    NaiGenerationCancellationLease? cancellationLease,
  }) async {
    final result = await generateImageWithEncodingsCancellable(
      params,
      onProgress: onProgress,
      focusedInpaintEnabled: focusedInpaintEnabled,
      minimumContextMegaPixels: minimumContextMegaPixels,
      focusedSelectionRect: focusedSelectionRect,
      focusedContextCrop: focusedContextCrop,
      cancellationLease: cancellationLease,
    );
    return result.$1;
  }

  Future<List<ImageGenerationArtifact>> generateImageArtifactsCancellable(
    ImageParams params, {
    void Function(int, int)? onProgress,
    bool focusedInpaintEnabled = false,
    double minimumContextMegaPixels = 88.0,
    Rect? focusedSelectionRect,
    Rect? focusedContextCrop,
    NaiGenerationCancellationLease? cancellationLease,
  }) async {
    final result = await _generateImageArtifacts(
      params,
      onProgress: onProgress,
      focusedInpaintEnabled: focusedInpaintEnabled,
      minimumContextMegaPixels: minimumContextMegaPixels,
      focusedSelectionRect: focusedSelectionRect,
      focusedContextCrop: focusedContextCrop,
      cancellationLease: cancellationLease,
    );
    return result.$1;
  }

  Future<(List<ImageGenerationArtifact>, Map<int, String>)>
  _generateImageArtifacts(
    ImageParams params, {
    void Function(int, int)? onProgress,
    required bool focusedInpaintEnabled,
    required double minimumContextMegaPixels,
    Rect? focusedSelectionRect,
    Rect? focusedContextCrop,
    NaiGenerationCancellationLease? cancellationLease,
  }) async {
    final request = _transport.beginRequest(
      _effectiveCancellationLease(cancellationLease),
    );
    CriticalNetworkActivityLease? activity;
    var mayHaveBilled = false;
    try {
      await _transport.waitForTurn(request);
      activity = _networkActivity.acquire(
        CriticalNetworkActivityType.imageGeneration,
      );
      final command = await _prepareCommand(
        params,
        isStream: false,
        focusedInpaintEnabled: focusedInpaintEnabled,
        minimumContextMegaPixels: minimumContextMegaPixels,
        focusedSelectionRect: focusedSelectionRect,
        focusedContextCrop: focusedContextCrop,
      );
      mayHaveBilled = true;
      final response = await _transport.sendZip(
        command.buildResult.requestData,
        request,
        onProgress: onProgress,
      );
      final artifacts = await _responseProcessor.processZip(
        response.data!,
        command.responseContext,
      );
      return (artifacts, command.buildResult.vibeEncodingMap);
    } on DioException catch (error) {
      if (isDefinitelyUnbilledDioError(error)) {
        mayHaveBilled = false;
      }
      rethrow;
    } finally {
      _transport.completeRequest(request);
      activity?.release(mayHaveBilled: mayHaveBilled);
    }
  }

  NaiGenerationCancellationLease createCancellationLease() =>
      _transport.createCancellationLease();

  /// Cancels one run when [lease] is supplied. The no-argument form is kept
  /// for legacy callers and targets only the transport's latest request.
  void cancelGeneration([NaiGenerationCancellationLease? lease]) {
    if (lease == null) {
      _legacyCancellationEpoch += 1;
      _transport.cancelCurrentRequest();
    } else {
      _transport.cancelLease(lease);
    }
  }

  void cancelCurrentGenerationRequest(NaiGenerationCancellationLease lease) =>
      _transport.cancelCurrentRequest(lease);

  void releaseCancellationLease(NaiGenerationCancellationLease lease) =>
      _transport.releaseLease(lease);

  Stream<ImageStreamChunk> generateImageStream(
    ImageParams params, {
    bool focusedInpaintEnabled = false,
    double minimumContextMegaPixels = 88.0,
    Rect? focusedSelectionRect,
    Rect? focusedContextCrop,
    NaiGenerationCancellationLease? cancellationLease,
  }) {
    final effectiveLease = _effectiveCancellationLease(cancellationLease);
    final legacyCancellationEpoch = effectiveLease == null
        ? _legacyCancellationEpoch
        : null;
    return _generateImageStream(
      params,
      effectiveLease,
      legacyCancellationEpoch: legacyCancellationEpoch,
      focusedInpaintEnabled: focusedInpaintEnabled,
      minimumContextMegaPixels: minimumContextMegaPixels,
      focusedSelectionRect: focusedSelectionRect,
      focusedContextCrop: focusedContextCrop,
    );
  }

  Stream<ImageStreamChunk> _generateImageStream(
    ImageParams params,
    NaiGenerationCancellationLease? cancellationLease, {
    required int? legacyCancellationEpoch,
    required bool focusedInpaintEnabled,
    required double minimumContextMegaPixels,
    Rect? focusedSelectionRect,
    Rect? focusedContextCrop,
  }) async* {
    // async* does not execute until listen, so an abandoned stream owns no
    // transport request. Leases and the legacy epoch retain pre-listen cancel.
    final request = _transport.beginRequest(cancellationLease);
    CriticalNetworkActivityLease? activity;
    var mayHaveBilled = false;
    try {
      if (legacyCancellationEpoch != null &&
          legacyCancellationEpoch != _legacyCancellationEpoch) {
        request.cancelToken.cancel('Generation cancelled before listen');
      }
      if (request.cancelToken.isCancelled) {
        yield ImageStreamChunk.error('Cancelled');
        return;
      }
      await _transport.waitForTurn(request);
      activity = _networkActivity.acquire(
        CriticalNetworkActivityType.imageGeneration,
      );
      final command = await _prepareCommand(
        params,
        isStream: true,
        focusedInpaintEnabled: focusedInpaintEnabled,
        minimumContextMegaPixels: minimumContextMegaPixels,
        focusedSelectionRect: focusedSelectionRect,
        focusedContextCrop: focusedContextCrop,
      );
      if (request.cancelToken.isCancelled) {
        yield ImageStreamChunk.error('Cancelled');
        return;
      }

      mayHaveBilled = true;
      final response = await _transport.sendStream(
        command.buildResult.requestData,
        request,
      );
      yield* _responseProcessor.processMessagePackStream(
        response.data!.stream,
        command.responseContext,
        cancelToken: request.cancelToken,
      );
    } on DioException catch (error) {
      if (isDefinitelyUnbilledDioError(error)) {
        mayHaveBilled = false;
      }
      final message = await _responseProcessor.formatStreamDioError(error);
      if (isStreamingGenerationUnsupportedError(message)) {
        _transport.discountRequest(request);
      }
      yield ImageStreamChunk.error(message);
    } catch (error) {
      AppLogger.e('Stream generation failed: $error', 'ImgGen');
      yield ImageStreamChunk.error(error.toString());
    } finally {
      _transport.completeRequest(request);
      activity?.release(mayHaveBilled: mayHaveBilled);
    }
  }

  Future<_PreparedGeneration> _prepareCommand(
    ImageParams params, {
    required bool isStream,
    required bool focusedInpaintEnabled,
    required double minimumContextMegaPixels,
    Rect? focusedSelectionRect,
    Rect? focusedContextCrop,
  }) async {
    final focusedRequest = await _responseProcessor.prepareFocusedInpaint(
      params,
      enabled: focusedInpaintEnabled,
      minimumContextMegaPixels: minimumContextMegaPixels,
      focusedSelectionRect: focusedSelectionRect,
      focusedContextCrop: focusedContextCrop,
    );
    final effectiveParams = _responseProcessor.applyFocusedRequest(
      params,
      focusedRequest,
    );

    final buildResult =
        await NAIImageRequestBuilder(
          params: effectiveParams,
          encodeVibe: _enhancementService.encodeVibe,
        ).build(
          sampler: mapSamplerForModel(
            effectiveParams.sampler,
            effectiveParams.model,
          ),
          isStream: isStream,
        );

    AppLogger.d(
      'Generating image with action: ${effectiveParams.action.value}, model: ${effectiveParams.model}',
      'ImgGen',
    );

    return _PreparedGeneration(
      buildResult: buildResult,
      responseContext: NaiGenerationResponseContext(
        originalParams: params,
        focusedRequest: focusedRequest,
        requestBuildResult: buildResult,
      ),
    );
  }
}

class _PreparedGeneration {
  const _PreparedGeneration({
    required this.buildResult,
    required this.responseContext,
  });

  final NAIImageRequestBuildResult buildResult;
  final NaiGenerationResponseContext responseContext;
}

/// NAIImageGenerationApiService Provider.
///
/// keepAlive ensures cancellation reaches the same facade and transport lease
/// that started the in-flight request.
@Riverpod(keepAlive: true)
NAIImageGenerationApiService naiImageGenerationApiService(Ref ref) {
  final dio = ref.watch(dioClientProvider);
  final enhancementService = ref.watch(naiImageEnhancementApiServiceProvider);
  final endpointService = ref.watch(naiApiEndpointServiceProvider);
  return NAIImageGenerationApiService(
    dio,
    enhancementService,
    endpointService,
    CriticalNetworkActivityCoordinator.instance,
    ref.watch(naiImageUploadCacheProvider),
    NaiGenerationTransport.orphanQuietPeriod,
    ref.watch(naiGenerationPacerProvider),
  );
}
