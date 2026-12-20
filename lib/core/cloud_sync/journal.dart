import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

import 'models.dart';

const legacySyncJournalVersion = 3;
const pagedSyncJournalVersion = 4;
const maxJournalBytes = 1024 * 1024;
const _maxLegacyMigrationJournalBytes = 64 * 1024 * 1024;
const _maxJournalPageDepth = 8;
const _maxDiagnosticFieldChars = 64 * 1024;

enum JournalOperation { synchronize, uploadLocal, restore, downloadRemote }

enum JournalPhase {
  prepared,
  uploadingObjects,
  uploadingManifest,
  committingHead,
  applyStarted,
  savingBase,
  rollbackStarted,
  completed,
}

class SyncJournal {
  SyncJournal({
    required this.operationId,
    required this.operation,
    required this.phase,
    required this.updatedAt,
    required this.snapshotId,
    required this.targetFingerprint,
    required this.expectedRevision,
    required this.uploadRequired,
    List<String> completedObjectIds = const [],
    this.manifestSha256,
    String? error,
    String? stackTrace,
    this.version = legacySyncJournalVersion,
  }) : completedObjectIds = List.unmodifiable(completedObjectIds),
       error = _boundDiagnosticText(error),
       stackTrace = _boundDiagnosticText(stackTrace) {
    if (version != legacySyncJournalVersion &&
        version != pagedSyncJournalVersion) {
      throw const CloudFormatException('unsupported journal version');
    }
    _identity(operationId, 'operation id');
    _identity(snapshotId, 'snapshot id');
    _sha(targetFingerprint, 'target fingerprint');
    if (manifestSha256 != null) _sha(manifestSha256!, 'manifest SHA-256');
    if (completedObjectIds.toSet().length != completedObjectIds.length ||
        completedObjectIds.any((id) => !_shaPattern.hasMatch(id)) ||
        !_isCanonicalObjectSet(completedObjectIds)) {
      throw const CloudFormatException('invalid journal object checkpoint');
    }
    if (!uploadRequired &&
        (completedObjectIds.isNotEmpty || manifestSha256 != null)) {
      throw const CloudFormatException('download journal has upload state');
    }
    if ((phase == JournalPhase.committingHead ||
            phase == JournalPhase.applyStarted ||
            phase == JournalPhase.savingBase) &&
        uploadRequired &&
        manifestSha256 == null) {
      throw const CloudFormatException('journal manifest is missing');
    }
  }

  final int version;
  final String operationId;
  final JournalOperation operation;
  final JournalPhase phase;
  final DateTime updatedAt;
  final String snapshotId;
  final String targetFingerprint;
  final String? expectedRevision;
  final bool uploadRequired;
  final List<String> completedObjectIds;
  final String? manifestSha256;
  final String? error;
  final String? stackTrace;

  bool get appliesLocally => operation != JournalOperation.uploadLocal;

  SyncJournal copyWith({
    JournalPhase? phase,
    List<String>? completedObjectIds,
    String? manifestSha256,
    Object? error,
    StackTrace? stackTrace,
    DateTime? now,
    int? version,
  }) => SyncJournal(
    version: version ?? this.version,
    operationId: operationId,
    operation: operation,
    phase: phase ?? this.phase,
    updatedAt: (now ?? DateTime.now()).toUtc(),
    snapshotId: snapshotId,
    targetFingerprint: targetFingerprint,
    expectedRevision: expectedRevision,
    uploadRequired: uploadRequired,
    completedObjectIds: completedObjectIds ?? this.completedObjectIds,
    manifestSha256: manifestSha256 ?? this.manifestSha256,
    error: error?.toString() ?? this.error,
    stackTrace: stackTrace?.toString() ?? this.stackTrace,
  );

  Map<String, Object?> toJson() => {
    'version': legacySyncJournalVersion,
    'operationId': operationId,
    'operation': operation.name,
    'phase': phase.name,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'snapshotId': snapshotId,
    'targetFingerprint': targetFingerprint,
    'expectedRevision': expectedRevision,
    'uploadRequired': uploadRequired,
    'completedObjectIds': completedObjectIds,
    'manifestSha256': manifestSha256,
    'error': error,
    'stackTrace': stackTrace,
  };

  factory SyncJournal.fromJson(Object? value) {
    final json = strictJsonMap(value, const {
      'version',
      'operationId',
      'operation',
      'phase',
      'updatedAt',
      'snapshotId',
      'targetFingerprint',
      'expectedRevision',
      'uploadRequired',
      'completedObjectIds',
      'manifestSha256',
      'error',
      'stackTrace',
    });
    final version = _field<int>(json, 'version');
    if (version != legacySyncJournalVersion) {
      throw const CloudFormatException('unsupported journal version');
    }
    final objects = json['completedObjectIds'];
    if (objects is! List || objects.any((entry) => entry is! String)) {
      throw const CloudFormatException('invalid journal value');
    }
    return _fromCommonFields(
      json,
      version: version,
      completedObjectIds: objects.cast<String>(),
    );
  }

  static SyncJournal _fromCommonFields(
    Map<String, Object?> json, {
    required int version,
    required List<String> completedObjectIds,
  }) {
    final operationName = _field<String>(json, 'operation');
    final phaseName = _field<String>(json, 'phase');
    final operation = JournalOperation.values
        .where((item) => item.name == operationName)
        .firstOrNull;
    final phase = JournalPhase.values
        .where((item) => item.name == phaseName)
        .firstOrNull;
    final dateText = _field<String>(json, 'updatedAt');
    final date = DateTime.tryParse(dateText);
    if (operation == null ||
        phase == null ||
        date == null ||
        !dateText.endsWith('Z')) {
      throw const CloudFormatException('invalid journal value');
    }
    for (final key in const [
      'expectedRevision',
      'manifestSha256',
      'error',
      'stackTrace',
    ]) {
      if (json[key] != null && json[key] is! String) {
        throw CloudFormatException('$key has invalid type');
      }
    }
    return SyncJournal(
      version: version,
      operationId: _field<String>(json, 'operationId'),
      operation: operation,
      phase: phase,
      updatedAt: date.toUtc(),
      snapshotId: _field<String>(json, 'snapshotId'),
      targetFingerprint: _field<String>(json, 'targetFingerprint'),
      expectedRevision: json['expectedRevision'] as String?,
      uploadRequired: _field<bool>(json, 'uploadRequired'),
      completedObjectIds: completedObjectIds,
      manifestSha256: json['manifestSha256'] as String?,
      error: json['error'] as String?,
      stackTrace: json['stackTrace'] as String?,
    );
  }
}

class JournalStore {
  JournalStore(this.file, {this.maxPageBytes = maxJournalBytes}) {
    if (maxPageBytes < 1024 || maxPageBytes > maxJournalBytes) {
      throw ArgumentError.value(
        maxPageBytes,
        'maxPageBytes',
        'Must be between 1024 and $maxJournalBytes bytes',
      );
    }
  }

  final File file;
  final int maxPageBytes;
  final Object _exclusiveZoneKey = Object();
  Future<void> _exclusiveTail = Future<void>.value();

  Directory get _pagesDirectory => Directory('${file.path}.pages');

  Future<T> runExclusive<T>(Future<T> Function() action) {
    if (identical(Zone.current[_exclusiveZoneKey], this)) {
      return action();
    }
    final previous = _exclusiveTail;
    final released = Completer<void>();
    _exclusiveTail = released.future;
    return () async {
      await previous;
      try {
        return await runZoned(action, zoneValues: {_exclusiveZoneKey: this});
      } finally {
        released.complete();
      }
    }();
  }

  Future<void> write(SyncJournal journal) async {
    await file.parent.create(recursive: true);
    final inlineBytes = utf8.encode(jsonEncode(journal.toJson()));
    if (inlineBytes.length <= maxPageBytes) {
      await _atomicWriteBytes(file, inlineBytes);
      await _deletePagesDirectory();
      return;
    }

    final paged = _encodePagedJournal(journal, maxPageBytes: maxPageBytes);
    await _pagesDirectory.create(recursive: true);
    for (final entry in paged.pages.entries) {
      final pageFile = _pageFile(entry.key);
      if (await pageFile.exists()) {
        final existingLength = await pageFile.length();
        if (existingLength == entry.value.length &&
            crypto.sha256.convert(await pageFile.readAsBytes()).toString() ==
                entry.key) {
          continue;
        }
      }
      await _atomicWriteBytes(pageFile, entry.value);
    }
    await _atomicWriteBytes(file, paged.rootBytes);
    await _pruneUnusedPages(paged.pages.keys.toSet());
  }

  Future<SyncJournal?> read() async {
    if (!await file.exists()) return null;
    try {
      final length = await file.length();
      if (length > _maxLegacyMigrationJournalBytes) {
        throw const CloudFormatException('journal is too large');
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > maxJournalBytes) {
        return _decodeLegacyOversizedV3(bytes);
      }
      final raw = jsonDecode(utf8.decode(bytes));
      if (raw is! Map<String, dynamic>) {
        throw const CloudFormatException('invalid journal JSON');
      }
      if (raw['version'] == pagedSyncJournalVersion) {
        return await _readPagedV4(raw);
      }
      return SyncJournal.fromJson(raw);
    } on CloudFormatException {
      rethrow;
    } catch (error) {
      throw CloudFormatException('invalid journal: $error');
    }
  }

  Future<void> delete() async {
    if (await file.exists()) await file.delete();
    final part = File('${file.path}.part');
    if (await part.exists()) await part.delete();
    await _deletePagesDirectory();
  }

  SyncJournal _decodeLegacyOversizedV3(List<int> bytes) {
    final raw = jsonDecode(utf8.decode(bytes));
    if (raw is! Map<String, dynamic> ||
        raw['version'] != legacySyncJournalVersion) {
      throw const CloudFormatException('journal is too large');
    }
    final journal = SyncJournal.fromJson(raw);
    // Only allow oversized legacy v3 journals whose size comes from
    // completedObjectIds; reject bloated metadata/error files.
    final withoutObjects = utf8.encode(
      jsonEncode(journal.copyWith(completedObjectIds: const []).toJson()),
    );
    if (withoutObjects.length > maxJournalBytes) {
      throw const CloudFormatException('journal is too large');
    }
    return journal;
  }

  Future<SyncJournal> _readPagedV4(Map<String, dynamic> raw) async {
    final json = strictJsonMap(raw, const {
      'version',
      'operationId',
      'operation',
      'phase',
      'updatedAt',
      'snapshotId',
      'targetFingerprint',
      'expectedRevision',
      'uploadRequired',
      'completedObjectPages',
      'manifestSha256',
      'error',
      'stackTrace',
    });
    final rawPages = json['completedObjectPages'];
    if (rawPages is! List) {
      throw const CloudFormatException('completedObjectPages must be an array');
    }
    final rootRefs = rawPages.map(_JournalPageRef.fromJson).toList();
    final seenPages = <String>{};
    final objectIds = <String>[];

    Future<void> visit(List<_JournalPageRef> refs, int depth) async {
      if (depth > _maxJournalPageDepth) {
        throw const CloudFormatException('journal page depth exceeded');
      }
      for (final ref in refs) {
        if (!seenPages.add(ref.objectId)) {
          throw const CloudFormatException(
            'duplicate or cyclic journal page reference',
          );
        }
        final pageFile = _pageFile(ref.objectId);
        if (!await pageFile.exists()) {
          throw CloudFormatException(
            'journal page ${ref.objectId} is missing',
          );
        }
        final pageBytes = await pageFile.readAsBytes();
        if (pageBytes.length > maxJournalBytes) {
          throw const CloudFormatException('journal page is too large');
        }
        ref.verifyBytes(pageBytes);
        final pageRaw = jsonDecode(utf8.decode(pageBytes));
        if (pageRaw is! Map<String, dynamic>) {
          throw const CloudFormatException('invalid journal page JSON');
        }
        final kind = pageRaw['kind'];
        if (kind == 'completedObjects') {
          final pageJson = strictJsonMap(pageRaw, const {
            'version',
            'kind',
            'objectIds',
          });
          if (_field<int>(pageJson, 'version') != pagedSyncJournalVersion) {
            throw const CloudFormatException(
              'unsupported journal page version',
            );
          }
          final ids = pageJson['objectIds'];
          if (ids is! List ||
              ids.isEmpty ||
              ids.any((item) => item is! String)) {
            throw const CloudFormatException('invalid journal page objectIds');
          }
          objectIds.addAll(ids.cast<String>());
        } else if (kind == 'index') {
          final pageJson = strictJsonMap(pageRaw, const {
            'version',
            'kind',
            'pages',
          });
          if (_field<int>(pageJson, 'version') != pagedSyncJournalVersion) {
            throw const CloudFormatException(
              'unsupported journal page version',
            );
          }
          final childRaw = pageJson['pages'];
          if (childRaw is! List || childRaw.isEmpty) {
            throw const CloudFormatException('invalid journal index page');
          }
          await visit(
            childRaw.map(_JournalPageRef.fromJson).toList(),
            depth + 1,
          );
        } else {
          throw const CloudFormatException('unsupported journal page kind');
        }
      }
    }

    await visit(rootRefs, 0);
    return SyncJournal._fromCommonFields(
      json,
      version: pagedSyncJournalVersion,
      completedObjectIds: objectIds,
    );
  }

  File _pageFile(String objectId) =>
      File('${_pagesDirectory.path}/$objectId.json');

  Future<void> _atomicWriteBytes(File target, List<int> bytes) async {
    final part = File('${target.path}.part');
    final sink = part.openWrite(mode: FileMode.writeOnly);
    try {
      sink.add(bytes);
      await sink.flush();
    } finally {
      await sink.close();
    }
    await part.rename(target.path);
  }

  Future<void> _pruneUnusedPages(Set<String> keepIds) async {
    if (!await _pagesDirectory.exists()) return;
    final keepNames = {for (final id in keepIds) '$id.json'};
    await for (final entity in _pagesDirectory.list()) {
      if (entity is! File) continue;
      final name = entity.path.replaceAll('\\', '/').split('/').last;
      if (!keepNames.contains(name)) {
        try {
          await entity.delete();
        } on FileSystemException {
          // Best-effort cleanup of superseded pages.
        }
      }
    }
  }

  Future<void> _deletePagesDirectory() async {
    if (await _pagesDirectory.exists()) {
      await _pagesDirectory.delete(recursive: true);
    }
  }
}

final class _JournalPageRef {
  _JournalPageRef({required this.objectId, required this.size}) {
    _sha(objectId, 'journal page objectId');
    if (size <= 0 || size > maxJournalBytes) {
      throw const CloudFormatException('journal page size is invalid');
    }
  }

  final String objectId;
  final int size;

  factory _JournalPageRef.fromJson(Object? value) {
    final json = strictJsonMap(value, const {'objectId', 'size'});
    return _JournalPageRef(
      objectId: _field<String>(json, 'objectId'),
      size: _field<int>(json, 'size'),
    );
  }

  Map<String, Object> toJson() => {'objectId': objectId, 'size': size};

  void verifyBytes(List<int> bytes) {
    if (bytes.length != size ||
        crypto.sha256.convert(bytes).toString() != objectId) {
      throw CloudFormatException(
        'journal page $objectId failed size or SHA-256 validation',
      );
    }
  }
}

final class _EncodedPagedJournal {
  const _EncodedPagedJournal({required this.rootBytes, required this.pages});

  final List<int> rootBytes;
  final Map<String, List<int>> pages;
}

_EncodedPagedJournal _encodePagedJournal(
  SyncJournal journal, {
  required int maxPageBytes,
}) {
  final pages = <String, List<int>>{};
  final leafRefs = <_JournalPageRef>[];

  void flushObjects(List<String> ids) {
    final bytes = utf8.encode(
      jsonEncode({
        'version': pagedSyncJournalVersion,
        'kind': 'completedObjects',
        'objectIds': ids,
      }),
    );
    if (bytes.length > maxPageBytes) {
      throw const CloudFormatException('journal page is too large');
    }
    final sha = crypto.sha256.convert(bytes).toString();
    pages[sha] = bytes;
    leafRefs.add(_JournalPageRef(objectId: sha, size: bytes.length));
  }

  // {"version":4,"kind":"completedObjects","objectIds":[]} -> 54 bytes
  const leafOverhead = 54;
  const shaEntryBytes = 66; // "<64hex>"
  var group = <String>[];
  var groupBytes = leafOverhead;
  for (final id in journal.completedObjectIds) {
    final added = shaEntryBytes + (group.isEmpty ? 0 : 1);
    if (group.isNotEmpty && groupBytes + added > maxPageBytes) {
      flushObjects(group);
      group = [id];
      groupBytes = leafOverhead + shaEntryBytes;
    } else {
      group.add(id);
      groupBytes += added;
    }
  }
  if (group.isNotEmpty) flushObjects(group);

  Map<String, Object?> rootJson(List<_JournalPageRef> refs) => {
    'version': pagedSyncJournalVersion,
    'operationId': journal.operationId,
    'operation': journal.operation.name,
    'phase': journal.phase.name,
    'updatedAt': journal.updatedAt.toUtc().toIso8601String(),
    'snapshotId': journal.snapshotId,
    'targetFingerprint': journal.targetFingerprint,
    'expectedRevision': journal.expectedRevision,
    'uploadRequired': journal.uploadRequired,
    'completedObjectPages': refs.map((ref) => ref.toJson()).toList(),
    'manifestSha256': journal.manifestSha256,
    'error': journal.error,
    'stackTrace': journal.stackTrace,
  };

  var currentRefs = leafRefs;
  var depth = 0;
  while (true) {
    final rootBytes = utf8.encode(jsonEncode(rootJson(currentRefs)));
    if (rootBytes.length <= maxPageBytes) {
      return _EncodedPagedJournal(rootBytes: rootBytes, pages: pages);
    }
    depth++;
    if (depth > _maxJournalPageDepth || currentRefs.length <= 1) {
      throw const CloudFormatException('journal is too large');
    }
    const indexOverhead = 39; // {"version":4,"kind":"index","pages":[]}
    final nextRefs = <_JournalPageRef>[];
    var indexGroup = <_JournalPageRef>[];
    var indexBytes = indexOverhead;
    void flushIndex() {
      final bytes = utf8.encode(
        jsonEncode({
          'version': pagedSyncJournalVersion,
          'kind': 'index',
          'pages': indexGroup.map((ref) => ref.toJson()).toList(),
        }),
      );
      if (bytes.length > maxPageBytes) {
        throw const CloudFormatException('journal index page is too large');
      }
      final sha = crypto.sha256.convert(bytes).toString();
      pages[sha] = bytes;
      nextRefs.add(_JournalPageRef(objectId: sha, size: bytes.length));
    }

    for (final ref in currentRefs) {
      final refBytes = utf8.encode(jsonEncode(ref.toJson())).length;
      final added = refBytes + (indexGroup.isEmpty ? 0 : 1);
      if (indexGroup.isNotEmpty && indexBytes + added > maxPageBytes) {
        flushIndex();
        indexGroup = [ref];
        indexBytes = indexOverhead + refBytes;
      } else {
        indexGroup.add(ref);
        indexBytes += added;
      }
    }
    if (indexGroup.isNotEmpty) flushIndex();
    currentRefs = nextRefs;
  }
}

T _field<T>(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! T) throw CloudFormatException('$key has invalid type');
  return value;
}

String? _boundDiagnosticText(String? value) {
  if (value == null || value.length <= _maxDiagnosticFieldChars) return value;
  return value.substring(0, _maxDiagnosticFieldChars);
}

bool _isCanonicalObjectSet(List<String> values) {
  for (var index = 1; index < values.length; index++) {
    if (values[index - 1].compareTo(values[index]) >= 0) return false;
  }
  return true;
}

final RegExp _shaPattern = RegExp(r'^[0-9a-f]{64}$');

void _identity(String value, String field) {
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$').hasMatch(value)) {
    throw CloudFormatException('invalid $field');
  }
}

void _sha(String value, String field) {
  if (!_shaPattern.hasMatch(value)) {
    throw CloudFormatException('invalid $field');
  }
}
