import 'dart:convert';
import 'dart:io';

import '../../core/cloud_sync/telemetry_log.dart';

/// Remembers which remote objects were verified, one per line. A damaged or
/// lost line only costs another check, so nothing here may fail a sync.
class VerifiedObjectCache {
  const VerifiedObjectCache(this._root);

  static const _maxBytes = 64 * 1024 * 1024;
  static const _maxLegacyBytes = 16 * 1024 * 1024;
  static const _maxProofLength = 1024;
  static const _objectIdLength = 64;

  final Directory _root;

  File get _file => File('${_root.path}/verified-remote-objects.txt');

  /// Written by releases that replaced the whole cache after every upload.
  File get _legacyFile => File('${_root.path}/verified-remote-objects.json');

  Future<Map<String, String>> read() async {
    final proofs = <String, String>{};
    await _tolerate('read', () async {
      if (await _legacyFile.exists()) proofs.addAll(await _readLegacy());
    });
    await _tolerate('read', () async {
      if (!await _file.exists() || await _file.length() > _maxBytes) return;
      final lines = _file
          .openRead()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (line.length <= _objectIdLength + 1) continue;
        final objectId = line.substring(0, _objectIdLength);
        final proof = line.substring(_objectIdLength + 1);
        if (line[_objectIdLength] == ' ' && _isStorable(objectId, proof)) {
          proofs[objectId] = proof;
        }
      }
    });
    return proofs;
  }

  Future<void> append(Map<String, String> proofs) =>
      _tolerate('append', () async {
        await _root.create(recursive: true);
        final isFull = await _file.exists() && await _file.length() > _maxBytes;
        await _file.writeAsString(
          _encode(proofs),
          mode: isFull ? FileMode.writeOnly : FileMode.writeOnlyAppend,
          flush: true,
        );
      });

  Future<void> replace(Map<String, String> proofs) =>
      _tolerate('replace', () async {
        await _root.create(recursive: true);
        final temporary = File('${_file.path}.tmp');
        await temporary.writeAsString(_encode(proofs), flush: true);
        await temporary.rename(_file.path);
        if (await _legacyFile.exists()) await _legacyFile.delete();
      });

  /// Every line starts with its line break, so the next append also ends a
  /// line that an interrupted write left unfinished.
  static String _encode(Map<String, String> proofs) => [
    for (final MapEntry(key: objectId, value: proof) in proofs.entries)
      if (_isStorable(objectId, proof)) '\n$objectId $proof',
  ].join();

  static bool _isStorable(String objectId, String proof) =>
      RegExp(r'^[0-9a-f]{64}$').hasMatch(objectId) &&
      proof.isNotEmpty &&
      proof.length <= _maxProofLength &&
      !proof.contains(RegExp(r'[\r\n]'));

  Future<Map<String, String>> _readLegacy() async {
    if (await _legacyFile.length() > _maxLegacyBytes) {
      throw const FormatException('verification cache is too large');
    }
    final value = jsonDecode(await _legacyFile.readAsString());
    if (value case {
      'version': 1,
      'objects': final Map<String, Object?> objects,
    } when value.length == 2) {
      return {
        for (final MapEntry(key: objectId, value: proof) in objects.entries)
          if (proof is String && _isStorable(objectId, proof)) objectId: proof,
      };
    }
    throw const FormatException('invalid verification cache');
  }

  static Future<void> _tolerate(
    String action,
    Future<void> Function() access,
  ) async {
    try {
      await access();
    } on Exception catch (error) {
      logCloudSyncMetrics(
        'Unable to $action the cloud object verification cache: '
        'type=${error.runtimeType}',
      );
    }
  }
}
