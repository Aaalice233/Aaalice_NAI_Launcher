import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;

import '../storage/local_storage_service.dart';
import '../utils/json_value_copy.dart';
import 'derivative_kind.dart';

class DerivativeLink {
  const DerivativeLink({
    required this.outputPath,
    required this.sourcePath,
    required this.createdAt,
  });

  final String outputPath;
  final String sourcePath;
  final DateTime createdAt;
}

/// App-private association between a derivative and its original.
///
/// Paths never enter image metadata and these keys are deliberately not part
/// of cloud-sync allowlists.
class DerivativeRegistry {
  DerivativeRegistry(this._storage, this._kind);

  static const _maxEntries = 500;

  // Gallery cards and the detail top bar query on every build.
  static final Map<String, ({String encoded, Map<String, Object?> entries})>
  _decodedByKey = {};
  static int _decodeCount = 0;

  @visibleForTesting
  static int get debugDecodeCount => _decodeCount;

  final LocalStorageService _storage;
  final DerivativeKind _kind;

  DerivativeLink? find(String outputPath) {
    final entries = _entries();
    final outputKey = _pathKey(outputPath);
    final value = entries[outputKey] ?? entries[outputPath];
    if (value is! Map) return null;
    final source = value['source'];
    final createdAt = value['createdAt'];
    if (source is! String || source.isEmpty || createdAt is! String) {
      return null;
    }
    final parsed = DateTime.tryParse(createdAt);
    if (parsed == null) return null;
    return DerivativeLink(
      outputPath: outputKey,
      sourcePath: source,
      createdAt: parsed,
    );
  }

  bool isDerivative(String path) =>
      find(path) != null || _kind.matchesFileName(path);

  Future<void> register({
    required String outputPath,
    required String sourcePath,
  }) async {
    final outputKey = _pathKey(outputPath);
    final sourceValue = _normalizedPath(sourcePath);
    if (outputKey.isEmpty ||
        sourceValue.isEmpty ||
        outputKey == _pathKey(sourceValue)) {
      return;
    }
    final entries = _read();
    entries.remove(outputPath);
    entries[outputKey] = {
      'source': sourceValue,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
    await _write(entries);
  }

  Future<void> relocatePath({
    required String oldPath,
    required String newPath,
  }) async {
    final oldKey = _pathKey(oldPath);
    final newKey = _pathKey(newPath);
    if (oldKey.isEmpty || newKey.isEmpty || oldKey == newKey) return;
    final entries = _read();
    var changed = false;
    final outputValue = entries.remove(oldKey) ?? entries.remove(oldPath);
    if (outputValue != null) {
      entries[newKey] = outputValue;
      changed = true;
    }
    final normalizedNewPath = _normalizedPath(newPath);
    for (final entry in entries.entries.toList()) {
      final value = entry.value;
      if (value is! Map ||
          _pathKey(value['source']?.toString() ?? '') != oldKey) {
        continue;
      }
      entries[entry.key] = {
        ...Map<String, Object?>.from(value),
        'source': normalizedNewPath,
      };
      changed = true;
    }
    if (changed) await _write(entries);
  }

  Future<void> remove(String outputPath) async {
    final entries = _read()
      ..remove(outputPath)
      ..remove(_pathKey(outputPath));
    await _write(entries);
  }

  Future<void> _write(Map<String, Object?> entries) {
    final sorted = entries.entries.toList()
      ..sort((a, b) {
        final aValue = a.value;
        final bValue = b.value;
        final aTime = aValue is Map
            ? aValue['createdAt']?.toString() ?? ''
            : '';
        final bTime = bValue is Map
            ? bValue['createdAt']?.toString() ?? ''
            : '';
        return bTime.compareTo(aTime);
      });
    final bounded = <String, Object?>{};
    for (final entry in sorted) {
      final value = entry.value;
      final source = value is Map ? value['source'] : null;
      if (source is! String || source.isEmpty) continue;
      bounded[entry.key] = value;
      if (bounded.length == _maxEntries) break;
    }
    return _storage.setSetting(_kind.storageKey, jsonEncode(bounded));
  }

  Map<String, Object?> _read() => Map<String, Object?>.of(_entries());

  Map<String, Object?> _entries() {
    final encoded = _storage.getSetting<Object?>(_kind.storageKey);
    if (encoded is! String || encoded.isEmpty) return const {};
    final cached = _decodedByKey[_kind.storageKey];
    if (cached != null && cached.encoded == encoded) return cached.entries;
    final entries = _decode(encoded);
    _decodedByKey[_kind.storageKey] = (encoded: encoded, entries: entries);
    return entries;
  }

  static Map<String, Object?> _decode(String encoded) {
    _decodeCount++;
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, Object?>) return const {};
      // Shared by every lookup until the stored text changes.
      return deepFrozenJsonMap(decoded);
    } on FormatException {
      return const {};
    }
  }

  String _pathKey(String path) {
    final normalized = _normalizedPath(path);
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  String _normalizedPath(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty || trimmed.contains('://')) return trimmed;
    return p.normalize(p.absolute(trimmed));
  }
}

/// Combined view over every [DerivativeKind]: one copy can carry a redaction
/// and a watermark at the same time.
class DerivativeLinks {
  DerivativeLinks(LocalStorageService storage)
    : _registries = {
        for (final kind in DerivativeKind.values)
          kind: DerivativeRegistry(storage, kind),
      };

  final Map<DerivativeKind, DerivativeRegistry> _registries;

  /// Kinds already applied to [path], by registration or by file name.
  Set<DerivativeKind> kindsOf(String path) => {
    for (final MapEntry(key: kind, value: registry) in _registries.entries)
      if (registry.isDerivative(path)) kind,
  };

  bool isDerivative(String path) =>
      _registries.values.any((registry) => registry.isDerivative(path));

  /// The newest registered link; kinds may have been registered separately.
  DerivativeLink? find(String outputPath) {
    DerivativeLink? newest;
    for (final registry in _registries.values) {
      final link = registry.find(outputPath);
      if (link == null) continue;
      if (newest == null || link.createdAt.isAfter(newest.createdAt)) {
        newest = link;
      }
    }
    return newest;
  }

  Future<void> register({
    required String outputPath,
    required String sourcePath,
    required Set<DerivativeKind> kinds,
  }) => Future.wait([
    for (final kind in kinds)
      _registries[kind]!.register(
        outputPath: outputPath,
        sourcePath: sourcePath,
      ),
  ]);

  Future<void> relocatePath({
    required String oldPath,
    required String newPath,
  }) => Future.wait([
    for (final registry in _registries.values)
      registry.relocatePath(oldPath: oldPath, newPath: newPath),
  ]);

  Future<void> remove(String outputPath) => Future.wait([
    for (final registry in _registries.values) registry.remove(outputPath),
  ]);
}
