import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/browser_multipart_body.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/critical_network_activity.dart';
import '../../../core/network/js_compatible_json.dart';
import '../../../core/network/nai_api_endpoint_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/decoded_image_size.dart';
import '../../../core/utils/exif_orientation.dart';
import '../../../core/utils/zip_utils.dart';
import '../../models/director/director_tool_output.dart';
import 'nai_billing_error_classifier.dart';

part 'nai_image_enhancement_api_service.g.dart';

/// NovelAI Image Enhancement API 服务
class NAIImageEnhancementApiService {
  final Dio _dio;
  final NaiApiEndpointService _endpointService;
  final CriticalNetworkActivityCoordinator _networkActivity;

  NAIImageEnhancementApiService(
    this._dio, [
    NaiApiEndpointService? endpointService,
    CriticalNetworkActivityCoordinator? networkActivity,
  ]) : _endpointService = endpointService ?? NaiApiEndpointService(),
       _networkActivity =
           networkActivity ?? CriticalNetworkActivityCoordinator.instance;

  // ==================== 图像增强类型常量 ====================
  static const String _reqTypeEmotion = 'emotion';
  static const String _reqTypeBgRemoval = 'bg-removal';
  static const String _reqTypeColorize = 'colorize';
  static const String _reqTypeDeclutter = 'declutter';
  static const String _reqTypeLineArt = 'lineart';
  static const String _reqTypeSketch = 'sketch';

  static const String _annotateTypeWd = 'wd-tagger';
  static const String _annotateTypeCanny = 'canny';
  static const String _annotateTypeDepth = 'depth';
  static const String _annotateTypeOpenpose = 'openpose';

  // ==================== 图像放大 API ====================

  /// V5 上线后 `/ai/upscale` 换代使用的固定模型与去模糊参数。
  static const String _upscaleModel = ImageModels.animeDiffusionV5Curated;
  static const int _upscaleDeclaredBlurSigma = 0;

  /// 调用 NovelAI `/ai/upscale` 端点进行超分辨率放大。
  ///
  /// V5 上线后接口换代：图片与 `{image, model, declared_blur_sigma}` 请求
  /// 描述通过 multipart 发往图像生成域。仅当服务端明确不认新格式
  /// （400/404/405/422）时回退旧版 `{image, width, height, scale}` 发主 API；
  /// 计费类与服务器错误（401/402/429/5xx）不回退，避免重复扣费。
  Future<Uint8List> upscaleImage(
    Uint8List image, {
    int scale = 2,
    void Function(int, int)? onProgress,
  }) async {
    final upload = await ExifOrientation.bakeToPngAsync(image);
    final activity = _networkActivity.acquire(
      CriticalNetworkActivityType.cloudUpscale,
    );
    var mayHaveBilled = false;
    try {
      final body = _buildImageToolMultipart(upload, <String, dynamic>{
        'image': 'image',
        'model': _upscaleModel,
        'declared_blur_sigma': _upscaleDeclaredBlurSigma,
      });

      mayHaveBilled = true;
      final response = await _dio.post(
        _endpointService.imageUrl(ApiConstants.upscaleEndpoint),
        data: body.bytes,
        options: Options(
          responseType: ResponseType.bytes,
          contentType: body.contentType,
        ),
        onReceiveProgress: onProgress,
      );

      return await _extractUpscaleResult(response.data as Uint8List);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      const legacyFallbackStatuses = {400, 404, 405, 422};
      if (status == null || !legacyFallbackStatuses.contains(status)) {
        if (isDefinitelyUnbilledDioError(e)) {
          mayHaveBilled = false;
        }
        AppLogger.w('Upscale image failed: ${e.message}', 'NAIEnhancement');
        throw Exception('图像放大失败: ${_mapDioError(e)}');
      }
      AppLogger.w(
        'Upscale v2 rejected with $status, falling back to legacy format',
        'NAIEnhancement',
      );
      // 不 await 时 finally 会在回退请求完成前释放租约
      mayHaveBilled = false;
      return await _upscaleImageLegacy(
        upload,
        scale: scale,
        onProgress: onProgress,
        onRequestAttempted: () => mayHaveBilled = true,
        onUnbilledError: () => mayHaveBilled = false,
      );
    } finally {
      activity.release(mayHaveBilled: mayHaveBilled);
    }
  }

  Future<Uint8List> _upscaleImageLegacy(
    Uint8List image, {
    required int scale,
    void Function(int, int)? onProgress,
    void Function()? onRequestAttempted,
    void Function()? onUnbilledError,
  }) async {
    try {
      final (width, height) = await _readImageSize(image);

      onRequestAttempted?.call();
      final response = await _dio.post(
        _endpointService.mainUrl(ApiConstants.upscaleEndpoint),
        data: {
          'image': base64Encode(image),
          'scale': scale,
          'width': width,
          'height': height,
        },
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'Accept': 'application/x-zip-compressed'},
        ),
        onReceiveProgress: onProgress,
      );

      return await _extractUpscaleResult(response.data as Uint8List);
    } on DioException catch (e) {
      if (isDefinitelyUnbilledDioError(e)) {
        onUnbilledError?.call();
      }
      AppLogger.w('Legacy upscale failed: ${e.message}', 'NAIEnhancement');
      throw Exception('图像放大失败: ${_mapDioError(e)}');
    }
  }

  static Future<(int, int)> _readImageSize(Uint8List image) async {
    final size = await DecodedImageSize.read(image);
    if (size == null) {
      throw Exception('无法解析图像尺寸');
    }
    return size;
  }

  // 端点可能直接返回图片字节，也可能返回 ZIP
  Future<Uint8List> _extractUpscaleResult(Uint8List raw) async {
    if (DecodedImageSize.readHeader(raw) != null) return raw;
    final images = await ZipUtils.extractAllImagesAsync(raw);
    if (images.isEmpty) {
      throw Exception('No images found in upscale response');
    }
    return images.first;
  }

  /// 官网图像端点共用的 multipart 布局：图片分块在前，`request` JSON 在后。
  ///
  /// JSON 里对应的图片字段写成分块名，字节只在分块里出现一次。
  static BrowserMultipartBody _buildImageToolMultipart(
    Uint8List image,
    Map<String, dynamic> request,
  ) {
    return BrowserMultipartBody.encode([
      BrowserMultipartPart(
        name: 'image',
        bytes: image,
        filename: 'blob',
        contentType: 'image/png',
      ),
      BrowserMultipartPart(
        name: 'request',
        bytes: utf8.encode(encodeJsCompatibleJson(request)),
        filename: 'blob',
        contentType: 'application/json',
      ),
    ]);
  }

  // ==================== Vibe Transfer API ====================
  Future<String> encodeVibe(
    Uint8List image, {
    required String model,
    double informationExtracted = 1.0,
  }) async {
    final upload = await ExifOrientation.bakeToPngAsync(image);
    final activity = _networkActivity.acquire(
      CriticalNetworkActivityType.vibeEncoding,
    );
    var mayHaveBilled = false;
    try {
      final body = _buildImageToolMultipart(upload, <String, dynamic>{
        'image': 'image',
        'information_extracted': informationExtracted,
        'model': model,
      });

      mayHaveBilled = true;
      final response = await _dio.post(
        _endpointService.imageUrl(ApiConstants.encodeVibeEndpoint),
        data: body.bytes,
        options: Options(
          responseType: ResponseType.bytes,
          contentType: body.contentType,
        ),
      );

      return base64Encode(response.data as Uint8List);
    } on DioException catch (e) {
      if (isDefinitelyUnbilledDioError(e)) {
        mayHaveBilled = false;
      }
      AppLogger.w('Encode vibe failed: ${e.message}', 'NAIEnhancement');
      throw Exception('Vibe编码失败: ${_mapDioError(e)}');
    } finally {
      activity.release(mayHaveBilled: mayHaveBilled);
    }
  }

  // ==================== 图像增强 API ====================

  /// 只有背景移除返回多张命名结果；不在表里的工具只取第一张。
  static const Map<String, List<DirectorResultVariant>>
  _resultVariantsByReqType = {
    _reqTypeBgRemoval: [
      DirectorResultVariant.masked,
      DirectorResultVariant.generated,
      DirectorResultVariant.blend,
    ],
  };

  Future<DirectorToolOutput> augmentImage(
    Uint8List image, {
    required String reqType,
    String? prompt,
    int defry = 0,
  }) async {
    final upload = await ExifOrientation.bakeToPngAsync(image);
    final activity = _networkActivity.acquire(
      CriticalNetworkActivityType.directorTool,
    );
    var mayHaveBilled = false;
    try {
      final (width, height) = await _readImageSize(upload);

      // 官网只有上色与表情工具带提示词和 defry，上色的空提示词也照发。
      final hasPromptControls =
          reqType == _reqTypeColorize || reqType == _reqTypeEmotion;
      final body = _buildImageToolMultipart(upload, <String, dynamic>{
        'req_type': reqType,
        'use_new_shared_trial': true,
        if (hasPromptControls) 'prompt': prompt ?? '',
        if (hasPromptControls) 'defry': defry.clamp(0, 5),
        'width': width,
        'height': height,
        'image': 'image',
      });

      mayHaveBilled = true;
      final response = await _dio.post(
        _endpointService.imageUrl(ApiConstants.augmentImageEndpoint),
        data: body.bytes,
        options: Options(
          responseType: ResponseType.bytes,
          contentType: body.contentType,
        ),
      );

      final images = await ZipUtils.extractAllImagesAsync(
        response.data as Uint8List,
      );
      if (images.isEmpty) {
        throw Exception('No images found in augment response');
      }

      final variants = _resultVariantsByReqType[reqType];
      final expectedCount = variants?.length ?? 1;
      if (images.length != expectedCount) {
        AppLogger.w(
          'Augment $reqType returned ${images.length} images, '
              'expected $expectedCount',
          'NAIEnhancement',
        );
      }
      if (variants == null) return DirectorToolOutput.single(images.first);
      return DirectorToolOutput.labelled(images, variants: variants);
    } on DioException catch (e) {
      if (isDefinitelyUnbilledDioError(e)) {
        mayHaveBilled = false;
      }
      AppLogger.w('Augment image failed: ${e.message}', 'NAIEnhancement');
      throw Exception('图像增强失败: ${_mapDioError(e)}');
    } finally {
      activity.release(mayHaveBilled: mayHaveBilled);
    }
  }

  Future<DirectorToolOutput> fixEmotion(
    Uint8List image, {
    required String prompt,
    int defry = 0,
  }) => augmentImage(
    image,
    reqType: _reqTypeEmotion,
    prompt: prompt,
    defry: defry,
  );

  Future<DirectorToolOutput> removeBackground(Uint8List image) =>
      augmentImage(image, reqType: _reqTypeBgRemoval);

  Future<DirectorToolOutput> colorize(
    Uint8List image, {
    String? prompt,
    int defry = 0,
  }) => augmentImage(
    image,
    reqType: _reqTypeColorize,
    prompt: prompt,
    defry: defry,
  );

  Future<DirectorToolOutput> declutter(Uint8List image) =>
      augmentImage(image, reqType: _reqTypeDeclutter);

  Future<DirectorToolOutput> extractLineArt(Uint8List image) =>
      augmentImage(image, reqType: _reqTypeLineArt);

  Future<DirectorToolOutput> toSketch(Uint8List image) =>
      augmentImage(image, reqType: _reqTypeSketch);

  // ==================== 图像标注 API ====================
  Future<dynamic> annotateImage(
    Uint8List image, {
    required String annotateType,
  }) async {
    try {
      final response = await _dio.post(
        _endpointService.imageUrl(ApiConstants.annotateImageEndpoint),
        data: {'image': base64Encode(image), 'req_type': annotateType},
        options: Options(
          responseType: annotateType == _annotateTypeWd
              ? ResponseType.json
              : ResponseType.bytes,
        ),
      );

      return annotateType == _annotateTypeWd
          ? response.data
          : response.data as Uint8List;
    } on DioException catch (e) {
      AppLogger.w('Annotate image failed: ${e.message}', 'NAIEnhancement');
      throw Exception('图像标注失败: ${_mapDioError(e)}');
    }
  }

  String _mapDioError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return '请求超时';
      case DioExceptionType.connectionError:
        return '网络连接错误';
      case DioExceptionType.badResponse:
        final statusCode = e.response?.statusCode;
        final responseData = e.response?.data;
        String? detail;
        if (responseData is String) {
          detail = responseData;
        } else if (responseData is List<int>) {
          try {
            final text = utf8.decode(responseData, allowMalformed: true);
            final json = jsonDecode(text);
            if (json is Map && json.containsKey('message')) {
              detail = json['message'] as String?;
            } else {
              detail = text;
            }
          } catch (_) {
            detail = String.fromCharCodes(responseData);
          }
        } else if (responseData != null) {
          detail = jsonEncode(responseData);
        }
        return detail == null || detail.isEmpty
            ? '服务器返回错误: $statusCode'
            : '服务器返回错误: $statusCode ($detail)';
      default:
        return e.message ?? '未知错误';
    }
  }

  Future<Map<String, dynamic>> getImageTags(Uint8List image) async =>
      await annotateImage(image, annotateType: _annotateTypeWd)
          as Map<String, dynamic>;

  Future<Uint8List> extractCannyEdge(Uint8List image) async =>
      await annotateImage(image, annotateType: _annotateTypeCanny) as Uint8List;

  Future<Uint8List> generateDepthMap(Uint8List image) async =>
      await annotateImage(image, annotateType: _annotateTypeDepth) as Uint8List;

  Future<Uint8List> extractPose(Uint8List image) async =>
      await annotateImage(image, annotateType: _annotateTypeOpenpose)
          as Uint8List;
}

/// NAIImageEnhancementApiService Provider
@riverpod
NAIImageEnhancementApiService naiImageEnhancementApiService(Ref ref) {
  final dio = ref.watch(dioClientProvider);
  final endpointService = ref.watch(naiApiEndpointServiceProvider);
  return NAIImageEnhancementApiService(dio, endpointService);
}
