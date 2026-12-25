import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/generation_rate_limit_provider.dart';
import '../../../data/datasources/remote/nai_generation_pacer.dart';

class GenerationCooldownState {
  const GenerationCooldownState({
    this.remainingSeconds = 0,
    this.isHoldingRequest = false,
  });

  final int remainingSeconds;

  /// 有生图请求在等间隔结束，此时还没有发给 NovelAI。
  final bool isHoldingRequest;

  bool get isActive => remainingSeconds > 0;

  @override
  bool operator ==(Object other) =>
      other is GenerationCooldownState &&
      other.remainingSeconds == remainingSeconds &&
      other.isHoldingRequest == isHoldingRequest;

  @override
  int get hashCode => Object.hash(remainingSeconds, isHoldingRequest);
}

final generationCooldownProvider =
    NotifierProvider<GenerationCooldownNotifier, GenerationCooldownState>(
      GenerationCooldownNotifier.new,
    );

/// 把发送层的生图间隔变成界面倒计时；间隔本身由 [NaiGenerationPacer] 执行。
class GenerationCooldownNotifier extends Notifier<GenerationCooldownState> {
  static const _tickInterval = Duration(milliseconds: 250);

  late NaiGenerationPacer _pacer;
  Timer? _ticker;

  @override
  GenerationCooldownState build() {
    final pacer = _pacer = ref.watch(naiGenerationPacerProvider)
      ..addListener(_refresh);
    ref.listen(generationRateLimitProvider, (_, _) => _refresh());
    ref.onDispose(() {
      pacer.removeListener(_refresh);
      _stopTicker();
    });

    final initialState = _readState();
    _tickWhileActive(initialState);
    return initialState;
  }

  /// 间隔是否已过，现在能否发起新的生成。
  bool canStartGeneration() => _pacer.remaining == Duration.zero;

  Future<void> waitUntilAvailable() async {
    while (!canStartGeneration()) {
      await Future<void>.delayed(_tickInterval);
    }
  }

  GenerationCooldownState _readState() => GenerationCooldownState(
    remainingSeconds:
        (_pacer.remaining.inMicroseconds / Duration.microsecondsPerSecond)
            .ceil(),
    isHoldingRequest: _pacer.isHolding,
  );

  void _refresh() {
    final next = _readState();
    if (state != next) state = next;
    _tickWhileActive(next);
  }

  void _tickWhileActive(GenerationCooldownState current) {
    if (current.isActive) {
      _ticker ??= Timer.periodic(_tickInterval, (_) => _refresh());
    } else {
      _stopTicker();
    }
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }
}
