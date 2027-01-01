import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/services/android_foreground_task_service.dart';
import 'package:nai_launcher/core/services/pixel_snap/pixel_snap_options.dart';
import 'package:nai_launcher/core/services/pixel_snap/pixel_snap_progress.dart';
import 'package:nai_launcher/core/services/pixel_snap/pixel_snap_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/director/director_tool_output.dart';
import 'package:nai_launcher/data/models/director/director_tool_type.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/director_tools_notifier.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';

import '../../helpers/recording_foreground_service.dart';
import '../../helpers/recording_image_registrar.dart';

final _imageA = _png(16);
final _imageB = _png(24);
final _result = Uint8List.fromList([9, 8, 7]);
final _pixelSnapOutput = PixelSnapOutput(
  pngBytes: _result,
  snappedWidth: 4,
  snappedHeight: 4,
  outputWidth: 4,
  outputHeight: 4,
  pitchX: 4,
  pitchY: 4,
  paletteSize: 2,
  downscaledForAnalysis: false,
);

Uint8List _png(int size) => img.encodePng(img.Image(width: size, height: size));

void main() {
  late _PendingApi api;
  late RecordingImageRegistrar registrar;
  late _PendingPixelSnap pixelSnap;
  late RecordingForegroundService android;
  late ProviderContainer container;
  late DirectorToolsNotifier notifier;

  setUp(() {
    api = _PendingApi();
    registrar = RecordingImageRegistrar();
    pixelSnap = _PendingPixelSnap();
    android = RecordingForegroundService();
    container = ProviderContainer(
      overrides: [
        authNotifierProvider.overrideWith(_Authenticated.new),
        naiImageEnhancementApiServiceProvider.overrideWithValue(api),
        subscriptionNotifierProvider.overrideWith(_IdleSubscription.new),
        imageGenerationNotifierProvider.overrideWith(() => registrar),
        pixelSnapServiceProvider.overrideWithValue(pixelSnap),
        androidForegroundTaskServiceProvider.overrideWithValue(android.service),
      ],
    );
    addTearDown(container.dispose);
    notifier = container.read(directorToolsNotifierProvider.notifier);
  });

  DirectorToolsState read() => container.read(directorToolsNotifierProvider);

  /// 与页面一样，有结果时登记进历史和图库。
  Future<void> run() {
    final request = read();
    return notifier.runTool(
      request,
      adopt: () => notifier.registerResult(request),
    );
  }

  test('上一次还没返回时再运行不发请求，返回后可以再运行', () async {
    await notifier.init(_imageA);
    final first = run();
    await pumpEventQueue();
    unawaited(run());
    await pumpEventQueue();
    expect(api.requests, hasLength(1));
    expect(read().isRunning, isTrue);

    api.requests.single.complete(DirectorToolOutput.single(_result));
    await first;
    expect(read().result, _result);
    expect(registrar.saved, [_result]);

    final second = run();
    await pumpEventQueue();
    expect(api.requests, hasLength(2));
    api.requests.last.completeError(StateError('rejected'));
    await second;
    expect(read().error, contains('rejected'));

    final retry = run();
    await pumpEventQueue();
    expect(api.requests, hasLength(3));
    api.requests.last.complete(DirectorToolOutput.single(_result));
    await retry;
  });

  test('运行中用同一张图重新打开，接着等原来的结果', () async {
    await notifier.init(_imageA);
    notifier
      ..selectTool(DirectorToolType.colorize)
      ..updatePrompt('red hair');
    final first = run();
    await pumpEventQueue();

    await notifier.init(Uint8List.fromList(_imageA));
    expect(read().isRunning, isTrue);
    expect(read().colorizeParams.prompt, 'red hair');
    unawaited(run());
    await pumpEventQueue();
    expect(api.requests, hasLength(1));

    api.requests.single.complete(DirectorToolOutput.single(_result));
    await first;
    expect(read().isRunning, isFalse);
    expect(read().result, _result);
    expect(registrar.saved, [_result]);
  });

  test('运行中切换工具或改提示词，登记仍用发起时的那份', () async {
    await notifier.init(_imageA);
    notifier
      ..selectTool(DirectorToolType.colorize)
      ..updatePrompt('red hair');
    final first = run();
    await pumpEventQueue();
    notifier
      ..updatePrompt('blue hair')
      ..selectTool(DirectorToolType.fixEmotion)
      ..updatePrompt('tears');

    api.requests.single.complete(DirectorToolOutput.single(_result));
    await first;
    expect(registrar.prompts, ['red hair']);
    expect(read().registration?.tool, DirectorToolType.colorize);
  });

  test('运行中换一张图打开：不能重复付费，旧结果只进图库', () async {
    await notifier.init(_imageA);
    notifier
      ..selectTool(DirectorToolType.colorize)
      ..updatePrompt('red hair');
    final first = run();
    await pumpEventQueue();

    await notifier.init(_imageB);
    expect(read().isRunning, isTrue);
    expect(read().selectedTool, DirectorToolType.removeBackground);
    unawaited(run());
    await pumpEventQueue();
    expect(api.requests, hasLength(1));

    api.requests.single.complete(DirectorToolOutput.single(_result));
    await first;
    expect(read().sourceImage, _imageB);
    expect(read().isRunning, isFalse);
    expect(read().result, isNull);
    expect(registrar.saved, [_result]);
    expect(registrar.prompts, ['red hair']);

    final second = run();
    await pumpEventQueue();
    expect(api.requests, hasLength(2));
    api.requests.last.complete(DirectorToolOutput.single(_result));
    await second;
    expect(read().result, _result);
  });

  test('安卓：运行中换了图，前台服务也持有到旧结果写完盘', () async {
    final writing = registrar.writing = Completer<void>();
    await notifier.init(_imageA);
    final first = run();
    await pumpEventQueue();
    await notifier.init(_imageB);
    api.requests.single.complete(DirectorToolOutput.single(_result));
    await pumpEventQueue();
    expect(registrar.saved, [_result]);
    expect(android.calls, ['start imageProcessing']);

    writing.complete();
    await first;
    expect(android.calls, ['start imageProcessing', 'stop']);
  });

  test('运行中换图后旧请求失败，新图不显示它的错误并恢复可用', () async {
    await notifier.init(_imageA);
    final first = run();
    await pumpEventQueue();
    await notifier.init(_imageB);

    api.requests.single.completeError(StateError('rejected'));
    await first;
    expect(read().isRunning, isFalse);
    expect(read().error, isNull);
    expect(registrar.saved, isEmpty);
  });

  test('换过图后再打开原来那张，也不会把旧结果写到页面上', () async {
    await notifier.init(_imageA);
    final first = run();
    await pumpEventQueue();
    await notifier.init(_imageB);
    await notifier.init(_imageA);
    expect(read().sourceImage, _imageA);
    expect(read().isRunning, isTrue);

    api.requests.single.complete(DirectorToolOutput.single(_result));
    await first;
    expect(read().isRunning, isFalse);
    expect(read().result, isNull);
    expect(registrar.saved, [_result]);
  });

  for (final (name, moveOn) in <(String, Future<void> Function())>[
    ('换一张图打开', () => notifier.init(_imageB)),
    ('再次运行', () async => unawaited(run())),
  ]) {
    test('结果写盘期间$name，不受阻塞，也收不到旧结果的提示', () async {
      await notifier.init(_imageA);
      final first = run();
      await pumpEventQueue();
      final writing = registrar.writing = Completer<void>();
      api.requests.single.complete(DirectorToolOutput.single(_result));
      await pumpEventQueue();
      expect(read().result, _result);

      registrar.writing = null;
      await moveOn();
      if (!read().isRunning) unawaited(run());
      await pumpEventQueue();
      expect(api.requests, hasLength(2));

      writing.complete();
      await first;
      expect(registrar.saved, [_result]);
      expect(read().registration, isNull);

      api.requests.last.complete(DirectorToolOutput.single(_result));
      await pumpEventQueue();
      expect(registrar.saved, hasLength(2));
      expect(read().registration?.succeeded, isTrue);
    });
  }

  test('结果写盘期间用同一张图重新打开，保留结果并收到提示；写完再打开才重置', () async {
    await notifier.init(_imageA);
    final first = run();
    await pumpEventQueue();
    final writing = registrar.writing = Completer<void>();
    api.requests.single.complete(DirectorToolOutput.single(_result));
    await pumpEventQueue();

    await notifier.init(Uint8List.fromList(_imageA));
    expect(read().result, _result);
    writing.complete();
    await first;
    expect(read().registration?.succeeded, isTrue);

    await notifier.init(_imageA);
    expect(read().result, isNull);
    expect(read().registration, isNull);
  });

  test('结果写盘期间把结果换成源图，再打开原图时重新开始', () async {
    await notifier.init(_imageA);
    final first = run();
    await pumpEventQueue();
    final writing = registrar.writing = Completer<void>();
    api.requests.single.complete(DirectorToolOutput.single(_result));
    await pumpEventQueue();
    notifier.applyResultAsSource();

    await notifier.init(_imageA);
    expect(read().sourceImage, _imageA);
    writing.complete();
    await first;
    expect(read().registration, isNull);
  });

  test('本机工具运行中换图会取消，来不及停下的结果也不写到新图上', () async {
    await notifier.init(_imageA);
    notifier.selectTool(DirectorToolType.pixelSnap);
    final first = run();
    await pumpEventQueue();
    expect(pixelSnap.cancellation?.isCancelled, isFalse);
    await notifier.init(_imageB);
    expect(pixelSnap.cancellation?.isCancelled, isTrue);
    pixelSnap.output.complete(_pixelSnapOutput);
    await first;

    expect(read().sourceImage, _imageB);
    expect(read().isRunning, isFalse);
    expect(read().result, isNull);
    expect(read().progress, isNull);
    expect(read().error, isNull);
    expect(registrar.saved, isEmpty);
  });

  test('没登录被拦下时不会重复登记上一次的结果', () async {
    await notifier.init(_imageA);
    final first = run();
    await pumpEventQueue();
    api.requests.single.complete(DirectorToolOutput.single(_result));
    await first;
    (container.read(authNotifierProvider.notifier) as _Authenticated).logOut();

    unawaited(run());
    await pumpEventQueue();
    expect(api.requests, hasLength(1));
    expect(registrar.saved, [_result]);
  });
}

class _Authenticated extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);

  void logOut() => state = const AuthState(status: AuthStatus.unauthenticated);
}

class _IdleSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();

  @override
  void schedulePostBillingRefresh({
    Duration delay = SubscriptionNotifier.postBillingRefreshDelay,
  }) {}
}

class _PendingApi extends NAIImageEnhancementApiService {
  _PendingApi() : super(Dio());

  final requests = <Completer<DirectorToolOutput>>[];

  @override
  Future<DirectorToolOutput> augmentImage(
    Uint8List image, {
    required String reqType,
    String? prompt,
    int defry = 0,
  }) {
    final request = Completer<DirectorToolOutput>();
    requests.add(request);
    return request.future;
  }
}

class _PendingPixelSnap extends PixelSnapService {
  final output = Completer<PixelSnapOutput>();
  PixelSnapCancellation? cancellation;

  @override
  Future<PixelSnapOutput> run(
    Uint8List pngBytes,
    PixelSnapOptions options, {
    void Function(PixelSnapProgress)? onProgress,
    PixelSnapCancellation? cancellation,
  }) {
    this.cancellation = cancellation;
    return output.future;
  }
}
