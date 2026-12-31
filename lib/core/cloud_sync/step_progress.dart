import 'dart:async';

/// Tells how many items of a long step are done. Work deep inside a data source
/// reports here without knowing which operation it belongs to.
abstract final class StepProgress {
  static final Object _zoneKey = Object();

  /// Passes what [action] reports to [listener].
  static T listen<T>(
    void Function(int completed, int total) listener,
    T Function() action,
  ) => runZoned(action, zoneValues: {_zoneKey: listener});

  /// A step that is done does not report itself, because the next one follows
  /// at once.
  static void report(int completed, int total) {
    if (completed >= total) return;
    final listener =
        Zone.current[_zoneKey] as void Function(int completed, int total)?;
    listener?.call(completed, total);
  }
}
