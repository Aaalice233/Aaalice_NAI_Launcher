import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent.dart';
import 'package:nai_launcher/core/agent/harness/compaction/compaction.dart';
import 'package:nai_launcher/core/agent/harness/harness_messages.dart';
import 'package:nai_launcher/core/agent/harness/session/session.dart';
import 'package:nai_launcher/core/agent/harness/session/session_jsonl.dart';
import 'package:nai_launcher/core/agent/resources/agent_chat_resource_draft_store.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/inpaint/inpaint_draft.dart';
import 'package:nai_launcher/data/models/inpaint/inpaint_draft_status.dart';
import 'package:nai_launcher/presentation/agent_chat/providers/agent_chat_state.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_chat_draft_controller.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_chat_session_controller.dart';

const _draftStatus = 'manualInpaintDraftStatus';

void main() {
  late Directory directory;
  late _Launcher launcher;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'agent-chat-single-writer-',
    );
    launcher = _Launcher(directory);
    for (final id in ['a', 'b']) {
      await launcher.repository.create(SessionCreateOptions(id: id));
    }
    await launcher.controller.activateSession('a');
  });

  tearDown(() => directory.delete(recursive: true));

  Future<List<String>> transcriptAfterRestart(String id) async {
    final restarted = _Launcher(directory);
    await restarted.controller.activateSession(id);
    return restarted.transcript;
  }

  // A repeated number makes replay skip the record without reporting it.
  void expectContiguousRecords(String id) {
    final sequences = _storedSequences(directory, id);
    expect(sequences, List.generate(sequences.length, (index) => index + 1));
  }

  group('renaming the active session', () {
    test('keeps the messages that follow', () async {
      final controller = launcher.controller;
      await controller.persistMessage(UserMessage.text('before 1'));
      await controller.persistMessage(UserMessage.text('before 2'));

      await controller.renameSession('a', 'renamed');
      for (final text in ['after 1', 'after 2', 'after 3']) {
        await controller.persistMessage(UserMessage.text(text));
      }

      expect(await transcriptAfterRestart('a'), [
        'before 1',
        'before 2',
        'after 1',
        'after 2',
        'after 3',
      ]);
      expect(await launcher.storedName('a'), 'renamed');
      expectContiguousRecords('a');
    });

    test('keeps the turns that follow two renames in a row', () async {
      await launcher.turn('before');

      await launcher.controller.renameSession('a', 'typo');
      await launcher.controller.renameSession('a', 'renamed');
      await launcher.turn('after');

      expect(await transcriptAfterRestart('a'), [
        'before',
        're: before',
        'after',
        're: after',
      ]);
      expect(await launcher.storedName('a'), 'renamed');
      expectContiguousRecords('a');
    });

    test('keeps the run record of the next turn', () async {
      await launcher.controller.renameSession('a', 'renamed');
      await launcher.turn('after');

      final reopened = await launcher.openStored('a');
      expect(
        (await reopened.findRecords()).map((record) => record.type),
        unorderedEquals(['operation_started', 'operation_finished']),
      );
      expectContiguousRecords('a');
    });

    test('is not undone by automatic naming', () async {
      await launcher.controller.renameSession('a', 'renamed');
      await launcher.turn('first prompt');

      expect(await launcher.storedName('a'), 'renamed');
    });

    test('still lets the last turn be rewound', () async {
      await launcher.turn('keep');
      await launcher.turn('rewind');

      await launcher.controller.renameSession('a', 'renamed');
      final checkpoint = await launcher.controller.beginRewindLastUserMessage();

      expect(checkpoint?.message.text, 'rewind');
      expect(launcher.transcript, ['keep', 're: keep']);
      expect(await transcriptAfterRestart('a'), ['keep', 're: keep']);
      expectContiguousRecords('a');
    });
  });

  test('renaming another session leaves the active one alone', () async {
    await launcher.turn('in a');

    await launcher.controller.renameSession('b', 'renamed');
    await launcher.turn('more in a');
    await launcher.controller.switchSession('b');
    await launcher.turn('in b');

    expect(await transcriptAfterRestart('a'), [
      'in a',
      're: in a',
      'more in a',
      're: more in a',
    ]);
    expect(await transcriptAfterRestart('b'), ['in b', 're: in b']);
    expect(await launcher.storedName('a'), 'in a');
    expect(await launcher.storedName('b'), 'renamed');
    expectContiguousRecords('a');
    expectContiguousRecords('b');
  });

  group('a manual inpaint draft update', () {
    for (final (stage, hold) in <(String, void Function(_Gate gate))>[
      ('its agent is being built', (gate) => launcher.agentGate = gate),
      ('the switch is being saved', (gate) => launcher.storageGate = gate),
    ]) {
      test('reaches the session being opened while $stage', () async {
        final gate = _Gate();
        hold(gate);
        final opening = launcher.controller.switchSession('b');
        await gate.reached;
        final update = launcher.controller.recordManualInpaintDraftUpdate(
          'b',
          _draft(),
        );
        await pumpEventQueue();
        gate.open();
        await Future.wait([opening, update]);
        await launcher.turn('after');

        final restored = await transcriptAfterRestart('b');
        expect(restored, [_draftStatus, 'after', 're: after']);
        expect(launcher.agentContext, restored);
        expect(await transcriptAfterRestart('a'), isEmpty);
        expectContiguousRecords('b');
      });
    }

    test('stays with the session being left', () async {
      final gate = _Gate();
      launcher.storageGate = gate;
      final opening = launcher.controller.switchSession('b');
      await gate.reached;
      final update = launcher.controller.recordManualInpaintDraftUpdate(
        'a',
        _draft(),
      );
      await pumpEventQueue();
      gate.open();
      await Future.wait([opening, update]);

      expect(await transcriptAfterRestart('a'), [_draftStatus]);
      expect(launcher.agentContext, isEmpty);
      expect(await transcriptAfterRestart('b'), isEmpty);
    });

    test('reaches the session being rewound', () async {
      await launcher.turn('rewind');
      final gate = _Gate();
      launcher.agentGate = gate;
      final rewinding = launcher.controller.beginRewindLastUserMessage();
      await gate.reached;
      final update = launcher.controller.recordManualInpaintDraftUpdate(
        'a',
        _draft(),
      );
      await pumpEventQueue();
      gate.open();
      await Future.wait([rewinding, update]);
      await launcher.turn('after');

      final restored = await transcriptAfterRestart('a');
      expect(restored, [_draftStatus, 'after', 're: after']);
      expect(launcher.agentContext, restored);
      expectContiguousRecords('a');
    });

    test('outlives a compaction that was already summarizing', () async {
      final controller = launcher.controller;
      await launcher.turn('summarized');
      await launcher.turn('kept');
      final snapshot = await controller.session!.findEntriesOnBranch();
      final retainedTail = controller.agent!.state.messages.sublist(2);

      final update = controller.recordManualInpaintDraftUpdate('a', _draft());
      final compaction = controller.recordCompaction(
        controller.session!,
        CompactResult(
          summary: 'summary',
          tokensBefore: 1,
          retainedTail: retainedTail,
        ),
        summarizedEntries: snapshot.length,
      );
      await Future.wait([update, compaction]);

      final compacted = ['compactionSummary', 'kept', 're: kept', _draftStatus];
      expect(launcher.agentContext, compacted);
      final restarted = _Launcher(directory);
      await restarted.controller.activateSession('a');
      expect(restarted.agentContext, compacted);
    });
  });
}

/// One launcher process working on the sessions stored in [directory].
class _Launcher {
  _Launcher(this.directory) : repository = JsonlSessionRepo(directory);

  final Directory directory;
  final JsonlSessionRepo repository;
  AgentChatState _state = const AgentChatState();
  _Gate? agentGate;
  _Gate? storageGate;

  late final _storage = _GatedStorage(() => storageGate);
  late final controller = AgentChatSessionController(
    repository: repository,
    localStorage: _storage,
    draftController: AgentChatDraftController(
      resourceStore: AgentChatResourceDraftStore(
        File('${directory.path}${Platform.pathSeparator}drafts.json'),
      ),
      localStorage: _storage,
      readState: () => _state,
      writeState: (next) => _state = next,
      createResourceResolver: () => throw UnimplementedError(),
      isMounted: () => true,
    ),
    workspaceDir: directory.path,
    buildAgent: () async {
      await agentGate?.pass();
      return Agent(
        AgentOptions(
          streamFn: (model, context, [options]) => throw UnimplementedError(),
        ),
      );
    },
    buildSystemPrompt: () async => '',
    readState: () => _state,
    writeState: (next) => _state = next,
    isMounted: () => true,
  );

  List<String> get transcript => _state.messages.map(_label).toList();
  List<String> get agentContext =>
      controller.agent!.state.messages.map(_label).toList();

  Future<Session> openStored(String id) async => repository.open(
    (await repository.list()).singleWhere((metadata) => metadata.id == id),
  );

  Future<String?> storedName(String id) async =>
      (await openStored(id)).getName();

  /// Persists one prompt and its reply in the order a real run does.
  Future<void> turn(String text) async {
    final prompt = UserMessage.text(text);
    final reply = AssistantMessage(
      content: [AssistantTextContent('re: $text')],
      stopReason: StopReason.stop,
    );
    controller.prepareRunPrompt(prompt);
    final turnId = (await controller.startTurn())!;
    controller.agent!.state.messages.addAll([prompt, reply]);
    await controller.persistMessage(prompt);
    await controller.autoNameSession();
    await controller.persistMessage(reply);
    await controller.finishTurn(
      turnId: turnId,
      outcome: OperationOutcomeKind.completed,
    );
  }
}

/// Holds an activation at a chosen await until [open] is called.
class _Gate {
  final _reached = Completer<void>();
  final _opened = Completer<void>();

  Future<void> get reached => _reached.future;

  Future<void> pass() {
    if (!_reached.isCompleted) _reached.complete();
    return _opened.future;
  }

  void open() => _opened.complete();
}

class _GatedStorage extends LocalStorageService {
  _GatedStorage(this._gate);

  final _Gate? Function() _gate;
  final Map<String, Object?> _values = {};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      _values[key] as T? ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    await _gate()?.pass();
    _values[key] = value;
  }
}

String _label(AgentMessage message) => switch (message) {
  UserMessage() => message.text,
  AssistantMessage() => message.text,
  HarnessCustomMessage() => message.customType,
  _ => message.role,
};

List<int> _storedSequences(Directory directory, String id) {
  final file = File(
    '${directory.path}${Platform.pathSeparator}agent_chat'
    '${Platform.pathSeparator}sessions${Platform.pathSeparator}$id.jsonl',
  );
  return [
    for (final line in file.readAsLinesSync().skip(1))
      switch (jsonDecode(line)) {
        {'entry': {'seq': final int seq}} ||
        {'record': {'seq': final int seq}} ||
        {'seq': final int seq} => seq,
        final other => throw StateError('Unexpected session line: $other'),
      },
  ];
}

InpaintDraft _draft() => InpaintDraft(
  id: 'draft',
  status: InpaintDraftStatus.submitted,
  source: const InpaintDraftAsset(
    sha256: 'source',
    sizeBytes: 1,
    width: 1,
    height: 1,
  ),
  parameterSnapshot: const {},
  estimatedAnlas: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);
