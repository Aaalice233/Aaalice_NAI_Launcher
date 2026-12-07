import 'dart:convert';
import 'dart:io' as io;

import '../../../agent_types.dart';
import '../../compaction/compaction.dart';
import '../session.dart';
import 'session_jsonl_codec.dart';
import 'session_jsonl_line_storage.dart';
import 'session_jsonl_protocol.dart';

/// 基于 JSONL 文件的会话存储。
///
/// 记录形态：
/// - `{"op":"entry",...}`：条目
/// - `{"op":"record",...}`：运行记录
/// - `{"op":"lane",...}`：lane 指针
/// - `{"op":"fact",...}`：name/label 事实
/// - 头行 `{"op":"header",...}`
class JsonlSessionStorage implements SessionStorage {
  JsonlSessionStorage(this.file, this._metadata) {
    _replay();
  }

  final io.File file;
  final SessionMetadata _metadata;
  final SessionState _state = SessionState();

  static Future<JsonlSessionStorage> create(
    String path,
    SessionMetadata metadata,
  ) async {
    final file = io.File(path);
    await file.parent.create(recursive: true);
    if (!file.existsSync()) {
      await file.writeAsString(
        '${jsonEncode(SessionJsonlProtocol.encodeHeader(metadata))}\n',
      );
    }
    return JsonlSessionStorage(file, metadata);
  }

  Future<JsonlSessionStorage> fork(
    String path,
    SessionMetadata metadata,
    ForkOptions options,
  ) async {
    final mutations = _state.createForkMutations(options);
    final storage = await create(path, metadata);
    for (final mutation in mutations) {
      storage._applyForkMutation(mutation);
    }
    return storage;
  }

  void _replay() {
    if (!file.existsSync()) {
      return;
    }
    final scan = SessionJsonlLineStorage(file).scanCompleteLinesSync();
    final lines = scan.lines;
    if (lines.isEmpty) {
      throw _invalidReplayLine(
        'is missing a header',
        path: file.path,
        lineNumber: 1,
      );
    }
    validateHeaderLine(lines.first, path: file.path, lineNumber: 1);
    for (var index = 1; index < lines.length; index++) {
      final lineNumber = index + 1;
      final mutation = parseMutationLine(
        lines[index],
        path: file.path,
        lineNumber: lineNumber,
      );
      try {
        _state.applyMutation(mutation);
      } on SessionError catch (error) {
        if (error.code == SessionErrorCode.invalidEntry) {
          throw _invalidReplayLine(
            error.message,
            path: file.path,
            lineNumber: lineNumber,
          );
        }
        rethrow;
      }
    }
  }

  /// Strictly decodes line 1 of a Launcher JSONL session file.
  static SessionMetadata validateHeaderLine(
    String line, {
    String? path,
    int lineNumber = 1,
  }) => _guardLine(path: path, lineNumber: lineNumber, () {
    final json = _parseJsonObject(line);
    if (json['op'] != SessionJsonlProtocol.header) {
      throw const _JsonlSchemaError('is not a session header');
    }
    return SessionMetadata(
      id: _requireNonEmptyString(json['id'], 'id'),
      createdAt: _requireTimestamp(json['createdAt']),
      parentSessionId: _requireNullableString(
        json['parentSessionId'],
        'parentSessionId',
      ),
    );
  });

  /// Strictly decodes a single mutation line in the shipped Launcher `op`
  /// JSONL envelope. Throws [SessionError] (`invalidEntry`) on syntax errors,
  /// unknown `op`/entry/record/fact types, or malformed fields.
  static SessionMutation parseMutationLine(
    String line, {
    String? path,
    int? lineNumber,
  }) => _guardLine(path: path, lineNumber: lineNumber, () {
    final json = _parseJsonObject(line);
    switch (json['op']) {
      case SessionJsonlProtocol.entry:
        return EntryMutation(
          entry: _decodeEntryStrict(json['entry'], requirePositiveSeq: true),
          lane: _requireNullableString(json['lane'], 'lane'),
        );
      case SessionJsonlProtocol.record:
        return RecordMutation(record: _decodeRecordStrict(json['record']));
      case SessionJsonlProtocol.lane:
        return LaneMutation(
          seq: _requireSequence(json['seq']),
          lane: _requireNonEmptyString(json['lane'], 'lane'),
          leafId: _requireNullableString(json['leafId'], 'leafId'),
        );
      case SessionJsonlProtocol.fact:
        final seq = _requireSequence(json['seq']);
        final fact = json['fact'];
        if (fact == 'name') {
          return NameFactMutation(
            seq: seq,
            name: _requireNullableString(json['name'], 'name'),
          );
        }
        if (fact == 'label') {
          return LabelFactMutation(
            seq: seq,
            targetId: _requireNonEmptyString(json['targetId'], 'targetId'),
            label: _requireNullableString(json['label'], 'label'),
          );
        }
        throw _JsonlSchemaError('has unknown fact type $fact');
      default:
        throw _JsonlSchemaError('has unknown mutation op ${json['op']}');
    }
  });

  void _append(Map<String, dynamic> json) {
    SessionJsonlLineStorage(file).appendJsonSync(json);
  }

  void _applyForkMutation(SessionMutation mutation) {
    // 先落盘再变更内存状态，写盘失败时内存与 JSONL 文件保持一致 (#11486)。
    switch (mutation) {
      case EntryMutation():
        _append({
          'op': 'entry',
          if (mutation.lane != null) 'lane': mutation.lane,
          'entry': encodeEntry(mutation.entry),
        });
      case LaneMutation():
        _append({
          'op': 'lane',
          'seq': mutation.seq,
          'lane': mutation.lane,
          'leafId': mutation.leafId,
        });
      case NameFactMutation():
        _append({
          'op': 'fact',
          'seq': mutation.seq,
          'fact': 'name',
          'name': mutation.name,
        });
      case LabelFactMutation():
        _append({
          'op': 'fact',
          'seq': mutation.seq,
          'fact': 'label',
          'targetId': mutation.targetId,
          'label': mutation.label,
        });
      case RecordMutation():
        throw SessionError(
          SessionErrorCode.storage,
          'Fork mutations must not contain records',
        );
    }
    _state.applyMutation(mutation);
  }

  // -- 编码 ---------------------------------------------------------------

  Map<String, dynamic> encodeEntry(SessionEntry entry) => {
    'type': entry.type,
    'id': entry.id,
    'seq': entry.seq,
    'parentId': entry.parentId,
    'timestamp': entry.timestamp,
    if (entry is MessageEntry)
      'message': encodeMessage(entry.message), // ignore: unnecessary_type_check
    if (entry is ModelChangeEntry) ...{
      'provider': entry.provider,
      'modelId': entry.modelId,
    },
    if (entry is ThinkingLevelEntry) 'thinkingLevel': entry.thinkingLevel,
    if (entry is ActiveToolsEntry) 'activeToolNames': entry.activeToolNames,
    if (entry is CompactionEntry) ...{
      'summary': entry.summary,
      'tokensBefore': entry.tokensBefore,
      'retainedTail': [
        for (final message in entry.retainedTail) encodeMessage(message),
      ],
      if (entry.details is CompactionDetails)
        'details': {
          'readFiles': (entry.details as CompactionDetails).readFiles,
          'modifiedFiles': (entry.details as CompactionDetails).modifiedFiles,
        },
      if (entry.usage != null) 'usage': entry.usage!.toJson(),
    },
    if (entry is BranchSummaryEntry) ...{
      'fromId': entry.fromId,
      'summary': entry.summary,
      'details': entry.details,
      if (entry.usage != null) 'usage': entry.usage!.toJson(),
    },
    if (entry is CustomEntry) ...{
      'customType': entry.customType,
      'data': entry.data,
    },
  };

  SessionEntry? decodeEntry(Object? json) {
    try {
      return _decodeEntryStrict(json, requirePositiveSeq: false);
    } on _JsonlSchemaError {
      return null;
    }
  }

  static SessionEntry _decodeEntryStrict(
    Object? json, {
    required bool requirePositiveSeq,
  }) {
    if (json is! Map<String, dynamic>) {
      throw const _JsonlSchemaError('entry must be a JSON object');
    }
    final type = _requireNonEmptyString(json['type'], 'entry.type');
    final id = _requireNonEmptyString(json['id'], 'entry.id');
    final seq = requirePositiveSeq
        ? _requireSequence(json['seq'])
        : _requireNonNegativeInt(json['seq'], 'entry.seq');
    final parentId = _requireNullableString(json['parentId'], 'entry.parentId');
    final timestamp = _requireTimestamp(json['timestamp']);
    switch (type) {
      case 'message':
        final message = decodeMessage(json['message']);
        if (message == null) {
          throw const _JsonlSchemaError('has invalid message payload');
        }
        return MessageEntry(
          id: id,
          message: message,
          seq: seq,
          parentId: parentId,
          timestamp: timestamp,
        );
      case 'model_change':
        return ModelChangeEntry(
          id: id,
          provider: _requireString(json['provider'], 'entry.provider'),
          modelId: _requireString(json['modelId'], 'entry.modelId'),
          seq: seq,
          parentId: parentId,
          timestamp: timestamp,
        );
      case 'thinking_level_change':
        return ThinkingLevelEntry(
          id: id,
          thinkingLevel: _requireString(
            json['thinkingLevel'],
            'entry.thinkingLevel',
          ),
          seq: seq,
          parentId: parentId,
          timestamp: timestamp,
        );
      case 'active_tools_change':
        return ActiveToolsEntry(
          id: id,
          activeToolNames: _requireStringList(
            json['activeToolNames'],
            'entry.activeToolNames',
          ),
          seq: seq,
          parentId: parentId,
          timestamp: timestamp,
        );
      case 'compaction':
        final detailsJson = json['details'];
        CompactionDetails? details;
        if (detailsJson != null) {
          if (detailsJson is! Map<String, dynamic>) {
            throw const _JsonlSchemaError('has invalid compaction details');
          }
          details = CompactionDetails(
            readFiles: detailsJson['readFiles'] == null
                ? const []
                : _requireStringList(
                    detailsJson['readFiles'],
                    'entry.details.readFiles',
                  ),
            modifiedFiles: detailsJson['modifiedFiles'] == null
                ? const []
                : _requireStringList(
                    detailsJson['modifiedFiles'],
                    'entry.details.modifiedFiles',
                  ),
          );
        }
        final rawTail = json['retainedTail'];
        if (rawTail is! List) {
          throw const _JsonlSchemaError('has invalid retainedTail');
        }
        final retainedTail = <AgentMessage>[
          for (final item in rawTail)
            decodeMessage(item) ??
                (throw const _JsonlSchemaError(
                  'has invalid retainedTail message',
                )),
        ];
        return CompactionEntry(
          id: id,
          summary: _requireString(json['summary'], 'entry.summary'),
          retainedTail: retainedTail,
          tokensBefore: _requireInt(json['tokensBefore'], 'entry.tokensBefore'),
          details: details,
          usage: _decodeOptionalUsageStrict(json['usage']),
          seq: seq,
          parentId: parentId,
          timestamp: timestamp,
        );
      case 'branch_summary':
        return BranchSummaryEntry(
          id: id,
          fromId: _requireString(json['fromId'], 'entry.fromId'),
          summary: _requireString(json['summary'], 'entry.summary'),
          details: json['details'],
          usage: _decodeOptionalUsageStrict(json['usage']),
          seq: seq,
          parentId: parentId,
          timestamp: timestamp,
        );
      case 'custom':
        return CustomEntry(
          id: id,
          customType: _requireString(json['customType'], 'entry.customType'),
          data: json['data'],
          seq: seq,
          parentId: parentId,
          timestamp: timestamp,
        );
      default:
        throw _JsonlSchemaError('has unknown entry type $type');
    }
  }

  // -- SessionStorage ------------------------------------------------------

  @override
  Future<SessionMetadata> getMetadata() async => _metadata;

  @override
  Future<List<LanePointer>> getLanes() async => _state.getLanes();

  @override
  Future<void> createLane(String lane, String? at) async {
    _state.validateNewLane(lane);
    _state.validateTarget(at);
    final seq = _state.nextSequence;
    _append({
      'op': 'lane',
      'seq': seq,
      'lane': lane,
      'leafId': at,
    });
    _state.applyMutation(LaneMutation(seq: seq, lane: lane, leafId: at));
  }

  @override
  Future<void> moveLane(String lane, String? to) async {
    _state.requireLane(lane);
    _state.validateTarget(to);
    final seq = _state.nextSequence;
    _append({
      'op': 'lane',
      'seq': seq,
      'lane': lane,
      'leafId': to,
    });
    _state.applyMutation(LaneMutation(seq: seq, lane: lane, leafId: to));
  }

  @override
  Future<SessionEntry> appendEntry(ProvisionedEntry entry, String lane) async {
    final parentId = _state.requireLane(lane);
    _state.validateUnusedId(entry.id);
    entry.parentId = parentId;
    entry.seq = _state.nextSequence;
    entry.timestamp = DateTime.now().millisecondsSinceEpoch;
    _append({'op': 'entry', 'lane': lane, 'entry': encodeEntry(entry)});
    _state.applyMutation(EntryMutation(entry: entry, lane: lane));
    return entry;
  }

  @override
  Future<LaneRecord> appendRecord(NewRecord record) async {
    _state.requireLane(record.lane);
    _state.validateUnusedId(record.id);
    final currentOpen = _state
        .findOpenOperations(record.lane, limit: 1)
        .firstOrNull;
    if (record is OperationStartedRecord && currentOpen != null) {
      throw SessionError(
        SessionErrorCode.storage,
        'Lane ${record.lane} already has an open operation ${currentOpen.id}',
      );
    }
    record.seq = _state.nextSequence;
    record.timestamp = DateTime.now().millisecondsSinceEpoch;
    final encodedRecord = _encodeRecord(record);
    _append({'op': 'record', 'record': encodedRecord});
    _state.applyMutation(RecordMutation(record: record));
    return record;
  }

  @override
  Future<SessionEntry?> getEntry(String id) async => _state.getEntry(id);

  @override
  Future<List<SessionEntry>> findEntries([EntryQuery? query]) async {
    return _state.findEntries(query);
  }

  @override
  Future<List<SessionEntry>> findEntriesOnBranch(
    EntryQuery query,
    BranchBounds bounds, {
    required String start,
  }) async {
    return _state.findEntriesOnBranch(query, bounds, start: start);
  }

  @override
  Future<List<LaneRecord>> findRecords([RecordQuery? query]) async {
    return _state.findRecords(query);
  }

  @override
  Future<List<OperationStartedRecord>> findOpenOperations(
    String lane, {
    int? limit,
  }) async {
    return _state.findOpenOperations(lane, limit: limit);
  }

  @override
  Future<List<LogItem>> getLog([LogOptions? options]) async {
    return _state.getLog(options);
  }

  @override
  Future<String?> getName() async => _state.getName();

  @override
  Future<void> setName(String? name) async {
    final seq = _state.nextSequence;
    _append({'op': 'fact', 'seq': seq, 'fact': 'name', 'name': name});
    _state.applyMutation(NameFactMutation(seq: seq, name: name));
  }

  @override
  Future<String?> getLabel(String id) async => _state.getLabel(id);

  @override
  Future<void> setLabel(String id, String? label) async {
    _state.validateTarget(id);
    final seq = _state.nextSequence;
    _append({
      'op': 'fact',
      'seq': seq,
      'fact': 'label',
      'targetId': id,
      'label': label,
    });
    _state.applyMutation(
      LabelFactMutation(seq: seq, targetId: id, label: label),
    );
  }

  @override
  Future<SessionStats> getStats() async => _state.getStats();

  // -- 记录编解码 ---------------------------------------------------------

  Map<String, dynamic> _encodeRecord(LaneRecord record) {
    final common = <String, dynamic>{
      'type': record.type,
      'id': record.id,
      'seq': record.seq,
      'lane': record.lane,
      'timestamp': record.timestamp,
    };
    if (record is OperationStartedRecord) {
      return {
        ...common,
        'sourceLeafId': record.sourceLeafId,
        'intent': _encodeRunIntent(record.intent),
      };
    }
    if (record is AbortRequestedRecord) {
      return {...common, 'runId': record.runId};
    }
    if (record is OperationFinishedRecord) {
      return {
        ...common,
        'runId': record.runId,
        'outcome': record.outcome.name,
        if (record.error != null)
          'error': {
            'code': record.error!.code,
            'message': record.error!.message,
          },
      };
    }
    if (record is StepAttemptRecord) {
      return {
        ...common,
        'runId': record.runId,
        'step': record.step,
        'attempt': record.attempt,
        'resultEntryId': record.resultEntryId,
        'compactionReason': record.compactionReason?.name,
      };
    }
    if (record is ToolStartedRecord) {
      return {
        ...common,
        'runId': record.runId,
        'assistantEntryId': record.assistantEntryId,
        'toolIndex': record.toolIndex,
        'toolCallId': record.toolCallId,
        'toolName': record.toolName,
        'effectiveArgs': record.effectiveArgs,
        'resultEntryId': record.resultEntryId,
        'replay': record.replay.name,
      };
    }
    if (record is QueueEnqueuedRecord) {
      return {
        ...common,
        'queue': record.queue.name,
        'target': encodeEntry(record.target),
        'runId': record.runId,
      };
    }
    if (record is QueueCancelledRecord) {
      return {...common, 'entryId': record.entryId, 'runId': record.runId};
    }
    if (record is WriteDeferredRecord) {
      return {
        ...common,
        'runId': record.runId,
        'target': encodeEntry(record.target),
      };
    }
    if (record is UsageRecord) {
      return {
        ...common,
        'usage': record.usage.toJson(),
        'cause': record.cause.name,
        'runId': record.runId,
        'entryId': record.entryId,
        'attempt': record.attempt,
        'stopReason': record.stopReason,
        'toolCallId': record.toolCallId,
        'details': record.details,
      };
    }
    throw SessionError(
      SessionErrorCode.invalidPayload,
      'Unsupported lane record type: ${record.runtimeType}',
    );
  }

  static LaneRecord _decodeRecordStrict(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const _JsonlSchemaError('record must be a JSON object');
    }
    final type = _requireNonEmptyString(json['type'], 'record.type');
    final id = _requireNonEmptyString(json['id'], 'record.id');
    final lane = _requireNonEmptyString(json['lane'], 'record.lane');
    final seq = _requireSequence(json['seq']);
    final timestamp = _requireTimestamp(json['timestamp']);
    switch (type) {
      case 'operation_started':
        return OperationStartedRecord(
          id: id,
          lane: lane,
          sourceLeafId: _requireNullableString(
            json['sourceLeafId'],
            'record.sourceLeafId',
          ),
          intent: _decodeRunIntentStrict(json['intent']),
          seq: seq,
          timestamp: timestamp,
        );
      case 'abort_requested':
        return AbortRequestedRecord(
          id: id,
          lane: lane,
          runId: _requireNonEmptyString(json['runId'], 'record.runId'),
          seq: seq,
          timestamp: timestamp,
        );
      case 'operation_finished':
        final errorJson = json['error'];
        ({String code, String message})? error;
        if (errorJson != null) {
          if (errorJson is! Map<String, dynamic>) {
            throw const _JsonlSchemaError('has invalid record.error');
          }
          error = (
            code: _requireString(errorJson['code'], 'record.error.code'),
            message: _requireString(
              errorJson['message'],
              'record.error.message',
            ),
          );
        }
        return OperationFinishedRecord(
          id: id,
          lane: lane,
          runId: _requireNonEmptyString(json['runId'], 'record.runId'),
          outcome: _requireEnumByName(
            OperationOutcomeKind.values,
            json['outcome'],
            'record.outcome',
          ),
          error: error,
          seq: seq,
          timestamp: timestamp,
        );
      case 'step_attempt':
        final rawCompactionReason = json['compactionReason'];
        return StepAttemptRecord(
          id: id,
          lane: lane,
          runId: _requireString(json['runId'], 'record.runId'),
          step: _requireString(json['step'], 'record.step'),
          attempt: _requireInt(json['attempt'], 'record.attempt'),
          resultEntryId: _requireString(
            json['resultEntryId'],
            'record.resultEntryId',
          ),
          compactionReason: rawCompactionReason == null
              ? null
              : _requireEnumByName(
                  CompactionReason.values,
                  rawCompactionReason,
                  'record.compactionReason',
                ),
          seq: seq,
          timestamp: timestamp,
        );
      case 'tool_started':
        final rawEffectiveArgs = json['effectiveArgs'];
        if (rawEffectiveArgs is! Map) {
          throw const _JsonlSchemaError('has invalid record.effectiveArgs');
        }
        return ToolStartedRecord(
          id: id,
          lane: lane,
          runId: _requireString(json['runId'], 'record.runId'),
          assistantEntryId: _requireString(
            json['assistantEntryId'],
            'record.assistantEntryId',
          ),
          toolIndex: _requireInt(json['toolIndex'], 'record.toolIndex'),
          toolCallId: _requireString(json['toolCallId'], 'record.toolCallId'),
          toolName: _requireString(json['toolName'], 'record.toolName'),
          effectiveArgs: rawEffectiveArgs.cast<String, dynamic>(),
          resultEntryId: _requireString(
            json['resultEntryId'],
            'record.resultEntryId',
          ),
          replay: _requireEnumByName(
            ReplayMode.values,
            json['replay'],
            'record.replay',
          ),
          seq: seq,
          timestamp: timestamp,
        );
      case 'queue_enqueued':
        return QueueEnqueuedRecord(
          id: id,
          lane: lane,
          queue: _requireEnumByName(
            QueueKind.values,
            json['queue'],
            'record.queue',
          ),
          target: _decodeEntryStrict(json['target'], requirePositiveSeq: false),
          runId: _requireNullableString(json['runId'], 'record.runId'),
          seq: seq,
          timestamp: timestamp,
        );
      case 'queue_cancelled':
        return QueueCancelledRecord(
          id: id,
          lane: lane,
          entryId: _requireString(json['entryId'], 'record.entryId'),
          runId: _requireNullableString(json['runId'], 'record.runId'),
          seq: seq,
          timestamp: timestamp,
        );
      case 'write_deferred':
        return WriteDeferredRecord(
          id: id,
          lane: lane,
          runId: _requireString(json['runId'], 'record.runId'),
          target: _decodeEntryStrict(json['target'], requirePositiveSeq: false),
          seq: seq,
          timestamp: timestamp,
        );
      case 'usage':
        final usage = _decodeOptionalUsageStrict(json['usage']);
        if (usage == null) {
          throw const _JsonlSchemaError('has missing record.usage');
        }
        final rawAttempt = json['attempt'];
        if (rawAttempt != null && rawAttempt is! int) {
          throw const _JsonlSchemaError('has invalid record.attempt');
        }
        return UsageRecord(
          id: id,
          lane: lane,
          usage: usage,
          cause: _requireEnumByName(
            UsageCause.values,
            json['cause'],
            'record.cause',
          ),
          runId: _requireNullableString(json['runId'], 'record.runId'),
          entryId: _requireNullableString(json['entryId'], 'record.entryId'),
          attempt: rawAttempt as int?,
          stopReason: _requireNullableString(
            json['stopReason'],
            'record.stopReason',
          ),
          toolCallId: _requireNullableString(
            json['toolCallId'],
            'record.toolCallId',
          ),
          details: json['details'],
          seq: seq,
          timestamp: timestamp,
        );
      default:
        throw _JsonlSchemaError('has unknown record type $type');
    }
  }

  Map<String, dynamic> _encodeRunIntent(RunIntent intent) => {
    'kind': intent.kind.name,
    'originalPrompt': [
      for (final message in intent.originalPrompt) encodeMessage(message),
    ],
    'initialMessages': [
      for (final entry in intent.initialMessages) encodeEntry(entry),
    ],
    'systemPromptOverride': intent.systemPromptOverride,
    'resumeData': intent.resumeData,
    'customInstructions': intent.customInstructions,
    'resultEntryId': intent.resultEntryId,
    'targetId': intent.targetId,
    'summarize': intent.summarize,
    'label': intent.label,
    'summaryEntryId': intent.summaryEntryId,
  };

  static RunIntent _decodeRunIntentStrict(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const _JsonlSchemaError('has invalid intent');
    }
    final rawOriginalPrompt = value['originalPrompt'];
    if (rawOriginalPrompt != null && rawOriginalPrompt is! List) {
      throw const _JsonlSchemaError('has invalid intent.originalPrompt');
    }
    final originalPrompt = <AgentMessage>[
      for (final item in rawOriginalPrompt as List? ?? const [])
        decodeMessage(item) ??
            (throw const _JsonlSchemaError(
              'has invalid message in intent.originalPrompt',
            )),
    ];
    final rawInitialMessages = value['initialMessages'];
    if (rawInitialMessages != null && rawInitialMessages is! List) {
      throw const _JsonlSchemaError('has invalid intent.initialMessages');
    }
    final initialMessages = <SessionEntry>[
      for (final item in rawInitialMessages as List? ?? const [])
        _decodeEntryStrict(item, requirePositiveSeq: false),
    ];
    final rawResumeData = value['resumeData'];
    if (rawResumeData != null && rawResumeData is! Map) {
      throw const _JsonlSchemaError('has invalid intent.resumeData');
    }
    final rawSummarize = value['summarize'];
    if (rawSummarize != null && rawSummarize is! bool) {
      throw const _JsonlSchemaError('has invalid intent.summarize');
    }
    return RunIntent(
      kind: _requireEnumByName(RunIntentKind.values, value['kind'], 'intent.kind'),
      originalPrompt: originalPrompt,
      initialMessages: initialMessages,
      systemPromptOverride: _requireNullableString(
        value['systemPromptOverride'],
        'intent.systemPromptOverride',
      ),
      resumeData: (rawResumeData as Map?)?.cast<String, dynamic>(),
      customInstructions: _requireNullableString(
        value['customInstructions'],
        'intent.customInstructions',
      ),
      resultEntryId: _requireNullableString(
        value['resultEntryId'],
        'intent.resultEntryId',
      ),
      targetId: _requireNullableString(value['targetId'], 'intent.targetId'),
      summarize: rawSummarize as bool?,
      label: _requireNullableString(value['label'], 'intent.label'),
      summaryEntryId: _requireNullableString(
        value['summaryEntryId'],
        'intent.summaryEntryId',
      ),
    );
  }

  static T _guardLine<T>(
    T Function() parse, {
    String? path,
    int? lineNumber,
  }) {
    try {
      return parse();
    } on _JsonlSchemaError catch (error) {
      throw _invalidReplayLine(error.message, path: path, lineNumber: lineNumber);
    }
  }

  static SessionError _invalidReplayLine(
    String message, {
    String? path,
    int? lineNumber,
  }) {
    final location = [
      if (path != null) ' $path',
      if (lineNumber != null) ': line $lineNumber',
    ].join();
    return SessionError(
      SessionErrorCode.invalidEntry,
      'Invalid JSONL session$location $message',
    );
  }

  static Map<String, dynamic> _parseJsonObject(String line) {
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException catch (error) {
      throw _JsonlSchemaError('is not valid JSON: ${error.message}');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const _JsonlSchemaError('is not a JSON object');
    }
    return decoded;
  }

  static String _requireString(Object? value, String field) =>
      value is String ? value : throw _JsonlSchemaError('has invalid $field');

  static String _requireNonEmptyString(Object? value, String field) =>
      value is String && value.isNotEmpty
          ? value
          : throw _JsonlSchemaError('has invalid $field');

  static String? _requireNullableString(Object? value, String field) =>
      value == null || value is String
          ? value as String?
          : throw _JsonlSchemaError('has invalid $field');

  static int _requireInt(Object? value, String field) =>
      value is int ? value : throw _JsonlSchemaError('has invalid $field');

  static int _requireNonNegativeInt(Object? value, String field) =>
      value is int && value >= 0
          ? value
          : throw _JsonlSchemaError('has invalid $field');

  static int _requireSequence(Object? value) =>
      value is int && value > 0
          ? value
          : throw const _JsonlSchemaError('has invalid seq');

  static int _requireTimestamp(Object? value) =>
      value is int && value >= 0
          ? value
          : throw const _JsonlSchemaError('has invalid timestamp');

  static List<String> _requireStringList(Object? value, String field) {
    if (value is! List) {
      throw _JsonlSchemaError('has invalid $field');
    }
    return [
      for (final item in value)
        item is String
            ? item
            : throw _JsonlSchemaError('has invalid item in $field'),
    ];
  }

  static T _requireEnumByName<T extends Enum>(
    List<T> values,
    Object? name,
    String field,
  ) {
    if (name is String) {
      for (final value in values) {
        if (value.name == name) {
          return value;
        }
      }
    }
    throw _JsonlSchemaError('has unknown $field $name');
  }

  static Usage? _decodeOptionalUsageStrict(Object? value) {
    if (value == null) return null;
    if (value is! Map<String, dynamic>) {
      throw const _JsonlSchemaError('has invalid usage');
    }
    final costJson = value['cost'];
    if (costJson != null && costJson is! Map<String, dynamic>) {
      throw const _JsonlSchemaError('has invalid usage.cost');
    }
    return Usage(
      input: (value['input'] as num?)?.toInt() ?? 0,
      output: (value['output'] as num?)?.toInt() ?? 0,
      cacheRead: (value['cacheRead'] as num?)?.toInt() ?? 0,
      cacheWrite: (value['cacheWrite'] as num?)?.toInt() ?? 0,
      totalTokens: (value['totalTokens'] as num?)?.toInt() ?? 0,
      cost: costJson is Map<String, dynamic>
          ? Cost(
              input: (costJson['input'] as num?)?.toDouble() ?? 0,
              output: (costJson['output'] as num?)?.toDouble() ?? 0,
              cacheRead: (costJson['cacheRead'] as num?)?.toDouble() ?? 0,
              cacheWrite: (costJson['cacheWrite'] as num?)?.toDouble() ?? 0,
              total: (costJson['total'] as num?)?.toDouble() ?? 0,
            )
          : const Cost(),
    );
  }
}

class _JsonlSchemaError implements Exception {
  const _JsonlSchemaError(this.message);

  final String message;
}

/// Message codec retained as part of the public JSONL API.
Map<String, dynamic> encodeMessage(AgentMessage message) =>
    SessionJsonlCodec.encode(message);

AgentMessage? decodeMessage(Object? value) => SessionJsonlCodec.decode(value);
