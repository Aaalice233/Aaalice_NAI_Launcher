import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/harness/env/dart_io_execution_env.dart';
import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/harness/tools/path_utils.dart';
import 'package:path/path.dart' as p;

import '../../../../helpers/pbt/pbt.dart';

const _unicodeSpaces = <int>[
  0x00A0,
  0x2000,
  0x2001,
  0x2002,
  0x2003,
  0x2004,
  0x2005,
  0x2006,
  0x2007,
  0x2008,
  0x2009,
  0x200A,
  0x202F,
  0x205F,
  0x3000,
];

final _unicodeSpaceRegex = RegExp(
  r'[\u00A0\u2000-\u200A\u202F\u205F\u3000]',
);

bool _isWithinCanonicalRoot(String canonicalRoot, String canonicalCandidate) {
  if (Platform.isWindows) {
    final rootLower = canonicalRoot.toLowerCase();
    final candLower = canonicalCandidate.toLowerCase();
    return rootLower == candLower || p.isWithin(rootLower, candLower);
  }
  return canonicalRoot == canonicalCandidate ||
      p.isWithin(canonicalRoot, canonicalCandidate);
}

Future<String> _canonicalizeForCheck(String candidate) async {
  var existing = p.normalize(candidate);
  final missing = <String>[];
  while (FileSystemEntity.typeSync(existing, followLinks: false) ==
      FileSystemEntityType.notFound) {
    final parent = p.dirname(existing);
    if (parent == existing) break;
    missing.add(p.basename(existing));
    existing = parent;
  }
  var resolved = await File(existing).resolveSymbolicLinks();
  for (final part in missing.reversed) {
    resolved = p.join(resolved, part);
  }
  return p.normalize(resolved);
}

void main() {
  late Directory tempParent;
  late Directory workspaceDir;
  late Directory siblingOutsideDir;
  late String canonicalWorkspaceRoot;
  late DartIoExecutionEnv confinedEnv;

  setUpAll(() async {
    tempParent = await Directory.systemTemp.createTemp('path_utils_pbt_');
    workspaceDir = await Directory(p.join(tempParent.path, 'ws')).create();
    // Sibling prefix-collision directory: "<parent>/ws_outside"
    siblingOutsideDir = await Directory(
      p.join(tempParent.path, 'ws_outside'),
    ).create();
    await Directory(p.join(workspaceDir.path, 'sub', 'deep')).create(
      recursive: true,
    );
    await File(p.join(workspaceDir.path, 'sub', 'hello.txt')).writeAsString('ok');
    await File(p.join(siblingOutsideDir.path, 'secret.txt')).writeAsString('no');
    canonicalWorkspaceRoot = await workspaceDir.resolveSymbolicLinks();
    confinedEnv = DartIoExecutionEnv(
      workingDirectory: workspaceDir.path,
      allowOutsideWorkingDirectory: false,
    );
  });

  tearDownAll(() async {
    if (await tempParent.exists()) {
      await tempParent.delete(recursive: true);
    }
  });

  group('normalizeToolPath properties', () {
    test('folds all Unicode spaces, strips at most one leading @, and is idempotent', () {
      const atoms = [
        'a',
        'file.txt',
        'sub/dir',
        r'sub\dir',
        '@',
        '@scope',
        '..',
        '中文',
        ' ',
      ];
      checkProperty<String>(
        description: 'normalizeToolPath Unicode space and @ prefix laws',
        pinnedExamples: [
          '',
          '@',
          '@@nested',
          '@dir/@scope/file.dart',
          '\u3000file\u00A0name.txt',
          '@\u2003sub/\u202Fname\u205F.png',
          'dir/@pinned/a.txt',
        ],
        generate: (rng, size) {
          final count = 1 + rng.nextInt(1 + (size ~/ 10).clamp(1, 10));
          final buffer = StringBuffer();
          if (rng.nextInt(3) == 0) buffer.write('@');
          for (var i = 0; i < count; i++) {
            if (rng.nextInt(3) == 0) {
              buffer.writeCharCode(
                _unicodeSpaces[rng.nextInt(_unicodeSpaces.length)],
              );
            } else {
              buffer.write(atoms[rng.nextInt(atoms.length)]);
            }
          }
          return buffer.toString();
        },
        shrink: shrinkString,
        runs: 150,
        property: (raw) {
          final normalized = normalizeToolPath(raw);
          // Zero Unicode spaces remain after normalization.
          expect(_unicodeSpaceRegex.hasMatch(normalized), isFalse);

          // Exact leading-@ rule: strips one leading @, never internal ones.
          final expectedWithoutAt = raw.replaceAll(_unicodeSpaceRegex, ' ');
          if (expectedWithoutAt.startsWith('@')) {
            expect(normalized, equals(expectedWithoutAt.substring(1)));
          } else {
            expect(normalized, equals(expectedWithoutAt));
          }

          // Idempotent whenever input does not start with '@@'.
          if (!raw.startsWith('@@')) {
            expect(normalizeToolPath(normalized), equals(normalized));
          }
        },
      );
    });
  });

  group('resolveToolPath workspace confinement properties', () {
    test('traversal and external paths are always rejected outside workspace', () async {
      final wsName = p.basename(workspaceDir.path);
      final siblingName = p.basename(siblingOutsideDir.path);
      final externalAbs = p.join(siblingOutsideDir.path, 'secret.txt');
      final parentFile = p.join(tempParent.path, 'outside.txt');

      await checkPropertyAsync<String>(
        description: 'resolveToolPath rejects all workspace escape attempts',
        pinnedExamples: [
          '..',
          '../outside.txt',
          '@../outside.txt',
          'sub/../../outside.txt',
          if (Platform.isWindows) r'sub\..\..\outside.txt',
          '../$siblingName/secret.txt',
          'sub/deep/../../../$siblingName/secret.txt',
          externalAbs,
          '@$externalAbs',
          parentFile,
          '../$wsName/../$siblingName/secret.txt',
          if (Platform.isWindows) r'\Windows\System32\drivers\etc\hosts',
          if (!Platform.isWindows) '/etc/passwd',
        ],
        generate: (rng, size) {
          final sep = Platform.isWindows && rng.nextBool() ? r'\' : '/';
          final prefixAt = rng.nextBool() ? '@' : '';
          final mode = rng.nextInt(4);
          if (mode == 0) {
            // Relative escape with more '..' than descending depth
            final downDepth = rng.nextInt(3);
            final upDepth = downDepth + 1 + rng.nextInt(3);
            final parts = <String>[
              for (var i = 0; i < downDepth; i++) 'dir$i',
              for (var i = 0; i < upDepth; i++) '..',
              'escaped_${rng.nextInt(50)}.txt',
            ];
            return '$prefixAt${parts.join(sep)}';
          }
          if (mode == 1) {
            // Prefix-collision sibling directory attack: ../ws_outside/...
            return '$prefixAt..$sep$siblingName${sep}file_${rng.nextInt(20)}.txt';
          }
          if (mode == 2) {
            // Absolute external path under sibling or parent
            final base = rng.nextBool() ? siblingOutsideDir.path : tempParent.path;
            final full = p.join(base, 'ext_${rng.nextInt(50)}.txt');
            final formatted = Platform.isWindows && rng.nextBool()
                ? full.replaceAll(r'\', '/')
                : full;
            return '$prefixAt$formatted';
          }
          // OS root escape
          return Platform.isWindows
              ? '$prefixAt${rng.nextBool() ? r'\outside.txt' : r'Z:\outside\file.txt'}'
              : '$prefixAt/tmp/outside_${rng.nextInt(99)}.txt';
        },
        shrink: shrinkString,
        runs: 80,
        property: (escapePath) async {
          await expectLater(
            resolveToolPath(confinedEnv, escapePath),
            throwsA(
              isA<FileError>().having(
                (e) => e.code,
                'code',
                anyOf(FileErrorCode.permissionDenied, FileErrorCode.invalid),
              ),
            ),
          );
          await expectLater(
            resolveReadToolPath(confinedEnv, escapePath),
            throwsA(
              isA<FileError>().having(
                (e) => e.code,
                'code',
                anyOf(FileErrorCode.permissionDenied, FileErrorCode.invalid),
              ),
            ),
          );
        },
      );
    });

    test(
      'valid in-workspace paths always resolve inside workspace with separator invariance',
      () async {
        const safeSegments = [
          'sub',
          'deep',
          'hello.txt',
          'alpha',
          'beta_1',
          'file\u00A0space.txt',
          'note\u3000name.md',
          '@inner',
        ];

        await checkPropertyAsync<List<String>>(
          description: 'resolveToolPath in-workspace confinement and separator invariance',
          pinnedExamples: const [
            ['.'],
            ['sub', 'hello.txt'],
            ['sub', 'deep', '..', 'hello.txt'],
            ['sub', '@inner', 'file\u3000name.txt'],
          ],
          generate: (rng, size) {
            final depth = 1 + rng.nextInt(4);
            final segments = <String>[];
            for (var i = 0; i < depth; i++) {
              segments.add(safeSegments[rng.nextInt(safeSegments.length)]);
              if (rng.nextInt(4) == 0) {
                // Balanced bounce that stays inside workspace: x/..
                segments.add('tmp_$i');
                segments.add('..');
              }
            }
            return segments;
          },
          shrink: shrinkList,
          runs: 80,
          property: (segments) async {
            final posixRel = segments.join('/');
            final prefixedRel = '@$posixRel';

            final resolvedPosix = await resolveToolPath(confinedEnv, posixRel);
            final resolvedRead = await resolveReadToolPath(
              confinedEnv,
              posixRel,
            );

            // Read/write path parity on all platforms.
            expect(resolvedPosix, equals(resolvedRead));

            // On Windows, '/' and '\' are interchangeable path separators;
            // on POSIX, '\' is a literal filename character.
            if (Platform.isWindows) {
              final winRel = segments.join(r'\');
              final resolvedWin = await resolveToolPath(confinedEnv, winRel);
              expect(resolvedPosix, equals(resolvedWin));
            }

            // Single leading @ resolves identically unless the first segment
            // itself already started with '@'.
            if (!posixRel.startsWith('@')) {
              final resolvedPrefixed = await resolveToolPath(
                confinedEnv,
                prefixedRel,
              );
              expect(resolvedPrefixed, equals(resolvedPosix));
            }

            // Canonical confinement check.
            final canonical = await _canonicalizeForCheck(resolvedPosix);
            expect(
              _isWithinCanonicalRoot(canonicalWorkspaceRoot, canonical),
              isTrue,
              reason: '$resolvedPosix escaped $canonicalWorkspaceRoot',
            );
          },
        );
      },
    );

    test(
      'arbitrary chaotic path fuzzing never throws uncaught errors and never escapes workspace',
      () async {
        const fuzzTokens = [
          '.',
          '..',
          '/',
          r'\',
          '@',
          'a',
          'b',
          ' ',
          '\u00A0',
          '\u3000',
          '\x00',
          ':',
          '~',
          'ws_outside',
        ];
        await checkPropertyAsync<String>(
          description: 'DartIoExecutionEnv + normalizeToolPath chaotic fuzz confinement',
          pinnedExamples: const [
            '',
            '.',
            '..',
            '///',
            r'\\\',
            'a\x00b',
            '@../ws_outside',
            '..../file',
          ],
          generate: (rng, size) {
            final len = rng.nextInt(1 + (size ~/ 6).clamp(1, 16));
            return List.generate(
              len,
              (_) => fuzzTokens[rng.nextInt(fuzzTokens.length)],
            ).join();
          },
          shrink: shrinkString,
          runs: 100,
          property: (raw) async {
            final normalized = normalizeToolPath(raw);
            final result = await confinedEnv.absolutePath(normalized);
            switch (result) {
              case HarnessOk<String, FileError>(value: final resolved):
                final canonical = await _canonicalizeForCheck(resolved);
                expect(
                  _isWithinCanonicalRoot(canonicalWorkspaceRoot, canonical),
                  isTrue,
                  reason:
                      'Fuzz input "$raw" resolved to "$resolved" outside "$canonicalWorkspaceRoot"',
                );
              case HarnessErr<String, FileError>(error: final err):
                expect(
                  err.code,
                  anyOf(FileErrorCode.permissionDenied, FileErrorCode.invalid),
                );
            }
          },
        );
      },
    );
  });
}
