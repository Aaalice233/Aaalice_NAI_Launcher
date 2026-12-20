import 'package:flutter_test/flutter_test.dart';

import 'pbt.dart';

void main() {
  group('PbtConfig and deterministic runner', () {
    test('runs pinnedExamples first on Trial 0 and reports pinned index', () {
      final seen = <int>[];
      expect(
        () => checkProperty<int>(
          description: 'pinned example failure',
          pinnedExamples: const [1, 2, -99, 4],
          generate: (rng, size) => rng.nextInt(10),
          property: (value) {
            seen.add(value);
            expect(value, isNonNegative);
          },
          runs: 10,
          config: const PbtConfig(seed: 12345, maxShrinkSteps: 50),
        ),
        throwsA(
          isA<TestFailure>()
              .having(
                (f) => f.message,
                'message',
                contains('Trial: 0 (pinnedExample #2)'),
              )
              .having((f) => f.message, 'message', contains('PBT_SEED=12345'))
              .having((f) => f.message, 'message', contains('-99')),
        ),
      );
      expect(seen, [1, 2, -99]);
    });

    test('is deterministic for a fixed seed and shrinks list counterexamples', () {
      TestFailure? firstFailure;
      try {
        checkProperty<List<int>>(
          description: 'list must not contain >= 50',
          generate: (rng, size) => List.generate(
            1 + rng.nextInt(12),
            (_) => rng.nextInt(100),
          ),
          shrink: (list) => shrinkList(list, shrinkElement: shrinkInt),
          property: (list) {
            expect(list.every((n) => n < 50), isTrue);
          },
          runs: 50,
          config: const PbtConfig(seed: 20261128, maxShrinkSteps: 100),
        );
      } on TestFailure catch (e) {
        firstFailure = e;
      }

      expect(firstFailure, isNotNull);
      expect(firstFailure!.message, contains('PBT_SEED=20261128'));
      expect(firstFailure.message, contains('PBT_TRIAL='));
      expect(firstFailure.message, contains('Shrunk counterexample'));
      expect(firstFailure.message, contains('[50]'));

      // Extract PBT_TRIAL and reproduce the exact failing trial in isolation.
      final trialMatch = RegExp(r'PBT_TRIAL=(\d+)').firstMatch(
        firstFailure.message!,
      );
      expect(trialMatch, isNotNull);
      final failingTrial = int.parse(trialMatch!.group(1)!);

      var executedTrials = 0;
      expect(
        () => checkProperty<List<int>>(
          description: 'list must not contain >= 50',
          generate: (rng, size) {
            executedTrials++;
            return List.generate(1 + rng.nextInt(12), (_) => rng.nextInt(100));
          },
          shrink: (list) => shrinkList(list, shrinkElement: shrinkInt),
          property: (list) {
            expect(list.every((n) => n < 50), isTrue);
          },
          runs: 50,
          config: PbtConfig(
            seed: 20261128,
            onlyTrial: failingTrial,
            maxShrinkSteps: 100,
          ),
        ),
        throwsA(
          isA<TestFailure>().having((f) => f.message, 'message', contains('[50]')),
        ),
      );
      expect(executedTrials, equals(1));
    });

    test('checkPropertyAsync shrinks async failures deterministically', () async {
      TestFailure? failure;
      try {
        await checkPropertyAsync<String>(
          description: 'async string cannot contain x',
          generate: (rng, size) => List.generate(
            1 + rng.nextInt(12),
            (_) => String.fromCharCode(0x76 + rng.nextInt(5)), // v..z
          ).join(),
          shrink: shrinkString,
          property: (text) async {
            await Future<void>.value();
            expect(text.contains('x'), isFalse);
          },
          runs: 50,
          config: const PbtConfig(seed: 777, maxShrinkSteps: 100),
        );
      } on TestFailure catch (e) {
        failure = e;
      }

      expect(failure, isNotNull);
      expect(
        failure!.message,
        contains('Shrunk counterexample'),
      );
      expect(failure.message, contains(': x\n'));
    });

    test('PbtConfig.fromEnvironment parses overrides cleanly', () {
      final config = PbtConfig.fromEnvironment(const {
        'PBT_SEED': '42',
        'PBT_RUNS': '250',
        'PBT_TRIAL': '7',
        'PBT_MAX_SHRINK_STEPS': '25',
      });
      expect(config.seed, 42);
      expect(config.runsOverride, 250);
      expect(config.effectiveRuns(40), 250);
      expect(config.onlyTrial, 7);
      expect(config.maxShrinkSteps, 25);
    });

    test(
      'repro banner includes PBT_RUNS and reproduces scaled-run size identically',
      () {
        ({int size, int value})? originalFailing;
        TestFailure? failure;
        try {
          checkProperty<({int size, int value})>(
            description: 'scaled run size repro',
            generate: (rng, size) => (size: size, value: rng.nextInt(10)),
            property: (sample) {
              // Only fails once size reaches 62 (around trial 310/500).
              if (sample.size >= 62 && sample.value == 7) {
                originalFailing = sample;
                fail('hit scaled threshold');
              }
            },
            runs: 100,
            config: const PbtConfig(
              seed: 20261128,
              runsOverride: 500,
              maxShrinkSteps: 0,
            ),
          );
        } on TestFailure catch (e) {
          failure = e;
        }

        expect(failure, isNotNull);
        expect(originalFailing, isNotNull);
        final msg = failure!.message!;
        final seedMatch = RegExp(r'PBT_SEED=(\d+)').firstMatch(msg);
        final runsMatch = RegExp(r'PBT_RUNS=(\d+)').firstMatch(msg);
        final trialMatch = RegExp(r'PBT_TRIAL=(\d+)').firstMatch(msg);
        expect(seedMatch, isNotNull);
        expect(runsMatch, isNotNull);
        expect(trialMatch, isNotNull);

        final parsedRuns = int.parse(runsMatch!.group(1)!);
        final parsedTrial = int.parse(trialMatch!.group(1)!);
        expect(parsedRuns, equals(500));
        expect(parsedTrial, greaterThan(100));

        // Replaying with the exact parsed PBT_SEED/PBT_RUNS/PBT_TRIAL reproduces
        // the exact same (size, value) sample in 1 trial.
        ({int size, int value})? replayed;
        expect(
          () => checkProperty<({int size, int value})>(
            description: 'scaled run size repro',
            generate: (rng, size) {
              final sample = (size: size, value: rng.nextInt(10));
              replayed = sample;
              return sample;
            },
            property: (sample) {
              if (sample.size >= 62 && sample.value == 7) {
                fail('hit scaled threshold');
              }
            },
            runs: 100,
            config: PbtConfig.fromEnvironment({
              'PBT_SEED': seedMatch!.group(1)!,
              'PBT_RUNS': runsMatch.group(1)!,
              'PBT_TRIAL': trialMatch.group(1)!,
              'PBT_MAX_SHRINK_STEPS': '0',
            }),
          ),
          throwsA(isA<TestFailure>()),
        );
        expect(replayed, equals(originalFailing));

        // Out-of-range PBT_TRIAL > totalRuns still clamps size to 0..100.
        int? observedSize;
        checkProperty<int>(
          description: 'clamps size when onlyTrial exceeds totalRuns',
          generate: (rng, size) {
            observedSize = size;
            return size;
          },
          property: (s) => expect(s, inInclusiveRange(0, 100)),
          runs: 10,
          config: const PbtConfig(
            seed: 99,
            onlyTrial: 500,
            maxShrinkSteps: 0,
          ),
        );
        expect(observedSize, equals(100));
      },
    );
  });
}
