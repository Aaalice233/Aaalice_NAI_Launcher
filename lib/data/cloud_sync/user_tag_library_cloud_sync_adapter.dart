import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/change_review.dart';
import '../../core/cloud_sync/telemetry_log.dart';
import '../../core/storage/local_storage_service.dart';
import '../../core/utils/byte_content.dart';
import '../services/tag_library_io_service.dart';
import '../services/tag_library_portable_thumbnail_store.dart';
import 'cloud_sync_data_adapter.dart';
import 'compressed_preview_cache.dart';
import 'portable_sync_record.dart';
import 'review/record_review_section.dart';
import 'review/record_shape.dart';
import 'review/review_section.dart';
import 'tag_library_thumbnail_compressor.dart';
import 'tag_preview_exporter.dart';

class UserTagLibraryCloudSyncAdapter extends ValidatingCloudSyncDataAdapter
    implements
        CloudSyncChangeStampAdapter,
        CloudSyncOptionalResourceAdapter,
        CloudSyncDamagedResourceAdapter,
        CloudSyncReviewableAdapter,
        CloudSyncReencodingAdapter,
        CloudSyncKeptContentAdapter {
  UserTagLibraryCloudSyncAdapter(
    this._storage,
    this._io, {
    required CompressedPreviewCache previewCache,
    this.includeThumbnails = true,
    TagLibraryThumbnailCompressor thumbnailCompressor =
        const TagLibraryThumbnailCompressor(),
  }) : _thumbnailCompressor = thumbnailCompressor,
       _previews = TagPreviewExporter(_io, thumbnailCompressor, previewCache);

  final LocalStorageService _storage;
  final TagLibraryIOService _io;
  final bool includeThumbnails;
  final TagLibraryThumbnailCompressor _thumbnailCompressor;
  final TagPreviewExporter _previews;

  static const adapterId = 'user-tag-library';

  static String categoryItemId(String categoryId) =>
      '$adapterId/category:$categoryId';

  @override
  String get id => adapterId;

  @override
  Set<String> get allowedKinds => const {'entry', 'category'};

  @override
  List<ReviewSection> get reviewSections => [
    RecordReviewSection(
      CloudSyncItemCategory.tagLibrary,
      id,
      (record) => record.kind == 'entry' ? _entryShape : _categoryShape,
    ),
  ];

  RecordShape get _entryShape => RecordShape(
    CloudSyncItemType.tagEntry,
    body: 'entry',
    title: (entry) => shortTitle(entry['name'], entry['content']),
    fields: const {
      'name': RecordField(CloudSyncDetailField.name),
      'content': RecordField(CloudSyncDetailField.content),
      'tags': RecordField(CloudSyncDetailField.tags, show: joinWords),
      'isFavorite': RecordField(CloudSyncDetailField.favorite),
      ..._cropFields,
    },
    container: const RecordContainer('categoryId', categoryItemId),
    orderKey: 'sortOrder',
    usageKeys: const {'useCount', 'lastUsedAt'},
    ignoredKeys: const {'id', 'createdAt', 'updatedAt', 'thumbnailExtension'},
    resource: RecordResource(
      CloudSyncDetailField.preview,
      mayBeOmitted: true,
      compared: includeThumbnails,
      storedApart: true,
      describedBy: const {'thumbnailExtension'},
    ),
  );

  /// How the preview is cropped, which fits no other picture.
  static const _cropFields = {
    'thumbnailOffsetX': _previewOffset,
    'thumbnailOffsetY': _previewOffset,
    'thumbnailScale': RecordField(
      CloudSyncDetailField.preview,
      compare: _enlargement,
      show: unreadable,
    ),
  };

  static const _previewOffset = RecordField(
    CloudSyncDetailField.preview,
    compare: _asDouble,
    show: unreadable,
  );

  static Object? _asDouble(Object? value) =>
      value is num ? value.toDouble() : value;

  /// Older entries have no scale until the app saves the library again, which
  /// makes it 1 without changing how they look.
  static Object? _enlargement(Object? scale) =>
      scale is num ? scale - 1.0 : scale;

  static final _categoryShape = RecordShape(
    CloudSyncItemType.tagCategory,
    body: 'category',
    title: (category) => shortTitle(category['name']),
    fields: const {'name': RecordField(CloudSyncDetailField.name)},
    container: const RecordContainer('parentId', categoryItemId),
    orderKey: 'sortOrder',
    ignoredKeys: const {'id', 'createdAt'},
  );

  @override
  Future<Set<String>> findSameContent(Map<String, BinaryCopies> copies) async {
    final previews = {
      for (final entry in _decodeList(_storage.getTagLibraryEntriesJson()))
        'entry:${entry['id']}': entry['thumbnail'] as String?,
    };
    final same = <String>{};
    for (final batch in copies.entries.slices(8)) {
      await Future.wait([
        for (final MapEntry(key: id, value: copy) in batch)
          _isSamePreview(previews[id], copy).then((isSame) {
            if (isSame) same.add(id);
          }),
      ]);
    }
    return same;
  }

  /// A backup holds the preview as it is here if it came from another device,
  /// and further compressed if other devices have pushed ours again.
  Future<bool> _isSamePreview(String? path, BinaryCopies copies) async {
    final backup = await _readAll(copies.backup.openRead());
    if (path != null && await _io.thumbnailLength(path) == backup.length) {
      final shown = await _io.readThumbnail(path);
      if (shown != null && ByteContent.equals(shown, backup)) return true;
    }
    return _thumbnailCompressor.isRecompressed(
      exported: await _readAll(copies.exported.openRead()),
      backup: backup,
    );
  }

  static Future<Uint8List> _readAll(Stream<List<int>> content) async {
    final builder = BytesBuilder(copy: false);
    await content.forEach(builder.add);
    return builder.takeBytes();
  }

  /// Compressing hundreds of previews for the first time takes minutes.
  @override
  Future<String> changeStamp() async {
    final entries = _storage.getTagLibraryEntriesJson();
    final state = jsonEncode([
      entries,
      _storage.getTagLibraryCategoriesJson(),
      if (includeThumbnails)
        for (final entry in _decodeList(entries))
          await _io.thumbnailStamp(entry['thumbnail'] as String?),
    ]);
    return sha256.convert(utf8.encode(state)).toString();
  }

  @override
  Stream<PortableSyncRecord> exportRecords() async* {
    final entries = _decodeList(_storage.getTagLibraryEntriesJson());
    final ExportedTagPreviews exported = includeThumbnails
        ? await _previews.export({
            for (final entry in entries) ?entry['thumbnail'] as String?,
          })
        : (previews: const {}, damaged: const {});
    for (final entry in entries) {
      final path = entry.remove('thumbnail');
      final preview = exported.previews[path];
      yield PortableSyncRecord(
        adapterId: id,
        id: 'entry:${entry['id']}',
        kind: 'entry',
        data: {
          'entry': entry,
          if (preview != null)
            'thumbnailExtension': CompressedTagThumbnail.extension,
        },
        resource: preview == null
            ? null
            : PortableSyncResource(
                relativePath:
                    'tag-library/${entry['id']}/thumbnail'
                    '${CompressedTagThumbnail.extension}',
                length: preview.length,
                mediaType: CompressedTagThumbnail.mediaType,
                openRead: preview.openRead,
              ),
        damagedResource: switch (exported.damaged[path]) {
          // A stand-in brings its own crop, so only this tells of the one here.
          final stamp? => jsonEncode([
            path,
            stamp,
            for (final key in _cropFields.keys)
              _entryShape.comparable(key, entry[key]),
          ]),
          null => null,
        },
      );
    }
    for (final category in _decodeList(
      _storage.getTagLibraryCategoriesJson(),
    )) {
      yield PortableSyncRecord(
        adapterId: id,
        id: 'category:${category['id']}',
        kind: 'category',
        data: {'category': category},
      );
    }
  }

  @override
  PortableSyncRecord withResourceOf(
    PortableSyncRecord record,
    PortableSyncRecord backup,
  ) => PortableSyncRecord(
    adapterId: record.adapterId,
    id: record.id,
    kind: record.kind,
    data: {
      'entry': _withCropOf(
        record.data['entry']! as Map,
        backup.data['entry']! as Map,
      ),
      'thumbnailExtension': backup.data['thumbnailExtension'],
    },
    resource: backup.resource,
  );

  static Map<String, Object?> _withCropOf(Map entry, Map other) {
    final cropped = Map<String, Object?>.from(entry);
    for (final key in _cropFields.keys) {
      if (other.containsKey(key)) {
        cropped[key] = other[key];
      } else {
        cropped.remove(key);
      }
    }
    return cropped;
  }

  @override
  void validateRecord(PortableSyncRecord record) {
    if (record.deleted) return;
    final object = record.data[record.kind];
    final stableId = record.id.substring(record.id.indexOf(':') + 1);
    if (object is! Map ||
        object['id'] is! String ||
        object['id'] != stableId ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,191}$').hasMatch(stableId)) {
      throw const CloudSyncPreflightException(
        'Invalid user tag library record',
      );
    }
    if (record.kind == 'entry' && object.containsKey('thumbnail')) {
      throw const CloudSyncPreflightException(
        'Local thumbnail path is not portable',
      );
    }
    final resource = record.resource;
    final extension = record.data['thumbnailExtension'];
    if (record.kind == 'category' && resource != null ||
        record.kind == 'entry' &&
            resource != null &&
            (extension is! String ||
                resource.relativePath !=
                    'tag-library/$stableId/thumbnail$extension')) {
      throw const CloudSyncPreflightException(
        'Invalid legacy tag thumbnail resource',
      );
    }
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) => _write(
    records,
    (record, entry, links) =>
        _stagePreview(record, entry, links, keepsExisting: true),
  );

  /// Records only hold compressed previews, and only if they are backed up.
  @override
  Future<CloudSyncUndoNotes> takeUndoNotes(
    List<PortableSyncRecord> records,
  ) async {
    final stored = _itemsById(_storage.getTagLibraryEntriesJson());
    final CloudSyncUndoNotes notes = {};
    for (final record in records.where(_isEntry)) {
      final entry = stored[_itemId(record)];
      if (!_replacesPreview(record, entry)) continue;
      if (entry == null) {
        // Deleted together with its preview, unless it is edited before that.
        if (!record.deleted) notes[record.id] = const {};
        continue;
      }
      final path = entry['thumbnail'] as String?;
      if (path == null && record.deleted) continue;
      final replacement = record.resource;
      notes[record.id] = {
        _pathKey: path,
        _hadFileKey: await _io.thumbnailLength(path) != null,
        _replacementKey: replacement == null
            ? null
            : _digest(await _readAll(replacement.openRead())),
      };
    }
    return notes;
  }

  static const _pathKey = 'path';
  static const _hadFileKey = 'hadFile';
  static const _replacementKey = 'replacedBy';

  @override
  Future<void> undo(
    List<PortableSyncRecord> records,
    CloudSyncUndoNotes? notes,
  ) async {
    await _write(
      records,
      (record, entry, links) => notes == null || record.deleted
          ? _stagePreview(record, entry, links)
          : _stageOriginal(record, entry, links, notes[record.id]),
      notes: notes ?? const {},
    );
    if (notes == null) return;
    await _io.deleteInterruptedThumbnails(
      {...records.map(_itemId), ...notes.keys.map(_itemIdIn)},
      paths: _pathsIn(notes),
      links: _linksOf(_storage.getTagLibraryEntriesJson()),
    );
  }

  @override
  Future<bool> discardKept(CloudSyncUndoNotes notes) async {
    final isDone = await _io.discardKeptThumbnails(
      _pathsIn(notes),
      links: _linksOf(_storage.getTagLibraryEntriesJson()),
    );
    if (!isDone) logCloudSyncMetrics('Replaced previews are left for later');
    return isDone;
  }

  TagLibraryThumbnailLinks _linksOf(
    String? entries, {
    Map<String, String> returning = const {},
  }) => TagLibraryThumbnailLinks({
    for (final entry in _decodeList(entries))
      entry['id'] as String: entry['thumbnail'] as String?,
  }, returning: returning);

  /// Returns null if the write did not come to the preview, or if the user has
  /// chosen another one since.
  Future<PortableThumbnailMutation?> _stageOriginal(
    PortableSyncRecord record,
    Map<String, dynamic>? entry,
    TagLibraryThumbnailLinks links,
    Map<String, Object?>? note,
  ) async {
    if (note == null) return null;
    final original = _originalIn(note);
    if (original == null) return _stagePreview(record, entry, links);
    final current = entry?['thumbnail'] as String?;
    if (current != null) {
      final shown = await _io.readThumbnail(current);
      if (shown != null && _digest(shown) != original.replacedBy) return null;
    } else if (entry != null && original.path != null) {
      return null;
    }
    return await _io.restorePortableThumbnail(
          _itemId(record),
          path: original.path,
          hadFile: original.hadFile,
          existingPath: current,
          links: links,
        ) ??
        await _stagePreview(record, entry, links);
  }

  /// Null if another app version noted something else.
  static ({String? path, bool hadFile, String? replacedBy})? _originalIn(
    Map<String, Object?> note,
  ) => switch (note) {
    {
      _pathKey: final String? path,
      _hadFileKey: final bool hadFile,
      _replacementKey: final String? replacedBy,
    }
        when path != null || !hadFile =>
      (path: path, hadFile: hadFile, replacedBy: replacedBy),
    _ => null,
  };

  static Iterable<String> _pathsIn(CloudSyncUndoNotes notes) =>
      notes.values.map((note) => note[_pathKey]).whereType<String>();

  static String _digest(List<int> bytes) => sha256.convert(bytes).toString();

  Future<void> _write(
    List<PortableSyncRecord> records,
    Future<PortableThumbnailMutation?> Function(
      PortableSyncRecord record,
      Map<String, dynamic>? entry,
      TagLibraryThumbnailLinks links,
    )
    stagePreview, {
    CloudSyncUndoNotes notes = const {},
  }) async {
    final previews = <String, PortableThumbnailMutation>{};
    final keepsCrop = <String>{};
    ({String? entries, String? categories})? replaced;
    try {
      final json = _storage.getTagLibraryEntriesJson();
      final stored = _itemsById(json);
      final links = _linksOf(
        json,
        returning: {
          for (final record in records)
            if (notes[record.id] case final note?)
              _itemId(record): ?_originalIn(note)?.path,
        },
      );
      for (final record in records.where(_isEntry)) {
        final id = _itemId(record);
        final entry = stored[id];
        final preview = await stagePreview(record, entry, links);
        if (preview != null) {
          previews[id] = preview;
          links.update(id, preview.path);
        } else if (!notes.containsKey(record.id) &&
            await _previews.isKnownDamaged(entry?['thumbnail'] as String?)) {
          // The crop came with the picture in the backup, not with this one,
          // unless the write replaced this one and it has returned already.
          keepsCrop.add(id);
        }
      }
      // That took a while, and entries edited in the meantime have to stay.
      replaced = (
        entries: _storage.getTagLibraryEntriesJson(),
        categories: _storage.getTagLibraryCategoriesJson(),
      );
      final entries = _itemsById(replaced.entries);
      final categories = _itemsById(replaced.categories);
      for (final record in records) {
        final isEntry = _isEntry(record);
        final items = isEntry ? entries : categories;
        final id = _itemId(record);
        if (record.deleted) {
          items.remove(id);
          continue;
        }
        final data = record.data[record.kind]! as Map;
        final current = items[id];
        final preview = previews.containsKey(id)
            ? previews[id]!.path
            : current?['thumbnail'];
        items[id] = {
          ...isEntry && current != null && keepsCrop.contains(id)
              ? _withCropOf(data, current)
              : data.cast<String, dynamic>(),
          if (isEntry && preview != null) 'thumbnail': preview,
        };
      }
      await _storage.setTagLibraryEntriesJson(
        jsonEncode(entries.values.toList()),
      );
      await _storage.setTagLibraryCategoriesJson(
        jsonEncode(categories.values.toList()),
      );
      for (final preview in previews.values) {
        await preview.commit();
      }
    } catch (_) {
      try {
        if (replaced != null) {
          await _restoreJson(replaced.entries, replaced.categories);
        }
      } finally {
        for (final preview in previews.values.toList().reversed) {
          await preview.rollback();
        }
      }
      rethrow;
    }
  }

  /// Returns null if the entry keeps the preview it has.
  Future<PortableThumbnailMutation?> _stagePreview(
    PortableSyncRecord record,
    Map<String, dynamic>? entry,
    TagLibraryThumbnailLinks links, {
    bool keepsExisting = false,
  }) async => _replacesPreview(record, entry)
      ? _io.stagePortableThumbnail(
          _itemId(record),
          extension: record.data['thumbnailExtension'] as String?,
          bytes: record.resource?.openRead(),
          existingPath: entry?['thumbnail'] as String?,
          keepsExisting: keepsExisting,
          links: links,
        )
      : null;

  /// A device that leaves its previews out of the backup keeps them.
  bool _replacesPreview(
    PortableSyncRecord record,
    Map<String, dynamic>? entry,
  ) =>
      record.deleted ||
      record.resource != null &&
          (includeThumbnails || entry?['thumbnail'] == null);

  static bool _isEntry(PortableSyncRecord record) => record.kind == 'entry';

  String _itemId(PortableSyncRecord record) => _itemIdIn(record.id);

  static String _itemIdIn(String recordId) =>
      recordId.substring(recordId.indexOf(':') + 1);

  Map<String, Map<String, dynamic>> _itemsById(String? json) => {
    for (final item in _decodeList(json)) item['id'] as String: item,
  };

  Future<void> _restoreJson(String? entries, String? categories) async {
    await _storage.setTagLibraryEntriesJson(entries ?? '[]');
    await _storage.setTagLibraryCategoriesJson(categories ?? '[]');
  }

  List<Map<String, dynamic>> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) throw const FormatException('Expected JSON list');
    return decoded
        .map((value) => Map<String, dynamic>.from(value as Map))
        .toList();
  }
}
