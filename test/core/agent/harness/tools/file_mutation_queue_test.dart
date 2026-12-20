import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/harness/tools/file_mutation_queue.dart';

class _FakeExecutionEnv implements ExecutionEnv {
  _FakeExecutionEnv({
    Future<HarnessResult<String, FileError>> Function(String path)?
    onAbsolutePath,
    Future<HarnessResult<String, FileError>> Function(String path)?
    onCanonicalPath,
  }) : _onAbsolutePath = onAbsolutePath,
       _onCanonicalPath = onCanonicalPath;

  final Future<HarnessResult<String, FileError>> Function(String path)?
  _onAbsolutePath;
  final Future<HarnessResult<String, FileError>> Function(String path)?
  _onCanonicalPath;

  @override
  String get cwd => '/workspace';

  @override
  Future<HarnessResult<String, FileError>> absolutePath(
    String path, [
    AbortSignal? abortSignal,
  ]) async {
    if (_onAbsolutePath != null) {
      return _onAbsolutePath(path);
    }
    return HarnessOk(path.startsWith('/') ? path : '$cwd/$path');
  }

  @override
  Future<HarnessResult<String, FileError>> canonicalPath(
    String path, [
    AbortSignal? abortSignal,
  ]) async {
    if (_onCanonicalPath != null) {
      return _onCanonicalPath(path);
    }
    return HarnessOk(path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  group('withFileMutationQueue', () {
    test(
      'serializes canonical path registration strictly in call order',
      () async {
        final events = <String>[];
        final firstLookupGate = Completer<void>();
        final firstStartedLookup = Completer<void>();
        var callCount = 0;

        final env = _FakeExecutionEnv(
          onCanonicalPath: (path) async {
            final index = ++callCount;
            events.add('canonical_start:$index:$path');
            if (index == 1) {
              firstStartedLookup.complete();
              await firstLookupGate.future;
            }
            events.add('canonical_end:$index:$path');
            return const HarnessOk('/real/target.txt');
          },
        );

        final first = withFileMutationQueue(env, '/link/target.txt', () async {
          events.add('fn_start:1');
          events.add('fn_end:1');
          return 1;
        });

        await firstStartedLookup.future;

        final second = withFileMutationQueue(env, '/real/target.txt', () async {
          events.add('fn_start:2');
          events.add('fn_end:2');
          return 2;
        });

        // Give the event loop a chance to start the second registration if it
        // were incorrectly unchained from state.registration.
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(
          events,
          ['canonical_start:1:/link/target.txt'],
          reason:
              'Second call must not start path registration until first call '
              'finishes registering its queue entry',
        );

        firstLookupGate.complete();
        expect(await Future.wait([first, second]), [1, 2]);
        expect(events, [
          'canonical_start:1:/link/target.txt',
          'canonical_end:1:/link/target.txt',
          'fn_start:1',
          'fn_end:1',
          'canonical_start:2:/real/target.txt',
          'canonical_end:2:/real/target.txt',
          'fn_start:2',
          'fn_end:2',
        ]);
      },
    );

    test(
      'serializes mutations on same canonical path while allowing independent paths concurrently',
      () async {
        final env = _FakeExecutionEnv(
          onCanonicalPath: (path) async {
            if (path == '/workspace/symlink.txt') {
              return const HarnessOk('/workspace/shared.txt');
            }
            return HarnessOk(path);
          },
        );

        final firstRelease = Completer<void>();
        final firstEntered = Completer<void>();
        final independentEntered = Completer<void>();
        var samePathSecondEntered = false;

        final first = withFileMutationQueue(
          env,
          '/workspace/shared.txt',
          () async {
            firstEntered.complete();
            await firstRelease.future;
            return 'first';
          },
        );
        await firstEntered.future;

        final samePathSecond = withFileMutationQueue(
          env,
          '/workspace/symlink.txt',
          () async {
            samePathSecondEntered = true;
            return 'second';
          },
        );

        final independent = withFileMutationQueue(
          env,
          '/workspace/other.txt',
          () async {
            independentEntered.complete();
            return 'other';
          },
        );

        // Independent file path must run while first file's mutation is still active.
        expect(await independent, 'other');
        expect(independentEntered.isCompleted, isTrue);
        expect(samePathSecondEntered, isFalse);

        firstRelease.complete();
        expect(await Future.wait([first, samePathSecond]), ['first', 'second']);
        expect(samePathSecondEntered, isTrue);
      },
    );

    test(
      'falls back to absolutePath on notFound/notSupported and recovers from errors',
      () async {
        var failOnce = true;
        final env = _FakeExecutionEnv(
          onCanonicalPath: (path) async {
            if (path == '/workspace/boom.txt' && failOnce) {
              failOnce = false;
              return HarnessErr(
                FileError(FileErrorCode.permissionDenied, 'denied', path),
              );
            }
            return HarnessErr(
              FileError(FileErrorCode.notFound, 'missing', path),
            );
          },
        );

        await expectLater(
          withFileMutationQueue(env, '/workspace/boom.txt', () async => 'nope'),
          throwsA(
            isA<FileError>().having(
              (error) => error.code,
              'code',
              FileErrorCode.permissionDenied,
            ),
          ),
        );

        // Queue registration chain must remain usable after registration error.
        final recovered = await withFileMutationQueue(
          env,
          '/workspace/boom.txt',
          () async => 'ok',
        );
        expect(recovered, 'ok');

        // Operation error must release the per-path queue for the next caller.
        await expectLater(
          withFileMutationQueue(
            env,
            '/workspace/new.txt',
            () async => throw StateError('mutation failed'),
          ),
          throwsStateError,
        );
        expect(
          await withFileMutationQueue(
            env,
            '/workspace/new.txt',
            () async => 'after-failure',
          ),
          'after-failure',
        );
      },
    );

    test(
      'isolates independent ExecutionEnv instances on the same path',
      () async {
        final envA = _FakeExecutionEnv();
        final envB = _FakeExecutionEnv();
        final envAEntered = Completer<void>();
        final envARelease = Completer<void>();

        final opA = withFileMutationQueue(envA, '/shared/file.txt', () async {
          envAEntered.complete();
          await envARelease.future;
          return 'A';
        });
        await envAEntered.future;

        final opB = await withFileMutationQueue(
          envB,
          '/shared/file.txt',
          () async => 'B',
        );
        expect(opB, 'B');

        envARelease.complete();
        expect(await opA, 'A');
      },
    );
  });
}
