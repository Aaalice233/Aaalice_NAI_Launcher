import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/harness/session/session.dart';
import 'package:nai_launcher/core/agent/harness/session/session_jsonl.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_session_recovery_service.dart';

void main() {
  group('AgentSessionRecoveryService (OD-2 outside Harness)', () {
    test(
      'detects legacy middle junk between consecutive valid seqs and saves a separate verified copy leaving original untouched',
      () async {
        final dir = await Directory.systemTemp.createTemp('od2-legacy-');
        addTearDown(() => dir.delete(recursive: true));
        final repo = JsonlSessionRepo(dir);
        final sourceFile = AgentSessionRecoveryService.sessionFileForId(
          repo,
          'legacy-1',
        )..parent.createSync(recursive: true);

        final lines = [
          jsonEncode({'op': 'header', 'id': 'legacy-1', 'createdAt': 10}),
          jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'before'}),
          '{damaged middle',
          jsonEncode({
            'op': 'entry',
            'lane': 'main',
            'entry': {
              'type': 'message',
              'id': 'm1',
              'seq': 2,
              'parentId': null,
              'timestamp': 11,
              'message': encodeMessage(UserMessage.text('hello recovered')),
            },
          }),
          jsonEncode({'op': 'fact', 'seq': 3, 'fact': 'name', 'name': 'after'}),
        ];
        // Include an unterminated torn crash tail at EOF as well.
        sourceFile.writeAsStringSync('${lines.join('\n')}\n{"op":"fact"');
        final originalBytes = sourceFile.readAsBytesSync();

        // Inside Harness: strict replay must refuse and leave file intact.
        expect(
          () => JsonlSessionStorage(
            sourceFile,
            const SessionMetadata(id: 'legacy-1', createdAt: 10),
          ),
          throwsA(
            isA<SessionError>().having(
              (error) => error.code,
              'code',
              SessionErrorCode.invalidEntry,
            ),
          ),
        );
        expect(sourceFile.readAsBytesSync(), originalBytes);

        // Outside Harness: read-only diagnostic identifies legacy middle junk.
        final diagnostic = AgentSessionRecoveryService.inspectFile(sourceFile);
        expect(
          diagnostic.status,
          AgentSessionIntegrityStatus.recoverableLegacyMiddleJunk,
        );
        expect(diagnostic.canCreateVerifiedCopy, isTrue);
        expect(diagnostic.hadIncompleteCrashTail, isTrue);
        expect(diagnostic.validMutationCount, 3);
        expect(diagnostic.previewName, 'after');
        expect(diagnostic.previewMessageCount, 1);
        expect(diagnostic.skippedJunkLines, hasLength(1));
        expect(diagnostic.skippedJunkLines.single.lineNumber, 3);
        expect(diagnostic.blockingIssues, isEmpty);
        expect(sourceFile.readAsBytesSync(), originalBytes);

        // Explicit recovery creates a separate verified copy.
        final recovered =
            await AgentSessionRecoveryService.createVerifiedCopyInRepo(
              repo,
              'legacy-1',
              recoveredSessionId: 'legacy-1-copy',
            );
        expect(recovered.metadata.id, 'legacy-1-copy');
        expect(recovered.metadata.parentSessionId, 'legacy-1');
        expect(recovered.recoveredPath, isNot(sourceFile.path));
        expect(sourceFile.readAsBytesSync(), originalBytes);

        // Verified copy opens strictly in Harness and supports further appends.
        final opened = await repo.open(recovered.metadata);
        expect(await opened.getName(), 'after');
        final branchEntries = await opened.findEntriesOnBranch(
          const EntryQuery(order: EntryOrder.oldestFirst),
        );
        expect(branchEntries, hasLength(1));
        expect(
          ((branchEntries.single as MessageEntry).message as UserMessage).text,
          'hello recovered',
        );

        await opened.setName('continued');
        final reopened = await repo.open(recovered.metadata);
        expect(await reopened.getName(), 'continued');
        expect(sourceFile.readAsBytesSync(), originalBytes);
      },
    );

    test(
      'refuses verified-copy recovery on real seq gaps, invalid mutations, and ambiguous suffixes',
      () async {
        final dir = await Directory.systemTemp.createTemp('od2-unrecoverable-');
        addTearDown(() => dir.delete(recursive: true));

        final unrecoverableCases = <String, String>{
          'real_seq_gap.jsonl':
              '${[
                jsonEncode({'op': 'header', 'id': 's1', 'createdAt': 1}),
                jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'one'}),
                '{lost seq 2',
                jsonEncode({'op': 'fact', 'seq': 3, 'fact': 'name', 'name': 'three'}),
              ].join('\n')}\n',
          'invalid_mutation_envelope.jsonl':
              '${[
                jsonEncode({'op': 'header', 'id': 's2', 'createdAt': 1}),
                jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'one'}),
                jsonEncode({'op': 'unknown_op', 'seq': 2}),
                jsonEncode({'op': 'fact', 'seq': 2, 'fact': 'name', 'name': 'two'}),
              ].join('\n')}\n',
          'ambiguous_trailing_junk.jsonl':
              '${[
                jsonEncode({'op': 'header', 'id': 's3', 'createdAt': 1}),
                jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'one'}),
                '{damaged trailing line',
              ].join('\n')}\n',
          'leading_junk_before_seq1.jsonl':
              '${[
                jsonEncode({'op': 'header', 'id': 's4', 'createdAt': 1}),
                '{leading junk',
                jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'one'}),
              ].join('\n')}\n',
          'missing_header.jsonl':
              '${[
                jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'one'}),
              ].join('\n')}\n',
          'malformed_message_field_type.jsonl':
              '${[
                jsonEncode({'op': 'header', 'id': 's5', 'createdAt': 1}),
                jsonEncode({
                  'op': 'entry',
                  'lane': 'main',
                  'entry': {
                    'type': 'message',
                    'id': 'm1',
                    'seq': 1,
                    'parentId': null,
                    'timestamp': 1,
                    'message': {'role': 'user', 'images': 123},
                  },
                }),
              ].join('\n')}\n',
          'malformed_usage_field_type.jsonl':
              '${[
                jsonEncode({'op': 'header', 'id': 's6', 'createdAt': 1}),
                jsonEncode({
                  'op': 'record',
                  'record': {
                    'type': 'usage',
                    'id': 'u1',
                    'lane': 'main',
                    'seq': 1,
                    'timestamp': 1,
                    'cause': 'assistant',
                    'usage': {'input': 'bad'},
                  },
                }),
              ].join('\n')}\n',
        };

        for (final entry in unrecoverableCases.entries) {
          final sourceFile = File(
            '${dir.path}${Platform.pathSeparator}${entry.key}',
          )..writeAsStringSync(entry.value);
          final targetFile = File(
            '${dir.path}${Platform.pathSeparator}copy_${entry.key}',
          );
          final originalBytes = sourceFile.readAsBytesSync();

          final diagnostic = AgentSessionRecoveryService.inspectFile(
            sourceFile,
          );
          expect(
            diagnostic.status,
            AgentSessionIntegrityStatus.unrecoverable,
            reason: 'Expected unrecoverable for ${entry.key}',
          );
          expect(diagnostic.canCreateVerifiedCopy, isFalse);
          expect(diagnostic.blockingIssues, isNotEmpty);

          await expectLater(
            AgentSessionRecoveryService.createVerifiedCopy(
              sourceFile,
              targetFile: targetFile,
              recoveredSessionId: 'copy-${entry.key}',
            ),
            throwsA(
              isA<SessionError>().having(
                (error) => error.code,
                'code',
                SessionErrorCode.invalidEntry,
              ),
            ),
          );
          expect(targetFile.existsSync(), isFalse);
          expect(sourceFile.readAsBytesSync(), originalBytes);
        }
      },
    );

    test(
      'reports clean valid sessions (including unterminated valid line and torn crash tail) as valid',
      () async {
        final dir = await Directory.systemTemp.createTemp('od2-valid-');
        addTearDown(() => dir.delete(recursive: true));

        final noNewline = File('${dir.path}${Platform.pathSeparator}a.jsonl')
          ..writeAsStringSync(
            '${jsonEncode({'op': 'header', 'id': 'a', 'createdAt': 1})}\n'
            '${jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'ok'})}',
          );
        final diagA = AgentSessionRecoveryService.inspectFile(noNewline);
        expect(diagA.status, AgentSessionIntegrityStatus.valid);
        expect(diagA.canCreateVerifiedCopy, isFalse);
        expect(diagA.hadIncompleteCrashTail, isFalse);
        expect(diagA.previewName, 'ok');

        final tornTail = File('${dir.path}${Platform.pathSeparator}b.jsonl')
          ..writeAsStringSync(
            '${jsonEncode({'op': 'header', 'id': 'b', 'createdAt': 1})}\n'
            '${jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'ok'})}\n'
            '{"op":"fact","seq":2',
          );
        final diagB = AgentSessionRecoveryService.inspectFile(tornTail);
        expect(diagB.status, AgentSessionIntegrityStatus.valid);
        expect(diagB.canCreateVerifiedCopy, isFalse);
        expect(diagB.hadIncompleteCrashTail, isTrue);
        expect(diagB.validMutationCount, 1);
      },
    );

    test(
      'refuses overwriting source file or colliding with existing target file',
      () async {
        final dir = await Directory.systemTemp.createTemp('od2-guards-');
        addTearDown(() => dir.delete(recursive: true));
        final sourceFile = File('${dir.path}${Platform.pathSeparator}src.jsonl')
          ..writeAsStringSync(
            '${[
              jsonEncode({'op': 'header', 'id': 'src', 'createdAt': 1}),
              jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'a'}),
              '{junk',
              jsonEncode({'op': 'fact', 'seq': 2, 'fact': 'name', 'name': 'b'}),
            ].join('\n')}\n',
          );
        final existingTarget = File(
          '${dir.path}${Platform.pathSeparator}taken.jsonl',
        )..writeAsStringSync('keep\n');

        await expectLater(
          AgentSessionRecoveryService.createVerifiedCopy(
            sourceFile,
            targetFile: sourceFile,
            recoveredSessionId: 'src',
          ),
          throwsA(
            isA<SessionError>().having(
              (error) => error.code,
              'code',
              SessionErrorCode.invalidPayload,
            ),
          ),
        );
        await expectLater(
          AgentSessionRecoveryService.createVerifiedCopy(
            sourceFile,
            targetFile: existingTarget,
            recoveredSessionId: 'taken',
          ),
          throwsA(
            isA<SessionError>().having(
              (error) => error.code,
              'code',
              SessionErrorCode.alreadyExists,
            ),
          ),
        );
        expect(existingTarget.readAsStringSync(), 'keep\n');
      },
    );
  });
}
