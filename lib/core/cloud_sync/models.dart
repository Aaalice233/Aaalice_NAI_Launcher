import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

const cloudSyncSchemaVersion = 3;

/// Schema of a manifest split into pages.
const cloudSyncPagedSchemaVersion = 4;

/// Hard limit for each object sent to or received from a backend.
const maxCloudObjectBytes = 4 * 1024 * 1024;

/// Largest manifest document or manifest page to publish.
const maxCloudManifestBytes = 1024 * 1024;

/// Published releases can write inline manifests slightly above
/// [maxCloudManifestBytes], so readers accept them.
const maxCloudManifestReadBytes = maxCloudManifestBytes + 64;

class CloudFormatException implements Exception {
  const CloudFormatException(this.message);
  final String message;
  @override
  String toString() => 'CloudFormatException: $message';
}

/// A document that is no JSON at all, as an interrupted upload leaves it on
/// servers that write in place. One from a newer release is never damaged.
class CloudDamagedDocumentException extends CloudFormatException {
  const CloudDamagedDocumentException(super.message);
}

/// Local sync state that is gone or no longer matches its checksum, as a power
/// cut or a failing disk leaves it. A file that merely cannot be opened right
/// now is not damaged.
class CloudDamagedLocalStateException extends CloudFormatException {
  const CloudDamagedLocalStateException(super.message);
}

class SnapshotRecordRef {
  SnapshotRecordRef({
    required this.recordId,
    required this.kind,
    required this.binary,
    required this.deleted,
    this.objectId,
    this.size,
    this.tombstoneIdentity,
  }) {
    _requireRecordIdentity(recordId);
    _requireIdentity(kind, 'kind');
    if (deleted) {
      if (objectId != null || size != null) {
        throw const CloudFormatException(
          'tombstone must not reference an object',
        );
      }
      if (tombstoneIdentity != null &&
          (tombstoneIdentity!.isEmpty ||
              tombstoneIdentity!.length > 64 * 1024)) {
        throw const CloudFormatException('tombstone identity is invalid');
      }
    } else {
      if (tombstoneIdentity != null) {
        throw const CloudFormatException(
          'live record must not contain tombstone identity',
        );
      }
      if (objectId == null || size == null) {
        throw const CloudFormatException(
          'live record must reference an object',
        );
      }
      _requireSha(objectId!);
      if (size! < 0 || size! > maxCloudObjectBytes) {
        throw const CloudFormatException(
          'object size is outside allowed range',
        );
      }
    }
  }

  final String recordId;
  final String kind;
  final bool binary;
  final bool deleted;
  final String? objectId;
  final int? size;
  final String? tombstoneIdentity;

  factory SnapshotRecordRef.fromJson(Object? value) {
    final json = _strictMap(value, {
      'recordId',
      'kind',
      'binary',
      'deleted',
      'objectId',
      'size',
      'tombstoneIdentity',
    });
    final binary = json['binary'];
    final deleted = json['deleted'];
    final objectId = json['objectId'];
    final size = json['size'];
    final tombstoneIdentity = json['tombstoneIdentity'];
    if (binary is! bool ||
        deleted is! bool ||
        (objectId != null && objectId is! String) ||
        (size != null && size is! int) ||
        (tombstoneIdentity != null && tombstoneIdentity is! String)) {
      throw const CloudFormatException('invalid record reference schema');
    }
    return SnapshotRecordRef(
      recordId: _string(json, 'recordId'),
      kind: _string(json, 'kind'),
      binary: binary,
      deleted: deleted,
      objectId: objectId as String?,
      size: size as int?,
      tombstoneIdentity: tombstoneIdentity as String?,
    );
  }

  Map<String, Object?> toJson() => {
    'recordId': recordId,
    'kind': kind,
    'binary': binary,
    'deleted': deleted,
    'objectId': objectId,
    'size': size,
    'tombstoneIdentity': tombstoneIdentity,
  };

  void verifyObject(List<int> bytes) {
    if (deleted || objectId == null || size == null) {
      throw const CloudFormatException('tombstone has no object');
    }
    _verifyContent(objectId!, size!, bytes);
  }
}

/// Returns the bytes of every listed page, in the same order.
typedef SnapshotManifestPageLoader =
    Future<List<List<int>>> Function(List<SnapshotManifestPageRef> pages);

/// Document stored under a snapshot id: a complete manifest, or the index of
/// the pages holding one that does not fit in a single document.
sealed class SnapshotManifestDocument {
  factory SnapshotManifestDocument.decode(List<int> bytes) {
    if (bytes.length > maxCloudManifestReadBytes) {
      throw const CloudFormatException('manifest is too large');
    }
    return _decodeJson(
      bytes,
      'manifest',
      (value) => value is Map && value['version'] == cloudSyncPagedSchemaVersion
          ? PagedSnapshotManifest.fromJson(value)
          : SnapshotManifest.fromJson(value),
    );
  }

  int get version;
  String get snapshotId;
  DateTime get createdAt;

  /// Number of records that are not tombstones.
  int get liveRecordCount;

  /// Returns the complete manifest, reading its pages when it has any.
  Future<SnapshotManifest> resolve(SnapshotManifestPageLoader loadPages);
}

class SnapshotManifest implements SnapshotManifestDocument {
  SnapshotManifest({
    required this.snapshotId,
    required this.createdAt,
    required List<SnapshotRecordRef> records,
    Map<String, List<String>> packs = const {},
    this.pageStarts = const {},
    this.version = cloudSyncSchemaVersion,
  }) : records = UnmodifiableListView(List.of(records)),
       packs = Map.unmodifiable(
         packs.map(
           (id, entries) => MapEntry(id, List<String>.unmodifiable(entries)),
         ),
       ) {
    if (version != 2 && version != cloudSyncSchemaVersion) {
      throw const CloudFormatException('unsupported manifest version');
    }
    _requireIdentity(snapshotId, 'snapshotId');
    if (records.map((record) => record.recordId).toSet().length !=
        records.length) {
      throw const CloudFormatException('duplicate record id');
    }
    for (var index = 1; index < records.length; index++) {
      if (records[index - 1].recordId.compareTo(records[index].recordId) >= 0) {
        throw const CloudFormatException('manifest records are not canonical');
      }
    }
    if (version == 2 && packs.isNotEmpty) {
      throw const CloudFormatException('legacy manifest cannot contain packs');
    }
    final sizes = <String, int>{};
    for (final record in records) {
      if (record.deleted) continue;
      final previous = sizes[record.objectId];
      if (previous != null && previous != record.size) {
        throw const CloudFormatException('shared object has conflicting sizes');
      }
      sizes[record.objectId!] = record.size!;
    }
    final packed = <String>{};
    for (final pack in packs.entries) {
      _requireSha(pack.key);
      if (pack.value.length < 2 || sizes.containsKey(pack.key)) {
        throw const CloudFormatException('invalid packed object identity');
      }
      var length = 0;
      for (final id in pack.value) {
        if (!sizes.containsKey(id) || !packed.add(id)) {
          throw const CloudFormatException(
            'unknown or duplicate packed object',
          );
        }
        length += sizes[id]!;
      }
      if (length > maxCloudObjectBytes) {
        throw const CloudFormatException('packed object is too large');
      }
    }
  }

  @override
  final int version;
  @override
  final String snapshotId;
  @override
  final DateTime createdAt;
  final List<SnapshotRecordRef> records;
  final Map<String, List<String>> packs;

  /// The first record or pack of every page this manifest was read from.
  final Set<String> pageStarts;

  @override
  late final int liveRecordCount = records
      .where((record) => !record.deleted)
      .length;

  @override
  Future<SnapshotManifest> resolve(
    SnapshotManifestPageLoader loadPages,
  ) async => this;

  factory SnapshotManifest.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const CloudFormatException('expected JSON object');
    }
    final json = _strictMap(value, {
      'version',
      'snapshotId',
      'createdAt',
      'records',
      if (value['version'] == cloudSyncSchemaVersion) 'packs',
    });
    return SnapshotManifest(
      version: _integer(json, 'version'),
      snapshotId: _string(json, 'snapshotId'),
      createdAt: _date(json, 'createdAt'),
      records: _decodeRecords(json['records']),
      packs: value['version'] == 2 ? const {} : _decodePacks(json['packs']),
    );
  }

  Map<String, Object> toJson() => {
    'version': version,
    'snapshotId': snapshotId,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'records': records.map((record) => record.toJson()).toList(),
    if (version != 2) 'packs': packs,
  };

  List<int> encode() => utf8.encode(jsonEncode(toJson()));
}

/// Index of the content-addressed pages that together hold one manifest.
class PagedSnapshotManifest implements SnapshotManifestDocument {
  PagedSnapshotManifest({
    required this.snapshotId,
    required this.createdAt,
    required this.liveRecordCount,
    required List<SnapshotManifestPageRef> pages,
  }) : pages = List.unmodifiable(pages) {
    _requireIdentity(snapshotId, 'snapshotId');
    if (liveRecordCount < 0) {
      throw const CloudFormatException('live record count is invalid');
    }
    if (pages.isEmpty ||
        pages.map((page) => page.objectId).toSet().length != pages.length) {
      throw const CloudFormatException('missing or duplicate manifest page');
    }
  }

  factory PagedSnapshotManifest.fromJson(Object? value) {
    final json = _strictMap(value, {
      'version',
      'snapshotId',
      'createdAt',
      'liveRecordCount',
      'pages',
    });
    if (_integer(json, 'version') != cloudSyncPagedSchemaVersion) {
      throw const CloudFormatException('unsupported manifest version');
    }
    final pages = json['pages'];
    if (pages is! List) {
      throw const CloudFormatException('pages must be an array');
    }
    return PagedSnapshotManifest(
      snapshotId: _string(json, 'snapshotId'),
      createdAt: _date(json, 'createdAt'),
      liveRecordCount: _integer(json, 'liveRecordCount'),
      pages: pages.map(SnapshotManifestPageRef.fromJson).toList(),
    );
  }

  @override
  final String snapshotId;
  @override
  final DateTime createdAt;
  @override
  final int liveRecordCount;
  final List<SnapshotManifestPageRef> pages;

  @override
  int get version => cloudSyncPagedSchemaVersion;

  @override
  Future<SnapshotManifest> resolve(SnapshotManifestPageLoader loadPages) async {
    final documents = await loadPages(pages);
    final records = <SnapshotRecordRef>[];
    final packs = <String, List<String>>{};
    final pageStarts = <String>{};
    for (final (index, ref) in pages.indexed) {
      final page = ref.open(documents[index]);
      if (page.start case final start?) pageStarts.add(start);
      records.addAll(page.records);
      for (final pack in page.packs.entries) {
        if (packs.containsKey(pack.key)) {
          throw const CloudFormatException('duplicate pack across pages');
        }
        packs[pack.key] = pack.value;
      }
    }
    // Writers may group records freely; only the complete manifest is ordered.
    records.sort((left, right) => left.recordId.compareTo(right.recordId));
    final manifest = SnapshotManifest(
      snapshotId: snapshotId,
      createdAt: createdAt,
      records: records,
      packs: packs,
      pageStarts: pageStarts,
    );
    if (manifest.liveRecordCount != liveRecordCount) {
      throw const CloudFormatException('manifest pages do not match the index');
    }
    return manifest;
  }

  Map<String, Object> toJson() => {
    'version': version,
    'snapshotId': snapshotId,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'liveRecordCount': liveRecordCount,
    'pages': pages.map((page) => page.toJson()).toList(),
  };

  List<int> encode() => utf8.encode(jsonEncode(toJson()));
}

class SnapshotManifestPageRef {
  SnapshotManifestPageRef({required this.objectId, required this.size}) {
    _requireSha(objectId);
    if (size <= 0 || size > maxCloudManifestBytes) {
      throw const CloudFormatException(
        'manifest page size is outside allowed range',
      );
    }
  }

  factory SnapshotManifestPageRef.fromJson(Object? value) {
    final json = _strictMap(value, {'objectId', 'size'});
    return SnapshotManifestPageRef(
      objectId: _string(json, 'objectId'),
      size: _integer(json, 'size'),
    );
  }

  final String objectId;
  final int size;

  Map<String, Object> toJson() => {'objectId': objectId, 'size': size};

  SnapshotManifestPage open(List<int> bytes) {
    _verifyContent(objectId, size, bytes);
    return SnapshotManifestPage.decode(bytes);
  }
}

/// Part of a paged manifest, stored like any other immutable object.
class SnapshotManifestPage {
  const SnapshotManifestPage.records(this.records) : packs = const {};
  const SnapshotManifestPage.packs(this.packs) : records = const [];

  factory SnapshotManifestPage.decode(List<int> bytes) =>
      _decodeJson(bytes, 'manifest page', SnapshotManifestPage.fromJson);

  factory SnapshotManifestPage.fromJson(Object? value) {
    // The payload field carries the same name as the page kind.
    final kind = value is Map ? value['kind'] : null;
    if (kind != 'records' && kind != 'packs') {
      throw const CloudFormatException('unsupported manifest page kind');
    }
    final json = _strictMap(value, {'version', 'kind', kind as String});
    if (_integer(json, 'version') != cloudSyncPagedSchemaVersion) {
      throw const CloudFormatException('unsupported manifest page version');
    }
    return kind == 'records'
        ? SnapshotManifestPage.records(_decodeRecords(json[kind]))
        : SnapshotManifestPage.packs(_decodePacks(json[kind]));
  }

  final List<SnapshotRecordRef> records;
  final Map<String, List<String>> packs;

  /// Id of the first record or pack, or null on an empty page.
  String? get start => records.firstOrNull?.recordId ?? packs.keys.firstOrNull;

  Map<String, Object> toJson() => {
    'version': cloudSyncPagedSchemaVersion,
    if (packs.isEmpty) ...{
      'kind': 'records',
      'records': records.map((record) => record.toJson()).toList(),
    } else ...{
      'kind': 'packs',
      'packs': packs,
    },
  };

  Uint8List encode() => utf8.encode(jsonEncode(toJson()));
}

class SnapshotHead {
  SnapshotHead({
    required this.snapshotId,
    required this.manifestSha256,
    required this.updatedAt,
    this.version = cloudSyncSchemaVersion,
  }) {
    if (version < 2 || version > cloudSyncPagedSchemaVersion) {
      throw const CloudFormatException('unsupported head version');
    }
    _requireIdentity(snapshotId, 'snapshotId');
    _requireSha(manifestSha256);
  }

  final int version;
  final String snapshotId;
  final String manifestSha256;
  final DateTime updatedAt;

  factory SnapshotHead.decode(List<int> bytes) {
    if (bytes.length > 64 * 1024) {
      throw const CloudFormatException('head is too large');
    }
    return _decodeJson(bytes, 'head', SnapshotHead.fromJson);
  }

  /// Null for a damaged document, which the next upload replaces.
  static SnapshotHead? tryDecode(List<int> bytes) {
    try {
      return SnapshotHead.decode(bytes);
    } on CloudDamagedDocumentException {
      return null;
    }
  }

  factory SnapshotHead.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const CloudFormatException('expected JSON object');
    }
    final json = _strictMap(value, {
      'version',
      'snapshotId',
      'manifestSha256',
      'updatedAt',
    });
    return SnapshotHead(
      version: _integer(json, 'version'),
      snapshotId: _string(json, 'snapshotId'),
      manifestSha256: _string(json, 'manifestSha256'),
      updatedAt: _date(json, 'updatedAt'),
    );
  }

  Map<String, Object> toJson() => {
    'version': version,
    'snapshotId': snapshotId,
    'manifestSha256': manifestSha256,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
  };

  List<int> encode() => utf8.encode(jsonEncode(toJson()));

  void verifyManifest(List<int> bytes) {
    if (crypto.sha256.convert(bytes).toString() != manifestSha256) {
      throw const CloudFormatException('manifest SHA-256 mismatch');
    }
  }
}

Map<String, Object?> strictJsonMap(Object? value, Set<String> keys) =>
    _strictMap(value, keys);

T _decodeJson<T>(
  List<int> bytes,
  String document,
  T Function(Object? value) parse,
) {
  final Object? value;
  try {
    value = jsonDecode(utf8.decode(bytes));
  } on FormatException catch (error) {
    throw CloudDamagedDocumentException('invalid $document JSON: $error');
  }
  try {
    return parse(value);
  } on CloudFormatException {
    rethrow;
  } catch (error) {
    throw CloudFormatException('invalid $document JSON: $error');
  }
}

void _verifyContent(String objectId, int size, List<int> bytes) {
  if (bytes.length != size) {
    throw CloudFormatException(
      'object $objectId size mismatch: expected $size, got ${bytes.length}',
    );
  }
  if (crypto.sha256.convert(bytes).toString() != objectId) {
    throw CloudFormatException('object $objectId SHA-256 mismatch');
  }
}

List<SnapshotRecordRef> _decodeRecords(Object? value) {
  if (value is! List) {
    throw const CloudFormatException('records must be an array');
  }
  return value.map(SnapshotRecordRef.fromJson).toList();
}

Map<String, List<String>> _decodePacks(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const CloudFormatException('packs must be an object');
  }
  return value.map((id, entries) {
    if (entries is! List || entries.any((entry) => entry is! String)) {
      throw const CloudFormatException('pack entries must be object ids');
    }
    return MapEntry(id, entries.cast<String>());
  });
}

Map<String, Object?> _strictMap(Object? value, Set<String> keys) {
  if (value is! Map<String, dynamic>) {
    throw const CloudFormatException('expected JSON object');
  }
  if (value.keys.toSet().difference(keys).isNotEmpty ||
      keys.difference(value.keys.toSet()).isNotEmpty) {
    throw const CloudFormatException('JSON fields do not match schema');
  }
  return value;
}

String _string(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String) throw CloudFormatException('$key must be a string');
  return value;
}

int _integer(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! int) throw CloudFormatException('$key must be an integer');
  return value;
}

DateTime _date(Map<String, Object?> json, String key) {
  final value = _string(json, key);
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !value.endsWith('Z')) {
    throw CloudFormatException('$key must be a UTC ISO-8601 timestamp');
  }
  return parsed.toUtc();
}

void _requireIdentity(String value, String field) {
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$').hasMatch(value)) {
    throw CloudFormatException('invalid $field');
  }
}

void _requireRecordIdentity(String value) {
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,65534}$').hasMatch(value)) {
    throw const CloudFormatException('invalid recordId');
  }
}

void _requireSha(String value) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) {
    throw const CloudFormatException('invalid SHA-256');
  }
}
