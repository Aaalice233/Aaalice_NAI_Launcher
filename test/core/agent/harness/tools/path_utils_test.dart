import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/harness/env/dart_io_execution_env.dart';
import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/harness/tools/path_utils.dart';
import 'package:nai_launcher/core/agent/harness/tools/write.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late DartIoExecutionEnv env;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('path_utils_test');
    env = DartIoExecutionEnv(workingDirectory: tmp.path);
  });

  tearDown(() => tmp.delete(recursive: true));

  String place(String name) => p.join(tmp.path, name);

  group('resolveWriteToolPath', () {
    // Pi #12758: a leading @ is part of the path, e.g. a project's @types/.
    for (final name in ['@types.d.ts', '会議\u3000メモ.md', 'my\u00A0notes.md']) {
      test('keeps the path as written: $name', () async {
        expect(await resolveWriteToolPath(env, name), place(name));
      });
    }

    test('write creates the file under the name as written', () async {
      const name = '会議\u3000メモ.md';
      await createWriteTool().executeWithContext(
        'call-1',
        {'path': name, 'content': 'memo'},
        null,
        null,
        ExecutionToolContext(env: env),
      );

      expect(tmp.listSync().map((entry) => p.basename(entry.path)), [name]);
    });
  });

  group('resolveReadToolPath', () {
    test('prefers the name as written for every Unicode space', () async {
      const spaces = [
        0xA0, 0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, //
        0x2007, 0x2008, 0x2009, 0x200A, 0x202F, 0x205F, 0x3000,
      ];
      await File(place('a memo.txt')).writeAsString('plain');
      for (final code in spaces) {
        final name = 'a${String.fromCharCode(code)}memo.txt';
        final reason = 'U+${code.toRadixString(16)}';

        // Nothing has that name yet: the plain-space name is the fallback.
        expect(await resolveReadToolPath(env, name), (
          spelling: 'a memo.txt',
          absolutePath: place('a memo.txt'),
        ), reason: reason);

        await File(place(name)).writeAsString('as written');
        expect(await resolveReadToolPath(env, name), (
          spelling: name,
          absolutePath: place(name),
        ), reason: reason);
      }
    });

    test('takes a folder named as written over a plain-space file', () async {
      await Directory(place('a\u00A0b')).create();
      await File(place('a b')).writeAsString('file');

      expect(
        (await resolveReadToolPath(env, 'a\u00A0b')).absolutePath,
        place('a\u00A0b'),
      );
    });

    test('returns the path as written when nothing matches', () async {
      expect(await resolveReadToolPath(env, 'my\u00A0notes.md'), (
        spelling: 'my\u00A0notes.md',
        absolutePath: place('my\u00A0notes.md'),
      ));
    });

    test('looks nothing up for a path with one spelling', () async {
      final strict = _NoLookupEnv(workingDirectory: tmp.path);

      expect(await resolveReadToolPath(strict, '@types/a.d.ts'), (
        spelling: '@types/a.d.ts',
        absolutePath: p.join(tmp.path, '@types', 'a.d.ts'),
      ));
    });
  });
}

final class _NoLookupEnv extends DartIoExecutionEnv {
  _NoLookupEnv({required super.workingDirectory});

  @override
  Future<HarnessResult<bool, FileError>> exists(
    String path, [
    AbortSignal? abortSignal,
  ]) => throw StateError('looked up $path');
}
