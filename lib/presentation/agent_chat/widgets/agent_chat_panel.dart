import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../prompt_assistant/providers/web_access_provider.dart';
import '../../agent_settings/providers/agent_settings_provider.dart';
import '../../providers/generation/image_generation_selectors.dart';
import '../../providers/image_generation_provider.dart';
import '../../../core/agent/agent_types.dart';
import '../../../core/agent/resources/agent_chat_resource_reference.dart';
import '../../widgets/common/ink_host.dart';
import '../providers/agent_chat_notifier.dart';
import '../providers/agent_chat_surface_registry.dart';
import 'agent_chat_composer.dart';
import 'agent_chat_header.dart';
import 'agent_chat_messages.dart';
import 'agent_chat_panel_controller.dart';
import 'agent_chat_panel_coordinator.dart';
import 'agent_chat_panel_view_data.dart';
import 'agent_chat_reading_preferences.dart';
import 'agent_resource_drop_region.dart';
import 'agent_chat_status.dart';
import 'agent_chat_question_card.dart';

final _agentChatViewportStoreProvider = Provider<AgentChatViewportStore>(
  (ref) => AgentChatViewportStore(),
);

/// Stable shell for the AI chat workspace.
///
/// Ephemeral editing, focus, scrolling, image and preview resources live in
/// [AgentChatPanelController]. Provider-facing operations live in
/// [AgentChatPanelCoordinator], while child widgets receive immutable data and
/// typed commands only.
class AgentChatPanel extends ConsumerStatefulWidget {
  const AgentChatPanel({
    super.key,
    this.onClose,
    this.onOpenSettings,
    this.fullScreen = false,
    this.headerWrapper,
    this.onPopOut,
    this.onDock,
    this.focusRequest,
    this.backgroundColor,
  });

  final VoidCallback? onClose;
  final VoidCallback? onOpenSettings;
  final bool fullScreen;
  final Widget Function(Widget child)? headerWrapper;
  final VoidCallback? onPopOut;
  final VoidCallback? onDock;

  /// Moves keyboard focus to the composer when the host asks for it, even if
  /// the request was issued before this panel mounted.
  final AgentChatFocusRequest? focusRequest;

  /// Canvas behind the stacked layout; defaults to the page surface.
  final Color? backgroundColor;

  @visibleForTesting
  static int debugPanelBuildCount = 0;

  @visibleForTesting
  static int debugHeaderBuildCount = 0;

  @visibleForTesting
  static int debugMessagesSlotBuildCount = 0;

  @visibleForTesting
  static int debugStatusBuildCount = 0;

  @visibleForTesting
  static int debugComposerBuildCount = 0;

  @visibleForTesting
  static void resetDebugCounters() {
    debugPanelBuildCount = 0;
    debugHeaderBuildCount = 0;
    debugMessagesSlotBuildCount = 0;
    debugStatusBuildCount = 0;
    debugComposerBuildCount = 0;
  }

  @override
  ConsumerState<AgentChatPanel> createState() => _AgentChatPanelState();
}

class _AgentChatPanelState extends ConsumerState<AgentChatPanel> {
  late final AgentChatPanelController _controller;
  late final AgentChatPanelCoordinator _coordinator;
  late final AgentChatPanelCommands _commands = _coordinator.commands(context);
  late final ValueNotifier<bool> _hasDraftTextNotifier;
  bool _syncingComposerFromState = false;

  @override
  void initState() {
    super.initState();
    final initialState = ref.read(agentChatNotifierProvider);
    _controller = AgentChatPanelController(
      viewportStore: ref.read(_agentChatViewportStoreProvider),
      initialSessionId: initialState.activeSessionId,
    )
      ..observe(initialState)
      ..syncComposerText(initialState.composerText);
    _hasDraftTextNotifier = ValueNotifier<bool>(
      _controller.inputController.text.trim().isNotEmpty,
    );
    _controller.inputController.addListener(_handleComposerInputChanged);
    _coordinator = AgentChatPanelCoordinator(
      ref: ref,
      controller: _controller,
      isMounted: () => mounted,
    );
    _coordinator.currentCanvasReference = _canvasReferenceForId(
      ref.read(
        imageGenerationNotifierProvider.select(selectCurrentCanvasImageId),
      ),
    );
    widget.focusRequest?.addListener(_scheduleRequestedFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(agentChatNotifierProvider.notifier).ensureInitialized(),
      );
      _applyRequestedFocus();
    });
  }

  @override
  void didUpdateWidget(AgentChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusRequest != widget.focusRequest) {
      oldWidget.focusRequest?.removeListener(_scheduleRequestedFocus);
      widget.focusRequest?.addListener(_scheduleRequestedFocus);
      _scheduleRequestedFocus();
    }
  }

  void _handleComposerInputChanged() {
    final text = _controller.inputController.text;
    _setHasDraftText(text.trim().isNotEmpty);
    if (_syncingComposerFromState) return;
    ref.read(agentChatNotifierProvider.notifier).setComposerText(text);
  }

  void _setHasDraftText(bool next) {
    if (_hasDraftTextNotifier.value == next) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _hasDraftTextNotifier.value != next) {
          _hasDraftTextNotifier.value = next;
        }
      });
      return;
    }
    _hasDraftTextNotifier.value = next;
  }

  void _syncComposerFromState(String text) {
    if (_controller.inputController.text == text) return;
    _syncingComposerFromState = true;
    try {
      _controller.syncComposerText(text);
    } finally {
      _syncingComposerFromState = false;
    }
    _setHasDraftText(_controller.inputController.text.trim().isNotEmpty);
  }

  // Hosts request focus in the frame that reveals them; waiting for layout
  // lets focus land on a composer that is already visible.
  void _scheduleRequestedFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyRequestedFocus());
  }

  void _applyRequestedFocus() {
    if (!mounted || widget.focusRequest?.consume() != true) return;
    _controller.inputFocus.requestFocus();
  }

  @override
  void dispose() {
    widget.focusRequest?.removeListener(_scheduleRequestedFocus);
    _controller.inputController.removeListener(_handleComposerInputChanged);
    _hasDraftTextNotifier.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AgentChatPanel.debugPanelBuildCount++;
    ref.listen<AgentChatState>(agentChatNotifierProvider, (_, next) {
      _controller.observe(next);
    });
    ref.listen<String>(
      agentChatNotifierProvider.select((state) => state.composerText),
      (_, next) => _syncComposerFromState(next),
    );
    ref.listen<String?>(
      imageGenerationNotifierProvider.select(selectCurrentCanvasImageId),
      (_, next) {
        _coordinator.currentCanvasReference = _canvasReferenceForId(next);
      },
    );

    final initialized = ref.watch(
      agentChatNotifierProvider.select((state) => state.initialized),
    );
    final chatReadingConfig = ref.watch(
      agentSettingsProvider.select((settings) => settings.settings.chat),
    );
    _controller.attachOverlayContext(context);
    final commands = _commands;

    return LayoutBuilder(
      builder: (context, constraints) {
        final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
        final shellLayout = _AgentChatShellLayout(
          fullScreen: widget.fullScreen,
          compactHeight: constraints.maxHeight <= 520 || keyboardVisible,
          width: constraints.maxWidth,
          height: constraints.maxHeight,
          onClose: widget.onClose,
          onOpenSettings: widget.onOpenSettings,
          headerWrapper: widget.headerWrapper,
          onPopOut: widget.onPopOut,
          onDock: widget.onDock,
        );
        final useStackedLayout =
            widget.fullScreen ||
            constraints.maxWidth < 600 ||
            shellLayout.compactHeight;
        final panel = AgentResourceDropRegion(
          onDrop: commands.addPendingResource,
          onDropImages: commands.attachImageFiles,
          enabled: initialized,
          child: useStackedLayout
              ? _MobileAgentChatLayout(
                  layout: shellLayout,
                  commands: commands,
                  controller: _controller,
                  hasDraftTextListenable: _hasDraftTextNotifier,
                  backgroundColor:
                      widget.backgroundColor ??
                      Theme.of(context).colorScheme.surface,
                )
              : _EmbeddedAgentChatLayout(
                  layout: shellLayout,
                  commands: commands,
                  controller: _controller,
                  hasDraftTextListenable: _hasDraftTextNotifier,
                ),
        );
        return AgentChatReadingPreferences(
          config: chatReadingConfig,
          desktop: switch (Theme.of(context).platform) {
            TargetPlatform.windows ||
            TargetPlatform.macOS ||
            TargetPlatform.linux => true,
            _ => false,
          },
          child: SafeArea(child: panel),
        );
      },
    );
  }
}

AgentChatResourceReference? _canvasReferenceForId(String? imageId) =>
    imageId == null
    ? null
    : AgentChatResourceReference(
        kind: AgentChatResourceKind.generatedImage,
        source: 'generation_history',
        resourceId: imageId,
      );

@immutable
class _AgentChatShellLayout {
  const _AgentChatShellLayout({
    required this.fullScreen,
    required this.compactHeight,
    required this.width,
    required this.height,
    required this.onClose,
    required this.onOpenSettings,
    required this.headerWrapper,
    required this.onPopOut,
    required this.onDock,
  });

  final bool fullScreen;
  final bool compactHeight;
  final double width;
  final double height;
  final VoidCallback? onClose;
  final VoidCallback? onOpenSettings;
  final Widget Function(Widget child)? headerWrapper;
  final VoidCallback? onPopOut;
  final VoidCallback? onDock;

  AgentChatPanelViewData viewData({
    required AgentChatState state,
    required WidgetRef ref,
    AgentChatResourceReference? currentCanvasReference,
  }) => AgentChatPanelViewData(
    state: state,
    config: ref.read(promptAssistantConfigProvider),
    agentSettings: ref.read(agentSettingsProvider),
    webAccess: ref.read(webAccessConfigProvider),
    fullScreen: fullScreen,
    compactHeight: compactHeight,
    width: width,
    height: height,
    onClose: onClose,
    onOpenSettings: onOpenSettings,
    headerWrapper: headerWrapper,
    onPopOut: onPopOut,
    onDock: onDock,
    currentCanvasReference: currentCanvasReference,
  );
}

class _EmbeddedAgentChatLayout extends ConsumerWidget {
  const _EmbeddedAgentChatLayout({
    required this.layout,
    required this.commands,
    required this.controller,
    required this.hasDraftTextListenable,
  });

  final _AgentChatShellLayout layout;
  final AgentChatPanelCommands commands;
  final AgentChatPanelController controller;
  final ValueListenable<bool> hasDraftTextListenable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (questionRequest, routeReady) = ref.watch(
      agentChatNotifierProvider.select(
        (state) => (state.questionRequest, state.routeReady),
      ),
    );
    return Column(
      children: [
        _ScopedAgentChatHeader(layout: layout, commands: commands),
        Expanded(
          child: _ScopedAgentChatMessages(
            layout: layout,
            commands: commands,
            controller: controller,
          ),
        ),
        _ScopedAgentChatStatus(layout: layout, commands: commands),
        if (questionRequest case final request?)
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AgentChatQuestionCard(request: request),
            ),
          )
        else if (routeReady)
          _ScopedAgentChatComposer(
            layout: layout,
            commands: commands,
            controller: controller,
            hasDraftTextListenable: hasDraftTextListenable,
          ),
      ],
    );
  }
}

class _MobileAgentChatLayout extends ConsumerWidget {
  const _MobileAgentChatLayout({
    required this.layout,
    required this.commands,
    required this.controller,
    required this.hasDraftTextListenable,
    required this.backgroundColor,
  });

  final _AgentChatShellLayout layout;
  final AgentChatPanelCommands commands;
  final AgentChatPanelController controller;
  final ValueListenable<bool> hasDraftTextListenable;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (questionRequest, routeReady) = ref.watch(
      agentChatNotifierProvider.select(
        (state) => (state.questionRequest, state.routeReady),
      ),
    );
    return ColoredBox(
      key: const ValueKey('agent-chat-mobile-viewport'),
      color: backgroundColor,
      child: InkHost(
        child: Column(
          children: [
            _ScopedAgentChatHeader(layout: layout, commands: commands),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Keep decisions adjacent to the composer without allowing a
                  // long approval or error to displace input on an IME viewport.
                  final statusFraction = layout.compactHeight ? 0.24 : 0.38;
                  final statusMaxHeight =
                      (constraints.maxHeight * statusFraction).clamp(
                        0.0,
                        280.0,
                      );
                  return Column(
                    children: [
                      Expanded(
                        child: _ScopedAgentChatMessages(
                          layout: layout,
                          commands: commands,
                          controller: controller,
                        ),
                      ),
                      _AgentChatStatusViewport(
                        key: const ValueKey(
                          'agent-chat-mobile-status-viewport',
                        ),
                        maxHeight: statusMaxHeight,
                        layout: layout,
                        commands: commands,
                      ),
                      if (questionRequest case final request?)
                        Expanded(
                          flex: 2,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: AgentChatQuestionCard(request: request),
                          ),
                        )
                      else if (routeReady)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: constraints.maxHeight * 0.82,
                          ),
                          child: _composer(),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _composer() {
    // Keep the EditableText under the same element hierarchy when the IME
    // changes the available height. Swapping this wrapper only for the compact
    // layout detached the externally-owned FocusNode and dismissed Android's
    // keyboard immediately after it opened.
    return _ScopedAgentChatComposer(
      layout: layout,
      commands: commands,
      controller: controller,
      hasDraftTextListenable: hasDraftTextListenable,
    );
  }
}

class _ScopedAgentChatHeader extends ConsumerWidget {
  const _ScopedAgentChatHeader({
    required this.layout,
    required this.commands,
  });

  final _AgentChatShellLayout layout;
  final AgentChatPanelCommands commands;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AgentChatPanel.debugHeaderBuildCount++;
    ref.watch(
      agentChatNotifierProvider.select(
        (state) => (
          state.activeSessionId,
          state.sessions,
          state.status,
          state.sessionTransitioning,
        ),
      ),
    );
    final viewData = layout.viewData(
      state: ref.read(agentChatNotifierProvider),
      ref: ref,
    );
    return AgentChatHeader(viewData: viewData, commands: commands);
  }
}

class _ScopedAgentChatMessages extends ConsumerWidget {
  const _ScopedAgentChatMessages({
    required this.layout,
    required this.commands,
    required this.controller,
  });

  final _AgentChatShellLayout layout;
  final AgentChatPanelCommands commands;
  final AgentChatPanelController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AgentChatPanel.debugMessagesSlotBuildCount++;
    ref.watch(
      agentChatNotifierProvider.select(
        (state) => (
          state.initialized,
          state.sessionContentLoading,
          state.routeReady,
          state.activeSessionId,
          state.messages,
          state.turns,
          state.streamingMessage,
          state.status,
          state.compacting,
          state.activities,
          state.sessionTransitioning,
          state.queuedMessages.isEmpty,
          state.pendingResources.isEmpty,
          state.hasEarlierTurns,
          state.historyLoading,
          state.prependAnchorEntryId,
        ),
      ),
    );
    final viewData = layout.viewData(
      state: ref.read(agentChatNotifierProvider),
      ref: ref,
    );
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => AgentChatMessages(
        viewData: viewData,
        commands: commands,
        controller: controller,
      ),
    );
  }
}

class _ScopedAgentChatStatus extends ConsumerWidget {
  const _ScopedAgentChatStatus({
    required this.layout,
    required this.commands,
  });

  final _AgentChatShellLayout layout;
  final AgentChatPanelCommands commands;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AgentChatPanel.debugStatusBuildCount++;
    ref.watch(
      agentChatNotifierProvider.select(
        (state) => (
          state.retryStatus,
          state.error,
          state.errorRetryAttempts,
          state.status,
          state.compacting,
          state.approvalRequest,
          state.error.isNotEmpty &&
              state.messages.any((message) => message is UserMessage),
        ),
      ),
    );
    final viewData = layout.viewData(
      state: ref.read(agentChatNotifierProvider),
      ref: ref,
    );
    return AgentChatStatus(viewData: viewData, commands: commands);
  }
}

class _ScopedAgentChatComposer extends ConsumerWidget {
  const _ScopedAgentChatComposer({
    required this.layout,
    required this.commands,
    required this.controller,
    required this.hasDraftTextListenable,
  });

  final _AgentChatShellLayout layout;
  final AgentChatPanelCommands commands;
  final AgentChatPanelController controller;
  final ValueListenable<bool> hasDraftTextListenable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(
      agentChatNotifierProvider.select(
        (state) => (
          state.initialized,
          state.routeReady,
          state.routeError,
          state.routeLabel,
          state.status,
          state.compacting,
          state.sessionTransitioning,
          state.sessionContentLoading,
          state.skills,
          state.queuedMessages,
          state.pendingResources,
          state.unavailableResourceKeys,
          state.contextUsage,
          state.thinkingLevel,
          state.availableThinkingLevels,
        ),
      ),
    );
    final config = ref.watch(promptAssistantConfigProvider);
    final agentSettings = ref.watch(agentSettingsProvider);
    final webAccess = ref.watch(webAccessConfigProvider);
    final currentCanvasId = ref.watch(
      imageGenerationNotifierProvider.select(selectCurrentCanvasImageId),
    );
    final viewData = AgentChatPanelViewData(
      state: ref.read(agentChatNotifierProvider),
      config: config,
      agentSettings: agentSettings,
      webAccess: webAccess,
      fullScreen: layout.fullScreen,
      compactHeight: layout.compactHeight,
      width: layout.width,
      height: layout.height,
      onClose: layout.onClose,
      onOpenSettings: layout.onOpenSettings,
      headerWrapper: layout.headerWrapper,
      onPopOut: layout.onPopOut,
      onDock: layout.onDock,
      currentCanvasReference: _canvasReferenceForId(currentCanvasId),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([controller, hasDraftTextListenable]),
      builder: (context, _) {
        AgentChatPanel.debugComposerBuildCount++;
        return AgentChatComposer(
          viewData: viewData,
          commands: commands,
          controller: controller,
        );
      },
    );
  }
}

class _AgentChatStatusViewport extends StatelessWidget {
  const _AgentChatStatusViewport({
    super.key,
    required this.maxHeight,
    required this.layout,
    required this.commands,
  });

  final double maxHeight;
  final _AgentChatShellLayout layout;
  final AgentChatPanelCommands commands;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: maxHeight),
    child: SingleChildScrollView(
      primary: false,
      child: _ScopedAgentChatStatus(layout: layout, commands: commands),
    ),
  );
}
