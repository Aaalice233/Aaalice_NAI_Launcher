import 'dart:async';
import 'dart:math';

import 'backend/cloud_sync_backend.dart';
import 'operation.dart';

/// Lets one operation sit out a lost connection. Whatever runs outside of a
/// wait, like the check of a saved connection, fails at once instead.
class OutageWait {
  OutageWait({
    void Function(bool isWaiting)? onChanged,
    Duration Function()? elapsed,
    Future<void> Function(Duration duration)? sleep,
  }) : _onChanged = onChanged,
       _elapsed = elapsed ?? _startStopwatch(),
       _sleep = sleep ?? OperationToken.sleep;

  /// How long the network may stay away. Every answer starts the time anew.
  static const limit = Duration(seconds: 60);

  static const _delays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 5),
  ];

  /// A server may refuse a file by hanging up. That looks like an outage except
  /// that other requests get through in the meantime.
  static const _maxOwnFailures = 10;

  /// Shorter interruptions are over before anybody could read about them.
  static const _noticeable = Duration(seconds: 1);

  /// Large files keep the answers apart for a few seconds although all is well.
  static const _suspiciousSilence = Duration(seconds: 5);

  /// A request that failed while others got through may do so again. It is an
  /// outage only if nothing gets through for this long.
  static const _certainOutage = Duration(seconds: 10);

  /// Sleeping this much longer than planned means that the device was suspended.
  static const _oversleeping = Duration(seconds: 5);

  static final Object _zoneKey = Object();

  static OutageWait? get current => Zone.current[_zoneKey] as OutageWait?;

  final void Function(bool isWaiting)? _onChanged;
  final Duration Function() _elapsed;
  final Future<void> Function(Duration duration) _sleep;
  bool _isWaiting = false;
  int _answers = 0;

  /// When something got through last or the operation went on after a pause.
  Duration? _answeredAt;

  /// When the first request since the last answer failed.
  Duration? _lostAt;

  T run<T>(T Function() action) {
    OperationToken.current?.addResumeListener(_startAnew);
    return runZoned(action, zoneValues: {_zoneKey: this});
  }

  /// Repeats [attempt] while the connection is lost and the operation may wait.
  /// A repeated attempt does not know what became of the one before. There is
  /// none unless [minDelay] has passed since then.
  static Future<T> retry<T>(
    Future<T> Function(bool isRepeat) attempt, {
    Duration minDelay = Duration.zero,
  }) async {
    final outage = current;
    if (outage == null) return attempt(false);
    final request = _WaitingRequest(outage, minDelay);
    for (var isRepeat = false; ; isRepeat = true) {
      try {
        return await attempt(isRepeat);
      } on CloudConnectionLostException catch (error, stackTrace) {
        if (!error.isFinal && await request.untilNextAttempt()) continue;
        Error.throwWithStackTrace(
          CloudConnectionLostException(
            error.message,
            cause: error.cause,
            isFinal: true,
          ),
          stackTrace,
        );
      }
    }
  }

  /// Returns whether this is an outage, which [retry] sits out. The first loss
  /// right after an answer may be a mere hiccup.
  bool recordLoss() {
    final now = _elapsed();
    final answeredAt = _answeredAt;
    final isOutage =
        answeredAt != null &&
        (_lostAt != null || now - answeredAt >= _noticeable);
    _lostAt ??= now;
    return isOutage;
  }

  void recordAnswer() {
    _answers++;
    _answeredAt = _elapsed();
    _lostAt = null;
    _setWaiting(false);
  }

  /// Ends an outage as soon as an answer begins to arrive: the rest of a large
  /// one can take minutes. An operation that starts offline needs a whole one.
  void recordFirstBytes() {
    if (_answeredAt != null && _lostAt != null) recordAnswer();
  }

  /// Nobody could have noticed the network while the operation was paused or the
  /// device suspended.
  void _startAnew() {
    final now = _elapsed();
    if (_answeredAt != null) _answeredAt = now;
    if (_lostAt != null) _lostAt = now;
  }

  void _setWaiting(bool isWaiting) {
    if (_isWaiting == isWaiting) return;
    _isWaiting = isWaiting;
    _onChanged?.call(isWaiting);
  }

  Future<void> _pauseFor(Duration delay) async {
    final startedAt = _elapsed();
    final token = OperationToken.current;
    final sleeping = _sleep(delay);
    await (token?.race(sleeping) ?? sleeping);
    if (_elapsed() - startedAt > delay + _oversleeping) _startAnew();
    await token?.checkpoint();
  }

  static Duration Function() _startStopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }
}

/// One request that keeps failing.
class _WaitingRequest {
  _WaitingRequest(this._outage, this._minDelay) : _answers = _outage._answers;

  final OutageWait _outage;
  final Duration _minDelay;
  int _answers;
  int _attempts = 0;

  /// How often it has failed again although something got through in between.
  int _ownFailures = 0;

  /// Completes with false when there is nothing to wait for.
  Future<bool> untilNextAttempt() async {
    final token = OperationToken.current;
    token?.throwIfCancelled();
    final answeredAt = _outage._answeredAt;
    // Without any answer yet, the operation started offline.
    if (answeredAt == null) return false;
    if (_attempts > 0 && _answers != _outage._answers) _ownFailures++;
    if (_ownFailures == OutageWait._maxOwnFailures) return false;
    _answers = _outage._answers;
    _outage.recordLoss();
    final now = _outage._elapsed();
    final lostFor = now - _outage._lostAt!;
    // The time starts anew when a paused operation goes on.
    final remaining = token?.isPaused ?? false
        ? OutageWait.limit
        : OutageWait.limit - lostFor;
    if (remaining <= Duration.zero || remaining < _minDelay) return false;
    final nobodyGetsThrough = _ownFailures == 0
        ? lostFor >= OutageWait._noticeable ||
              now - answeredAt >= OutageWait._suspiciousSilence
        : lostFor >= OutageWait._certainOutage;
    if (nobodyGetsThrough) _outage._setWaiting(true);
    final delay =
        OutageWait._delays[min(_attempts++, OutageWait._delays.length - 1)];
    await _outage._pauseFor(
      _shorter(delay > _minDelay ? delay : _minDelay, remaining),
    );
    return true;
  }

  static Duration _shorter(Duration first, Duration second) =>
      first < second ? first : second;
}
