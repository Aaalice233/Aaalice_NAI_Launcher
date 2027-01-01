import 'dart:io';

import '../../core/cloud_sync/models.dart';
import '../../core/cloud_sync/telemetry_log.dart';
import 'checksummed_json_file.dart';
import 'cloud_sync_data_adapter.dart';
import 'cloud_sync_operation_storage.dart';

/// Keeps what the adapters noted before an operation wrote local data. The
/// notes are neither published nor compared with anything. Without them an
/// undo leaves more behind, so losing them must not stop it.
class CloudSyncUndoStorage {
  const CloudSyncUndoStorage(this._operations);

  final CloudSyncOperationStorage _operations;

  /// Saves [notes]. Calling the returned function puts them in place of what
  /// an earlier attempt of the same operation noted.
  Future<Future<void> Function()> prepare(
    String operationId,
    Map<String, CloudSyncUndoNotes> notes,
  ) => _file(operationId).prepare(notes);

  /// Null if nothing was noted, as by earlier versions, or if it is damaged.
  Future<Map<String, CloudSyncUndoNotes>?> read(String operationId) async {
    try {
      final content = await _file(operationId).read();
      if (content == null) return null;
      return _mapObject(content, (notes) => _mapObject(notes, _object));
    } on CloudFormatException catch (error) {
      logCloudSyncMetrics(
        'Cloud sync lost the undo notes of an operation: $error',
      );
      return null;
    }
  }

  static Map<String, T> _mapObject<T>(
    Object? value,
    T Function(Object? value) convert,
  ) => _object(value).map((key, value) => MapEntry(key, convert(value)));

  static Map<String, Object?> _object(Object? value) =>
      value is Map<String, Object?>
      ? value
      : throw const CloudDamagedLocalStateException('invalid undo notes');

  ChecksummedJsonFile _file(String operationId) => ChecksummedJsonFile(
    File('${_operations.undo(operationId).path}/notes.json'),
  );
}
