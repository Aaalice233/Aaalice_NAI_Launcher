import 'dart:collection';

import '../../../core/agent/agent.dart';
import '../../../core/agent/context_usage.dart';
import '../../../core/agent/harness/session/session_types.dart'
    as session_types;
import '../models/agent_chat_prompt_envelope.dart';
import '../providers/agent_chat_state.dart';
import 'agent_chat_auto_retry.dart';
import 'agent_chat_session_controller.dart';
import 'agent_tool_permission_controller.dart';

class AgentChatEventController {
  AgentChatEventController({
    required AgentChatSessionController sessionController,
    required AgentToolPermissionController permissionController,
    required AgentChatAutoRetry autoRetry,
    required AgentChatState Function() readState,
    required void Function(AgentChatState state) writeState,
    required bool Function() isMounted,
  }) : _sessionController = sessionController,
       _permissionController = permissionController,
       _autoRetry = autoRetry,
       _readState = readState,
       _writeState = writeState,
       _isMounted = isMounted;

  final AgentChatSessionController _sessionController;
  final AgentToolPermissionController _permissionController;
  final AgentChatAutoRetry _autoRetry;
  final AgentChatState Function() _readState;
  final void Function(AgentChatState) _writeState;
  final bool Function() _isMounted;
  final Queue<_AgentRunTurnContext> _runContexts = Queue();

  /// Operation left open because an automatic retry follows its failure.
  String? _deferredTurnId;

  _AgentRunTurnContext? get _currentRunContext =>
      _runContexts.isEmpty ? null : _runContexts.last;

  _AgentRunTurnContext? get _contextWithActiveTurn {
    for (final context in _runContexts.toList().reversed) {
      if (context.currentTurnId != null) return context;
    }
    return null;
  }

  Future<void> handle(AgentEvent event, AbortSignal signal) async {
    if (!_isMounted()) return;
    switch (event) {
      case AgentEventAgentStart():
        _deferredTurnId = null;
        final turnId = await _sessionController.startTurn();
        if (turnId != null) {
          _runContexts.add(_AgentRunTurnContext(turnId));
        }
      case AgentEventMessageStart():
        if (event.message is AssistantMessage) {
          _writeState(
            _readState().copyWith(
              streamingMessage: event.message as AssistantMessage,
              workPhase: AgentChatWorkPhase.thinking,
            ),
          );
        } else if (isVisualUserMessage(event.message)) {
          _publishQueue();
        }
      case AgentEventMessageUpdate():
        final update = event.assistantMessageEvent;
        if (update is AmTextDelta || update is AmThinkingDelta) {
          final partial = update.partial;
          _writeState(
            _readState().copyWith(
              streamingMessage: partial,
              workPhase: update is AmThinkingDelta
                  ? AgentChatWorkPhase.thinking
                  : AgentChatWorkPhase.responding,
            ),
          );
        }
      case AgentEventMessageEnd():
        final message = event.message;
        if (message is AssistantMessage) {
          _autoRetry.recordAssistantMessage(message);
        }
        final shouldPersist =
            message is! AssistantMessage ||
            message.content.any(
              (content) => switch (content) {
                AssistantTextContent() =>
                  content.text.trim().isNotEmpty ||
                      content.signature?.isNotEmpty == true,
                AssistantThinkingContent() =>
                  content.thinking.trim().isNotEmpty ||
                      content.signature?.isNotEmpty == true,
                ToolCallContent() =>
                  content.id.trim().isNotEmpty &&
                      content.name.trim().isNotEmpty,
              },
            );
        if (!shouldPersist) {
          _writeState(_readState().copyWith(clearStreamingMessage: true));
        } else {
          _writeState(
            _readState().copyWith(
              messages: [..._readState().messages, message],
              clearStreamingMessage: true,
            ),
          );
          await _sessionController.persistMessage(message);
          if (isVisualUserMessage(message)) {
            await _sessionController.autoNameSession();
          }
        }
        if (message is AssistantMessage && message.usage != null) {
          _sessionController.totalUsage =
              _sessionController.totalUsage + message.usage!;
        }
        final current = _readState();
        final contextUsage = resolveAgentContextUsage(
          _sessionController.agent?.state.messages ?? current.messages,
          contextWindow: current.contextUsage.contextWindow,
        );
        _writeState(
          current.copyWith(
            totalUsage: _sessionController.totalUsage,
            lastRequestUsage: message is AssistantMessage
                ? message.usage
                : null,
            clearLastRequestUsage:
                message is AssistantMessage && message.usage == null,
            contextUsage: contextUsage,
          ),
        );
      case AgentEventToolExecutionStart():
        final args = event.args;
        final normalizedArgs = args is Map<String, dynamic>
            ? args
            : const <String, dynamic>{};
        final turnId =
            _contextWithActiveTurn?.currentTurnId ??
            _sessionController.activeTurnId;
        await _sessionController.recordToolStarted(
          toolCallId: event.toolCallId,
          toolName: event.toolName,
          args: normalizedArgs,
        );
        final startedAt = DateTime.now().millisecondsSinceEpoch;
        _writeState(
          _readState().copyWith(
            activities: [
              ..._readState().activities,
              AgentToolActivity(
                toolCallId: event.toolCallId,
                toolName: event.toolName,
                args: normalizedArgs,
                turnId: turnId,
                itemId: 'call:${event.toolCallId}',
                startedAt: startedAt,
              ),
            ],
            workPhase: AgentChatWorkPhase.usingTools,
          ),
        );
      case AgentEventToolExecutionUpdate():
        final preview = event.partialResult.content
            .whereType<ToolResultTextContent>()
            .map((content) => content.text)
            .join();
        _writeState(
          _readState().copyWith(
            activities: [
              for (final activity in _readState().activities)
                activity.toolCallId == event.toolCallId
                    ? activity.copyWith(content: preview)
                    : activity,
            ],
          ),
        );
      case AgentEventToolExecutionEnd():
        await _permissionController.writeAudit(
          id: '${event.toolCallId}.result',
          summary: '${event.toolName} completed',
          result: _permissionController.takeDecision(event.toolCallId),
          error: event.isError ? _resultPreview(event.result) : null,
        );
        _writeState(
          _readState().copyWith(
            activities: [
              for (final activity in _readState().activities)
                activity.toolCallId == event.toolCallId
                    ? activity.copyWith(
                        status: event.isError
                            ? AgentToolActivityStatus.failed
                            : AgentToolActivityStatus.succeeded,
                        content: _resultPreview(event.result),
                        completedAt: DateTime.now().millisecondsSinceEpoch,
                      )
                    : activity,
            ],
          ),
        );
      case AgentEventAgentEnd():
        final runContext = _runContexts.isEmpty ? null : _runContexts.first;
        final turnId = runContext?.currentTurnId ?? runContext?.lastTurnId;
        if (_autoRetry.willRetryAfter(event.messages)) {
          // The retried continuation belongs to the same operation, and input
          // queued during the failed attempt is delivered to it.
          if (runContext != null) {
            _runContexts.remove(runContext);
          }
          _deferredTurnId = turnId ?? _sessionController.activeTurnId;
          break;
        }
        AssistantMessage? lastAssistant;
        for (final message in event.messages.reversed) {
          if (message is AssistantMessage) {
            lastAssistant = message;
            break;
          }
        }
        final failed = lastAssistant?.stopReason == StopReason.error;
        final aborted = lastAssistant?.stopReason == StopReason.aborted;
        await _finishRun(
          turnId: turnId,
          outcome: failed
              ? session_types.OperationOutcomeKind.failed
              : aborted
              ? session_types.OperationOutcomeKind.aborted
              : session_types.OperationOutcomeKind.completed,
          error: failed ? lastAssistant?.errorMessage : null,
        );
        if (runContext != null) {
          _runContexts.remove(runContext);
        }
        await _writeSettledState();
      case AgentEventTurnEnd():
        final message = event.message;
        // A Pi run operation spans the complete Agent lifecycle. Individual
        // assistant turns may still be followed by steering, tools, or
        // follow-up input, so only AgentEnd may persist operation_finished.
        if (message is AssistantMessage &&
            message.errorMessage != null &&
            message.stopReason == StopReason.error &&
            !_autoRetry.willRetryAfter([message])) {
          _writeState(
            _readState().copyWith(
              error: message.errorMessage,
              errorRetryAttempts: _autoRetry.attempt,
              workPhase: AgentChatWorkPhase.failed,
            ),
          );
        }
      case AgentEventTurnStart():
        final runContext = _currentRunContext;
        if (runContext == null) {
          final turnId = await _sessionController.startTurn();
          if (turnId != null) {
            _runContexts.add(_AgentRunTurnContext(turnId));
          }
        } else if (runContext.currentTurnId == null) {
          final turnId = await _sessionController.startTurn();
          if (turnId != null) {
            runContext
              ..currentTurnId = turnId
              ..lastTurnId = turnId;
          }
        }
        _publishQueue();
    }
  }

  void _publishQueue() {
    final agent = _sessionController.agent;
    if (agent == null) return;
    _writeState(_readState().copyWith(queuedMessages: _queuedMessages(agent)));
  }

  /// Settles an operation deferred for a retry that never continued, because
  /// it was cancelled or failed to start. No-op when nothing is deferred.
  Future<void> settleDeferredRun({
    required session_types.OperationOutcomeKind outcome,
    String? error,
  }) async {
    final turnId = _deferredTurnId;
    _deferredTurnId = null;
    if (turnId == null || !_isMounted()) return;
    await _finishRun(turnId: turnId, outcome: outcome, error: error);
    await _writeSettledState();
  }

  Future<void> _finishRun({
    required String? turnId,
    required session_types.OperationOutcomeKind outcome,
    String? error,
  }) async {
    final agent = _sessionController.agent;
    if (agent != null) {
      final unconsumed = _queuedMessages(agent);
      for (final queued in unconsumed) {
        await _sessionController.cancelQueuedPrompt(queued.message);
      }
      agent.clearAllQueues();
    }
    if (turnId != null) {
      await _sessionController.finishTurn(
        turnId: turnId,
        outcome: outcome,
        error: error,
      );
    }
  }

  Future<void> _writeSettledState() async {
    final sessions = await _sessionController.listSessions();
    final agent = _sessionController.agent;
    _writeState(
      _readState().copyWith(
        activities: const [],
        sessions: sessions,
        queuedMessages: agent == null ? const [] : _queuedMessages(agent),
        workPhase: AgentChatWorkPhase.idle,
      ),
    );
  }

  String _resultPreview(AgentToolResult result) => result.content
      .whereType<ToolResultTextContent>()
      .map((content) => content.text)
      .join();

  List<AgentQueuedMessage> _queuedMessages(Agent agent) => [
    for (final entry in agent.steeringQueue)
      AgentQueuedMessage(
        kind: AgentQueuedMessageKind.steering,
        id: entry.id,
        message: entry.message,
      ),
    for (final entry in agent.followUpQueue)
      AgentQueuedMessage(
        kind: AgentQueuedMessageKind.followUp,
        id: entry.id,
        message: entry.message,
      ),
  ];
}

final class _AgentRunTurnContext {
  _AgentRunTurnContext(String turnId)
    : currentTurnId = turnId,
      lastTurnId = turnId;

  String? currentTurnId;
  String lastTurnId;
}
