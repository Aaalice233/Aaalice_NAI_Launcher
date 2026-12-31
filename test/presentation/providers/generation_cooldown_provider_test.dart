import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/generation_rate_limit_provider.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_generation_pacer.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';

import '../../helpers/memory_local_storage.dart';

void main() {
  late MemoryLocalStorage storage;

  late double jitter;

  setUp(() {
    storage = MemoryLocalStorage();
    jitter = 0;
  });

  void setLimit({required bool enabled, int seconds = 10}) {
    storage.values[StorageKeys.protectionLimitGenerationInterval] = enabled;
    storage.values[StorageKeys.protectionGenerationIntervalSeconds] = seconds;
  }

  void drive(void Function(FakeAsync async, ProviderContainer container) body) {
    fakeAsync((async) {
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          authNotifierProvider.overrideWith(_AuthenticatedAuthNotifier.new),
          naiGenerationPacerClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 7, 27, 12).add(async.elapsed),
          ),
          naiGenerationPacerJitterProvider.overrideWithValue(() => jitter),
        ],
      );
      try {
        body(async, container);
      } finally {
        container.dispose();
        async.flushMicrotasks();
      }
    });
  }

  Object startRequest(ProviderContainer container) {
    final request = Object();
    unawaited(
      container
          .read(naiGenerationPacerProvider)
          .takeTurn(request, CancelToken()),
    );
    return request;
  }

  void endRequest(ProviderContainer container, Object request) => container
      .read(naiGenerationPacerProvider)
      .endTurn(request, restartsInterval: true);

  GenerationCooldownState cooldownOf(ProviderContainer container) =>
      container.read(generationCooldownProvider);

  bool canStart(ProviderContainer container) =>
      container.read(generationCooldownProvider.notifier).canStartGeneration();

  test('倒计时从生图结束开始，过了设定秒数才能再开始', () {
    setLimit(enabled: true);
    drive((async, container) {
      container.listen(generationCooldownProvider, (_, _) {});
      final request = startRequest(container);
      async.elapse(const Duration(seconds: 30));
      expect(cooldownOf(container).isActive, isFalse);

      endRequest(container, request);
      expect(cooldownOf(container).remainingSeconds, 10);
      expect(canStart(container), isFalse);

      async.elapse(const Duration(milliseconds: 9500));
      expect(cooldownOf(container).remainingSeconds, 1);
      expect(canStart(container), isFalse);

      async.elapse(const Duration(milliseconds: 500));
      expect(cooldownOf(container).isActive, isFalse);
      expect(canStart(container), isTrue);
    });
  });

  test('倒计时包含随机加长的部分，归零的同一刻放行等待的请求', () {
    setLimit(enabled: true);
    jitter = 0.5;
    drive((async, container) {
      final countdown = <int>[];
      container.listen(
        generationCooldownProvider.select((state) => state.remainingSeconds),
        (_, seconds) => countdown.add(seconds),
      );
      endRequest(container, startRequest(container));
      var hasTurn = false;
      container
          .read(naiGenerationPacerProvider)
          .takeTurn(Object(), CancelToken())
          .then((_) => hasTurn = true);

      async.elapse(const Duration(milliseconds: 10999));
      expect(hasTurn, isFalse);
      expect(canStart(container), isFalse);

      async.elapse(const Duration(milliseconds: 1));
      expect(hasTurn, isTrue);
      expect(canStart(container), isTrue);
      expect(countdown, [
        for (var seconds = 11; seconds >= 0; seconds--) seconds,
      ]);
    });
  });

  test('只看限制生图频率自己的开关，不看保护模式', () {
    for (final protectionMode in [false, true]) {
      for (final limited in [false, true]) {
        storage = MemoryLocalStorage()
          ..values[StorageKeys.protectionMode] = protectionMode;
        setLimit(enabled: limited, seconds: 30);
        drive((async, container) {
          endRequest(container, startRequest(container));

          expect(
            cooldownOf(container).remainingSeconds,
            limited ? 30 : 0,
            reason: '保护模式 $protectionMode，限制生图频率 $limited',
          );
        });
      }
    }
  });

  test('生图刚结束时打开限制或改间隔，倒计时立即跟上', () {
    setLimit(enabled: false);
    drive((async, container) {
      container.listen(generationCooldownProvider, (_, _) {});
      endRequest(container, startRequest(container));
      expect(cooldownOf(container).isActive, isFalse);

      final limit = container.read(generationRateLimitProvider.notifier);
      limit.setEnabled(true);
      async.flushMicrotasks();
      expect(cooldownOf(container).remainingSeconds, 10);

      limit.setIntervalSeconds(4);
      async.flushMicrotasks();
      expect(cooldownOf(container).remainingSeconds, 4);

      limit.setEnabled(false);
      async.flushMicrotasks();
      expect(cooldownOf(container).isActive, isFalse);
    });
  });

  test('重启后接着上次生图结束的时间倒数', () {
    setLimit(enabled: true, seconds: 20);
    storage.values[StorageKeys.generationLastEndedAt] = DateTime.utc(
      2026,
      7,
      27,
      11,
      59,
      53,
    ).millisecondsSinceEpoch;
    drive((async, container) {
      expect(cooldownOf(container).remainingSeconds, 13);
    });
  });

  test('间隔执行者重建后倒计时接着走', () {
    setLimit(enabled: true);
    drive((async, container) {
      container.listen(generationCooldownProvider, (_, _) {});
      endRequest(container, startRequest(container));
      async.flushMicrotasks();

      container.invalidate(naiGenerationPacerProvider);
      expect(cooldownOf(container).remainingSeconds, 10);

      async.elapse(const Duration(seconds: 3));
      expect(cooldownOf(container).remainingSeconds, 7);
    });
  });

  test('有请求在等间隔时标记为等待中，发出后清除', () {
    setLimit(enabled: true);
    drive((async, container) {
      container.listen(generationCooldownProvider, (_, _) {});
      endRequest(container, startRequest(container));

      startRequest(container);
      expect(cooldownOf(container).isHoldingRequest, isTrue);

      async.elapse(const Duration(seconds: 10));
      expect(cooldownOf(container).isHoldingRequest, isFalse);
    });
  });

  test('等待可用在间隔过后返回', () {
    setLimit(enabled: true);
    drive((async, container) {
      endRequest(container, startRequest(container));
      var available = false;
      container
          .read(generationCooldownProvider.notifier)
          .waitUntilAvailable()
          .then((_) => available = true);

      async.elapse(const Duration(milliseconds: 9900));
      expect(available, isFalse);

      async.elapse(const Duration(milliseconds: 250));
      expect(available, isTrue);
    });
  });

  test('间隔没过时再点生成会被拒绝', () {
    setLimit(enabled: true);
    drive((async, container) {
      endRequest(container, startRequest(container));

      GenerationOutcome? outcome;
      container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(const ImageParams(prompt: '1girl'))
          .then((value) => outcome = value);
      async.flushMicrotasks();

      expect(outcome, isA<GenerationCooldownActive>());
      expect(
        container.read(imageGenerationNotifierProvider).status,
        GenerationStatus.idle,
      );
    });
  });

  group('请求在等间隔时', () {
    void expectCancellable(
      ProviderContainer container, {
      required bool cancellable,
    }) => expect(container.read(generationCancellableProvider), cancellable);

    // 智能体与 Krita 取消时，生成页可能不在前台，没有界面监听这个状态
    for (final watched in [true, false]) {
      final audience = watched ? '界面在监听' : '没有界面监听';
      test('$audience：没开允许取消生成也能取消，发出后就不能了', () {
        setLimit(enabled: true);
        drive((async, container) {
          if (watched) {
            container.listen(generationCancellableProvider, (_, _) {});
          }
          endRequest(container, startRequest(container));
          expectCancellable(container, cancellable: false);

          startRequest(container);
          async.flushMicrotasks();
          expectCancellable(container, cancellable: true);

          async.elapse(const Duration(seconds: 10));
          expectCancellable(container, cancellable: false);
        });
      });
    }

    test('开了允许取消生成时一直能取消', () {
      setLimit(enabled: true);
      storage.values[StorageKeys.generationCancelAllowed] = true;
      drive((async, container) {
        expectCancellable(container, cancellable: true);
      });
    });
  });
}

class _AuthenticatedAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}
