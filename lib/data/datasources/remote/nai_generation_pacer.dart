import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/storage_keys.dart';
import '../../../core/network/generation_rate_limit_provider.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/wait_jitter.dart';

/// Keeps generation requests apart by the user's minimum interval, counted
/// from the end of the previous request and lengthened at random.
///
/// While an interval is set, requests also never overlap.
class NaiGenerationPacer extends ChangeNotifier {
  NaiGenerationPacer({
    required Duration Function() readInterval,
    DateTime Function() now = DateTime.now,
    double Function() nextJitter = _noJitter,
    DateTime? lastEndedAt,
    Future<void> Function(DateTime endedAt)? persistEnd,
  }) : _readInterval = readInterval,
       _now = now,
       _nextJitter = nextJitter,
       _jitter = nextJitter(),
       _lastEndedAt = lastEndedAt,
       _persistEnd = persistEnd;

  static const _recheckInterval = Duration(milliseconds: 250);

  final Duration Function() _readInterval;
  final DateTime Function() _now;
  final double Function() _nextJitter;
  final Future<void> Function(DateTime endedAt)? _persistEnd;

  final Set<Object> _running = {};
  DateTime? _lastEndedAt;

  // Drawn once per interval: [remaining] is polled and must not jump. Kept as a
  // factor, so a changed setting still applies while waiting.
  double _jitter;
  int _heldCount = 0;
  bool _isDisposed = false;

  static double _noJitter() => 0;

  /// Whether a request is waiting for its turn and has not been sent yet.
  bool get isHolding => _heldCount > 0;

  /// How much of the interval is left; zero when a request may be sent.
  Duration get remaining {
    final interval = _readInterval();
    final endedAt = _lastEndedAt;
    if (interval <= Duration.zero || endedAt == null) return Duration.zero;
    final now = _now();
    // The clock was set back: count again instead of waiting for it to catch up.
    if (now.isBefore(endedAt)) _lastEndedAt = now;
    final left =
        WaitJitter.lengthen(interval, _jitter) - now.difference(_lastEndedAt!);
    return left.isNegative ? Duration.zero : left;
  }

  bool get _isOpen =>
      _readInterval() <= Duration.zero ||
      (_running.isEmpty && remaining == Duration.zero);

  /// Completes once [request] may be sent; it keeps the turn until [endTurn].
  Future<void> takeTurn(Object request, CancelToken cancelToken) async {
    if (_running.contains(request)) return;
    if (!_isOpen) {
      final held = Stopwatch()..start();
      _heldCount++;
      notifyListeners();
      try {
        do {
          await Future.any<void>([
            Future<void>.delayed(_untilNextCheck),
            cancelToken.whenCancel,
          ]);
          if (cancelToken.isCancelled) throw cancelToken.cancelError!;
        } while (!_isOpen);
      } finally {
        _heldCount--;
        notifyListeners();
      }
      AppLogger.i(
        'Generation request held ${held.elapsedMilliseconds}ms '
            'by the minimum interval',
        'ImgGen',
      );
    }
    _running.add(request);
  }

  // Rechecked on a short beat, so a changed setting applies while waiting.
  Duration get _untilNextCheck {
    final left = remaining;
    return left > Duration.zero && left < _recheckInterval
        ? left
        : _recheckInterval;
  }

  /// [restartsInterval] is false when NovelAI never worked on the request.
  void endTurn(Object request, {required bool restartsInterval}) {
    if (!_running.remove(request) || !restartsInterval || _isDisposed) return;
    final endedAt = _lastEndedAt = _now();
    _jitter = _nextJitter();
    notifyListeners();
    if (_readInterval() > Duration.zero) unawaited(_persist(endedAt));
  }

  Future<void> _persist(DateTime endedAt) async {
    try {
      await _persistEnd?.call(endedAt);
    } catch (error) {
      AppLogger.w(
        'Failed to persist the end of a generation request: '
            '${error.runtimeType}',
        'ImgGen',
      );
    }
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}

final naiGenerationPacerClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Draws from 0 up to, but not including, 1.
final naiGenerationPacerJitterProvider = Provider<double Function()>(
  (ref) => Random().nextDouble,
);

/// Outlives the transport, which is rebuilt whenever its HTTP client is.
final naiGenerationPacerProvider = Provider<NaiGenerationPacer>((ref) {
  final storage = ref.read(localStorageServiceProvider);
  final lastEndedAt = storage.getSetting<int>(
    StorageKeys.generationLastEndedAt,
  );
  final pacer = NaiGenerationPacer(
    readInterval: () => ref.read(generationRateLimitProvider).interval,
    now: ref.read(naiGenerationPacerClockProvider),
    nextJitter: ref.read(naiGenerationPacerJitterProvider),
    lastEndedAt: lastEndedAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(lastEndedAt, isUtc: true),
    persistEnd: (endedAt) => storage.setSetting(
      StorageKeys.generationLastEndedAt,
      endedAt.millisecondsSinceEpoch,
    ),
  );
  ref.onDispose(pacer.dispose);
  return pacer;
});
