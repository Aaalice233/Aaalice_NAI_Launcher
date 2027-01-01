import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/services/android_foreground_task_service.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/director/director_tool_output.dart';
import 'package:nai_launcher/data/models/director/director_tool_type.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/director_tools_notifier.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';

import '../../helpers/recording_foreground_service.dart';

void main() {
  test('Director Tools 成本估算统一复用 AnlasCalculator', () {
    const width = 1280;
    const height = 960;

    for (final tool in DirectorToolType.values) {
      final state = DirectorToolsState(
        selectedTool: tool,
        imageWidth: width,
        imageHeight: height,
      );
      if (tool.runsLocally) {
        expect(state.estimatedAnlasCost(), 0, reason: tool.name);
        expect(
          state.estimatedAnlasCost(isOpus: true),
          0,
          reason: '${tool.name} Opus',
        );
        continue;
      }
      final isBackgroundRemoval = tool == DirectorToolType.removeBackground;

      expect(
        state.estimatedAnlasCost(),
        AnlasCalculator.calculateAugmentCost(
          width: width,
          height: height,
          isBgRemoval: isBackgroundRemoval,
        ),
        reason: tool.name,
      );
      expect(
        state.estimatedAnlasCost(isOpus: true),
        AnlasCalculator.calculateAugmentCost(
          width: width,
          height: height,
          isBgRemoval: isBackgroundRemoval,
          isOpus: true,
        ),
        reason: '${tool.name} Opus',
      );
    }
  });

  test('背景移除按次计价 3×基础价+5，Opus 也不免费', () {
    for (final (width, height, expected) in [
      (512, 768, 29),
      (832, 1216, 65),
      (1024, 1536, 95),
    ]) {
      for (final isOpus in [false, true]) {
        final state = DirectorToolsState(
          imageWidth: width,
          imageHeight: height,
        );
        expect(
          state.estimatedAnlasCost(isOpus: isOpus),
          expected,
          reason: '${width}x$height Opus=$isOpus',
        );
      }
    }
    const declutter = DirectorToolsState(
      selectedTool: DirectorToolType.declutter,
      imageWidth: 1024,
      imageHeight: 1024,
    );
    expect(declutter.estimatedAnlasCost(isOpus: true), 0);
    expect(declutter.estimatedAnlasCost(), greaterThan(0));
  });

  for (final status in [AuthStatus.unauthenticated, AuthStatus.loading]) {
    test('Director Tools 在 $status 时不上传且保持业务状态', () async {
      final apiService = _RecordingEnhancementApiService();
      final container = _createContainer(apiService, status);
      addTearDown(container.dispose);
      final notifier = container.read(directorToolsNotifierProvider.notifier);
      final source = Uint8List.fromList([1, 2, 3]);
      await notifier.init(source);
      notifier
        ..selectTool(DirectorToolType.colorize)
        ..updatePrompt('keep prompt')
        ..selectTool(DirectorToolType.removeBackground);
      final before = container.read(directorToolsNotifierProvider);

      await notifier.runTool(before);

      final after = container.read(directorToolsNotifierProvider);
      expect(apiService.uploadCalls, 0);
      expect(after.isRunning, isFalse);
      expect(after.sourceImage, same(before.sourceImage));
      expect(after.colorizeParams, before.colorizeParams);
      expect(after.colorizeParams.prompt, 'keep prompt');
      expect(after.emotionParams, before.emotionParams);
      expect(after.selectedEmotion, before.selectedEmotion);
      expect(after.selectedTool, before.selectedTool);
      expect(after.result, before.result);
      expect(after.error, before.error);
      expect(
        container.read(authPromptRequestProvider)?.reason,
        AuthPromptReason.directorTools,
      );
    });
  }

  test('本地工具未登录也直接放行，不弹登录提示', () async {
    final apiService = _RecordingEnhancementApiService();
    final container = _createContainer(apiService, AuthStatus.unauthenticated);
    addTearDown(container.dispose);
    final notifier = container.read(directorToolsNotifierProvider.notifier);
    await notifier.init(Uint8List.fromList([1, 2, 3]));
    notifier.selectTool(DirectorToolType.pixelSnap);

    await notifier.runTool(container.read(directorToolsNotifierProvider));

    final after = container.read(directorToolsNotifierProvider);
    expect(apiService.uploadCalls, 0);
    expect(container.read(authPromptRequestProvider), isNull);
    // 源图是三个字节的垃圾，本机引擎解码失败收尾；有 error 就说明门禁没拦住它。
    expect(after.error, isNotNull);
    expect(after.isRunning, isFalse);
  });

  test('Director Tools 登录后保留成功调用路径', () async {
    final apiService = _RecordingEnhancementApiService();
    final container = _createContainer(apiService, AuthStatus.authenticated);
    addTearDown(container.dispose);
    final notifier = container.read(directorToolsNotifierProvider.notifier);
    await notifier.init(Uint8List.fromList([1, 2, 3]));

    await notifier.runTool(container.read(directorToolsNotifierProvider));

    final state = container.read(directorToolsNotifierProvider);
    expect(apiService.uploadCalls, 1);
    expect(state.isRunning, isFalse);
    expect(state.result, Uint8List.fromList([9, 8, 7]));
    expect(state.error, isNull);
    expect(container.read(authPromptRequestProvider), isNull);
  });

  group('安卓切到后台', () {
    Future<List<String>> run({
      AuthStatus status = AuthStatus.authenticated,
      DirectorToolType tool = DirectorToolType.removeBackground,
      Object? failure,
      Uint8List? source,
    }) async {
      final android = RecordingForegroundService();
      final apiService = _RecordingEnhancementApiService()
        ..failure = failure
        ..onUpload = () => android.calls.add('request');
      final container = _createContainer(
        apiService,
        status,
        foreground: android.service,
      );
      addTearDown(container.dispose);
      final notifier = container.read(directorToolsNotifierProvider.notifier);
      await notifier.init(source ?? Uint8List.fromList([1, 2, 3]));
      notifier.selectTool(tool);
      await notifier.runTool(
        container.read(directorToolsNotifierProvider),
        adopt: () async {
          await pumpEventQueue();
          android.calls.add('saved');
        },
      );
      return android.calls;
    }

    test('前台服务持有到结果登记完成，请求失败也释放', () async {
      expect(await run(), [
        'start imageProcessing',
        'request',
        'saved',
        'stop',
      ]);
      expect(await run(failure: StateError('rejected')), [
        'start imageProcessing',
        'request',
        'stop',
      ]);
    });

    test('未登录和本机工具不启动前台服务', () async {
      expect(await run(status: AuthStatus.unauthenticated), isEmpty);
      expect(await run(tool: DirectorToolType.pixelSnap), isEmpty);
    });

    test('本机工具不启动前台服务，结果照常登记', () async {
      final pixelArt = img.Image(width: 64, height: 64);
      for (final pixel in pixelArt) {
        final light = (pixel.x ~/ 8 + pixel.y ~/ 8).isEven;
        pixel.setRgb(light ? 230 : 20, light ? 200 : 40, light ? 60 : 160);
      }
      final calls = await run(
        tool: DirectorToolType.pixelSnap,
        source: img.encodePng(pixelArt),
      );
      expect(calls, ['saved']);
    });
  });
}

ProviderContainer _createContainer(
  _RecordingEnhancementApiService apiService,
  AuthStatus status, {
  AndroidForegroundTaskService? foreground,
}) {
  return ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(() => _TestAuthNotifier(status)),
      naiImageEnhancementApiServiceProvider.overrideWithValue(apiService),
      subscriptionNotifierProvider.overrideWith(_TestSubscriptionNotifier.new),
      if (foreground != null)
        androidForegroundTaskServiceProvider.overrideWithValue(foreground),
    ],
  );
}

class _TestAuthNotifier extends AuthNotifier {
  _TestAuthNotifier(this.authStatus);

  final AuthStatus authStatus;

  @override
  AuthState build() => AuthState(status: authStatus);
}

class _RecordingEnhancementApiService extends NAIImageEnhancementApiService {
  _RecordingEnhancementApiService() : super(Dio());

  int uploadCalls = 0;
  Object? failure;
  void Function()? onUpload;

  @override
  Future<DirectorToolOutput> removeBackground(Uint8List image) async {
    uploadCalls++;
    onUpload?.call();
    if (failure case final error?) throw error;
    return DirectorToolOutput.single(Uint8List.fromList([9, 8, 7]));
  }
}

class _TestSubscriptionNotifier extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();

  @override
  void schedulePostBillingRefresh({
    Duration delay = SubscriptionNotifier.postBillingRefreshDelay,
  }) {}
}
