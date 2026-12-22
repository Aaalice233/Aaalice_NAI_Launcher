import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/context_usage.dart';
import 'package:nai_launcher/core/agent/harness/compaction/compaction.dart';
import 'package:nai_launcher/core/agent/harness/compaction/compaction_utils.dart';
import 'package:nai_launcher/core/agent/harness/env/dart_io_execution_env.dart';
import 'package:nai_launcher/core/agent/harness/harness_messages.dart';
import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/harness/session/session.dart';
import 'package:nai_launcher/core/agent/harness/session/session_context.dart';
import 'package:nai_launcher/core/agent/harness/session/session_jsonl.dart';
import 'package:nai_launcher/core/agent/harness/tools/bash.dart';
import 'package:nai_launcher/core/agent/harness/tools/edit_diff.dart';
import 'package:nai_launcher/core/agent/harness/tools/file_mutation_queue.dart';
import 'package:nai_launcher/core/agent/harness/tools/image.dart';
import 'package:nai_launcher/core/agent/harness/tools/path_utils.dart';
import 'package:nai_launcher/core/agent/harness/utils/truncate.dart';

const _model = Model(
  id: 'm',
  name: 'M',
  api: 'test',
  provider: 'p',
  contextWindow: 1000,
  maxTokens: 512,
);

AssistantMessage _assistant(String text, {Usage? usage}) {
  return AssistantMessage(
    content: [AssistantTextContent(text)],
    stopReason: StopReason.stop,
    usage: usage,
    provider: 'p',
    model: 'm',
  );
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('harness_test');
  });

  tearDown(() async {
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
  });

  group('harnessConvertToLlm', () {
    test('maps compaction summary to prefixed user message', () {
      final messages = <AgentMessage>[
        UserMessage.text('hi'),
        const CompactionSummaryMessage(
          summary: 'earlier stuff',
          tokensBefore: 99,
          timestamp: 1,
        ),
      ];
      final llm = harnessConvertToLlm(messages);
      expect(llm.length, 2);
      final last = llm.last as UserMessage;
      expect(last.text, contains('<summary>'));
      expect(last.text, contains('earlier stuff'));
    });

    test('excludes bashExecution with excludeFromContext', () {
      final messages = <AgentMessage>[
        const BashExecutionMessage(
          command: 'ls',
          output: '',
          exitCode: 0,
          cancelled: false,
          truncated: false,
          timestamp: 1,
          excludeFromContext: true,
        ),
      ];
      expect(harnessConvertToLlm(messages), isEmpty);
    });

    test('drops empty failed messages but keeps partial text', () {
      final emptyAborted = AssistantMessage(
        content: const [],
        stopReason: StopReason.aborted,
      );
      final emptyError = AssistantMessage(
        content: const [],
        stopReason: StopReason.error,
      );
      final partialAborted = AssistantMessage(
        content: const [AssistantTextContent('partial answer')],
        stopReason: StopReason.aborted,
      );

      final llm = harnessConvertToLlm([
        UserMessage.text('first'),
        emptyAborted,
        emptyError,
        UserMessage.text('continue'),
        partialAborted,
      ]);

      expect(llm, hasLength(3));
      expect(llm.whereType<AssistantMessage>().single.text, 'partial answer');
    });

    test('never replays failed requests but keeps interrupted text', () {
      final failedCall = AssistantMessage(
        content: const [
          AssistantTextContent('half of a failed'),
          ToolCallContent(id: 'failed-call', name: 'read', arguments: {}),
        ],
        stopReason: StopReason.error,
        errorMessage: 'terminated',
      );
      final interrupted = AssistantMessage(
        content: const [AssistantTextContent('interrupted answer')],
        stopReason: StopReason.aborted,
      );

      final llm = harnessConvertToLlm([
        UserMessage.text('first'),
        failedCall,
        ToolResultMessage(
          toolCallId: 'failed-call',
          toolName: 'read',
          content: const [ToolResultTextContent('orphan')],
        ),
        AssistantMessage(
          content: const [AssistantTextContent('retried answer')],
          stopReason: StopReason.stop,
        ),
        UserMessage.text('second'),
        interrupted,
        UserMessage.text('continue'),
      ]);

      expect(llm.whereType<ToolResultMessage>(), isEmpty);
      expect(llm.whereType<AssistantMessage>().map((m) => m.text), [
        'retried answer',
        'interrupted answer',
      ]);
    });

    test('keeps complete tool calls and removes broken tool history', () {
      final completeCall = AssistantMessage(
        content: const [
          ToolCallContent(id: 'complete', name: 'read', arguments: {}),
        ],
        stopReason: StopReason.toolUse,
      );
      final incompleteCall = AssistantMessage(
        content: const [
          AssistantTextContent('I will check.'),
          ToolCallContent(id: 'first', name: 'read', arguments: {}),
          ToolCallContent(id: 'missing', name: 'read', arguments: {}),
        ],
        stopReason: StopReason.aborted,
      );
      final llm = harnessConvertToLlm([
        UserMessage.text('complete request'),
        completeCall,
        ToolResultMessage(
          toolCallId: 'complete',
          toolName: 'read',
          content: const [ToolResultTextContent('done')],
        ),
        UserMessage.text('broken request'),
        incompleteCall,
        ToolResultMessage(
          toolCallId: 'first',
          toolName: 'read',
          content: const [ToolResultTextContent('partial')],
        ),
        ToolResultMessage(
          toolCallId: 'orphan',
          toolName: 'read',
          content: const [ToolResultTextContent('orphan')],
        ),
        UserMessage.text('continue'),
      ]);

      expect(llm.whereType<ToolResultMessage>(), hasLength(1));
      expect(llm.whereType<ToolResultMessage>().single.toolCallId, 'complete');
      final assistants = llm.whereType<AssistantMessage>().toList();
      expect(assistants, hasLength(2));
      expect(assistants.last.text, 'I will check.');
      expect(assistants.last.toolCalls, isEmpty);
    });

    test('session restore ignores empty failed assistant messages', () {
      final context = buildSessionContext([
        MessageEntry(id: 'user', message: UserMessage.text('hello')),
        MessageEntry(
          id: 'aborted',
          message: AssistantMessage(
            content: const [],
            stopReason: StopReason.aborted,
          ),
        ),
        MessageEntry(
          id: 'error',
          message: AssistantMessage(
            content: const [],
            stopReason: StopReason.error,
          ),
        ),
      ]);

      expect(context.messages, hasLength(1));
      expect(context.messages.single, isA<UserMessage>());
    });
  });

  group('compaction', () {
    test('estimateTokens uses chars/4 for user and custom text', () {
      expect(estimateTokens(UserMessage.text('a' * 40)), 10);
      expect(
        estimateTokens(
          HarnessCustomMessage(
            customType: 'status',
            display: true,
            textContent: 'a' * 40,
            timestamp: 1,
          ),
        ),
        10,
      );
    });

    test('context usage is unknown without a valid model window', () {
      final usage = resolveAgentContextUsage([
        _assistant('done', usage: const Usage(totalTokens: 100)),
      ], contextWindow: 0);

      expect(usage.tokens, isNull);
      expect(usage.contextWindow, isNull);
      expect(usage.percent, isNull);
      expect(usage.estimated, isFalse);
    });

    test(
      'context usage anchors valid usage and estimates trailing messages',
      () {
        final trailingUser = UserMessage.text('a' * 40);
        final trailingTool = ToolResultMessage(
          toolCallId: 'call',
          toolName: 'read',
          content: const [ToolResultTextContent('tool output')],
        );
        final usage = resolveAgentContextUsage([
          _assistant('done', usage: const Usage(totalTokens: 100)),
          trailingTool,
          trailingUser,
        ], contextWindow: 1000);

        expect(
          usage.tokens,
          100 + estimateTokens(trailingTool) + estimateTokens(trailingUser),
        );
        expect(usage.estimated, isTrue);
        expect(usage.percent, isNotNull);
      },
    );

    test(
      'invalid usage is skipped while the complete context is estimated',
      () {
        for (final message in [
          AssistantMessage(
            content: const [AssistantTextContent('aborted')],
            stopReason: StopReason.aborted,
            usage: const Usage(totalTokens: 100),
          ),
          AssistantMessage(
            content: const [AssistantTextContent('error')],
            stopReason: StopReason.error,
            usage: const Usage(totalTokens: 100),
          ),
          _assistant('zero', usage: Usage.empty),
        ]) {
          final tail = UserMessage.text('tail');
          final usage = resolveAgentContextUsage([
            message,
            tail,
          ], contextWindow: 1000);
          expect(usage.tokens, estimateTokens(message) + estimateTokens(tail));
          expect(usage.percent, isNotNull);
          expect(usage.estimated, isTrue);
        }
      },
    );

    test('context after compaction waits for a post-compaction anchor', () {
      final summary = createCompactionSummaryMessage(
        'summary',
        400,
        200,
        retainedTailLength: 1,
      );
      final staleAssistant = AssistantMessage(
        content: const [AssistantTextContent('retained')],
        stopReason: StopReason.stop,
        usage: const Usage(totalTokens: 400),
        timestamp: 100,
      );
      final unknown = resolveAgentContextUsage([
        summary,
        staleAssistant,
        UserMessage.text('retained tail'),
      ], contextWindow: 1000);

      expect(unknown.tokens, isNull);
      expect(unknown.contextWindow, 1000);
      expect(unknown.percent, isNull);

      final freshAssistant = AssistantMessage(
        content: const [AssistantTextContent('fresh')],
        stopReason: StopReason.stop,
        usage: const Usage(totalTokens: 120),
        // Sequence, not wall-clock time, determines whether this response was
        // produced after compaction.
        timestamp: 100,
      );
      final known = resolveAgentContextUsage([
        summary,
        staleAssistant,
        freshAssistant,
      ], contextWindow: 1000);
      expect(known.tokens, 120);
      expect(known.percent, 12);
      expect(known.estimated, isFalse);
    });

    test('shouldCompact respects threshold', () {
      const settings = CompactionSettings(
        enabled: true,
        reserveTokens: 200,
        keepRecentTokens: 100,
      );
      expect(shouldCompact(900, 1000, settings), isTrue);
      expect(shouldCompact(700, 1000, settings), isFalse);
      expect(
        shouldCompact(900, 1000, settings.copyWith(enabled: false)),
        isFalse,
      );
    });

    test('prepareCompaction + compact summarize and retain tail', () async {
      // 构造：大量旧消息 + 少量近期消息。
      final entries = <SessionEntry>[];
      var id = 0;
      for (var i = 0; i < 12; i++) {
        entries.add(
          MessageEntry(
            id: 'u${id++}',
            message: UserMessage.text('question ${'x' * 200} $i'),
          ),
        );
        entries.add(
          MessageEntry(id: 'a${id++}', message: _assistant('answer $i')),
        );
      }

      final prepResult = prepareCompaction(
        entries,
        const CompactionSettings(
          enabled: true,
          reserveTokens: 100,
          keepRecentTokens: 300,
        ),
      );
      final prep = prepResult.valueOrNull;
      expect(prep, isNotNull);
      expect(prep!.messagesToSummarize, isNotEmpty);
      expect(prep.retainedTail.length, lessThan(entries.length));

      // completeSimple 桩：返回固定摘要。
      Future<AssistantMessage> completeSimple(
        Model model,
        Context context, [
        SimpleStreamOptions? options,
      ]) async {
        return _assistant('SUMMARY');
      }

      final result = await compact(prep, completeSimple, _model);
      final value = result.valueOrNull!;
      expect(value.summary, contains('SUMMARY'));
      expect(value.tokensBefore, greaterThan(0));
      expect(value.retainedTail.length, prep.retainedTail.length);

      // 生成的条目可被 buildSessionContext 折叠为摘要消息 + 尾部。
      final compactionEntry = CompactionEntry(
        id: 'c1',
        summary: value.summary,
        retainedTail: value.retainedTail,
        tokensBefore: value.tokensBefore,
      );
      final rebuilt = buildSessionContext([compactionEntry]);
      expect(rebuilt.messages.first, isA<CompactionSummaryMessage>());
      expect(rebuilt.messages.length, 1 + value.retainedTail.length);
    });
  });

  group('JsonlSessionStorage', () {
    test('append/reopen round-trips entries', () async {
      final file = File('${tmp.path}${Platform.pathSeparator}s1.jsonl');
      const metadata = SessionMetadata(id: 's1', createdAt: 42);
      final storage = await JsonlSessionStorage.create(file.path, metadata);
      final session = Session(storage);

      await session.appendMessage(UserMessage.text('hello'));
      final assistantMessage = _assistant('world');
      await session.appendMessage(assistantMessage);

      final reopened = await JsonlSessionStorage.create(file.path, metadata);
      final reopenedSession = Session(reopened);
      // 默认 newestFirst：从叶子（最新）向根，条目均为 MessageEntry。
      final entries = await reopenedSession.findEntriesOnBranch();
      expect(entries.length, 2);
      final newest = (entries[0] as MessageEntry).message as AssistantMessage;
      final oldest = (entries[1] as MessageEntry).message as UserMessage;
      expect(newest.text, 'world');
      expect(oldest.text, 'hello');
      expect(await reopenedSession.getLeafId(), isNotNull);
    });

    test('tool result JSON details survive reopen', () async {
      final file = File('${tmp.path}${Platform.pathSeparator}details.jsonl');
      const metadata = SessionMetadata(id: 'details', createdAt: 42);
      final storage = await JsonlSessionStorage.create(file.path, metadata);
      final session = Session(storage);

      await session.appendMessage(
        ToolResultMessage(
          toolCallId: 'read-image',
          toolName: 'read',
          content: const [ToolResultTextContent('Read image file [image/png]')],
          details: const {
            'files': ['C:/workspace/result.png'],
          },
        ),
      );

      final reopened = JsonlSessionStorage(file, metadata);
      final entries = await Session(reopened).findEntriesOnBranch();
      final result = (entries.single as MessageEntry).message;

      expect(result, isA<ToolResultMessage>());
      expect((result as ToolResultMessage).details, {
        'files': ['C:/workspace/result.png'],
      });
    });

    test('unsupported tool result details do not break persistence', () {
      final encoded = encodeMessage(
        ToolResultMessage(
          toolCallId: 'runtime-details',
          toolName: 'read',
          content: const [ToolResultTextContent('text')],
          details: Object(),
        ),
      );

      expect(encoded, isNot(contains('details')));
      expect(() => jsonEncode(encoded), returnsNormally);
    });

    test('append/reopen round-trips every lane record type', () async {
      final file = File('${tmp.path}${Platform.pathSeparator}records.jsonl');
      const metadata = SessionMetadata(id: 'records', createdAt: 42);
      final storage = await JsonlSessionStorage.create(file.path, metadata);
      final session = Session(storage);
      final queuedEntry = MessageEntry(
        id: 'queued-entry',
        message: UserMessage.text('queued'),
      );
      final deferredEntry = CustomEntry(
        id: 'deferred-entry',
        customType: 'deferred',
        data: const {'ok': true},
      );

      await session.appendRecord(
        OperationStartedRecord(
          id: 'run-1',
          lane: 'main',
          sourceLeafId: null,
          intent: RunIntent(
            kind: RunIntentKind.run,
            originalPrompt: [UserMessage.text('start')],
            initialMessages: [
              MessageEntry(
                id: 'initial-entry',
                message: UserMessage.text('initial'),
              ),
            ],
            systemPromptOverride: 'system',
            resumeData: const {'cursor': 3},
          ),
        ),
      );
      await session.appendRecord(
        AbortRequestedRecord(id: 'abort-1', lane: 'main', runId: 'run-1'),
      );
      await session.appendRecord(
        StepAttemptRecord(
          id: 'step-1',
          lane: 'main',
          runId: 'run-1',
          step: 'compaction',
          attempt: 2,
          resultEntryId: 'result-1',
          compactionReason: CompactionReason.threshold,
        ),
      );
      await session.appendRecord(
        ToolStartedRecord(
          id: 'tool-1',
          lane: 'main',
          runId: 'run-1',
          assistantEntryId: 'assistant-1',
          toolIndex: 4,
          toolCallId: 'call-1',
          toolName: 'read',
          effectiveArgs: const {'path': 'image.png'},
          resultEntryId: 'tool-result-1',
          replay: ReplayMode.safe,
        ),
      );
      await session.appendRecord(
        QueueEnqueuedRecord(
          id: 'queue-1',
          lane: 'main',
          queue: QueueKind.steer,
          target: queuedEntry,
          runId: 'run-1',
        ),
      );
      await session.appendRecord(
        QueueCancelledRecord(
          id: 'cancel-1',
          lane: 'main',
          entryId: 'queued-entry',
          runId: 'run-1',
        ),
      );
      await session.appendRecord(
        WriteDeferredRecord(
          id: 'deferred-1',
          lane: 'main',
          runId: 'run-1',
          target: deferredEntry,
        ),
      );
      await session.appendRecord(
        UsageRecord(
          id: 'usage-1',
          lane: 'main',
          usage: const Usage(
            input: 10,
            output: 4,
            totalTokens: 14,
            cost: Cost(total: 0.25),
          ),
          cause: UsageCause.tool,
          runId: 'run-1',
          toolCallId: 'call-1',
          details: const {'provider': 'test'},
        ),
      );
      await session.appendRecord(
        OperationFinishedRecord(
          id: 'finish-1',
          lane: 'main',
          runId: 'run-1',
          outcome: OperationOutcomeKind.failed,
          error: (code: 'failed', message: 'expected failure'),
        ),
      );

      final reopened = JsonlSessionStorage(file, metadata);
      final records = await reopened.findRecords(
        const RecordQuery(order: EntryOrder.oldestFirst),
      );
      expect(records.length, 9);
      expect(records.map((record) => record.runtimeType), [
        OperationStartedRecord,
        AbortRequestedRecord,
        StepAttemptRecord,
        ToolStartedRecord,
        QueueEnqueuedRecord,
        QueueCancelledRecord,
        WriteDeferredRecord,
        UsageRecord,
        OperationFinishedRecord,
      ]);
      final started = records.first as OperationStartedRecord;
      expect(started.intent.originalPrompt.single, isA<UserMessage>());
      expect(started.intent.initialMessages.single, isA<MessageEntry>());
      expect(started.intent.resumeData, {'cursor': 3});
      final tool = records[3] as ToolStartedRecord;
      expect(tool.effectiveArgs, {'path': 'image.png'});
      expect(tool.replay, ReplayMode.safe);
      final usage = records[7] as UsageRecord;
      expect(usage.usage.totalTokens, 14);
      expect(usage.usage.cost.total, 0.25);
      final finished = records.last as OperationFinishedRecord;
      expect(finished.outcome, OperationOutcomeKind.failed);
      expect(finished.error?.message, 'expected failure');
      expect(await reopened.findOpenOperations('main'), isEmpty);
    });

    test('buildSessionContext collapses after compaction entry', () async {
      final file = File('${tmp.path}${Platform.pathSeparator}s2.jsonl');
      const metadata = SessionMetadata(id: 's2', createdAt: 1);
      final storage = await JsonlSessionStorage.create(file.path, metadata);
      final session = Session(storage);

      await session.appendMessage(UserMessage.text('old question'));
      await session.appendMessage(
        _assistant('old answer', usage: const Usage(totalTokens: 900)),
      );

      await session.appendEntry(
        CompactionEntry(
          id: 'c',
          summary: 'the old talk',
          retainedTail: [UserMessage.text('recent')],
          tokensBefore: 5000,
          details: const CompactionDetails(
            readFiles: ['old.txt'],
            modifiedFiles: ['new.txt'],
          ),
          usage: const Usage(totalTokens: 12),
        ),
        'main',
      );

      final entries = await session.findEntriesOnBranch(
        const EntryQuery(order: EntryOrder.oldestFirst),
      );
      final context = buildSessionContext(entries);
      // compaction 条目折叠其上方历史 → 摘要消息 + 保留尾部。
      expect(context.messages.length, 2);
      expect(context.messages.first, isA<CompactionSummaryMessage>());
      expect((context.messages.last as UserMessage).text, 'recent');
      expect(
        resolveAgentContextUsage(context.messages, contextWindow: 1000).tokens,
        isNull,
      );

      // 重放后语义一致。
      final reopened = JsonlSessionStorage(file, metadata);
      final entries2 = await reopened.findEntriesOnBranch(
        const EntryQuery(order: EntryOrder.oldestFirst),
        const BranchBounds(),
        start: (await reopened.getLanes()).first.leafId!,
      );
      final context2 = buildSessionContext(entries2);
      expect(context2.messages.length, 2);
      expect(
        resolveAgentContextUsage(context2.messages, contextWindow: 1000).tokens,
        isNull,
      );
      final reopenedCompaction = entries2.whereType<CompactionEntry>().single;
      expect(reopenedCompaction.usage?.totalTokens, 12);
      final details = reopenedCompaction.details as CompactionDetails;
      expect(details.readFiles, ['old.txt']);
      expect(details.modifiedFiles, ['new.txt']);
    });

    test('listWithFileInfo reports header metadata and file stat', () async {
      final repo = JsonlSessionRepo(Directory(tmp.path));
      final a = await repo.create();
      await a.appendMessage(UserMessage.text('first message text'));
      final b = await repo.create();
      await b.appendMessage(UserMessage.text('derive my name please'));

      final aId = (await a.getMetadata()).id;
      final bId = (await b.getMetadata()).id;
      final expectedModifiedAt = DateTime(2026, 1, 2, 3, 4, 5);
      final aFile = File(
        '${tmp.path}${Platform.pathSeparator}agent_chat'
        '${Platform.pathSeparator}sessions${Platform.pathSeparator}$aId.jsonl',
      );
      final bFile = File(
        '${tmp.path}${Platform.pathSeparator}agent_chat'
        '${Platform.pathSeparator}sessions${Platform.pathSeparator}$bId.jsonl',
      );
      await aFile.setLastModified(expectedModifiedAt);
      await bFile.setLastModified(expectedModifiedAt.add(const Duration(days: 1)));

      final listed = await repo.listWithFileInfo();
      expect([for (final item in listed) item.metadata.id], [bId, aId]);
      final byId = {for (final item in listed) item.metadata.id: item};
      expect(
        byId[aId]!.modifiedAt.millisecondsSinceEpoch,
        expectedModifiedAt.millisecondsSinceEpoch,
      );
      expect(byId[aId]!.path, aFile.path);
      expect(byId[aId]!.size, aFile.lengthSync());
    });

    test('listWithFileInfo skips files without a header first line', () async {
      final repo = JsonlSessionRepo(Directory(tmp.path));
      final valid = await repo.create();
      final validId = (await valid.getMetadata()).id;
      final sessions = Directory(
        '${tmp.path}${Platform.pathSeparator}agent_chat'
        '${Platform.pathSeparator}sessions',
      );
      File(
        '${sessions.path}${Platform.pathSeparator}blank-first-line.jsonl',
      ).writeAsStringSync('\n{"op":"header","id":"late","createdAt":1}\n');
      File(
        '${sessions.path}${Platform.pathSeparator}not-a-header.jsonl',
      ).writeAsStringSync('{"op":"entry"}\n');

      final listed = await repo.listWithFileInfo();
      expect([for (final item in listed) item.metadata.id], [validId]);
    });
  });

  group('Pi 1.6 harness alignment', () {
    test('sliceHead, sliceTail, and truncateLine do not split surrogate pairs', () {
      const emoji = '\u{1F600}'; // 2 UTF-16 code units
      const sample = 'ab${emoji}cd';
      expect(sliceHead(sample, 3), 'ab');
      expect(sliceHead(sample, 4), 'ab$emoji');
      expect(sliceTail(sample, 3), 'cd');
      expect(sliceTail(sample, 4), '${emoji}cd');
      expect(truncateLine(sample, 3).text, 'ab... [truncated]');
    });

    test('serializeConversation omits thinking blocks and keeps surrogate integrity', () {
      const emoji = '\u{1F600}';
      final oversizedTool = '${'a' * (toolResultMaxChars - 1)}${emoji}tail';
      final serialized = serializeConversation([
        UserMessage.text('question'),
        AssistantMessage(
          content: const [
            AssistantThinkingContent('private reasoning'),
            AssistantTextContent('visible answer'),
          ],
          stopReason: StopReason.stop,
        ),
        ToolResultMessage(
          toolCallId: 'c1',
          toolName: 'read',
          content: [ToolResultTextContent(oversizedTool)],
        ),
      ]);

      expect(serialized, isNot(contains('private reasoning')));
      expect(serialized, contains('[Assistant]: visible answer'));
      // Verify no lone high surrogate was emitted at truncation boundary.
      final units = serialized.codeUnits;
      for (var i = 0; i < units.length; i++) {
        final isHigh = units[i] >= 0xD800 && units[i] <= 0xDBFF;
        if (isHigh) {
          expect(i + 1 < units.length, isTrue);
          expect(units[i + 1] >= 0xDC00 && units[i + 1] <= 0xDFFF, isTrue);
        }
      }
    });

    test('findCutPoint keeps preceding assistant tool call when trailing tool result exceeds budget', () {
      final entries = <SessionEntry>[
        MessageEntry(id: 'u1', message: UserMessage.text('old question')),
        MessageEntry(id: 'a1', message: _assistant('old answer')),
        MessageEntry(id: 'u2', message: UserMessage.text('second question')),
        MessageEntry(
          id: 'a2',
          message: AssistantMessage(
            content: const [
              ToolCallContent(id: 'tc1', name: 'read', arguments: {}),
            ],
            stopReason: StopReason.toolUse,
          ),
        ),
        MessageEntry(
          id: 't2',
          message: ToolResultMessage(
            toolCallId: 'tc1',
            toolName: 'read',
            content: [ToolResultTextContent('x' * 4000)],
          ),
        ),
      ];

      final cut = findCutPoint(entries, 0, entries.length, 200);
      expect(cut.firstKeptEntryIndex, 3);
      expect(cut.isSplitTurn, isTrue);
      expect(cut.turnStartIndex, 2);
    });

    test('compact rejects length-truncated summaries and tool calls, and omits fixed maxTokens cap', () async {
      final entries = <SessionEntry>[
        for (var i = 0; i < 6; i++) ...[
          MessageEntry(id: 'u$i', message: UserMessage.text('msg ${'a' * 200} $i')),
          MessageEntry(id: 'a$i', message: _assistant('reply $i')),
        ],
      ];
      final prep = prepareCompaction(
        entries,
        const CompactionSettings(
          enabled: true,
          reserveTokens: 100,
          keepRecentTokens: 100,
        ),
      ).valueOrNull!;

      SimpleStreamOptions? receivedOptions;
      final lengthResult = await compact(
        prep,
        (model, context, [options]) async {
          receivedOptions = options;
          return AssistantMessage(
            content: const [AssistantTextContent('truncated summary')],
            stopReason: StopReason.length,
          );
        },
        _model,
      );
      expect(receivedOptions?.maxTokens, isNull);
      expect(lengthResult.errorOrNull?.code, CompactionErrorCode.summarizationFailed);
      expect(lengthResult.errorOrNull?.message, contains('incomplete'));

      final toolCallResult = await compact(
        prep,
        (model, context, [options]) async => AssistantMessage(
          content: const [
            ToolCallContent(id: 't1', name: 'read', arguments: {}),
          ],
          stopReason: StopReason.toolUse,
        ),
        _model,
      );
      expect(toolCallResult.errorOrNull?.code, CompactionErrorCode.summarizationFailed);
      expect(toolCallResult.errorOrNull?.message, contains('attempted to call a tool'));
    });

    test('detectSupportedImageMimeType requires full GIF87a or GIF89a header', () {
      expect(
        detectSupportedImageMimeType(Uint8List.fromList('GIF89a...'.codeUnits)),
        'image/gif',
      );
      expect(
        detectSupportedImageMimeType(Uint8List.fromList('GIF87a...'.codeUnits)),
        'image/gif',
      );
      expect(
        detectSupportedImageMimeType(Uint8List.fromList('GIFxxxx'.codeUnits)),
        isNull,
      );
    });

    test('applyReplacementsToOriginal preserves line endings of untouched lines', () {
      const original = 'line1\r\nline2\nline3\r\n';
      final normalized = normalizeToLF(original);
      final applied = applyEditsToNormalizedContent(
        normalized,
        const [Edit(oldText: 'line2', newText: 'updated2')],
        'mixed.txt',
      );
      final updated = applyReplacementsToOriginal(original, applied.replacements);
      expect(updated, 'line1\r\nupdated2\nline3\r\n');
    });

    test('SessionJsonlCodec round-trips thinkingLevel and tool durationMs', () {
      final assistant = AssistantMessage(
        content: const [AssistantTextContent('ok')],
        stopReason: StopReason.stop,
        provider: 'openai',
        model: 'gpt-6.2-sol',
        thinkingLevel: 'xhigh',
        timestamp: 100,
      );
      final toolResult = ToolResultMessage(
        toolCallId: 'c1',
        toolName: 'read',
        content: const [ToolResultTextContent('data')],
        durationMs: 42,
        timestamp: 101,
      );

      final decodedAssistant =
          decodeMessage(encodeMessage(assistant)) as AssistantMessage;
      final decodedTool =
          decodeMessage(encodeMessage(toolResult)) as ToolResultMessage;

      expect(decodedAssistant.thinkingLevel, 'xhigh');
      expect(decodedTool.durationMs, 42);
    });
  });

  group('Pi 1.10 harness alignment', () {
    BashExecutionMessage bash({
      bool excludeFromContext = false,
      bool truncated = false,
      String? fullOutputPath,
      String? fullOutputError,
    }) => BashExecutionMessage(
      command: 'git diff',
      output: 'x' * 800,
      exitCode: 0,
      cancelled: false,
      truncated: truncated,
      fullOutputPath: fullOutputPath,
      fullOutputError: fullOutputError,
      excludeFromContext: excludeFromContext,
      timestamp: 1,
    );

    test('estimateTokens ignores !! bash output excluded from context', () {
      // #12513: the model never sees it, so it must not trigger compaction.
      expect(estimateTokens(bash(excludeFromContext: true)), 0);
      expect(estimateTokens(bash()), 202);
    });

    test('bash execution text says why the full output is missing', () {
      expect(
        bashExecutionToText(bash(truncated: true, fullOutputPath: '/t/a.log')),
        endsWith('[Output truncated. Full output: /t/a.log]'),
      );
      expect(
        bashExecutionToText(bash(truncated: true, fullOutputError: 'ENOSPC')),
        endsWith('[Output truncated. Could not save the full output: ENOSPC]'),
      );
      expect(
        bashExecutionToText(bash(truncated: true)),
        endsWith('[Output truncated]'),
      );
      expect(bashExecutionToText(bash()), isNot(contains('[Output')));
    });

    test('truncateTail keeps the end of an over-long line before blank lines', () {
      // #12350: the output used to be only the blank line.
      final result = truncateTail('first line\n${'y' * 60000}END\n\n');
      expect(result.lastLinePartial, isTrue);
      expect(result.content, matches(RegExp(r'^y+END\n$')));
      expect(result.outputLines, 2);
      expect(result.outputBytes, defaultMaxBytes);
    });

    for (final length in [60000, 219000]) {
      test('bash shows the end of an over-long line followed by a blank line '
          '($length bytes)', () async {
        final env = _ScriptedShellEnv(
          'first line\n${'y' * length}END\n\n',
          workingDirectory: tmp.path,
          tempFileDirectory: tmp.path,
        );
        final result = await createBashTool().executeWithContext(
          'call-long-line',
          {'command': 'long-line'},
          null,
          null,
          ExecutionToolContext(env: env),
        );
        final text = (result.content.single as ToolResultTextContent).text;
        final details = result.details as BashToolDetails;

        expect(details.truncation?.lastLinePartial, isTrue);
        expect(text, matches(RegExp(r'^y+END\n')));
        expect(text, contains('[Showing last 50.0KB of line 2 '));
        expect(details.fullOutputPath, isNotNull);
        expect(details.fullOutputError, isNull);
      });
    }

    test('bash keeps truncated output when the temp file cannot be created', () async {
      // #10585: a full disk used to fail the whole command.
      final env = _ScriptedShellEnv(
        List.generate(3000, (i) => 'line $i').join('\n'),
        workingDirectory: tmp.path,
        tempFileError: 'ENOSPC: no space left on device',
      );
      final result = await createBashTool().executeWithContext(
        'call-no-temp',
        {'command': 'many-lines'},
        null,
        null,
        ExecutionToolContext(env: env),
      );
      final text = (result.content.single as ToolResultTextContent).text;
      final details = result.details as BashToolDetails;

      expect(text, startsWith('line 1000\n'));
      expect(
        text,
        endsWith(
          '[Showing lines 1001-3000 of 3000. Could not save the full output: '
          'ENOSPC: no space left on device]',
        ),
      );
      expect(details.fullOutputPath, isNull);
      expect(details.fullOutputError, 'ENOSPC: no space left on device');
    });

    test('bash drops a partly written temp file when a write fails', () async {
      final env = _ScriptedShellEnv(
        List.generate(3000, (i) => 'line $i').join('\n'),
        workingDirectory: tmp.path,
        tempFileDirectory: tmp.path,
        failAppendAfter: 1,
      );
      final result = await createBashTool().executeWithContext(
        'call-write-fails',
        {'command': 'many-lines'},
        null,
        null,
        ExecutionToolContext(env: env),
      );
      final text = (result.content.single as ToolResultTextContent).text;
      final details = result.details as BashToolDetails;

      expect(env.createdTempFile, isNotNull);
      expect(File(env.createdTempFile!).existsSync(), isFalse);
      expect(details.fullOutputPath, isNull);
      expect(details.fullOutputError, 'disk quota exceeded');
      expect(text, endsWith('Could not save the full output: disk quota exceeded]'));
    });

    test(
      'file mutations share one queue for a missing file named in different '
      'casing on Windows',
      () async {
        final env = DartIoExecutionEnv(workingDirectory: tmp.path);
        final order = <String>[];
        await Future.wait([
          withFileMutationQueue(env, '${tmp.path}/new.txt', () async {
            order.add('lower:start');
            await Future<void>.delayed(const Duration(milliseconds: 30));
            order.add('lower:end');
          }),
          withFileMutationQueue(env, '${tmp.path}/NEW.txt', () async {
            order.add('upper:start');
            order.add('upper:end');
          }),
        ]);

        expect(order, ['lower:start', 'lower:end', 'upper:start', 'upper:end']);
      },
      skip: Platform.isWindows
          ? false
          : 'Path casing is only folded on Windows (Pi getPathComparisonKey).',
    );
  });
}

/// Feeds a fixed output through `onStdout` in 8 KiB chunks, like a real shell.
final class _ScriptedShellEnv extends DartIoExecutionEnv {
  _ScriptedShellEnv(
    this.output, {
    required super.workingDirectory,
    this.tempFileError,
    this.tempFileDirectory,
    this.failAppendAfter,
  });

  final String output;
  final String? tempFileError;
  final String? tempFileDirectory;
  final int? failAppendAfter;
  String? createdTempFile;
  var _appends = 0;

  @override
  Future<HarnessResult<ShellExecResult, ExecutionError>> exec(
    String command, [
    ShellExecOptions? options,
  ]) async {
    for (var i = 0; i < output.length; i += 8192) {
      final end = i + 8192 < output.length ? i + 8192 : output.length;
      options?.onStdout?.call(output.substring(i, end));
    }
    return ok(const ShellExecResult(stdout: '', stderr: '', exitCode: 0));
  }

  @override
  Future<HarnessResult<String, FileError>> createTempFile({
    String? prefix,
    String? suffix,
    AbortSignal? abortSignal,
  }) async {
    if (tempFileError case final message?) {
      return err(FileError(FileErrorCode.unknown, message));
    }
    if (tempFileDirectory case final directory?) {
      final path = '$directory/${prefix ?? ''}output${suffix ?? ''}';
      File(path).writeAsStringSync('');
      return ok(createdTempFile = path);
    }
    return super.createTempFile(
      prefix: prefix,
      suffix: suffix,
      abortSignal: abortSignal,
    );
  }

  @override
  Future<HarnessResult<void, FileError>> appendFile(
    String path,
    Object content, [
    AbortSignal? abortSignal,
  ]) async {
    final limit = failAppendAfter;
    if (limit != null && ++_appends > limit) {
      return err(FileError(FileErrorCode.unknown, 'disk quota exceeded', path));
    }
    return super.appendFile(path, content, abortSignal);
  }
}
