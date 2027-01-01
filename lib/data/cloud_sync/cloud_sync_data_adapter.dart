import 'portable_sync_record.dart';

class CloudSyncPreflightException implements Exception {
  const CloudSyncPreflightException(this.message);
  final String message;

  @override
  String toString() => 'CloudSyncPreflightException: $message';
}

/// Rejected because of the Skills on this device, while the backup is fine.
class CloudSyncLocalSkillException extends CloudSyncPreflightException {
  const CloudSyncLocalSkillException(super.message);
}

abstract interface class CloudSyncDataAdapter {
  String get id;

  Stream<PortableSyncRecord> exportRecords();

  /// Validates every record without changing business data. A write only passes
  /// the records it changes; whatever they refer to may already exist locally.
  Future<void> preflight(List<PortableSyncRecord> records);

  /// Called only after every adapter in the registry passed preflight.
  Future<void> apply(List<PortableSyncRecord> records);
}

/// Implemented by adapters whose records have to match each other. Preflight
/// cannot check that, because it may only see some of them.
abstract interface class CloudSyncSnapshotValidatingAdapter
    implements CloudSyncDataAdapter {
  /// Validates all records of this adapter in one snapshot.
  Future<void> validateSnapshot(List<PortableSyncRecord> records);
}

/// Implemented by adapters that would refuse records because of other local
/// data. That may have changed since the interrupted write, and a rollback
/// that cannot finish blocks every later operation.
abstract interface class CloudSyncRollbackAdapter
    implements CloudSyncDataAdapter {
  /// Puts back what [records] replaced, as far as local data still allows.
  Future<void> rollback(List<PortableSyncRecord> records);
}

/// JSON values that describe what a write changes apart from its records, by
/// the ID of the record that does it.
typedef CloudSyncUndoNotes = Map<String, Map<String, Object?>>;

/// Implemented by adapters whose writes change more here than their records
/// hold. A recovery point has no place for the rest, because it can become the
/// base of a later merge.
abstract interface class CloudSyncUndoNotesAdapter
    implements CloudSyncDataAdapter {
  /// Called with the same list as [preflight] and [apply], between them.
  Future<CloudSyncUndoNotes> takeUndoNotes(List<PortableSyncRecord> records);

  /// Puts back what [records] replaced and what their [notes] describe, except
  /// for anything that was changed again since. Such records are not passed,
  /// but their notes are. [notes] are null if they were lost or never taken.
  Future<void> undo(
    List<PortableSyncRecord> records,
    CloudSyncUndoNotes? notes,
  );
}

/// Implemented by adapters that set replaced content aside for an undo, which
/// costs nothing, instead of copying it into their notes.
abstract interface class CloudSyncKeptContentAdapter
    implements CloudSyncUndoNotesAdapter {
  /// Deletes what was kept, now that nothing will be undone anymore. [notes] are
  /// those of the write, or empty if they were lost. Returns false if something
  /// is left for the next time, which must not fail the operation.
  Future<bool> discardKept(CloudSyncUndoNotes notes);
}

/// Implemented by adapters whose portable IDs also occur in metadata or
/// resource paths. A conflict copy must be a complete, independently
/// applicable business record.
abstract interface class CloudSyncConflictCopyAdapter {
  PortableSyncRecord copyForConflict(
    PortableSyncRecord source, {
    required String newPortableId,
  });
}

/// Implemented by adapters that keep the binary content they have when a
/// record arrives without any. Unchanged content is then not written again,
/// which would replace an original with its compressed backup.
abstract interface class CloudSyncOptionalResourceAdapter {}

/// Implemented by adapters that go on without a local file nobody can read
/// ([PortableSyncRecord.resourceIsDamaged]).
abstract interface class CloudSyncDamagedResourceAdapter {
  /// [record] with the file that [backup] has of it, and with everything that
  /// only makes sense together with that file.
  PortableSyncRecord withResourceOf(
    PortableSyncRecord record,
    PortableSyncRecord backup,
  );
}

/// Implemented by adapters whose records are added but never edited. Apart from
/// the others, they do not travel again with every edit.
abstract interface class CloudSyncAppendOnlyAdapter {}

/// Implemented by adapters that take long to export, so that data nobody
/// touched is not exported a second time.
abstract interface class CloudSyncChangeStampAdapter
    implements CloudSyncDataAdapter {
  /// Differs whenever [exportRecords] would yield something else.
  Future<String> changeStamp();
}

abstract class ValidatingCloudSyncDataAdapter implements CloudSyncDataAdapter {
  const ValidatingCloudSyncDataAdapter();

  Set<String> get allowedKinds;

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {
    final seen = <String>{};
    for (final record in records) {
      if (record.adapterId != id || !allowedKinds.contains(record.kind)) {
        throw CloudSyncPreflightException('Record is not allowed by $id');
      }
      if (!seen.add(record.id)) {
        throw CloudSyncPreflightException('Duplicate record ${record.id}');
      }
      _rejectSecrets(record.data);
      validateRecord(record);
    }
  }

  void validateRecord(PortableSyncRecord record) {}

  /// Returns only the stable fields required to apply this record's deletion.
  /// Tombstones live in manifests, so copying arbitrary live payload data here
  /// would make rollback metadata grow without a useful bound.
  Map<String, Object?> tombstoneData(PortableSyncRecord record) => const {};

  static void rejectSecrets(Map<String, Object?> data) => _rejectSecrets(data);

  static void _rejectSecrets(Object? value, [String path = 'data']) {
    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key.toString();
        if (_looksSecret(key)) {
          throw CloudSyncPreflightException('Secret-like field at $path.$key');
        }
        _rejectSecrets(entry.value, '$path.$key');
      }
    } else if (value is Iterable) {
      var index = 0;
      for (final item in value) {
        _rejectSecrets(item, '$path[${index++}]');
      }
    }
  }

  static final RegExp _secretKey = RegExp(
    r'(token|password|passwd|api.?key|access.?key|secret|credential|authorization|cookie)',
    caseSensitive: false,
  );

  // Records repeat the same few names, but maps can also have user text as keys.
  static const _maxKnownKeys = 4096;
  static final Map<String, bool> _knownKeys = {};

  static bool _looksSecret(String key) {
    if (_knownKeys.length >= _maxKnownKeys) _knownKeys.clear();
    return _knownKeys[key] ??= _secretKey.hasMatch(key);
  }
}
