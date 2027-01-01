import 'dart:io';

import '../../core/cloud_sync/telemetry_log.dart';
import 'checksummed_json_file.dart';

/// A small file that only saves work. A damaged or lost one is as good as none,
/// so nothing here may fail a sync.
class BestEffortJsonFile {
  BestEffortJsonFile(File file, this._description)
    : _file = ChecksummedJsonFile(file);

  final ChecksummedJsonFile _file;
  final String _description;

  Future<T?> read<T>(T Function(Object? content) decode) =>
      _tolerate('read', () async {
        final content = await _file.read();
        return content == null ? null : decode(content);
      });

  Future<void> write(Object content) =>
      _tolerate('write', () => _file.write(content));

  Future<T?> _tolerate<T>(String action, Future<T?> Function() access) async {
    try {
      return await access();
    } catch (error) {
      logCloudSyncMetrics(
        'Unable to $action the $_description: type=${error.runtimeType}',
      );
      return null;
    }
  }
}
