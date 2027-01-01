import 'dart:async';

/// Runs [action] without recording a stack trace for each of its callbacks,
/// which `flutter test` always does and which takes longer than most of them.
Future<T> withoutStackChains<T>(Future<T> Function() action) => runZoned(
  action,
  zoneSpecification: ZoneSpecification(
    registerCallback: <R>(_, _, _, callback) => callback,
    registerUnaryCallback: <R, A>(_, _, _, callback) => callback,
    registerBinaryCallback: <R, A, B>(_, _, _, callback) => callback,
  ),
);
