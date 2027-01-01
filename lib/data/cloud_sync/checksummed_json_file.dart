import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/models.dart';

/// A small file of local sync state that is only replaced as a whole.
class ChecksummedJsonFile {
  const ChecksummedJsonFile(this._file);

  final File _file;

  /// Returns null if there is no such file, and throws a
  /// [CloudFormatException] if it is damaged.
  Future<Object?> read() async {
    if (!await _file.exists()) return null;
    final json = strictJsonMap(_decode(await _file.readAsBytes()), const {
      'sha256',
      'content',
    });
    if (json['sha256'] != _checksum(json['content'])) {
      throw const CloudDamagedLocalStateException('checksum mismatch');
    }
    return json['content'];
  }

  Future<void> write(Object content) async {
    final replace = await prepare(content);
    await replace();
  }

  /// Does everything that takes time, so that [content] replaces the file at
  /// once when the returned function is called.
  Future<Future<void> Function()> prepare(Object content) async {
    await _file.parent.create(recursive: true);
    final temporary = File('${_file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({'sha256': _checksum(content), 'content': content}),
      flush: true,
    );
    return () => temporary.rename(_file.path);
  }

  static Object? _decode(List<int> bytes) {
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException catch (error) {
      throw CloudDamagedLocalStateException('invalid JSON: ${error.message}');
    }
  }

  static String _checksum(Object? content) =>
      '${sha256.convert(utf8.encode(jsonEncode(content)))}';
}
