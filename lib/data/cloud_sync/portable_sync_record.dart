import 'dart:collection';

/// Business-layer record independent from any cloud transport or snapshot.
class PortableSyncRecord {
  PortableSyncRecord({
    required this.adapterId,
    required this.id,
    required this.kind,
    Map<String, Object?> data = const {},
    this.resource,
    this.damagedResource,
    this.deleted = false,
  }) : data = UnmodifiableMapView(Map.of(data)) {
    if (!_identity.hasMatch(adapterId) || !_identity.hasMatch(id)) {
      throw const FormatException('Invalid portable sync record identity');
    }
    if (!_kind.hasMatch(kind)) {
      throw const FormatException('Invalid portable sync record kind');
    }
    if (deleted && resource != null) {
      throw const FormatException('A tombstone cannot carry a resource');
    }
    if (resourceIsDamaged && (deleted || resource != null)) {
      throw const FormatException('A damaged resource cannot be carried');
    }
  }

  static final RegExp _identity = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._:-]{0,191}$',
  );
  static final RegExp _kind = RegExp(r'^[a-z][a-z0-9._-]{0,63}$');

  final String adapterId;
  final String id;
  final String kind;
  final Map<String, Object?> data;
  final PortableSyncResource? resource;

  /// Tells the local file, and how it is shown, apart from any other when it
  /// cannot be backed up as it is. Never part of a backup, where the record
  /// would read as one without a file.
  final String? damagedResource;
  final bool deleted;

  bool get resourceIsDamaged => damagedResource != null;
}

/// What turning one snapshot into another does to a single record.
class PortableRecordChange {
  const PortableRecordChange({
    required this.recordId,
    required this.before,
    required this.after,
    required this.sameResource,
  });

  /// ID of the metadata record in the snapshots.
  final String recordId;

  /// Null if the record did not exist, or if its old state is unknown.
  final PortableSyncRecord? before;

  /// The record to write, marked as deleted if it has to go.
  final PortableSyncRecord after;

  /// Whether the binary content stays as it is.
  final bool sameResource;
}

typedef PortableResourceReader = Stream<List<int>> Function();

/// Lazy binary payload. [openRead] must create a fresh stream on every call.
class PortableSyncResource {
  PortableSyncResource({
    required this.relativePath,
    required this.length,
    required this.openRead,
    this.mediaType = 'application/octet-stream',
  }) {
    final normalized = relativePath.replaceAll('\\', '/');
    if (length < 0 ||
        normalized != relativePath ||
        normalized.length > 1024 ||
        normalized.contains('\u0000') ||
        normalized.startsWith('/') ||
        normalized
            .split('/')
            .any(
              (part) =>
                  part.isEmpty ||
                  part == '.' ||
                  part == '..' ||
                  part.contains(':'),
            )) {
      throw const FormatException('Unsafe portable resource path');
    }
  }

  final String relativePath;
  final int length;
  final String mediaType;
  final PortableResourceReader openRead;
}
