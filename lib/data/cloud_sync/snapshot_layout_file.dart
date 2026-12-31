import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/models.dart';
import '../../core/cloud_sync/snapshot_layout.dart';
import '../../core/cloud_sync/telemetry_log.dart';

/// Keeps the last known [SnapshotLayout]. An unreadable file only makes the
/// next upload larger, so nothing here may fail a sync.
class SnapshotLayoutFile {
  const SnapshotLayoutFile(this._file);

  final File _file;

  Future<SnapshotLayout?> read() => _tolerate('read', () async {
    if (!await _file.exists()) return null;
    final json = strictJsonMap(jsonDecode(await _file.readAsString()), const {
      'sha256',
      'layout',
    });
    if (json['sha256'] != _checksum(json['layout'])) {
      throw const CloudFormatException('snapshot layout checksum mismatch');
    }
    return SnapshotLayout.fromJson(json['layout']);
  });

  Future<void> write(SnapshotLayout layout) => _tolerate('write', () async {
    final content = layout.toJson();
    await _file.parent.create(recursive: true);
    final temporary = File('${_file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({'sha256': _checksum(content), 'layout': content}),
      flush: true,
    );
    await temporary.rename(_file.path);
  });

  static String _checksum(Object? layout) =>
      '${sha256.convert(utf8.encode(jsonEncode(layout)))}';

  static Future<T?> _tolerate<T>(
    String action,
    Future<T?> Function() access,
  ) async {
    try {
      return await access();
    } catch (error) {
      logCloudSyncMetrics(
        'Unable to $action the snapshot layout: type=${error.runtimeType}',
      );
      return null;
    }
  }
}
