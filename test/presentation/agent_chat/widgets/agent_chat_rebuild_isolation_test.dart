import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/agent_chat/providers/agent_chat_notifier.dart';
import 'package:nai_launcher/presentation/agent_chat/widgets/agent_chat_messages.dart';
import 'package:nai_launcher/presentation/agent_chat/widgets/agent_chat_panel.dart';

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = Directory.systemTemp.createTempSync(
      'agent_chat_rebuild_isolation_hive_',
    );
    Hive.init(hiveDir.path);
    await Hive.openBox(StorageKeys.settingsBox, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close().timeout(const Duration(seconds: 10));
    if (hiveDir.existsSync()) hiveDir.deleteSync(recursive: true);
  });

  setUp(() {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.windows,
    );
    AgentChatPanel.resetDebugCounters();
    AgentChatMessages.resetDebugCounters();
  });

  tearDown(() => PlatformCapabilities.debugOverride = null);

  testWidgets(
    'composer typing causes 0 thread projections and streaming tokens avoid rebuilding unrelated chrome',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync(
        'agent_chat_rebuild_panel_',
      );
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(_MemoryLocalStorage()),
          secureStorageServiceProvider.overrideWithValue(_MemorySecureStorage()),
          agentChatNotifierProvider.overrideWith(
            () => _StreamingTestNotifier(
              supportDir: tempDir,
              workspaceDir: tempDir,
            ),
          ),
        ],
      );
      addTearDown(() {
        container.dispose();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      await tester.runAsync(() async {
        container.read(agentChatNotifierProvider);
        for (var attempt = 0; attempt < 200; attempt++) {
          if (container.read(agentChatNotifierProvider).initialized) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });

      final notifier =
          container.read(agentChatNotifierProvider.notifier)
              as _StreamingTestNotifier;
      notifier.seedConversation(
        messages: [
          UserMessage.text('Hello agent', timestamp: 1700000000000),
          AssistantMessage(
            content: const [AssistantTextContent('Initial assistant reply.')],
            stopReason: StopReason.stop,
            timestamp: 1700000001000,
          ),
        ],
      );

      tester.view.physicalSize = const Size(1100, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(width: 720, height: 760, child: AgentChatPanel()),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Initial assistant reply.'), findsOneWidget);
      expect(AgentChatMessages.debugThreadProjectionCount, 1);

      // Phase 1: Typing 10 characters one-by-one in composer.
      final projectionsBeforeTyping =
          AgentChatMessages.debugThreadProjectionCount;
      final panelBuildsBeforeTyping = AgentChatPanel.debugPanelBuildCount;
      final headerBuildsBeforeTyping = AgentChatPanel.debugHeaderBuildCount;
      final messagesBuildsBeforeTyping =
          AgentChatPanel.debugMessagesSlotBuildCount;
      final statusBuildsBeforeTyping = AgentChatPanel.debugStatusBuildCount;
      final composerBuildsBeforeTyping = AgentChatPanel.debugComposerBuildCount;

      final inputFinder = find.byKey(const ValueKey('agent-chat-input'));
      expect(inputFinder, findsOneWidget);
      const typedPhrase = 'hello test';
      for (var i = 1; i <= typedPhrase.length; i++) {
        await tester.enterText(inputFinder, typedPhrase.substring(0, i));
        await tester.pump();
      }

      // Strictly 0 AgentChatThreadModel.fromMessages reconstructions while typing!
      expect(
        AgentChatMessages.debugThreadProjectionCount - projectionsBeforeTyping,
        0,
      );
      // Zero panel/header/messages/status rebuilds on composer typing!
      expect(
        AgentChatPanel.debugPanelBuildCount - panelBuildsBeforeTyping,
        0,
      );
      expect(
        AgentChatPanel.debugHeaderBuildCount - headerBuildsBeforeTyping,
        0,
      );
      expect(
        AgentChatPanel.debugMessagesSlotBuildCount - messagesBuildsBeforeTyping,
        0,
      );
      expect(
        AgentChatPanel.debugStatusBuildCount - statusBuildsBeforeTyping,
        0,
      );
      // Composer only rebuilds once when draft flips empty -> non-empty.
      expect(
        AgentChatPanel.debugComposerBuildCount - composerBuildsBeforeTyping,
        1,
      );
      expect(container.read(agentChatNotifierProvider).composerText, typedPhrase);

      // Phase 2: Streaming 10 assistant token chunks while messages/turns are unchanged.
      notifier.beginStreaming();
      await tester.pump();

      final projectionsBeforeStreamTokens =
          AgentChatMessages.debugThreadProjectionCount;
      final panelBuildsBeforeStreamTokens = AgentChatPanel.debugPanelBuildCount;
      final headerBuildsBeforeStreamTokens =
          AgentChatPanel.debugHeaderBuildCount;
      final statusBuildsBeforeStreamTokens =
          AgentChatPanel.debugStatusBuildCount;
      final composerBuildsBeforeStreamTokens =
          AgentChatPanel.debugComposerBuildCount;

      var accumulated = '';
      for (var token = 1; token <= 10; token++) {
        accumulated = '$accumulated token$token';
        notifier.emitStreamingText(accumulated);
        await tester.pump();
      }

      // Strictly 0 thread projections across all 10 streaming token updates!
      expect(
        AgentChatMessages.debugThreadProjectionCount -
            projectionsBeforeStreamTokens,
        0,
      );
      // Unrelated chrome (panel shell, header, status, composer) rebuilds 0 times!
      expect(
        AgentChatPanel.debugPanelBuildCount - panelBuildsBeforeStreamTokens,
        0,
      );
      expect(
        AgentChatPanel.debugHeaderBuildCount - headerBuildsBeforeStreamTokens,
        0,
      );
      expect(
        AgentChatPanel.debugStatusBuildCount - statusBuildsBeforeStreamTokens,
        0,
      );
      expect(
        AgentChatPanel.debugComposerBuildCount -
            composerBuildsBeforeStreamTokens,
        0,
      );
      expect(find.textContaining('token10'), findsOneWidget);

      // Phase 3: Committing a new assistant message re-projects exactly once.
      final projectionsBeforeCommit =
          AgentChatMessages.debugThreadProjectionCount;
      notifier.commitAssistantMessage('Final committed answer.');
      await tester.pump();

      expect(
        AgentChatMessages.debugThreadProjectionCount - projectionsBeforeCommit,
        1,
      );
      expect(find.text('Final committed answer.'), findsOneWidget);
    },
  );
}

class _StreamingTestNotifier extends AgentChatNotifier {
  _StreamingTestNotifier({
    required super.supportDir,
    required super.workspaceDir,
  }) : super(presetSkills: const []);

  void seedConversation({required List<Message> messages}) {
    state = state.copyWith(
      routeReady: true,
      messages: List<Message>.unmodifiable(messages),
    );
  }

  void beginStreaming() {
    state = state.copyWith(
      status: AgentChatRunStatus.running,
      streamingMessage: AssistantMessage(
        content: const [AssistantTextContent('Starting')],
        stopReason: StopReason.stop,
        timestamp: 1700000002000,
      ),
    );
  }

  void emitStreamingText(String text) {
    state = state.copyWith(
      streamingMessage: AssistantMessage(
        content: [AssistantTextContent(text)],
        stopReason: StopReason.stop,
        timestamp: 1700000002000,
      ),
    );
  }

  void commitAssistantMessage(String text) {
    state = state.copyWith(
      status: AgentChatRunStatus.idle,
      clearStreamingMessage: true,
      messages: List<Message>.unmodifiable([
        ...state.messages,
        AssistantMessage(
          content: [AssistantTextContent(text)],
          stopReason: StopReason.stop,
          timestamp: 1700000003000,
        ),
      ]),
    );
  }
}

class _MemoryLocalStorage extends LocalStorageService {
  final Map<String, Object?> _values = {};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    final value = _values[key];
    return value == null ? defaultValue : value as T;
  }

  @override
  Future<void> setSetting<T>(String key, T value) async {
    _values[key] = value;
  }
}

class _MemorySecureStorage extends SecureStorageService {
  @override
  Future<String?> getAgentWebAccessExaApiKey() async => null;
}
