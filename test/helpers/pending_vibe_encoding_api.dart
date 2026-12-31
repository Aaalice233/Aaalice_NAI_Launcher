import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';

typedef VibeEncodingRequest = ({
  Uint8List image,
  String model,
  double informationExtracted,
  Completer<String> response,
});

/// 记录每次付费编码请求，由测试决定何时返回。
class PendingVibeEncodingApi extends NAIImageEnhancementApiService {
  PendingVibeEncodingApi() : super(Dio());

  final requests = <VibeEncodingRequest>[];

  @override
  Future<String> encodeVibe(
    Uint8List image, {
    required String model,
    double informationExtracted = 1.0,
  }) {
    final response = Completer<String>();
    requests.add((
      image: image,
      model: model,
      informationExtracted: informationExtracted,
      response: response,
    ));
    return response.future;
  }
}
