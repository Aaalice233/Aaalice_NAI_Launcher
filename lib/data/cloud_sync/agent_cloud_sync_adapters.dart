import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/agent/skill_archive_service.dart';
import '../../core/agent/skill_catalog.dart';
import '../../core/cloud_sync/change_review.dart';
import '../../core/cloud_sync/telemetry_log.dart';
import '../../core/constants/storage_keys.dart';
import '../../core/storage/local_storage_service.dart';
import '../models/agent/agent_settings.dart';
import 'cloud_sync_data_adapter.dart';
import 'portable_sync_record.dart';
import 'review/app_review_sections.dart';
import 'review/record_shape.dart';
import 'review/review_section.dart';
import 'review/skill_review_section.dart';

class AgentSystemPromptCloudSyncAdapter extends ValidatingCloudSyncDataAdapter
    implements CloudSyncReviewableAdapter {
  AgentSystemPromptCloudSyncAdapter(this._storage);

  final LocalStorageService _storage;

  @override
  String get id => 'agent-system-prompt';

  @override
  Set<String> get allowedKinds => const {'configuration'};

  @override
  List<ReviewSection> get reviewSections => [
    singleRecordSection(
      CloudSyncItemCategory.assistants,
      id,
      RecordShape(
        CloudSyncItemType.agentPrompt,
        title: (_) => null,
        // Writing a backup without a mode leaves the one here.
        writtenOver: (chat, before) => {
          ...chat,
          _modeKey: chat[_modeKey] ?? before[_modeKey],
        },
        fields: const {
          'customSystemPrompt': RecordField(CloudSyncDetailField.content),
          _modeKey: RecordField(
            CloudSyncDetailField.other,
            compare: _unlessDefault,
            show: unreadable,
          ),
        },
        ignoredKeys: const {'version'},
        isBlank: (chat) => '${chat['customSystemPrompt'] ?? ''}'.trim().isEmpty,
      ),
    ),
  ];

  static const _modeKey = 'systemPromptMode';

  /// Settings from before there were modes have none until the app saves them
  /// again, which makes it this one.
  static Object? _unlessDefault(Object? mode) =>
      mode == AgentSystemPromptMode.append.name ? '' : mode;

  @override
  Stream<PortableSyncRecord> exportRecords() async* {
    final raw = _storage.getSetting<String>(StorageKeys.agentSettingsJson);
    final settings = raw == null || raw.isEmpty
        ? const AgentSettings().toJson()
        : _jsonMap(jsonDecode(raw), 'Agent settings');
    final chat = _jsonMap(settings['chat'], 'Agent chat settings');
    final prompt = chat['customSystemPrompt'];
    final mode = chat['systemPromptMode'];
    if (prompt is! String ||
        prompt.length > AgentSettings.maxCustomPromptLength ||
        (mode != null && mode != 'append' && mode != 'override')) {
      throw const CloudSyncPreflightException(
        'Agent system prompt settings are invalid',
      );
    }
    yield PortableSyncRecord(
      adapterId: id,
      id: 'custom',
      kind: 'configuration',
      data: {
        'version': 1,
        'customSystemPrompt': prompt,
        'systemPromptMode': mode,
      },
    );
  }

  @override
  void validateRecord(PortableSyncRecord record) {
    if (record.deleted) {
      if (record.id != 'custom' ||
          record.resource != null ||
          record.data.isNotEmpty) {
        throw const CloudSyncPreflightException(
          'Invalid Agent system prompt tombstone',
        );
      }
      return;
    }
    final localChat = _storedAgentChat();
    final mode = record.data['systemPromptMode'];
    if (record.id != 'custom' ||
        record.resource != null ||
        record.data.keys.toSet().difference(const {
          'version',
          'customSystemPrompt',
          'systemPromptMode',
        }).isNotEmpty ||
        record.data['version'] != 1 ||
        record.data['customSystemPrompt'] is! String ||
        (record.data['customSystemPrompt']! as String).length >
            AgentSettings.maxCustomPromptLength ||
        (mode != null && mode != 'append' && mode != 'override')) {
      throw const CloudSyncPreflightException(
        'Invalid Agent system prompt backup',
      );
    }
    if (mode != null && !localChat.containsKey('systemPromptMode')) {
      throw const CloudSyncPreflightException(
        'This app version cannot restore the system prompt mode',
      );
    }
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    for (final record in records) {
      final raw = _storage.getSetting<String>(StorageKeys.agentSettingsJson);
      final settings = raw == null || raw.isEmpty
          ? const AgentSettings().toJson()
          : _jsonMap(jsonDecode(raw), 'Agent settings');
      final chat = _jsonMap(settings['chat'], 'Agent chat settings');
      if (record.deleted) {
        final defaults = _jsonMap(
          const AgentSettings().toJson()['chat'],
          'Default Agent chat settings',
        );
        chat['customSystemPrompt'] = defaults['customSystemPrompt'];
        chat['systemPromptMode'] = defaults['systemPromptMode'];
      } else {
        chat['customSystemPrompt'] = record.data['customSystemPrompt'];
        final mode = record.data['systemPromptMode'];
        if (mode != null) chat['systemPromptMode'] = mode;
      }
      settings['chat'] = chat;
      await _storage.setSetting(
        StorageKeys.agentSettingsJson,
        jsonEncode(settings),
      );
    }
  }

  Map<String, dynamic> _storedAgentChat() {
    final raw = _storage.getSetting<String>(StorageKeys.agentSettingsJson);
    if (raw == null || raw.isEmpty) {
      return _jsonMap(
        const AgentSettings().toJson()['chat'],
        'Agent chat settings',
      );
    }
    final settings = _jsonMap(jsonDecode(raw), 'Agent settings');
    return _jsonMap(settings['chat'], 'Agent chat settings');
  }
}

class AgentSkillsCloudSyncAdapter extends ValidatingCloudSyncDataAdapter
    implements
        CloudSyncSnapshotValidatingAdapter,
        CloudSyncUndoNotesAdapter,
        CloudSyncReviewableAdapter,
        CloudSyncUnlistedContentAdapter,
        CloudSyncReencodingAdapter {
  AgentSkillsCloudSyncAdapter({
    required List<SkillRoot> roots,
    required Set<String> selectedSkillIds,
    SkillArchiveService archiveService = const SkillArchiveService(),
  }) : _roots = {for (final root in roots) root.source: Directory(root.path)},
       _selectedSkillIds = Set.unmodifiable(selectedSkillIds),
       _archiveService = archiveService;

  final Map<SkillSource, Directory> _roots;
  final Set<String> _selectedSkillIds;
  final SkillArchiveService _archiveService;

  /// Plans of a finished preflight, kept only as long as its records.
  final _restorePlans = Expando<List<_SkillRestorePlan>>();

  @override
  String get id => 'agent-skills';

  @override
  Set<String> get allowedKinds => const {'selection', 'skill'};

  @override
  List<ReviewSection> get reviewSections => [SkillReviewSection(id)];

  @override
  bool isListed(PortableSyncRecord record) =>
      record.kind != 'skill' || _selectedSkillIds.contains(record.id);

  @override
  Future<List<PortableSyncRecord>> readUnlisted(Set<String> ids) async {
    final wanted = ids.difference(_selectedSkillIds);
    if (wanted.isEmpty) return const [];
    final manifests = <String, File>{};
    for (final entry in await _installedSkills()) {
      if (wanted.contains(entry.backupId)) {
        manifests[entry.backupId] ??= File(entry.skill.filePath);
      }
    }
    return [
      for (final MapEntry(key: backupId, value: manifest) in manifests.entries)
        await _exportSkill(backupId, manifest),
    ];
  }

  /// Read from disk every time, because Skills also come and go outside of the
  /// app while an adapter lives as long as its connection.
  Future<List<SkillCatalogEntry>> _installedSkills() async =>
      (await const SkillCatalogService().scan(
        roots: [
          for (final MapEntry(key: source, value: folder) in _roots.entries)
            SkillRoot(path: folder.path, source: source),
        ],
      )).entries;

  @override
  Future<Set<String>> findSameContent(Map<String, BinaryCopies> copies) async =>
      {
        for (final MapEntry(key: backupId, value: copy) in copies.entries)
          if (await _holdSameFiles(backupId, copy)) backupId,
      };

  Future<bool> _holdSameFiles(String backupId, BinaryCopies copies) async {
    final (:source, :name) = parseSkillBackupId(backupId);
    final target = _roots[source];
    if (target == null) return false;
    Future<String> contentHash(PortableSyncResource archive) async =>
        (await _previewArchive(
          await _readArchive(archive),
          name: name,
          target: target,
        )).contentHash;
    try {
      return await contentHash(copies.exported) ==
          await contentHash(copies.backup);
    } on Exception {
      // A damaged archive is refused once it is about to be installed.
      return false;
    }
  }

  @override
  Stream<PortableSyncRecord> exportRecords() async* {
    if (_selectedSkillIds.length > 500) {
      throw const CloudSyncLocalSkillException(
        'Too many Skills were selected for backup',
      );
    }
    await _recoverInterruptedInstalls();
    final installed = _selectedSkillIds.isEmpty
        ? const <SkillCatalogEntry>[]
        : await _installedSkills();
    final manifests = {
      for (final backupId in _selectedSkillIds.toList()..sort())
        backupId: _selectedManifest(backupId, installed),
    };
    yield PortableSyncRecord(
      adapterId: id,
      id: 'selection',
      kind: 'selection',
      data: {'version': 1, 'skillIds': manifests.keys.toList()},
    );
    for (final MapEntry(key: backupId, value: manifest) in manifests.entries) {
      yield await _exportSkill(backupId, manifest);
    }
  }

  Future<PortableSyncRecord> _exportSkill(
    String backupId,
    File manifest,
  ) async {
    final (:source, :name) = parseSkillBackupId(backupId);
    final bytes = await _archiveService.exportSkills([
      (name: name, manifest: manifest),
    ]);
    return PortableSyncRecord(
      adapterId: id,
      id: backupId,
      kind: 'skill',
      data: {
        'version': 1,
        'skillId': backupId,
        'name': name,
        'source': source.name,
      },
      resource: PortableSyncResource(
        relativePath: 'agent-skills/${source.name}/$name.zip',
        mediaType: 'application/zip',
        length: bytes.length,
        openRead: () => Stream.value(bytes),
      ),
    );
  }

  File _selectedManifest(String backupId, List<SkillCatalogEntry> installed) {
    final matches = installed
        .where((entry) => entry.backupId == backupId)
        .toList(growable: false);
    if (matches.length == 1) return File(matches.single.skill.filePath);
    throw CloudSyncLocalSkillException(
      'Selected Skill $backupId is missing or ambiguous',
    );
  }

  /// Only cloud sync installs into these folders, one operation at a time, so
  /// whatever is pending there was interrupted. The settings page imports into
  /// the piUser folder and cleans it up itself.
  Future<void> _recoverInterruptedInstalls() async {
    for (final MapEntry(key: source, value: folder) in _roots.entries) {
      if (source == SkillSource.piUser) continue;
      try {
        await _archiveService.recoverInterruptedInstalls(folder);
      } on Exception catch (error) {
        // Matters only for a Skill in this folder, which is refused later.
        logCloudSyncMetrics(
          'Interrupted Skill install could not be recovered: '
          'type=${error.runtimeType}',
        );
      }
    }
  }

  @override
  Future<void> validateSnapshot(List<PortableSyncRecord> records) async {
    await super.preflight(records);
    // Nothing is left of a backup that no longer includes Skills.
    if (records.every((record) => record.deleted)) return;
    final selections = records
        .where((record) => record.kind == 'selection' && !record.deleted)
        .toList(growable: false);
    if (selections.length != 1) {
      throw const CloudSyncPreflightException(
        'Skill backup must contain one selection record',
      );
    }
    final selected = (selections.single.data['skillIds']! as List)
        .cast<String>()
        .toSet();
    final liveSkills = records
        .where((record) => record.kind == 'skill' && !record.deleted)
        .map((record) => record.id)
        .toSet();
    if (selected.length !=
            (selections.single.data['skillIds']! as List).length ||
        selected.length > 500 ||
        selected.length != liveSkills.length ||
        !selected.containsAll(liveSkills)) {
      throw const CloudSyncPreflightException(
        'Skill selection does not match its archived Skills',
      );
    }
  }

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {
    await super.preflight(records);
    _restorePlans[records] = await _prepareRestorePlans(records);
  }

  @override
  void validateRecord(PortableSyncRecord record) {
    if (record.kind == 'selection') {
      if (record.deleted) {
        if (record.id != 'selection' ||
            record.resource != null ||
            record.data.isNotEmpty) {
          throw const CloudSyncPreflightException(
            'Invalid Skill selection tombstone',
          );
        }
        return;
      }
      final ids = record.data['skillIds'];
      if (record.id != 'selection' ||
          record.resource != null ||
          record.data.keys.toSet().difference(const {
            'version',
            'skillIds',
          }).isNotEmpty ||
          record.data['version'] != 1 ||
          ids is! List ||
          !ids.every((value) => value is String && _isValidBackupId(value))) {
        throw const CloudSyncPreflightException(
          'Invalid Skill selection backup',
        );
      }
      return;
    }
    if (record.deleted) {
      if (record.resource != null ||
          record.data.isNotEmpty ||
          !_isValidBackupId(record.id)) {
        throw const CloudSyncPreflightException('Invalid Skill tombstone');
      }
      return;
    }
    final source = record.data['source'];
    final name = record.data['name'];
    final skillId = record.data['skillId'];
    if (record.data.keys.toSet().difference(const {
          'version',
          'skillId',
          'name',
          'source',
        }).isNotEmpty ||
        record.data['version'] != 1 ||
        source is! String ||
        name is! String ||
        skillId != record.id ||
        !_isValidBackupId(record.id)) {
      throw const CloudSyncPreflightException('Invalid archived Skill');
    }
    final parsed = parseSkillBackupId(record.id);
    if (parsed.source.name != source || parsed.name != name) {
      throw const CloudSyncPreflightException(
        'Archived Skill identity does not match its source',
      );
    }
    final resource = record.resource;
    if (resource == null ||
        resource.mediaType != 'application/zip' ||
        resource.length <= 0 ||
        resource.length > SkillArchiveService.maxArchiveBytes ||
        resource.relativePath != 'agent-skills/$source/$name.zip') {
      throw const CloudSyncPreflightException('Invalid Skill archive');
    }
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    for (final plan in await _plansFor(records)) {
      await _install(plan);
    }
  }

  @override
  Future<CloudSyncUndoNotes> takeUndoNotes(
    List<PortableSyncRecord> records,
  ) async => {
    for (final plan in await _plansFor(records))
      if (plan.isNew)
        plan.backupId: {
          _contentHashKey: plan.contentHash,
          _installedAtKey: plan.installedAt.millisecondsSinceEpoch,
        },
  };

  static const _contentHashKey = 'contentHash';
  static const _installedAtKey = 'installedAt';

  @override
  Future<void> undo(
    List<PortableSyncRecord> records,
    CloudSyncUndoNotes? notes,
  ) async {
    await _recoverInterruptedInstalls();
    for (final PortableSyncRecord(:id) in records) {
      final note = notes?[id];
      if (note != null && _isValidBackupId(id)) await _undoInstall(id, note);
    }
    final installed = await _installedSkills();
    for (final record in _liveSkills(records)) {
      await _requireNoInterruptedInstall(record);
      final plan = await _planRollback(record, installed);
      if (plan != null) await _install(plan);
    }
  }

  /// Removes the Skill that a pull installed. Its [note] was taken before that,
  /// so it may not have come to it, and the user may have installed one since.
  /// Once a Skill is part of the backup, no export works without it.
  Future<void> _undoInstall(String backupId, Map<String, Object?> note) async {
    final (:source, :name) = parseSkillBackupId(backupId);
    final target = _roots[source];
    if (target == null) return;
    final folder = Directory(p.join(target.path, name));
    if (!await folder.exists()) return;
    if (!_selectedSkillIds.contains(backupId) &&
        await _isAsInstalled(folder, note)) {
      await _archiveService.uninstall(targetDirectory: target, name: name);
    } else {
      logCloudSyncMetrics('A Skill changed since its pull stays installed');
    }
  }

  Future<bool> _isAsInstalled(
    Directory folder,
    Map<String, Object?> note,
  ) async {
    await for (final entity in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final modified = await entity.lastModified();
      if (modified.millisecondsSinceEpoch != note[_installedAtKey]) {
        return false;
      }
    }
    try {
      return await _installedContentHash(
            File(p.join(folder.path, 'SKILL.md')),
            name: p.basename(folder.path),
            target: folder.parent,
          ) ==
          note[_contentHashKey];
    } on Exception catch (error) {
      if (error is! CloudSyncPreflightException && error is! FormatException) {
        rethrow;
      }
      // Holds something that no installed Skill does, such as a link.
      return false;
    }
  }

  /// Like [_planRestore], but also null for whatever a pull refuses to
  /// replace, because undoing one must not replace it either.
  Future<_SkillRestorePlan?> _planRollback(
    PortableSyncRecord record,
    List<SkillCatalogEntry> installed,
  ) async {
    try {
      return await _planRestore(record, installed);
    } on Exception catch (error) {
      if (error is! CloudSyncPreflightException && error is! FormatException) {
        rethrow;
      }
      logCloudSyncMetrics(
        'A Skill is left as it is while its pull is undone: '
        'type=${error.runtimeType}',
      );
      return null;
    }
  }

  Future<void> _install(_SkillRestorePlan plan) => _archiveService.install(
    bytes: plan.bytes,
    targetDirectory: plan.target,
    replaceSkillNames: plan.replace ? {plan.name} : const {},
    installedAt: plan.installedAt,
  );

  Iterable<PortableSyncRecord> _liveSkills(List<PortableSyncRecord> records) =>
      records.where((record) => record.kind == 'skill' && !record.deleted);

  Future<List<_SkillRestorePlan>> _plansFor(
    List<PortableSyncRecord> records,
  ) async => _restorePlans[records] ??= await _prepareRestorePlans(records);

  Future<List<_SkillRestorePlan>> _prepareRestorePlans(
    List<PortableSyncRecord> records,
  ) async {
    final skills = _liveSkills(records).toList();
    if (skills.isEmpty) return const [];
    final installed = await _installedSkills();
    final plans = <_SkillRestorePlan>[];
    for (final record in skills) {
      await _requireNoInterruptedInstall(record);
      final plan = await _planRestore(record, installed);
      if (plan != null) plans.add(plan);
    }
    return plans;
  }

  /// Null if the installed Skill already consists of the same files.
  Future<_SkillRestorePlan?> _planRestore(
    PortableSyncRecord record,
    List<SkillCatalogEntry> installedSkills,
  ) async {
    final (:source, :name) = parseSkillBackupId(record.id);
    final target = _roots[source];
    if (target == null) {
      throw CloudSyncLocalSkillException(
        'The ${source.name} Skill source is unavailable',
      );
    }
    final bytes = await _readArchive(record.resource!);
    final item = await _previewArchive(bytes, name: name, target: target);
    final localMatches = installedSkills
        .where((entry) => entry.backupId == record.id)
        .toList(growable: false);
    if (localMatches.length > 1) {
      throw CloudSyncLocalSkillException(
        'Local Skill ${record.id} is ambiguous',
      );
    }
    if (localMatches.length == 1) {
      final local = localMatches.single;
      final installed = await _installedContentHash(
        File(local.skill.filePath),
        name: name,
        target: target,
      );
      if (installed == item.contentHash) return null;
      final normalizedTarget = p.normalize(
        p.join(target.path, name, 'SKILL.md'),
      );
      if (p.normalize(local.skill.filePath) != normalizedTarget) {
        throw CloudSyncLocalSkillException(
          'Skill ${record.id} conflicts with a different local source',
        );
      }
    }
    final folder = Directory(p.join(target.path, name));
    if (item.conflicts &&
        (!item.canReplace ||
            // Not a readable Skill, so nobody was asked about replacing it.
            localMatches.isEmpty && !await folder.list().isEmpty)) {
      throw CloudSyncLocalSkillException(
        'Skill ${record.id} conflicts with a non-replaceable target',
      );
    }
    return _SkillRestorePlan(
      backupId: record.id,
      name: name,
      target: target,
      bytes: bytes,
      contentHash: item.contentHash,
      replace: item.conflicts,
      isNew: localMatches.isEmpty,
    );
  }

  Future<String> _installedContentHash(
    File manifest, {
    required String name,
    required Directory target,
  }) async {
    final bytes = await _archiveService.exportSkills([
      (name: name, manifest: manifest),
    ]);
    return (await _previewArchive(
      bytes,
      name: name,
      target: target,
    )).contentHash;
  }

  Future<SkillArchiveItem> _previewArchive(
    Uint8List bytes, {
    required String name,
    required Directory target,
  }) async {
    final preview = await _archiveService.previewImport(
      bytes: bytes,
      targetDirectory: target,
      recoverInterruptedTransactions: false,
    );
    if (preview.items.length != 1 || preview.items.single.name != name) {
      throw const CloudSyncPreflightException(
        'Skill archive identity does not match its record',
      );
    }
    return preview.items.single;
  }

  Future<void> _requireNoInterruptedInstall(PortableSyncRecord record) async {
    final source = parseSkillBackupId(record.id).source;
    final target = _roots[source];
    if (target != null && await _archiveService.hasUnfinishedInstall(target)) {
      throw CloudSyncLocalSkillException(
        'The ${source.name} Skill source requires recovery first',
      );
    }
  }

  Future<Uint8List> _readArchive(PortableSyncResource resource) async {
    final builder = BytesBuilder(copy: false);
    var length = 0;
    await for (final chunk in resource.openRead()) {
      length += chunk.length;
      if (length > resource.length ||
          length > SkillArchiveService.maxArchiveBytes) {
        throw const CloudSyncPreflightException(
          'Skill archive length exceeds its declaration',
        );
      }
      builder.add(chunk);
    }
    if (length != resource.length) {
      throw const CloudSyncPreflightException(
        'Skill archive length does not match its declaration',
      );
    }
    return builder.takeBytes();
  }

  bool _isValidBackupId(String value) {
    try {
      parseSkillBackupId(value);
      return true;
    } on FormatException {
      return false;
    }
  }
}

class _SkillRestorePlan {
  _SkillRestorePlan({
    required this.backupId,
    required this.name,
    required this.target,
    required this.bytes,
    required this.contentHash,
    required this.replace,
    required this.isNew,
  });

  final String backupId;
  final String name;
  final Directory target;
  final Uint8List bytes;
  final String contentHash;
  final bool replace;

  /// Whether there is no such Skill to put back later.
  final bool isNew;

  /// The modification time of its files, which tells it from the same Skill
  /// installed by the user. Some file systems only keep every other second, so
  /// anything written from now on needs a distance.
  final DateTime installedAt = DateTime.fromMillisecondsSinceEpoch(
    (DateTime.now().millisecondsSinceEpoch - 10000) ~/ 2000 * 2000,
  );
}

Map<String, dynamic> _jsonMap(Object? value, String name) {
  if (value is! Map) throw CloudSyncPreflightException('$name is invalid');
  return value.map((key, value) {
    if (key is! String) {
      throw CloudSyncPreflightException('$name has a non-string field');
    }
    return MapEntry(key, value);
  });
}
