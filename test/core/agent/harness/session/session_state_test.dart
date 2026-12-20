import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/harness/compaction/compaction.dart';
import 'package:nai_launcher/core/agent/harness/session/session.dart';
import 'package:nai_launcher/core/agent/harness/session/session_jsonl.dart';
import 'package:nai_launcher/core/agent/harness/session/session_memory.dart';

void main() {
  group('SessionState.createForkMutations', () {
    test(
      'clones entries without mutating source seq, log, or cursor pagination',
      () {
        final state = SessionState();
        final e1 = MessageEntry(
          id: 'e1',
          message: UserMessage.text('first'),
          seq: 1,
          parentId: null,
          timestamp: 100,
        );
        state.applyMutation(EntryMutation(entry: e1, lane: 'main'));
        state.applyMutation(
          RecordMutation(
            record: OperationStartedRecord(
              id: 'run-1',
              lane: 'main',
              sourceLeafId: 'e1',
              intent: const RunIntent(kind: RunIntentKind.run),
              seq: 2,
              timestamp: 101,
            ),
          ),
        );
        state.applyMutation(
          RecordMutation(
            record: OperationFinishedRecord(
              id: 'fin-1',
              lane: 'main',
              runId: 'run-1',
              outcome: OperationOutcomeKind.completed,
              seq: 3,
              timestamp: 102,
            ),
          ),
        );
        final e2 = MessageEntry(
          id: 'e2',
          message: AssistantMessage(
            content: const [AssistantTextContent('reply')],
            stopReason: StopReason.stop,
          ),
          seq: 4,
          parentId: 'e1',
          timestamp: 103,
        );
        state.applyMutation(EntryMutation(entry: e2, lane: 'main'));
        state.applyMutation(
          EntryMutation(
            entry: ActiveToolsEntry(
              id: 't1',
              activeToolNames: ['read'],
              seq: 5,
              parentId: 'e2',
              timestamp: 104,
            ),
            lane: 'main',
          ),
        );
        state.applyMutation(
          EntryMutation(
            entry: CompactionEntry(
              id: 'c1',
              summary: 'sum',
              retainedTail: [UserMessage.text('tail')],
              tokensBefore: 42,
              details: const CompactionDetails(
                readFiles: ['a.txt'],
                modifiedFiles: ['b.txt'],
              ),
              seq: 6,
              parentId: 't1',
              timestamp: 105,
            ),
            lane: 'main',
          ),
        );
        final e3 = MessageEntry(
          id: 'e3',
          message: UserMessage.text('follow-up'),
          seq: 7,
          parentId: 'c1',
          timestamp: 106,
        );
        state.applyMutation(EntryMutation(entry: e3, lane: 'main'));

        final beforeSeqs = {
          for (final entry in state.findEntries(
            const EntryQuery(order: EntryOrder.oldestFirst),
          ))
            entry.id: entry.seq,
        };
        expect(beforeSeqs, {'e1': 1, 'e2': 4, 't1': 5, 'c1': 6, 'e3': 7});

        // Fork the main branch (records are excluded so forked seqs compress to 1..5).
        final forkMutations = state.createForkMutations(
          const ForkOptions(scope: 'branch', entryId: 'e3', position: 'at'),
        );
        final forkedEntries = forkMutations
            .whereType<EntryMutation>()
            .map((mutation) => mutation.entry)
            .toList();
        expect(forkedEntries.map((entry) => entry.seq), [1, 2, 3, 4, 5]);

        // Source entries must retain their exact original sequence numbers.
        expect(e1.seq, 1);
        expect(e2.seq, 4);
        expect(e3.seq, 7);
        for (final item in state.getLog()) {
          if (item is LogEntryItem) {
            expect(
              item.entry.seq,
              item.seq,
              reason: 'Log entry ${item.entry.id} seq drifted from log seq',
            );
          }
        }

        // Cursor pagination on source session must remain completely intact.
        final afterSeq2 = state.findEntries(
          const EntryQuery(
            order: EntryOrder.oldestFirst,
            cursor: EntryCursor(afterSeq: 2),
          ),
        );
        expect(afterSeq2.map((entry) => entry.id), ['e2', 't1', 'c1', 'e3']);

        // Forked entries must be distinct instances (no mutable aliasing).
        final forkedE2 = forkedEntries.firstWhere((entry) => entry.id == 'e2');
        expect(identical(forkedE2, e2), isFalse);
        final forkedTools =
            forkedEntries.firstWhere((entry) => entry.id == 't1')
                as ActiveToolsEntry;
        forkedTools.activeToolNames.add('write');
        expect(
          (state.getEntry('t1') as ActiveToolsEntry).activeToolNames,
          ['read'],
        );
      },
    );

    test(
      'InMemorySessionStorage.fork isolates source and forked entry state',
      () async {
        final repo = InMemorySessionRepo();
        final source = await repo.create(const SessionCreateOptions(id: 'src'));
        final e1Id = await source.appendMessage(UserMessage.text('one'));
        await source.appendRecord(
          OperationStartedRecord(
            id: 'op-1',
            lane: 'main',
            sourceLeafId: e1Id,
            intent: const RunIntent(kind: RunIntentKind.run),
          ),
        );
        await source.appendRecord(
          OperationFinishedRecord(
            id: 'op-1-done',
            lane: 'main',
            runId: 'op-1',
            outcome: OperationOutcomeKind.completed,
          ),
        );
        final e2Id = await source.appendMessage(UserMessage.text('two'));

        final sourceBefore = await source.getEntry(e2Id);
        expect(sourceBefore?.seq, 4);

        final forked = await repo.fork(
          await source.getMetadata(),
          const ForkOptions(scope: 'tree'),
        );
        final forkedE2 = await forked.getEntry(e2Id);
        final sourceAfter = await source.getEntry(e2Id);

        expect(forkedE2?.seq, 2);
        expect(sourceAfter?.seq, 4);
        expect(identical(forkedE2, sourceAfter), isFalse);
      },
    );

    test(
      'JsonlSessionStorage.fork keeps live source session sequences intact',
      () async {
        final tmp = await Directory.systemTemp.createTemp('fork-source-');
        addTearDown(() => tmp.delete(recursive: true));
        final sourceFile = File(
          '${tmp.path}${Platform.pathSeparator}source.jsonl',
        );
        final forkFile = File('${tmp.path}${Platform.pathSeparator}fork.jsonl');
        final sourceStorage = await JsonlSessionStorage.create(
          sourceFile.path,
          const SessionMetadata(id: 'source', createdAt: 1),
        );
        final e1 = await sourceStorage.appendEntry(
          MessageEntry(id: 'e1', message: UserMessage.text('hello')),
          'main',
        );
        await sourceStorage.appendRecord(
          OperationStartedRecord(
            id: 'run-1',
            lane: 'main',
            sourceLeafId: e1.id,
            intent: const RunIntent(kind: RunIntentKind.run),
          ),
        );
        await sourceStorage.appendRecord(
          OperationFinishedRecord(
            id: 'fin-1',
            lane: 'main',
            runId: 'run-1',
            outcome: OperationOutcomeKind.completed,
          ),
        );
        final e2 = await sourceStorage.appendEntry(
          MessageEntry(id: 'e2', message: UserMessage.text('world')),
          'main',
        );
        expect(e2.seq, 4);

        final forked = await sourceStorage.fork(
          forkFile.path,
          const SessionMetadata(
            id: 'forked',
            createdAt: 2,
            parentSessionId: 'source',
          ),
          const ForkOptions(scope: 'tree'),
        );

        expect((await forked.getEntry('e2'))?.seq, 2);
        expect((await sourceStorage.getEntry('e2'))?.seq, 4);
        final paginated = await sourceStorage.findEntries(
          const EntryQuery(
            order: EntryOrder.oldestFirst,
            cursor: EntryCursor(afterSeq: 2),
          ),
        );
        expect(paginated.map((entry) => entry.id), ['e2']);
      },
    );
  });

  group('SessionState invariants', () {
    test('rejects non-consecutive seq, duplicate id, and missing parents', () {
      final state = SessionState();
      expect(
        () => state.applyMutation(
          const NameFactMutation(seq: 2, name: 'gap'),
        ),
        throwsA(
          isA<SessionError>().having(
            (error) => error.code,
            'code',
            SessionErrorCode.invalidEntry,
          ),
        ),
      );

      state.applyMutation(
        EntryMutation(
          entry: MessageEntry(
            id: 'e1',
            message: UserMessage.text('root'),
            seq: 1,
            parentId: null,
            timestamp: 1,
          ),
          lane: 'main',
        ),
      );
      expect(
        () => state.applyMutation(
          EntryMutation(
            entry: MessageEntry(
              id: 'e1',
              message: UserMessage.text('dup'),
              seq: 2,
              parentId: 'e1',
              timestamp: 2,
            ),
            lane: 'main',
          ),
        ),
        throwsA(
          isA<SessionError>().having(
            (error) => error.code,
            'code',
            SessionErrorCode.invalidEntry,
          ),
        ),
      );
      expect(
        () => state.applyMutation(
          EntryMutation(
            entry: MessageEntry(
              id: 'e2',
              message: UserMessage.text('orphan'),
              seq: 2,
              parentId: 'missing',
              timestamp: 2,
            ),
          ),
        ),
        throwsA(
          isA<SessionError>().having(
            (error) => error.code,
            'code',
            SessionErrorCode.invalidEntry,
          ),
        ),
      );
    });

    test(
      'property: repeated branch/tree forks preserve source sequences and produce replayable target states',
      () {
        for (var trial = 0; trial < 25; trial++) {
          final state = SessionState();
          final messageIds = <String>[];
          String? mainLeaf;
          var seq = 1;

          for (var step = 0; step < 12; step++) {
            final kind = (trial * 7 + step * 3) % 5;
            if (kind == 0 || mainLeaf == null) {
              final id = 'm-$trial-$step';
              state.applyMutation(
                EntryMutation(
                  entry: MessageEntry(
                    id: id,
                    message: UserMessage.text('msg $trial/$step'),
                    seq: seq++,
                    parentId: mainLeaf,
                    timestamp: 1000 + step,
                  ),
                  lane: 'main',
                ),
              );
              mainLeaf = id;
              messageIds.add(id);
            } else if (kind == 1) {
              state.applyMutation(
                RecordMutation(
                  record: UsageRecord(
                    id: 'u-$trial-$step',
                    lane: 'main',
                    usage: Usage(
                      input: step + 1,
                      output: 2,
                      totalTokens: step + 3,
                    ),
                    cause: UsageCause.assistant,
                    seq: seq++,
                    timestamp: 1000 + step,
                  ),
                ),
              );
            } else if (kind == 2) {
              final id = 'c-$trial-$step';
              state.applyMutation(
                EntryMutation(
                  entry: CustomEntry(
                    id: id,
                    customType: 'note',
                    data: {'step': step},
                    seq: seq++,
                    parentId: mainLeaf,
                    timestamp: 1000 + step,
                  ),
                  lane: 'main',
                ),
              );
              mainLeaf = id;
            } else if (kind == 3) {
              state.applyMutation(
                NameFactMutation(seq: seq++, name: 'session-$trial-$step'),
              );
            } else {
              state.applyMutation(
                LabelFactMutation(
                  seq: seq++,
                  targetId: messageIds.last,
                  label: 'lbl-$step',
                ),
              );
            }
          }

          final beforeEntries = {
            for (final entry in state.findEntries(
              const EntryQuery(order: EntryOrder.oldestFirst),
            ))
              entry.id: entry.seq,
          };
          final beforeNextSeq = state.nextSequence;

          final forkOptionsList = <ForkOptions>[
            const ForkOptions(scope: 'tree'),
            ForkOptions(
              scope: 'branch',
              entryId: messageIds.last,
              position: 'at',
            ),
            ForkOptions(
              scope: 'branch',
              entryId: messageIds.last,
              position: 'before',
            ),
          ];

          for (final options in forkOptionsList) {
            final mutations = state.createForkMutations(options);
            final target = SessionState();
            for (final mutation in mutations) {
              target.applyMutation(mutation);
            }
            expect(target.nextSequence, mutations.length + 1);
            expect(target.getName(), state.getName());
          }

          expect(state.nextSequence, beforeNextSeq);
          final afterEntries = {
            for (final entry in state.findEntries(
              const EntryQuery(order: EntryOrder.oldestFirst),
            ))
              entry.id: entry.seq,
          };
          expect(afterEntries, beforeEntries);
          for (final item in state.getLog()) {
            if (item is LogEntryItem) {
              expect(item.entry.seq, item.seq);
            }
          }
        }
      },
    );
  });
}
