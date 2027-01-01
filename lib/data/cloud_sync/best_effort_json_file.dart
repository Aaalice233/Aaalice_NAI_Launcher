import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/models.dart';
import '../../core/cloud_sync/telemetry_log.dart';

/// A small file that only saves work. A damaged or lost one is as good as none,
/// so nothing here may fail a sync.
class BestEffortJsonFile {
  const BestEffortJsonFile(this._file, this._description);

  final File _file;
  final String _description;

  Future<T?> read<T>(T Function(Object? content) decode) =>
      _tolerate('read', () async {
        if (!await _file.exists()) return null;
        final json = strictJsonMap(
          jsonDecode(await _file.readAsString()),
          const {'sha256', 'content'},
        );
        if (json['sha256'] != _checksum(json['content'])) {
          throw const CloudFormatException('checksum mismatch');
        }
        return decode(json['content']);
      });

  Future<void> write(Object content) => _tolerate('write', () async {
    await _file.parent.create(recursive: true);
    final temporary = File('${_file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({'sha256': _checksum(content), 'content': content}),
      flush: true,
    );
    await temporary.rename(_file.path);
  });

  static String _checksum(Object? content) =>
      '${sha256.convert(utf8.encode(jsonEncode(content)))}';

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
