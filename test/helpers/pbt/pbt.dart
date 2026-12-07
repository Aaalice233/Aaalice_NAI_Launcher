import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

const int defaultPbtSeed = 20261128;
const int defaultPbtMaxShrinkSteps = 150;

/// Environment-driven configuration (`PBT_SEED`, `PBT_RUNS`, `PBT_TRIAL`,
/// `PBT_MAX_SHRINK_STEPS`) for deterministic property-based tests.
final class PbtConfig {
  const PbtConfig({
    required this.seed,
    this.runsOverride,
    this.onlyTrial,
    required this.maxShrinkSteps,
  });

  factory PbtConfig.fromEnvironment([Map<String, String>? env]) {
    final source = env ?? Platform.environment;
    int? parse(String key, {int? minValue}) {
      final value = int.tryParse(source[key]?.trim() ?? '');
      if (value == null) return null;
      return minValue == null || value >= minValue ? value : null;
    }

    return PbtConfig(
      seed: parse('PBT_SEED') ?? defaultPbtSeed,
      runsOverride: parse('PBT_RUNS', minValue: 1),
      onlyTrial: parse('PBT_TRIAL', minValue: 1),
      maxShrinkSteps:
          parse('PBT_MAX_SHRINK_STEPS', minValue: 0) ?? defaultPbtMaxShrinkSteps,
    );
  }

  final int seed;
  final int? runsOverride;
  final int? onlyTrial;
  final int maxShrinkSteps;

  int effectiveRuns(int defaultRuns) => max(1, runsOverride ?? defaultRuns);
}

/// Derives an independent 31-bit deterministic PRNG seed for [trialIndex].
int derivePbtTrialSeed(int baseSeed, int trialIndex) {
  var x = (baseSeed ^ (trialIndex * 0x9E3779B9)) & 0x7FFFFFFF;
  x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0x7FFFFFFF;
  x = ((x ^ (x >> 16)) * 0x45D9F3B) & 0x7FFFFFFF;
  return (x ^ (x >> 16)) & 0x7FFFFFFF;
}

/// Runs a synchronous deterministic property check inside `flutter_test`.
///
/// Runs [pinnedExamples] first (Trial 0), then [runs] seeded trials, with
/// bounded greedy shrinking and a copy-pasteable repro banner on failure.
void checkProperty<T>({
  required String description,
  required T Function(Random rng, int size) generate,
  required void Function(T value) property,
  List<T> pinnedExamples = const [],
  Iterable<T> Function(T value)? shrink,
  String Function(T value)? formatValue,
  int runs = 100,
  int? seed,
  int? maxShrinkSteps,
  PbtConfig? config,
}) {
  final cfg = config ?? PbtConfig.fromEnvironment();
  final baseSeed = seed ?? cfg.seed;
  final totalRuns = cfg.effectiveRuns(runs);
  final shrinkBudget = maxShrinkSteps ?? cfg.maxShrinkSteps;
  final format = formatValue ?? _formatDefault;

  if (cfg.onlyTrial == null) {
    for (var i = 0; i < pinnedExamples.length; i++) {
      try {
        property(pinnedExamples[i]);
      } catch (e, st) {
        _failPinned(description, i, baseSeed, format(pinnedExamples[i]), e, st);
      }
    }
  }

  final start = cfg.onlyTrial ?? 1;
  final end = cfg.onlyTrial ?? totalRuns;
  for (var trial = start; trial <= end; trial++) {
    final trialSeed = derivePbtTrialSeed(baseSeed, trial);
    final input = generate(Random(trialSeed), _sizeFor(trial, totalRuns));
    try {
      property(input);
    } catch (e, st) {
      var best = input;
      var bestErr = e;
      var bestSt = st;
      var steps = 0;
      if (shrink != null && shrinkBudget > 0) {
        var evals = 0;
        final evalBudget = shrinkBudget * 8;
        while (steps < shrinkBudget && evals < evalBudget) {
          var improved = false;
          for (final cand in shrink(best)) {
            if (++evals > evalBudget) break;
            try {
              property(cand);
            } catch (ce, cst) {
              best = cand;
              bestErr = ce;
              bestSt = cst;
              steps++;
              improved = true;
              break;
            }
          }
          if (!improved) break;
        }
      }
      _failTrial(
        description,
        trial,
        totalRuns,
        baseSeed,
        trialSeed,
        format(input),
        format(best),
        steps,
        bestErr,
        bestSt,
      );
    }
  }
}

/// Runs an asynchronous deterministic property check inside `flutter_test`.
Future<void> checkPropertyAsync<T>({
  required String description,
  required T Function(Random rng, int size) generate,
  required FutureOr<void> Function(T value) property,
  List<T> pinnedExamples = const [],
  Iterable<T> Function(T value)? shrink,
  String Function(T value)? formatValue,
  int runs = 40,
  int? seed,
  int? maxShrinkSteps,
  PbtConfig? config,
}) async {
  final cfg = config ?? PbtConfig.fromEnvironment();
  final baseSeed = seed ?? cfg.seed;
  final totalRuns = cfg.effectiveRuns(runs);
  final shrinkBudget = maxShrinkSteps ?? cfg.maxShrinkSteps;
  final format = formatValue ?? _formatDefault;

  if (cfg.onlyTrial == null) {
    for (var i = 0; i < pinnedExamples.length; i++) {
      try {
        await property(pinnedExamples[i]);
      } catch (e, st) {
        _failPinned(description, i, baseSeed, format(pinnedExamples[i]), e, st);
      }
    }
  }

  final start = cfg.onlyTrial ?? 1;
  final end = cfg.onlyTrial ?? totalRuns;
  for (var trial = start; trial <= end; trial++) {
    final trialSeed = derivePbtTrialSeed(baseSeed, trial);
    final input = generate(Random(trialSeed), _sizeFor(trial, totalRuns));
    try {
      await property(input);
    } catch (e, st) {
      var best = input;
      var bestErr = e;
      var bestSt = st;
      var steps = 0;
      if (shrink != null && shrinkBudget > 0) {
        var evals = 0;
        final evalBudget = shrinkBudget * 8;
        while (steps < shrinkBudget && evals < evalBudget) {
          var improved = false;
          for (final cand in shrink(best)) {
            if (++evals > evalBudget) break;
            try {
              await property(cand);
            } catch (ce, cst) {
              best = cand;
              bestErr = ce;
              bestSt = cst;
              steps++;
              improved = true;
              break;
            }
          }
          if (!improved) break;
        }
      }
      _failTrial(
        description,
        trial,
        totalRuns,
        baseSeed,
        trialSeed,
        format(input),
        format(best),
        steps,
        bestErr,
        bestSt,
      );
    }
  }
}

/// Shrinks an integer toward [toward] using binary halving.
Iterable<int> shrinkInt(int value, {int toward = 0}) sync* {
  if (value == toward) return;
  yield toward;
  var delta = value - toward;
  while (delta.abs() > 1) {
    delta ~/= 2;
    yield value - delta;
  }
  final step = value > toward ? value - 1 : value + 1;
  if (step != toward) yield step;
}

/// Shrinks a string by trying empty, halves, and single-character deletions.
Iterable<String> shrinkString(String value) sync* {
  if (value.isEmpty) return;
  yield '';
  if (value.length == 1) return;
  final mid = value.length ~/ 2;
  yield value.substring(0, mid);
  yield value.substring(mid);
  for (var i = 0; i < value.length && i < 32; i++) {
    yield value.substring(0, i) + value.substring(i + 1);
  }
}

/// Delta-debugging list shrinker (also shrinks command traces).
Iterable<List<T>> shrinkList<T>(
  List<T> items, {
  Iterable<T> Function(T item)? shrinkElement,
}) sync* {
  if (items.isEmpty) return;
  yield const [];
  if (items.length > 1) {
    for (var chunk = items.length ~/ 2; chunk >= 1; chunk ~/= 2) {
      for (var start = 0; start < items.length; start += chunk) {
        final end = min(start + chunk, items.length);
        if (start == 0 && end == items.length) continue;
        yield [...items.sublist(0, start), ...items.sublist(end)];
      }
    }
  }
  if (shrinkElement != null) {
    for (var i = 0; i < items.length; i++) {
      for (final smaller in shrinkElement(items[i])) {
        yield [...items.sublist(0, i), smaller, ...items.sublist(i + 1)];
      }
    }
  }
}

int _sizeFor(int trial, int totalRuns) {
  if (totalRuns <= 1) return 50;
  return (((trial - 1) * 100) ~/ (totalRuns - 1)).clamp(0, 100);
}

String _formatDefault(Object? value) {
  final text = '$value';
  return text.length <= 400 ? text : '${text.substring(0, 397)}...';
}

Never _failPinned(
  String desc,
  int index,
  int baseSeed,
  String input,
  Object error,
  StackTrace st,
) {
  final msg =
      'Property failed: $desc\n'
      '  Trial: 0 (pinnedExample #$index) | PBT_SEED=$baseSeed\n'
      '  Failing input: $input\n'
      '  Reproduce: PBT_SEED=$baseSeed flutter test --plain-name "$desc"\n'
      '  Original error: $error\n';
  Error.throwWithStackTrace(TestFailure(msg), st);
}

Never _failTrial(
  String desc,
  int trial,
  int totalRuns,
  int baseSeed,
  int trialSeed,
  String original,
  String shrunk,
  int steps,
  Object error,
  StackTrace st,
) {
  final msg =
      'Property failed: $desc\n'
      '  Trial: $trial/$totalRuns | PBT_SEED=$baseSeed | Trial seed: $trialSeed\n'
      '  Original failing input: $original\n'
      '  Shrunk counterexample ($steps shrink steps): $shrunk\n'
      '  Reproduce: PBT_SEED=$baseSeed PBT_RUNS=$totalRuns PBT_TRIAL=$trial '
      'flutter test --plain-name "$desc"\n'
      '  Original error: $error\n';
  Error.throwWithStackTrace(TestFailure(msg), st);
}
