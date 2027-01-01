import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/services/android_foreground_task_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';

import '../../../helpers/pending_vibe_encoding_api.dart';
import '../../../helpers/recording_foreground_service.dart';

const _model = ImageModels.animeDiffusionV45Full;

void main() {
  late PendingVibeEncodingApi api;
  late _CountingSubscription subscription;
  late RecordingForegroundService android;
  late GenerationParamsNotifier params;
  late NaiApiEndpointService endpoints;

  setUp(() {
    api = PendingVibeEncodingApi();
    android = RecordingForegroundService();
    subscription = _CountingSubscription();
    endpoints = NaiApiEndpointService();
    final container = ProviderContainer(
      overrides: [
        androidForegroundTaskServiceProvider.overrideWithValue(android.service),
        authNotifierProvider.overrideWith(_Authenticated.new),
        generationParamsNotifierProvider.overrideWith(_Params.new),
        naiApiEndpointServiceProvider.overrideWithValue(endpoints),
        naiImageEnhancementApiServiceProvider.overrideWithValue(api),
        subscriptionNotifierProvider.overrideWith(() => subscription),
      ],
    );
    addTearDown(container.dispose);
    params = container.read(generationParamsNotifierProvider.notifier);
  });

  Future<String?> encode({
    List<int> image = const [1, 2, 3],
    String model = _model,
    double informationExtracted = 0.7,
    void Function()? onRequest,
  }) => params.encodeVibeWithCache(
    Uint8List.fromList(image),
    model: model,
    informationExtracted: informationExtracted,
    onRequest: onRequest,
  );

  test('请求还没返回时再次编码同一张图，只发一次并拿到同一个结果', () async {
    final first = encode();
    final second = encode();
    await pumpEventQueue();
    final third = encode();
    await pumpEventQueue();
    expect(api.requests, hasLength(1));

    api.requests.single.response.complete('encoded');
    expect(await Future.wait([first, second, third]), [
      'encoded',
      'encoded',
      'encoded',
    ]);
    expect(await encode(), 'encoded');
    expect(api.requests, hasLength(1));
    expect(subscription.refreshes, 1);
  });

  test('等通知权限时加入和请求发出后加入的调用，都会收到已发出的通知', () async {
    final permission = Completer<void>();
    android.permission = permission;
    final sent = <String>[];
    final first = encode(onRequest: () => sent.add('first'));
    final second = encode(onRequest: () => sent.add('second'));
    await pumpEventQueue();
    expect(sent, isEmpty);
    expect(api.requests, isEmpty);

    permission.complete();
    await pumpEventQueue();
    expect(sent, ['first', 'second']);
    final third = encode(onRequest: () => sent.add('third'));
    await pumpEventQueue();
    expect(sent, ['first', 'second', 'third']);
    expect(api.requests, hasLength(1));

    api.requests.single.response.complete('encoded');
    expect(await Future.wait([first, second, third]), everyElement('encoded'));
  });

  test('图片、模型或信息提取不同时各发各的', () async {
    final results = [
      encode(),
      encode(image: [1, 2, 4]),
      encode(model: ImageModels.animeDiffusionV45Curated),
      encode(informationExtracted: 0.8),
    ];
    await pumpEventQueue();
    expect(api.requests, hasLength(4));

    for (final (index, request) in api.requests.indexed) {
      request.response.complete('encoded-$index');
    }
    expect(await Future.wait(results), [
      'encoded-0',
      'encoded-1',
      'encoded-2',
      'encoded-3',
    ]);
  });

  test('切换到另一个端点后不等旧端点的请求，同一端点内仍只发一次', () async {
    final old = encode();
    await pumpEventQueue();
    endpoints.setCurrent(
      const NaiApiEndpointConfig(
        mainBaseUrl: 'https://main.example.test',
        imageBaseUrl: 'https://image.example.test',
      ),
    );
    final switched = [encode(), encode()];
    await pumpEventQueue();
    expect(api.requests, hasLength(2));

    api.requests.first.response.completeError(StateError('timed out'));
    expect(await old, isNull);
    final joined = encode();
    await pumpEventQueue();
    expect(api.requests, hasLength(2));

    api.requests.last.response.complete('encoded');
    expect(await Future.wait([...switched, joined]), [
      'encoded',
      'encoded',
      'encoded',
    ]);
  });

  test('请求失败时等待的调用一起失败，不会自动重发；之后可以重试', () async {
    final waiting = [encode(), encode()];
    await pumpEventQueue();
    api.requests.single.response.completeError(StateError('rejected'));
    expect(await Future.wait(waiting), [null, null]);
    expect(api.requests, hasLength(1));

    final retry = encode();
    await pumpEventQueue();
    expect(api.requests, hasLength(2));
    api.requests.last.response.complete('encoded');
    expect(await retry, 'encoded');
  });

  test('编码途中点生成或保存到库，复用这次请求', () async {
    final image = Uint8List.fromList([1, 2, 3]);
    final vibe = VibeReference(
      displayName: 'raw',
      vibeEncoding: '',
      rawImageData: image,
      infoExtracted: 0.7,
      sourceType: VibeSourceType.rawImage,
    );
    final manual = encode();
    final forGeneration = params.ensureVibeReferencesEncoded([
      vibe,
    ], syncCurrentState: false);
    final forLibrary = params.prepareVibeForLibraryParamSave(
      vibe,
      strength: 0.6,
      infoExtracted: 0.7,
    );
    await pumpEventQueue();
    expect(api.requests, hasLength(1));

    api.requests.single.response.complete('encoded');
    expect(await manual, 'encoded');
    expect((await forGeneration).single.vibeEncoding, 'encoded');
    expect((await forLibrary)?.vibeEncoding, 'encoded');
  });
}

class _Authenticated extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _Params extends GenerationParamsNotifier {
  @override
  ImageParams build() => const ImageParams(model: _model);
}

class _CountingSubscription extends SubscriptionNotifier {
  int refreshes = 0;

  @override
  SubscriptionState build() => const SubscriptionState.initial();

  @override
  void schedulePostBillingRefresh({
    Duration delay = SubscriptionNotifier.postBillingRefreshDelay,
  }) => refreshes++;
}
