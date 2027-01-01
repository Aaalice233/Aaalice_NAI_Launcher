import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/presentation/providers/generation/vibe_reference_service.dart';

import '../../../helpers/recording_foreground_service.dart';

class _Storage extends Mock implements VibeLibraryStorageService {}

class _Api extends NAIImageEnhancementApiService {
  _Api(this._calls) : super(Dio());

  final List<String> _calls;
  Object? failure;

  @override
  Future<String> encodeVibe(
    Uint8List image, {
    required String model,
    double informationExtracted = 1.0,
  }) async {
    _calls.add('request');
    if (failure case final error?) throw error;
    return 'encoding-${image.first}';
  }
}

void main() {
  const model = ImageModels.animeDiffusionV4Full;
  late RecordingForegroundService android;
  late _Api api;
  late VibeReferenceService service;
  late bool authenticated;

  VibeReference raw(int id) => VibeReference(
    displayName: 'Vibe $id',
    vibeEncoding: '',
    rawImageData: Uint8List.fromList([id]),
    sourceType: VibeSourceType.rawImage,
  );

  setUp(() {
    android = RecordingForegroundService();
    api = _Api(android.calls);
    authenticated = true;
    service = VibeReferenceService(
      libraryStorage: _Storage(),
      enhancementApi: api,
      endpoints: NaiApiEndpointService(),
      foreground: android.service,
      requestEncodingAuthentication: () => authenticated,
      preparePostBillingRefresh: () {},
      schedulePostBillingRefresh: () {},
    );
  });

  Future<VibeEncodingResult> encode(int id) => service.encode(
    Uint8List.fromList([id]),
    model: model,
    informationExtracted: 0.7,
  );

  test('付费请求期间持有前台服务，失败也释放', () async {
    const held = ['start imageProcessing', 'request', 'stop'];
    expect((await encode(1)).encoding, 'encoding-1');
    expect(android.calls, held);

    android.calls.clear();
    api.failure = StateError('rejected');
    expect((await encode(2)).encoding, isNull);
    expect(android.calls, held);
  });

  test('缓存命中和未登录不启动前台服务', () async {
    await encode(1);
    android.calls.clear();
    await encode(1);
    authenticated = false;
    await encode(2);
    expect(android.calls, isEmpty);
  });

  test('保存到库时，编码过的结果还在缓存里就不启动前台服务', () async {
    await encode(1);
    android.calls.clear();
    final reference = raw(1).withEncodedVibe('old', model: 'another-model');
    final prepared = await service.runLibrarySave(
      [reference],
      model: model,
      informationExtracted: 0.7,
      save: () => service.prepareForLibrarySave(
        reference,
        model: model,
        strength: 0.6,
        informationExtracted: 0.7,
      ),
    );
    expect(prepared?.vibeEncoding, 'encoding-1');
    expect(android.calls, isEmpty);
  });

  test('生图时编码不改变通知文字', () async {
    final endGeneration = await android.service.acquire();
    final encoded = await service.ensureEncoded([raw(1)], model: model);
    expect(encoded.single.vibeEncoding, 'encoding-1');
    await endGeneration();
    expect(android.calls, ['start ai', 'request', 'stop']);
  });
}
