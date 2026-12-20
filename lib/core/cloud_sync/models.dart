import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

export 'manifest_pages.dart';

const cloudSyncSchemaVersion = 3;
const cloudSyncPagedSchemaVersion = 4;

/// Hard limit for each object sent to or received from a backend.
const maxCloudObjectBytes = 4 * 1024 * 1024;

/// Hard limit for each encoded manifest or manifest page.
const maxCloudManifestBytes = 1024 * 1024;

/// Hard limit for each encoded HEAD pointer.
const maxCloudHeadBytes = 64 * 1024;

class CloudFormatException implements Exception {
  const CloudFormatException(this.message);
  final String message;
  @override
  String toString() => 'CloudFormatException: $message';
}

class SnapshotManifestPageRef {
  SnapshotManifestPageRef({required this.objectId, required this.size}) {
    _requireSha(objectId);
    if (size <= 0 || size > maxCloudManifestBytes) {
      throw const CloudFormatException('manifest page size is invalid');
    }
  }

  final String objectId;
  final int size;

  factory SnapshotManifestPageRef.fromJson(Object? value) {
    final json = _strictMap(value, const {'objectId', 'size'});
    return SnapshotManifestPageRef(
      objectId: _string(json, 'objectId'),
      size: _integer(json, 'size'),
    );
  }

  Map<String, Object> toJson() => {'objectId': objectId, 'size': size};

  void verifyBytes(List<int> bytes) {
    if (bytes.length != size) {
      throw CloudFormatException(
        'manifest page $objectId size mismatch: '
        'expected $size, got ${bytes.length}',
      );
    }
    if (crypto.sha256.convert(bytes).toString() != objectId) {
      throw CloudFormatException('manifest page $objectId SHA-256 mismatch');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SnapshotManifestPageRef &&
      objectId == other.objectId &&
      size == other.size;

  @override
  int get hashCode => Object.hash(objectId, size);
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
    if (bytes.length != size) {
      throw CloudFormatException(
        'object $objectId size mismatch: expected $size, got ${bytes.length}',
      );
    }
    if (crypto.sha256.convert(bytes).toString() != objectId) {
      throw CloudFormatException('object $objectId SHA-256 mismatch');
    }
  }
}

class SnapshotManifest {
  SnapshotManifest({
    required this.snapshotId,
    required this.createdAt,
    List<SnapshotRecordRef> records = const [],
    Map<String, List<String>> packs = const {},
    List<SnapshotManifestPageRef> pages = const [],
    int? liveRecordCount,
    this.version = cloudSyncSchemaVersion,
  }) : records = UnmodifiableListView(List.of(records)),
       packs = Map.unmodifiable(
         packs.map(
           (id, entries) => MapEntry(id, List<String>.unmodifiable(entries)),
         ),
       ),
       pages = UnmodifiableListView(List.of(pages)),
       liveRecordCount = version == cloudSyncPagedSchemaVersion
           ? (liveRecordCount ?? -1)
           : records.where((record) => !record.deleted).length {
    if (version != 2 &&
        version != cloudSyncSchemaVersion &&
        version != cloudSyncPagedSchemaVersion) {
      throw const CloudFormatException('unsupported manifest version');
    }
    _requireIdentity(snapshotId, 'snapshotId');
    if (version == cloudSyncPagedSchemaVersion) {
      if (this.records.isNotEmpty || this.packs.isNotEmpty) {
        throw const CloudFormatException(
          'paged manifest cannot contain inline records or packs',
        );
      }
      if (this.liveRecordCount < 0) {
        throw const CloudFormatException(
          'paged manifest requires a non-negative liveRecordCount',
        );
      }
      if (this.liveRecordCount > 0 && this.pages.isEmpty) {
        throw const CloudFormatException(
          'paged manifest with live records must reference pages',
        );
      }
      final seenPages = <String>{};
      for (final page in this.pages) {
        if (!seenPages.add(page.objectId)) {
          throw const CloudFormatException('duplicate manifest page reference');
        }
      }
      return;
    }
    if (this.pages.isNotEmpty) {
      throw const CloudFormatException(
        'inline manifest cannot contain page references',
      );
    }
    if (liveRecordCount != null && liveRecordCount != this.liveRecordCount) {
      throw const CloudFormatException('manifest live record count mismatch');
    }
    if (this.records.map((record) => record.recordId).toSet().length !=
        this.records.length) {
      throw const CloudFormatException('duplicate record id');
    }
    for (var index = 1; index < this.records.length; index++) {
      if (this.records[index - 1].recordId.compareTo(
            this.records[index].recordId,
          ) >=
          0) {
        throw const CloudFormatException('manifest records are not canonical');
      }
    }
    if (version == 2 && this.packs.isNotEmpty) {
      throw const CloudFormatException('legacy manifest cannot contain packs');
    }
    final sizes = <String, int>{};
    for (final record in this.records) {
      if (record.deleted) continue;
      final previous = sizes[record.objectId];
      if (previous != null && previous != record.size) {
        throw const CloudFormatException('shared object has conflicting sizes');
      }
      sizes[record.objectId!] = record.size!;
    }
    final packed = <String>{};
    for (final pack in this.packs.entries) {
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

  final int version;
  final String snapshotId;
  final DateTime createdAt;
  final List<SnapshotRecordRef> records;
  final Map<String, List<String>> packs;
  final List<SnapshotManifestPageRef> pages;
  final int liveRecordCount;

  bool get isPaged => version == cloudSyncPagedSchemaVersion;

  static const _maxLegacyMigrationManifestBytes = 64 * 1024 * 1024;

  factory SnapshotManifest.decode(List<int> bytes) {
    if (bytes.length > maxCloudManifestBytes) {
      throw const CloudFormatException('manifest is too large');
    }
    try {
      return SnapshotManifest.fromJson(jsonDecode(utf8.decode(bytes)));
    } on CloudFormatException {
      rethrow;
    } catch (error) {
      throw CloudFormatException('invalid manifest JSON: $error');
    }
  }

  /// Decodes an already-staged oversized legacy v2/v3 manifest artifact during
  /// local recovery migration so it can be re-encoded into bounded v4 pages.
  /// Never used for remote manifest downloads or HEAD publication.
  factory SnapshotManifest.decodeLegacyOversized(List<int> bytes) {
    if (bytes.length > _maxLegacyMigrationManifestBytes) {
      throw const CloudFormatException('manifest is too large');
    }
    try {
      final manifest = SnapshotManifest.fromJson(
        jsonDecode(utf8.decode(bytes)),
      );
      if (manifest.isPaged) {
        throw const CloudFormatException('paged manifest exceeds size limit');
      }
      return manifest;
    } on CloudFormatException {
      rethrow;
    } catch (error) {
      throw CloudFormatException('invalid manifest JSON: $error');
    }
  }

  factory SnapshotManifest.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const CloudFormatException('expected JSON object');
    }
    final rawVersion = value['version'];
    if (rawVersion == cloudSyncPagedSchemaVersion) {
      final json = _strictMap(value, const {
        'version',
        'snapshotId',
        'createdAt',
        'liveRecordCount',
        'pages',
      });
      final rawPages = json['pages'];
      if (rawPages is! List) {
        throw const CloudFormatException('pages must be an array');
      }
      return SnapshotManifest(
        version: _integer(json, 'version'),
        snapshotId: _string(json, 'snapshotId'),
        createdAt: _date(json, 'createdAt'),
        liveRecordCount: _integer(json, 'liveRecordCount'),
        pages: rawPages.map(SnapshotManifestPageRef.fromJson).toList(),
      );
    }
    final json = _strictMap(value, {
      'version',
      'snapshotId',
      'createdAt',
      'records',
      if (rawVersion == cloudSyncSchemaVersion) 'packs',
    });
    final rawRecords = json['records'];
    if (rawRecords is! List) {
      throw const CloudFormatException('records must be an array');
    }
    return SnapshotManifest(
      version: _integer(json, 'version'),
      snapshotId: _string(json, 'snapshotId'),
      createdAt: _date(json, 'createdAt'),
      records: rawRecords.map(SnapshotRecordRef.fromJson).toList(),
      packs: rawVersion == 2 ? const {} : _decodePacks(json['packs']),
    );
  }

  Map<String, Object> toJson() {
    if (isPaged) {
      return {
        'version': version,
        'snapshotId': snapshotId,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'liveRecordCount': liveRecordCount,
        'pages': pages.map((page) => page.toJson()).toList(),
      };
    }
    return {
      'version': version,
      'snapshotId': snapshotId,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'records': records.map((record) => record.toJson()).toList(),
      if (version != 2) 'packs': packs,
    };
  }

  List<int> encode() {
    final bytes = utf8.encode(jsonEncode(toJson()));
    if (bytes.length > maxCloudManifestBytes) {
      throw const CloudFormatException('manifest is too large');
    }
    return bytes;
  }
}

class SnapshotHead {
  SnapshotHead({
    required this.snapshotId,
    required this.manifestSha256,
    required this.updatedAt,
    this.version = cloudSyncSchemaVersion,
  }) {
    if (version != 2 &&
        version != cloudSyncSchemaVersion &&
        version != cloudSyncPagedSchemaVersion) {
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
    if (bytes.length > maxCloudHeadBytes) {
      throw const CloudFormatException('head is too large');
    }
    try {
      return SnapshotHead.fromJson(jsonDecode(utf8.decode(bytes)));
    } on CloudFormatException {
      rethrow;
    } catch (error) {
      throw CloudFormatException('invalid head JSON: $error');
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

  List<int> encode() {
    final bytes = utf8.encode(jsonEncode(toJson()));
    if (bytes.length > maxCloudHeadBytes) {
      throw const CloudFormatException('head is too large');
    }
    return bytes;
  }

  void verifyManifest(List<int> bytes) {
    if (crypto.sha256.convert(bytes).toString() != manifestSha256) {
      throw const CloudFormatException('manifest SHA-256 mismatch');
    }
  }
}

Map<String, Object?> strictJsonMap(Object? value, Set<String> keys) =>
    _strictMap(value, keys);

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
