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
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/presentation/adaptive/interaction_policy.dart';
import 'package:nai_launcher/presentation/agent_chat/providers/agent_chat_notifier.dart';
import 'package:nai_launcher/presentation/agent_chat/widgets/agent_chat_panel.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/settings_card.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/settings_page_layout.dart';
import 'package:nai_launcher/presentation/widgets/character/inline_character_row.dart';
import 'package:nai_launcher/presentation/widgets/queue/execution_stats_panel.dart';

import '../../helpers/viewport_scenarios.dart';

/// Captures every FlutterError (including RenderFlex overflow) thrown while
/// executing [action] and fails if any error occurred.
Future<void> _expectZeroFlutterErrors(
  WidgetTester tester,
  String contextLabel,
  Future<void> Function() action,
) async {
  final recorded = <FlutterErrorDetails>[];
  final previousHandler = FlutterError.onError;
  FlutterError.onError = recorded.add;
  try {
    await action();
    final pending = tester.takeException();
    expect(
      pending,
      isNull,
      reason: 'Unexpected tester exception in $contextLabel: $pending',
    );
  } finally {
    FlutterError.onError = previousHandler;
  }
  expect(
    recorded,
    isEmpty,
    reason:
        'FlutterError(s) in $contextLabel:\n'
        '${recorded.map((d) => d.exceptionAsString()).join('\n')}',
  );
}

const _touchPolicy = InteractionPolicy.touchFirst;
const _desktopPolicy = InteractionPolicy(
  modality: InteractionModality.pointer,
  touchAvailable: false,
  precisePointerAvailable: true,
);

String _describePolicy(InteractionPolicy policy) =>
    policy.prefersTouchPresentation ? 'touch' : 'desktop';

void _setViewport(WidgetTester tester, ViewportScenario scenario) {
  tester.view
    ..physicalSize = scenario.size
    ..devicePixelRatio = 1
    ..padding = scenario.padding
    ..viewInsets = FakeViewPadding(bottom: scenario.keyboard);
}

void main() {
  final compactAndEdgeViewports = <ViewportScenario>[
    ...formViewports,
    // Portrait phone with 4-side SafeArea and zero keyboard.
    (
      size: const Size(320, 720),
      keyboard: 0,
      padding: const FakeViewPadding(left: 12, top: 32, right: 16, bottom: 28),
    ),
  ];

  group('Bucket B1 — Queue controls (ExecutionStatsPanel) viewport matrix', () {
    for (final textScale in const [1.0, 3.0]) {
      for (final policy in const [_touchPolicy, _desktopPolicy]) {
        testWidgets(
          'zero overflow and reachable actions across all viewports '
          '(textScale=${textScale}x, policy=${_describePolicy(policy)})',
          (tester) async {
            addTearDown(tester.view.reset);

            for (final viewport in compactAndEdgeViewports) {
              var addTapped = 0;
              _setViewport(tester, viewport);
              final label =
                  'ExecutionStatsPanel ${describeViewport(viewport)} '
                  'scale=$textScale policy=${_describePolicy(policy)}';

              await _expectZeroFlutterErrors(tester, label, () async {
                await tester.pumpWidget(
                  ProviderScope(
                    overrides: [
                      queueExecutionNotifierProvider.overrideWith(
                        _RunningQueueExecutionNotifier.new,
                      ),
                      replicationQueueNotifierProvider.overrideWith(
                        _QueueWithTasksNotifier.new,
                      ),
                    ],
                    child: localizedTestApp(
                      textScale: textScale,
                      interactionPolicy: policy,
                      home: Scaffold(
                        body: SafeArea(
                          child: SingleChildScrollView(
                            child: ExecutionStatsPanel(
                              onAddCurrentTask: () => addTapped++,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
                await tester.pump();
              });

              final addButton = find.byKey(const Key('queue-add-current-task'));
              expect(addButton, findsOneWidget, reason: label);
              expect(
                find.byType(FilledButton),
                findsWidgets,
                reason: 'Primary pause/start button missing in $label',
              );

              await tester.ensureVisible(addButton);
              await tester.pump();
              await tester.tap(addButton);
              await tester.pump();
              expect(addTapped, 1, reason: 'Add task action unreachable: $label');
            }
          },
        );
      }
    }

    testWidgets(
      'preserves queue status and action reachability across live breakpoint transitions',
      (tester) async {
        addTearDown(tester.view.reset);
        var addCount = 0;
        final container = ProviderContainer(
          overrides: [
            queueExecutionNotifierProvider.overrideWith(
              _RunningQueueExecutionNotifier.new,
            ),
            replicationQueueNotifierProvider.overrideWith(
              _QueueWithTasksNotifier.new,
            ),
          ],
        );
        addTearDown(container.dispose);

        _setViewport(tester, formViewports.first);
        await _expectZeroFlutterErrors(tester, 'initial mount', () async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: localizedTestApp(
                home: Scaffold(
                  body: SafeArea(
                    child: SingleChildScrollView(
                      child: ExecutionStatsPanel(
                        onAddCurrentTask: () => addCount++,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
        });

        final sequence = <ViewportScenario>[
          for (final w in responsiveWidths) plainViewport(Size(w, 900)),
          (size: const Size(740, 360), keyboard: 160, padding: landscapePadding),
          plainViewport(const Size(320, 800), keyboard: 280),
          plainViewport(const Size(1600, 900)),
        ];

        for (final viewport in sequence) {
          _setViewport(tester, viewport);
          await _expectZeroFlutterErrors(
            tester,
            'resize to ${describeViewport(viewport)}',
            () => tester.pump(),
          );
          expect(
            container.read(queueExecutionNotifierProvider).status,
            QueueExecutionStatus.running,
          );
          expect(
            container.read(replicationQueueNotifierProvider).tasks,
            hasLength(2),
          );
        }

        final addButton = find.byKey(const Key('queue-add-current-task'));
        await tester.ensureVisible(addButton);
        await tester.tap(addButton);
        await tester.pump();
        expect(addCount, 1);
      },
    );
  });

  group('Bucket B1 — Generation character row (InlineCharacterRow) matrix', () {
    for (final textScale in const [1.0, 3.0]) {
      testWidgets(
        'zero overflow and reachable add/select controls across viewports '
        '(textScale=${textScale}x)',
        (tester) async {
          addTearDown(tester.view.reset);

          for (final viewport in compactAndEdgeViewports) {
            final policy = viewport.size.width < 600
                ? _touchPolicy
                : _desktopPolicy;
            _setViewport(tester, viewport);
            final label =
                'InlineCharacterRow ${describeViewport(viewport)} '
                'scale=$textScale policy=${_describePolicy(policy)}';

            await _expectZeroFlutterErrors(tester, label, () async {
              await tester.pumpWidget(
                ProviderScope(
                  overrides: [
                    characterPromptRepositoryProvider.overrideWith(
                      (ref) => _MemoryCharacterPromptRepository(
                        const CharacterPromptConfig(
                          characters: [
                            CharacterPrompt(
                              id: 'alice',
                              name: 'Alice',
                              prompt: '1girl, blue_eyes',
                            ),
                            CharacterPrompt(
                              id: 'bob',
                              name: 'Bob',
                              prompt: '1boy, silver_hair',
                            ),
                          ],
                        ),
                      ),
                    ),
                    imageGenerationNotifierProvider.overrideWith(
                      _IdleImageGenerationNotifier.new,
                    ),
                  ],
                  child: localizedTestApp(
                    locale: const Locale('en'),
                    textScale: textScale,
                    interactionPolicy: policy,
                    home: const Scaffold(
                      body: SafeArea(
                        child: SingleChildScrollView(
                          child: InlineCharacterRow(),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();
            });

            expect(
              find.byKey(const Key('character-add-menu')),
              findsOneWidget,
              reason: label,
            );
            expect(find.text('Alice'), findsOneWidget, reason: label);
          }
        },
      );
    }

    testWidgets(
      'retains selected character and draft editor across breakpoint transitions, short landscape and IME',
      (tester) async {
        addTearDown(tester.view.reset);
        final repo = _MemoryCharacterPromptRepository(
          const CharacterPromptConfig(
            characters: [
              CharacterPrompt(
                id: 'alice',
                name: 'Alice',
                prompt: '1girl, blue_eyes',
              ),
              CharacterPrompt(
                id: 'bob',
                name: 'Bob',
                prompt: '1boy, silver_hair',
              ),
            ],
          ),
        );
        final container = ProviderContainer(
          overrides: [
            characterPromptRepositoryProvider.overrideWith((ref) => repo),
            imageGenerationNotifierProvider.overrideWith(
              _IdleImageGenerationNotifier.new,
            ),
          ],
        );
        addTearDown(container.dispose);

        _setViewport(tester, plainViewport(const Size(1180, 900)));
        await _expectZeroFlutterErrors(tester, 'initial mount', () async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: localizedTestApp(
                locale: const Locale('en'),
                home: const Scaffold(
                  body: SafeArea(
                    child: SingleChildScrollView(child: InlineCharacterRow()),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
        });

        container.read(selectedCharacterIdProvider.notifier).select('alice');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(container.read(selectedCharacterIdProvider), 'alice');

        final transitions = <ViewportScenario>[
          plainViewport(const Size(320, 800), keyboard: 280),
          plainViewport(const Size(600, 900)),
          (size: const Size(740, 360), keyboard: 160, padding: landscapePadding),
          plainViewport(const Size(840, 900)),
          plainViewport(const Size(1600, 900)),
          plainViewport(const Size(320, 720)),
        ];

        for (final viewport in transitions) {
          _setViewport(tester, viewport);
          await _expectZeroFlutterErrors(
            tester,
            'InlineCharacterRow transition ${describeViewport(viewport)}',
            () => tester.pump(),
          );
          expect(
            container.read(selectedCharacterIdProvider),
            'alice',
            reason:
                'Selected character lost on ${describeViewport(viewport)}',
          );
        }
      },
    );
  });

  group('Bucket B1 — Settings sections (SettingsPageLayout & SettingsCard) matrix', () {
    for (final textScale in const [1.0, 3.0]) {
      testWidgets(
        'zero overflow across all 11 formViewports with SafeArea and IME '
        '(textScale=${textScale}x)',
        (tester) async {
          addTearDown(tester.view.reset);

          for (final viewport in formViewports) {
            var toggled = false;
            var actionClicked = 0;
            _setViewport(tester, viewport);
            final label =
                'SettingsPageLayout ${describeViewport(viewport)} '
                'scale=$textScale';

            await _expectZeroFlutterErrors(tester, label, () async {
              await tester.pumpWidget(
                localizedTestApp(
                  textScale: textScale,
                  interactionPolicy: viewport.size.width < 600
                      ? _touchPolicy
                      : _desktopPolicy,
                  home: _StatefulSettingsHarness(
                    key: ValueKey('settings-${describeViewport(viewport)}'),
                    onAction: () => actionClicked++,
                    onToggle: (value) => toggled = value,
                  ),
                ),
              );
              await tester.pump();
            });

            final primaryAction = find.byKey(
              const ValueKey('settings-primary-action'),
            );
            expect(primaryAction, findsOneWidget, reason: label);
            await tester.ensureVisible(primaryAction);
            await tester.pump();
            await tester.tap(primaryAction);
            await tester.pump();
            expect(actionClicked, 1, reason: label);

            final switchFinder = find.byKey(const ValueKey('settings-switch'));
            await tester.ensureVisible(switchFinder);
            await tester.pump();
            await tester.tap(switchFinder);
            await tester.pump();
            expect(toggled, isTrue, reason: label);
          }
        },
      );
    }

    testWidgets(
      'preserves scroll offset, text draft, and switch state across breakpoint and IME transitions',
      (tester) async {
        addTearDown(tester.view.reset);
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final textController = TextEditingController();
        addTearDown(textController.dispose);

        _setViewport(tester, plainViewport(const Size(320, 640)));
        await _expectZeroFlutterErrors(tester, 'settings mount', () async {
          await tester.pumpWidget(
            localizedTestApp(
              home: _StatefulSettingsHarness(
                scrollController: scrollController,
                textController: textController,
              ),
            ),
          );
          await tester.pump();
        });

        await tester.enterText(
          find.byKey(const ValueKey('settings-draft-input')),
          'persisted-proxy-url',
        );
        await tester.pump();

        final switchFinder = find.byKey(const ValueKey('settings-switch'));
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pump();

        if (scrollController.position.maxScrollExtent > 40) {
          scrollController.jumpTo(40);
          await tester.pump();
        }
        final savedOffset = scrollController.offset;

        for (final viewport in <ViewportScenario>[
          plainViewport(const Size(600, 900)),
          plainViewport(const Size(840, 900)),
          plainViewport(const Size(1180, 900)),
          plainViewport(const Size(1600, 900)),
          (size: const Size(740, 360), keyboard: 160, padding: landscapePadding),
          plainViewport(const Size(320, 640), keyboard: 240),
        ]) {
          _setViewport(tester, viewport);
          await _expectZeroFlutterErrors(
            tester,
            'settings resize ${describeViewport(viewport)}',
            () => tester.pump(),
          );
          expect(textController.text, 'persisted-proxy-url');
          expect(
            tester.widget<Switch>(switchFinder).value,
            isTrue,
            reason: 'Switch state lost on ${describeViewport(viewport)}',
          );
          if (savedOffset > 0 &&
              scrollController.position.maxScrollExtent >= savedOffset) {
            expect(
              scrollController.offset,
              greaterThan(0),
              reason: 'Scroll offset reset on ${describeViewport(viewport)}',
            );
          }
        }
      },
    );
  });

  group('Bucket B1 — Agent Chat panel (AgentChatPanel) viewport matrix', () {
    late Directory hiveDir;

    setUpAll(() async {
      hiveDir = Directory.systemTemp.createTempSync(
        'responsive_matrix_agent_hive_',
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
    });

    tearDown(() {
      PlatformCapabilities.debugOverride = null;
    });

    testWidgets(
      'zero overflow across 320/600/840/1180/1600, short landscape, IME, SafeArea, '
      'and retains composer draft across breakpoint transitions',
      (tester) async {
        addTearDown(tester.view.reset);
        final tempDir = Directory.systemTemp.createTempSync(
          'responsive_matrix_agent_panel_',
        );
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemoryLocalStorage(),
            ),
            secureStorageServiceProvider.overrideWithValue(
              _MemorySecureStorage(),
            ),
            agentChatNotifierProvider.overrideWith(
              () => _ResponsiveAgentChatNotifier(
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

        (container.read(agentChatNotifierProvider.notifier)
                as _ResponsiveAgentChatNotifier)
            .seedConversation(
              messages: [
                UserMessage.text('Check 3x scale', timestamp: 1700000000000),
                AssistantMessage(
                  content: const [
                    AssistantTextContent('3x text renders cleanly.'),
                  ],
                  stopReason: StopReason.stop,
                  timestamp: 1700000001000,
                ),
              ],
            );

        (container.read(agentChatNotifierProvider.notifier)
                as _ResponsiveAgentChatNotifier)
            .seedConversation(
              messages: [
                UserMessage.text('Describe composition', timestamp: 1700000000000),
                AssistantMessage(
                  content: const [
                    AssistantTextContent('Use balanced framing and lighting.'),
                  ],
                  stopReason: StopReason.stop,
                  timestamp: 1700000001000,
                ),
              ],
            );

        _setViewport(tester, plainViewport(const Size(1180, 900)));
        await _expectZeroFlutterErrors(tester, 'AgentChatPanel mount', () async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: localizedTestApp(
                home: const Scaffold(
                  body: SafeArea(child: AgentChatPanel()),
                ),
              ),
            ),
          );
          await tester.pump();
        });

        final inputFinder = find.byKey(const ValueKey('agent-chat-input'));
        expect(inputFinder, findsOneWidget);
        await tester.enterText(inputFinder, 'keep draft across resize');
        await tester.pump();
        expect(
          container.read(agentChatNotifierProvider).composerText,
          'keep draft across resize',
        );

        final matrixViewports = <ViewportScenario>[
          for (final w in responsiveWidths) plainViewport(Size(w, 900)),
          (size: const Size(740, 360), keyboard: 0, padding: landscapePadding),
          (size: const Size(740, 360), keyboard: 120, padding: landscapePadding),
          (
            size: const Size(320, 800),
            keyboard: 260,
            padding: const FakeViewPadding(
              left: 12,
              top: 32,
              right: 20,
              bottom: 28,
            ),
          ),
          plainViewport(const Size(1600, 900)),
        ];

        for (final viewport in matrixViewports) {
          _setViewport(tester, viewport);
          await _expectZeroFlutterErrors(
            tester,
            'AgentChatPanel ${describeViewport(viewport)}',
            () => tester.pump(),
          );
          expect(
            container.read(agentChatNotifierProvider).composerText,
            'keep draft across resize',
            reason: 'Composer draft lost on ${describeViewport(viewport)}',
          );
          expect(
            find.byKey(const ValueKey('agent-chat-input')),
            findsOneWidget,
            reason: 'Composer input lost on ${describeViewport(viewport)}',
          );
        }
      },
    );

    testWidgets(
      'renders cleanly at 3x text scaling on desktop and compact viewports',
      (tester) async {
        addTearDown(tester.view.reset);
        final tempDir = Directory.systemTemp.createTempSync(
          'responsive_matrix_agent_3x_',
        );
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemoryLocalStorage(),
            ),
            secureStorageServiceProvider.overrideWithValue(
              _MemorySecureStorage(),
            ),
            agentChatNotifierProvider.overrideWith(
              () => _ResponsiveAgentChatNotifier(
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

        (container.read(agentChatNotifierProvider.notifier)
                as _ResponsiveAgentChatNotifier)
            .seedConversation(
              messages: [
                UserMessage.text('Check 3x scale', timestamp: 1700000000000),
                AssistantMessage(
                  content: const [
                    AssistantTextContent('3x text renders cleanly.'),
                  ],
                  stopReason: StopReason.stop,
                  timestamp: 1700000001000,
                ),
              ],
            );

        for (final width in responsiveWidths) {
          final viewport = plainViewport(Size(width, 900));
          _setViewport(tester, viewport);
          await _expectZeroFlutterErrors(
            tester,
            'AgentChatPanel 3x width=$width',
            () async {
              await tester.pumpWidget(
                UncontrolledProviderScope(
                  container: container,
                  child: localizedTestApp(
                    textScale: 3.0,
                    interactionPolicy: width < 600
                        ? _touchPolicy
                        : _desktopPolicy,
                    home: const Scaffold(
                      body: SafeArea(child: AgentChatPanel()),
                    ),
                  ),
                ),
              );
              await tester.pump();
            },
          );
          expect(
            find.byKey(const ValueKey('agent-chat-input')),
            findsOneWidget,
            reason: 'Composer missing at width=$width (3x)',
          );
        }
      },
    );
  });
}

class _RunningQueueExecutionNotifier extends QueueExecutionNotifier {
  @override
  QueueExecutionState build() => const QueueExecutionState(
    status: QueueExecutionStatus.running,
    totalTasksInSession: 2,
  );
}

class _QueueWithTasksNotifier extends ReplicationQueueNotifier {
  @override
  ReplicationQueueState build() => ReplicationQueueState(
    tasks: [
      ReplicationTask.create(prompt: '1girl, blue_eyes'),
      ReplicationTask.create(prompt: '1boy, silver_hair'),
    ],
  );
}

class _IdleImageGenerationNotifier extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();
}

class _MemoryCharacterPromptRepository extends CharacterPromptRepository {
  _MemoryCharacterPromptRepository(this.config);

  CharacterPromptConfig config;

  @override
  CharacterPromptConfig load() => config;

  @override
  Future<bool> save(CharacterPromptConfig value) async {
    config = value;
    return true;
  }
}

class _StatefulSettingsHarness extends StatefulWidget {
  const _StatefulSettingsHarness({
    super.key,
    this.scrollController,
    this.textController,
    this.onAction,
    this.onToggle,
  });

  final ScrollController? scrollController;
  final TextEditingController? textController;
  final VoidCallback? onAction;
  final ValueChanged<bool>? onToggle;

  @override
  State<_StatefulSettingsHarness> createState() =>
      _StatefulSettingsHarnessState();
}

class _StatefulSettingsHarnessState extends State<_StatefulSettingsHarness> {
  bool _enabled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          controller: widget.scrollController,
          padding: const EdgeInsets.all(16),
          child: SettingsPageLayout(
            title: 'Network & Sync Settings',
            description:
                'Configure network proxy, local cache limits, and backup rules.',
            actions: FilledButton(
              key: const ValueKey('settings-primary-action'),
              onPressed: widget.onAction ?? () {},
              child: const Text('Save'),
            ),
            children: [
              SettingsCard(
                title: 'Connection',
                description: 'Endpoint and proxy configuration',
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const ValueKey('settings-draft-input'),
                        controller: widget.textController,
                        decoration: const InputDecoration(
                          labelText: 'Proxy address',
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        key: const ValueKey('settings-switch-tile'),
                        title: const Text('Enable automatic retry'),
                        value: _enabled,
                        onChanged: (value) {
                          setState(() => _enabled = value);
                          widget.onToggle?.call(value);
                        },
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Switch(
                          key: const ValueKey('settings-switch'),
                          value: _enabled,
                          onChanged: (value) {
                            setState(() => _enabled = value);
                            widget.onToggle?.call(value);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SettingsCard(
                title: 'Storage & Diagnostics',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(title: Text('Database integrity check')),
                    ListTile(title: Text('Thumbnail cache policy')),
                    ListTile(title: Text('Diagnostic log export')),
                    ListTile(title: Text('Cloud sync metadata')),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResponsiveAgentChatNotifier extends AgentChatNotifier {
  _ResponsiveAgentChatNotifier({
    required super.supportDir,
    required super.workspaceDir,
  }) : super(presetSkills: const []);

  void seedConversation({required List<Message> messages}) {
    state = state.copyWith(
      routeReady: true,
      messages: List<Message>.unmodifiable(messages),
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
