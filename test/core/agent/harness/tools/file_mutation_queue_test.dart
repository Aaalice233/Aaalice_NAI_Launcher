import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/harness/env/dart_io_execution_env.dart';
import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/harness/tools/edit.dart';
import 'package:nai_launcher/core/agent/harness/tools/file_mutation_queue.dart';
import 'package:nai_launcher/core/agent/harness/tools/path_utils.dart';
import 'package:nai_launcher/core/agent/harness/tools/write.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('mutation_queue_test');
  });

  tearDown(() => tmp.delete(recursive: true));

  File file(String name) => File(p.join(tmp.path, name));

  Future<AgentToolResult> edit(ExecutionEnv env, String path) =>
      createEditTool().executeWithContext(
        'edit',
        {
          'path': path,
          'edits': [
            {'oldText': 'before', 'newText': 'after'},
          ],
        },
        null,
        null,
        ExecutionToolContext(env: env),
      );

  Future<AgentToolResult> write(ExecutionEnv env, String path, String text) =>
      createWriteTool().executeWithContext(
        'write',
        {'path': path, 'content': text},
        null,
        null,
        ExecutionToolContext(env: env),
      );

  group('withFileMutationQueues', () {
    test('orders mutations sharing any path, also after one fails, and runs '
        'disjoint ones at once', () async {
      final env = DartIoExecutionEnv(workingDirectory: tmp.path);
      final held = Completer<void>();
      final order = <int>[];
      final first = withFileMutationQueues(env, ['a', 'b', 'a'], () async {
        order.add(1);
        await held.future;
        throw StateError('first failed');
      });
      final firstFails = expectLater(first, throwsStateError);
      final second = withFileMutationQueues(env, [
        'c',
        'b',
      ], () async => order.add(2));
      final third = withFileMutationQueues(env, [
        'a',
        'c',
      ], () async => order.add(3));
      await withFileMutationQueues(env, ['d'], () async => order.add(4));
      expect(order, [1, 4]);

      held.complete();
      await firstFails;
      await Future.wait([second, third]);
      expect(order, [1, 4, 2, 3]);
    });

    test('keeps request order when the first key resolves last', () async {
      final env = _GatedEnv(workingDirectory: tmp.path);
      final order = <String>[];
      final first = withFileMutationQueue(env, 'a.txt', () async {
        order.add('first');
      });
      final second = withFileMutationQueue(env, 'a.txt', () async {
        order.add('second');
      });
      await env.firstCanonicalPath.future;
      await pumpEventQueue();
      expect(order, isEmpty);

      env.release.complete();
      await Future.wait([first, second]);
      expect(order, ['first', 'second']);
    });
  });

  group('an edit and a later write of one file', () {
    for (final (name, editPath, writePath) in [
      ('one spelling', 'a.txt', 'a.txt'),
      (
        'an edit found by another spelling',
        'meeting\u3000notes.md',
        'meeting notes.md',
      ),
    ]) {
      test('stay in request order, with $name', () async {
        final env = DartIoExecutionEnv(workingDirectory: tmp.path);
        await file(writePath).writeAsString('before');

        final results = await Future.wait([
          edit(env, editPath),
          write(env, writePath, 'before replacement'),
        ]);

        expect(
          (results.first.content.single as ToolResultTextContent).text,
          'Successfully replaced 1 block(s) in $writePath.',
        );
        expect(await file(writePath).readAsString(), 'before replacement');
      });
    }

    test('never fail on a spelling that does not resolve', () async {
      // The plain-space place is only a possible match; the edit does not use it.
      const name = 'meeting\u3000notes.md';
      final env = _UnresolvableEnv('meeting notes.md', tmp.path);
      await file(name).writeAsString('before');

      await edit(env, name);

      expect(await file(name).readAsString(), 'after');
    });
  });
}

/// Holds the first canonical-path lookup until released.
final class _GatedEnv extends DartIoExecutionEnv {
  _GatedEnv({required super.workingDirectory});

  final firstCanonicalPath = Completer<void>();
  final release = Completer<void>();

  @override
  Future<HarnessResult<String, FileError>> canonicalPath(
    String path, [
    AbortSignal? abortSignal,
  ]) async {
    if (!firstCanonicalPath.isCompleted) {
      firstCanonicalPath.complete();
      await release.future;
    }
    return super.canonicalPath(path, abortSignal);
  }
}

/// Fails to resolve one name, like a link loop or a name too long.
final class _UnresolvableEnv extends DartIoExecutionEnv {
  _UnresolvableEnv(this.name, String workingDirectory)
    : super(workingDirectory: workingDirectory);

  final String name;

  @override
  Future<HarnessResult<String, FileError>> canonicalPath(
    String path, [
    AbortSignal? abortSignal,
  ]) async => p.basename(path) == name
      ? err(FileError(FileErrorCode.unknown, 'link loop', path))
      : super.canonicalPath(path, abortSignal);
}
