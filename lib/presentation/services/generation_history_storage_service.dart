import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/generation_history_box_storage.dart';
import '../../core/utils/app_logger.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/fixed_tag/fixed_tag_usage_snapshot.dart';
import '../providers/generation/generation_models.dart';

/// Tests and embedders opt in explicitly so independently-created provider
/// containers cannot leak history into one another through a shared Hive box.
final generationSessionPersistenceEnabledProvider = Provider<bool>(
  (ref) => false,
);

final generationHistoryStorageServiceProvider =
    Provider<GenerationHistoryStorageService>(
      (ref) => GenerationHistoryStorageService(
        enabled: ref.watch(generationSessionPersistenceEnabledProvider),
        boxStorage: ref.watch(generationHistoryBoxStorageProvider),
      ),
    );

/// Metadata-only order index plus the initial hydrated window restored from
/// persistent generation history.
class GenerationHistoryIndex {
  const GenerationHistoryIndex({
    required this.order,
    required this.initialImages,
    required this.deferredIds,
  });

  static const empty = GenerationHistoryIndex(
    order: <String>[],
    initialImages: <GeneratedImage>[],
    deferredIds: <String>[],
  );

  /// Ordered persisted record IDs bounded to [GenerationHistoryStorageService.maxEntries].
  final List<String> order;

  /// Records hydrated within the initial retention budget.
  ///
  /// Always includes the first valid persisted record when one exists so the
  /// initial preview restores even when a single payload exceeds the budget.
  final List<GeneratedImage> initialImages;

  /// Remaining ordered record IDs left lazily on disk for on-demand reads.
  final List<String> deferredIds;

  bool get hasDeferred => deferredIds.isNotEmpty;
}

/// Durable backing store for the bounded generation history.
///
/// Records are stored independently so adding one result does not rewrite the
/// PNG bytes of every older result. A save writes the order after its records.
/// An unusable index is rebuilt from stored records before cleanup.
///
/// The box is lazy: startup restores the lightweight order index and hydrates
/// only a byte-bounded initial window (always preserving the first valid
/// preview), leaving older payloads on disk for on-demand reads without
/// evicting them during subsequent saves.
class GenerationHistoryStorageService {
  GenerationHistoryStorageService({
    this.enabled = true,
    GenerationHistoryBoxStorage boxStorage =
        const GenerationHistoryBoxStorage(),
    this.maxRestoreBytes = defaultMaxRestoreBytes,
  }) : assert(maxRestoreBytes >= 0),
       _boxStorage = boxStorage;

  static const _orderKey = 'generation_history_v1_order';
  static const _recordPrefix = 'generation_history_v1_record_';
  static const _tag = 'GenerationHistory';
  static const maxEntries = 50;

  /// Default eager-restore byte cap so startup never pins 50 full-res PNGs in RAM.
  static const defaultMaxRestoreBytes = 16 * 1024 * 1024;

  final bool enabled;
  final GenerationHistoryBoxStorage _boxStorage;
  final int maxRestoreBytes;
  Future<void> _pending = Future<void>.value();
  int _clearEpoch = 0;

  final Set<String> _knownIds = <String>{};
  final Set<List<String>> _pendingSaveOrders = {};

  bool get _canAccessBox => enabled && _boxStorage.isOpen;

  /// Restores the initial byte-bounded window of persisted history.
  ///
  /// Preserves backward compatibility with [ImageGenerationNotifier] while
  /// avoiding eager decoding of up to 50 full-res image payloads on startup.
  /// Unhydrated older records remain indexed on disk and are preserved across
  /// concurrent or subsequent saves.
  Future<List<GeneratedImage>> load() async {
    final index = await loadIndex();
    return index.initialImages;
  }

  /// Reads the lightweight order index and hydrates only the initial window
  /// within [maxInitialBytes] / [maxInitialCount], always including the first
  /// valid record when one exists.
  Future<GenerationHistoryIndex> loadIndex({
    int? maxInitialBytes,
    int? maxInitialCount,
  }) {
    final loadEpoch = _clearEpoch;
    final effectiveMaxBytes = maxInitialBytes ?? maxRestoreBytes;
    assert(effectiveMaxBytes >= 0);
    final effectiveMaxCount = maxInitialCount == null
        ? maxEntries
        : maxInitialCount.clamp(1, maxEntries);
    return _serialized(
      () => _loadIndex(
        loadEpoch: loadEpoch,
        maxBytes: effectiveMaxBytes,
        maxCount: effectiveMaxCount,
      ),
    );
  }

  /// Reads only the persisted ID order without decoding image byte payloads
  /// when the order index is valid.
  Future<List<String>> loadOrder() {
    final loadEpoch = _clearEpoch;
    return _serialized(() async {
      if (!_canAccessBox || _clearEpoch != loadEpoch) return const <String>[];
      final order = await _readOrRebuildOrder(expectedClearEpoch: loadEpoch);
      if (_clearEpoch != loadEpoch) return const <String>[];
      await _cleanupOrphanKeys(order);
      if (_clearEpoch != loadEpoch) return const <String>[];
      return List<String>.unmodifiable(order.take(maxEntries));
    });
  }

  /// Lazily reads and decodes a single persisted record on demand.
  Future<GeneratedImage?> loadImageById(String id) {
    final loadEpoch = _clearEpoch;
    return _serialized(() async {
      if (!_canAccessBox || _clearEpoch != loadEpoch) return null;
      final image = await _readAndDecodeRecord(id);
      if (_clearEpoch != loadEpoch) return null;
      if (image != null) {
        _knownIds.add(image.id);
      }
      return image;
    });
  }

  /// Lazily reads a bounded slice of persisted records starting at [offset].
  Future<List<GeneratedImage>> loadRange({
    int offset = 0,
    int limit = maxEntries,
    int? maxBytes,
  }) {
    assert(offset >= 0 && limit >= 0);
    assert(maxBytes == null || maxBytes >= 0);
    final loadEpoch = _clearEpoch;
    return _serialized(() async {
      if (!_canAccessBox || _clearEpoch != loadEpoch || limit == 0) {
        return const <GeneratedImage>[];
      }
      final order = await _readOrRebuildOrder(expectedClearEpoch: loadEpoch);
      if (_clearEpoch != loadEpoch) return const <GeneratedImage>[];
      final boundedOrder = order.take(maxEntries).toList(growable: false);
      if (offset >= boundedOrder.length) return const <GeneratedImage>[];

      final slice = boundedOrder.skip(offset).take(limit);
      final images = <GeneratedImage>[];
      var loadedBytes = 0;

      for (final id in slice) {
        if (_clearEpoch != loadEpoch) return const <GeneratedImage>[];
        if (maxBytes != null && images.isNotEmpty && loadedBytes >= maxBytes) {
          break;
        }
        final image = await _readAndDecodeRecord(id);
        if (_clearEpoch != loadEpoch) return const <GeneratedImage>[];
        if (image == null) continue;
        if (maxBytes != null &&
            images.isNotEmpty &&
            loadedBytes + image.bytes.length > maxBytes) {
          break;
        }
        images.add(image);
        loadedBytes += image.bytes.length;
      }

      if (_clearEpoch != loadEpoch) return const <GeneratedImage>[];
      _knownIds.addAll(images.map((image) => image.id));
      return List<GeneratedImage>.unmodifiable(images);
    });
  }

  Future<GenerationHistoryIndex> _loadIndex({
    required int loadEpoch,
    required int maxBytes,
    required int maxCount,
  }) async {
    if (!_canAccessBox || _clearEpoch != loadEpoch) {
      return GenerationHistoryIndex.empty;
    }

    final order = await _readOrRebuildOrder(expectedClearEpoch: loadEpoch);
    if (_clearEpoch != loadEpoch) return GenerationHistoryIndex.empty;

    final boundedOrder = order.take(maxEntries).toList(growable: false);
    final images = <GeneratedImage>[];
    final deferredIds = <String>[];
    var restoredBytes = 0;

    for (var i = 0; i < boundedOrder.length; i++) {
      if (_clearEpoch != loadEpoch) return GenerationHistoryIndex.empty;
      if (images.isNotEmpty &&
          (images.length >= maxCount || restoredBytes >= maxBytes)) {
        deferredIds.addAll(boundedOrder.sublist(i));
        break;
      }

      final id = boundedOrder[i];
      final image = await _readAndDecodeRecord(id);
      if (_clearEpoch != loadEpoch) return GenerationHistoryIndex.empty;
      if (image == null) continue;

      if (images.isNotEmpty && restoredBytes + image.bytes.length > maxBytes) {
        deferredIds.addAll(boundedOrder.sublist(i));
        break;
      }

      images.add(image);
      restoredBytes += image.bytes.length;
    }

    if (_clearEpoch != loadEpoch) return GenerationHistoryIndex.empty;
    await _cleanupOrphanKeys(order);
    if (_clearEpoch != loadEpoch) return GenerationHistoryIndex.empty;

    _knownIds.addAll(images.map((image) => image.id));
    return GenerationHistoryIndex(
      order: List<String>.unmodifiable(boundedOrder),
      initialImages: List<GeneratedImage>.unmodifiable(images),
      deferredIds: List<String>.unmodifiable(deferredIds),
    );
  }

  Future<GeneratedImage?> _readAndDecodeRecord(String id) async {
    try {
      final raw = await _boxStorage.read('$_recordPrefix$id');
      if (raw is! Map) return null;
      return _decodeRecord(id, raw);
    } catch (_) {
      AppLogger.w('Skipping invalid persisted generation image', _tag);
      return null;
    }
  }

  Future<void> _cleanupOrphanKeys(List<String> order) async {
    final indexedKeys = order.map((id) => '$_recordPrefix$id').toSet();
    final staleKeys = _boxStorage
        .keysWithPrefix(_recordPrefix)
        .where((key) => !indexedKeys.contains(key))
        .toList();
    if (staleKeys.isNotEmpty) {
      await _boxStorage.deleteAll(staleKeys);
    }
  }

  Future<List<String>> _readOrRebuildOrder({int? expectedClearEpoch}) async {
    final Object? raw;
    try {
      raw = await _boxStorage.read(_orderKey);
    } catch (_) {
      return _rebuildOrder(
        _boxStorage.keysWithPrefix(_recordPrefix),
        expectedClearEpoch: expectedClearEpoch,
      );
    }
    if (expectedClearEpoch != null && _clearEpoch != expectedClearEpoch) {
      return const [];
    }
    if (raw is List) return raw.whereType<String>().toList(growable: false);
    final recordKeys = _boxStorage.keysWithPrefix(_recordPrefix);
    if (raw == null && recordKeys.isEmpty) return const [];
    return _rebuildOrder(recordKeys, expectedClearEpoch: expectedClearEpoch);
  }

  Future<List<String>> _rebuildOrder(
    List<String> recordKeys, {
    int? expectedClearEpoch,
  }) async {
    final datedRecords = <({String id, DateTime createdAt})>[];
    final undatedIds = <String>[];
    for (final key in recordKeys) {
      if (expectedClearEpoch != null && _clearEpoch != expectedClearEpoch) {
        return const [];
      }
      final id = key.substring(_recordPrefix.length);
      final createdAt = await _readRecordCreatedAt(key);
      if (createdAt == null) {
        undatedIds.add(id);
      } else {
        datedRecords.add((id: id, createdAt: createdAt));
      }
    }
    if (expectedClearEpoch != null && _clearEpoch != expectedClearEpoch) {
      return const [];
    }
    datedRecords.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final order = [for (final record in datedRecords) record.id, ...undatedIds];
    await _boxStorage.put(_orderKey, order);
    AppLogger.e('Invalid persisted generation history order', null, null, _tag);
    return order;
  }

  Future<DateTime?> _readRecordCreatedAt(String key) async {
    try {
      final raw = await _boxStorage.read(key);
      final createdAt = raw is Map ? raw['createdAt'] : null;
      return createdAt is String ? DateTime.tryParse(createdAt) : null;
    } catch (_) {
      AppLogger.w('Skipping unreadable generation history record date', _tag);
      return null;
    }
  }

  Future<void> persistImages({
    required Iterable<GeneratedImage> changedImages,
    required List<String> order,
  }) {
    final records = <String, Map<String, dynamic>>{
      for (final image in changedImages)
        '$_recordPrefix${image.id}': _encodeRecord(image),
    };
    final requestedOrder = List<String>.unmodifiable(order.toSet());
    // Capture what the caller could see before a queued restore finishes.
    final knownIdsAtSubmission = <String>{
      ..._knownIds,
      for (final pendingOrder in _pendingSaveOrders) ...pendingOrder,
    };
    _pendingSaveOrders.add(requestedOrder);

    return _enqueue(() async {
      if (!_canAccessBox) return;

      final previousOrder = await _readOrRebuildOrder();
      final boundedOrder = <String>{
        ...requestedOrder,
        ...previousOrder.where((id) => !knownIdsAtSubmission.contains(id)),
      }.take(maxEntries).toList(growable: false);
      if (records.isNotEmpty) {
        await _boxStorage.putAll(records);
      }
      await _boxStorage.put(_orderKey, boundedOrder);

      final retained = boundedOrder.toSet();
      _knownIds
        ..addAll(requestedOrder)
        ..retainAll(retained);
      final evictedKeys = previousOrder
          .toSet()
          .difference(retained)
          .map((id) => '$_recordPrefix$id')
          .toList();
      if (evictedKeys.isNotEmpty) {
        await _boxStorage.deleteAll(evictedKeys);
      }
    }).whenComplete(() {
      _pendingSaveOrders.remove(requestedOrder);
    });
  }

  Future<void> clear() {
    // Synchronously invalidate any in-flight restore so cleared history cannot
    // resurrect after clear() is invoked.
    _clearEpoch++;
    return _enqueue(() async {
      if (!_canAccessBox) return;
      await _boxStorage.put(_orderKey, const <String>[]);
      _knownIds.clear();
      final recordKeys = _boxStorage.keysWithPrefix(_recordPrefix);
      if (recordKeys.isNotEmpty) await _boxStorage.deleteAll(recordKeys);
    });
  }

  Future<void> flush() => _pending;

  Future<void> _enqueue(Future<void> Function() operation) => _serialized(
    operation,
    onError: (error, _) => AppLogger.e(
      'Failed to persist generation history (${error.runtimeType})',
      null,
      null,
      _tag,
    ),
  );

  Future<T> _serialized<T>(
    Future<T> Function() operation, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) {
    final next = _pending.then((_) => operation());
    _pending = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        onError?.call(error, stackTrace);
      },
    );
    return next;
  }

  static Map<String, dynamic> _encodeRecord(GeneratedImage image) {
    return <String, dynamic>{
      'bytes': image.bytes,
      'width': image.width,
      'height': image.height,
      'createdAt': image.createdAt.toIso8601String(),
      'kind': image.kind.name,
      'metadata': image.metadata == null
          ? null
          : jsonEncode(image.metadata!.toJson()),
      'fixedTagUsageSnapshot': image.fixedTagUsageSnapshot == null
          ? null
          : jsonEncode(image.fixedTagUsageSnapshot!.toJson()),
      'preserveOriginalBytesOnSave': image.preserveOriginalBytesOnSave,
      'fileNameSuffix': image.fileNameSuffix,
      'filePath': image.filePath,
    };
  }

  static GeneratedImage? _decodeRecord(String id, Map<dynamic, dynamic> raw) {
    final rawBytes = raw['bytes'];
    final bytes = rawBytes is Uint8List
        ? rawBytes
        : rawBytes is List<int>
        ? Uint8List.fromList(rawBytes)
        : null;
    if (bytes == null || bytes.isEmpty) return null;

    final width = raw['width'];
    final height = raw['height'];
    if (width is! int || width <= 0 || height is! int || height <= 0) {
      return null;
    }

    final createdAt =
        DateTime.tryParse(raw['createdAt'] as String? ?? '') ?? DateTime.now();
    final kindName = raw['kind'] as String?;
    final kind = GeneratedImageKind.values.firstWhere(
      (value) => value.name == kindName,
      orElse: () => GeneratedImageKind.completed,
    );

    return GeneratedImage(
      id: id,
      bytes: bytes,
      width: width,
      height: height,
      createdAt: createdAt,
      kind: kind,
      metadata: _decodeOptionalJson(raw, 'metadata', NaiImageMetadata.fromJson),
      fixedTagUsageSnapshot: _decodeOptionalJson(
        raw,
        'fixedTagUsageSnapshot',
        FixedTagUsageSnapshot.fromJson,
      ),
      preserveOriginalBytesOnSave:
          raw['preserveOriginalBytesOnSave'] as bool? ?? false,
      fileNameSuffix: raw['fileNameSuffix'] as String? ?? '',
      filePath: raw['filePath'] as String?,
    );
  }

  static T? _decodeOptionalJson<T>(
    Map<dynamic, dynamic> raw,
    String field,
    T Function(Map<String, dynamic>) decode,
  ) {
    final value = raw[field];
    if (value is! String || value.isEmpty) return null;
    try {
      final decoded = jsonDecode(value);
      return decoded is Map<String, dynamic> ? decode(decoded) : null;
    } catch (_) {
      AppLogger.w('Invalid optional generation history field $field', _tag);
      return null;
    }
  }
}
