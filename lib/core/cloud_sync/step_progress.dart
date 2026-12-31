import 'dart:async';

/// Counts what a long operation has done. Work deep inside a data source adds to
/// it without knowing which operation it belongs to or what others have added.
abstract final class StepProgress {
  static final Object _zoneKey = Object();

  /// Tells [listener] how many items [action] has done, each time there are
  /// more. How many there will be is only known once all of them were listed.
  static T listen<T>(
    void Function(int completed) listener,
    T Function() action,
  ) {
    var completed = 0;
    return runZoned(
      action,
      zoneValues: {_zoneKey: (int count) => listener(completed += count)},
    );
  }

  static void add(int count) {
    final add = Zone.current[_zoneKey] as void Function(int count)?;
    add?.call(count);
  }
}
