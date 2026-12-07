import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/agent/agent.dart';
import 'package:nai_launcher/core/agent/harness/session/session.dart';
import 'package:nai_launcher/core/agent/harness/session/session_jsonl.dart';
import 'package:nai_launcher/core/agent/resources/agent_chat_resource_draft_store.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/presentation/agent_chat/providers/agent_chat_state.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_chat_draft_controller.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_chat_session_controller.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_session_recovery_service.dart';

void main() {
  late Directory hiveDirectory;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp(
      'agent-session-controller-recovery-hive-',
    );
    Hive.init(hiveDirectory.path);
    await Hive.openBox(StorageKeys.settingsBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (hiveDirectory.existsSync()) {
      hiveDirectory.deleteSync(recursive: true);
    }
  });

  group('AgentChatSessionController OD-2 wiring', () {
    test(
      'surfaces read-only diagnostic on damaged switch and activates explicit verified copy without touching source',
      () async {
        final dir = await Directory.systemTemp.createTemp('od2-controller-');
        addTearDown(() => dir.delete(recursive: true));
        final repo = JsonlSessionRepo(dir);
        final healthy = await repo.create(
          const SessionCreateOptions(id: 'healthy'),
        );
        await healthy.appendMessage(UserMessage.text('healthy msg'));

        final legacyFile = AgentSessionRecoveryService.sessionFileForId(
          repo,
          'legacy-mid',
        );
        legacyFile.writeAsStringSync(
          '${[
            jsonEncode({'op': 'header', 'id': 'legacy-mid', 'createdAt': 1}),
            jsonEncode({
              'op': 'fact',
              'seq': 1,
              'fact': 'name',
              'name': 'before',
            }),
            '{damaged middle',
            jsonEncode({
              'op': 'fact',
              'seq': 2,
              'fact': 'name',
              'name': 'legacy recovered',
            }),
          ].join('\n')}\n',
        );
        final legacyOriginalBytes = legacyFile.readAsBytesSync();

        var state = const AgentChatState();
        final localStorage = LocalStorageService();
        final draftController = AgentChatDraftController(
          resourceStore: AgentChatResourceDraftStore(
            File('${dir.path}${Platform.pathSeparator}drafts.json'),
          ),
          localStorage: localStorage,
          readState: () => state,
          writeState: (next) => state = next,
          createResourceResolver: () => throw UnimplementedError(),
          isMounted: () => true,
        );
        final controller = AgentChatSessionController(
          repository: repo,
          localStorage: localStorage,
          draftController: draftController,
          workspaceDir: dir.path,
          buildAgent: () async => Agent(
            AgentOptions(
              streamFn: (model, context, [options]) =>
                  throw UnimplementedError(),
            ),
          ),
          buildSystemPrompt: () async => '',
          readState: () => state,
          writeState: (next) => state = next,
          isMounted: () => true,
        );

        await controller.activateSession('healthy');
        expect(state.activeSessionId, 'healthy');

        await controller.switchSession('legacy-mid');
        expect(state.activeSessionId, 'healthy');
        expect(controller.pendingRecoveryDiagnostic, isNotNull);
        expect(
          controller.pendingRecoveryDiagnostic!.canCreateVerifiedCopy,
          isTrue,
        );
        expect(state.error, contains('legacy-mid'));
        expect(legacyFile.readAsBytesSync(), legacyOriginalBytes);

        final recovered = await controller.recoverLegacySessionAsVerifiedCopy(
          'legacy-mid',
          recoveredSessionId: 'legacy-mid-verified',
        );
        expect(recovered.metadata.id, 'legacy-mid-verified');
        expect(state.activeSessionId, 'legacy-mid-verified');
        expect(controller.pendingRecoveryDiagnostic, isNull);
        expect(await controller.session!.getName(), 'legacy recovered');
        expect(legacyFile.readAsBytesSync(), legacyOriginalBytes);
      },
    );

    test(
      'restoreLastSession falls back cleanly when last active session has a real seq gap',
      () async {
        final dir = await Directory.systemTemp.createTemp('od2-restore-');
        addTearDown(() => dir.delete(recursive: true));
        final repo = JsonlSessionRepo(dir);
        final good = await repo.create(const SessionCreateOptions(id: 'good'));
        await good.appendMessage(UserMessage.text('still good'));

        final gapFile = AgentSessionRecoveryService.sessionFileForId(
          repo,
          'gapped',
        );
        gapFile.writeAsStringSync(
          '${[
            jsonEncode({'op': 'header', 'id': 'gapped', 'createdAt': 2}),
            jsonEncode({'op': 'fact', 'seq': 1, 'fact': 'name', 'name': 'one'}),
            jsonEncode({'op': 'fact', 'seq': 3, 'fact': 'name', 'name': 'gap'}),
          ].join('\n')}\n',
        );
        final gapOriginalBytes = gapFile.readAsBytesSync();

        final localStorage = LocalStorageService();
        await localStorage.setSetting(
          StorageKeys.agentChatActiveSession,
          'gapped',
        );

        var state = const AgentChatState();
        final draftController = AgentChatDraftController(
          resourceStore: AgentChatResourceDraftStore(
            File('${dir.path}${Platform.pathSeparator}drafts.json'),
          ),
          localStorage: localStorage,
          readState: () => state,
          writeState: (next) => state = next,
          createResourceResolver: () => throw UnimplementedError(),
          isMounted: () => true,
        );
        final controller = AgentChatSessionController(
          repository: repo,
          localStorage: localStorage,
          draftController: draftController,
          workspaceDir: dir.path,
          buildAgent: () async => Agent(
            AgentOptions(
              streamFn: (model, context, [options]) =>
                  throw UnimplementedError(),
            ),
          ),
          buildSystemPrompt: () async => '',
          readState: () => state,
          writeState: (next) => state = next,
          isMounted: () => true,
        );

        await controller.restoreLastSession();

        expect(state.activeSessionId, 'good');
        expect(controller.pendingRecoveryDiagnostic, isNotNull);
        expect(
          controller.pendingRecoveryDiagnostic!.status,
          AgentSessionIntegrityStatus.unrecoverable,
        );
        expect(
          controller.pendingRecoveryDiagnostic!.canCreateVerifiedCopy,
          isFalse,
        );
        expect(state.error, contains('gapped'));
        expect(gapFile.readAsBytesSync(), gapOriginalBytes);
      },
    );

    test(
      'activateSession opens a valid 31st session omitted by repository list limit without error',
      () async {
        final dir = await Directory.systemTemp.createTemp('od2-over-limit-');
        addTearDown(() => dir.delete(recursive: true));
        final repo = JsonlSessionRepo(dir);
        final baseline = DateTime(2026, 1, 1);

        final oldest = await repo.create(
          const SessionCreateOptions(id: 'session-oldest'),
        );
        await oldest.setName('oldest valid session');
        AgentSessionRecoveryService.sessionFileForId(
          repo,
          'session-oldest',
        ).setLastModifiedSync(baseline);

        for (var i = 1; i <= 31; i++) {
          final id = 'session-$i';
          await repo.create(SessionCreateOptions(id: id));
          AgentSessionRecoveryService.sessionFileForId(
            repo,
            id,
          ).setLastModifiedSync(baseline.add(Duration(minutes: i)));
        }

        // Confirm repository.list() omits session-oldest due to _listLimit = 30.
        expect(
          (await repo.list()).any((item) => item.id == 'session-oldest'),
          isFalse,
        );

        var state = const AgentChatState();
        final localStorage = LocalStorageService();
        final draftController = AgentChatDraftController(
          resourceStore: AgentChatResourceDraftStore(
            File('${dir.path}${Platform.pathSeparator}drafts.json'),
          ),
          localStorage: localStorage,
          readState: () => state,
          writeState: (next) => state = next,
          createResourceResolver: () => throw UnimplementedError(),
          isMounted: () => true,
        );
        final controller = AgentChatSessionController(
          repository: repo,
          localStorage: localStorage,
          draftController: draftController,
          workspaceDir: dir.path,
          buildAgent: () async => Agent(
            AgentOptions(
              streamFn: (model, context, [options]) =>
                  throw UnimplementedError(),
            ),
          ),
          buildSystemPrompt: () async => '',
          readState: () => state,
          writeState: (next) => state = next,
          isMounted: () => true,
        );

        await controller.activateSession('session-oldest');

        expect(state.activeSessionId, 'session-oldest');
        expect(state.error, isEmpty);
        expect(controller.pendingRecoveryDiagnostic, isNull);
        expect(await controller.session!.getName(), 'oldest valid session');
      },
    );

    test(
      'activateSession rejects an unlisted file with a damaged header and publishes diagnostic without touching source',
      () async {
        final dir = await Directory.systemTemp.createTemp('od2-bad-header-');
        addTearDown(() => dir.delete(recursive: true));
        final repo = JsonlSessionRepo(dir);
        final brokenFile = AgentSessionRecoveryService.sessionFileForId(
          repo,
          'broken-header',
        );
        brokenFile.parent.createSync(recursive: true);
        brokenFile.writeAsStringSync('{not-a-header\n');
        final originalBytes = brokenFile.readAsBytesSync();

        var state = const AgentChatState();
        final localStorage = LocalStorageService();
        final draftController = AgentChatDraftController(
          resourceStore: AgentChatResourceDraftStore(
            File('${dir.path}${Platform.pathSeparator}drafts.json'),
          ),
          localStorage: localStorage,
          readState: () => state,
          writeState: (next) => state = next,
          createResourceResolver: () => throw UnimplementedError(),
          isMounted: () => true,
        );
        final controller = AgentChatSessionController(
          repository: repo,
          localStorage: localStorage,
          draftController: draftController,
          workspaceDir: dir.path,
          buildAgent: () async => Agent(
            AgentOptions(
              streamFn: (model, context, [options]) =>
                  throw UnimplementedError(),
            ),
          ),
          buildSystemPrompt: () async => '',
          readState: () => state,
          writeState: (next) => state = next,
          isMounted: () => true,
        );

        await expectLater(
          controller.activateSession('broken-header'),
          throwsA(
            isA<SessionError>().having(
              (error) => error.code,
              'code',
              SessionErrorCode.invalidEntry,
            ),
          ),
        );
        expect(controller.pendingRecoveryDiagnostic, isNotNull);
        expect(
          controller.pendingRecoveryDiagnostic!.status,
          AgentSessionIntegrityStatus.unrecoverable,
        );
        expect(state.error, isNotEmpty);
        expect(brokenFile.readAsBytesSync(), originalBytes);
      },
    );
  });
}
