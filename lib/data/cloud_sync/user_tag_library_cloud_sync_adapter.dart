import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/change_review.dart';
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
        CloudSyncReencodingAdapter {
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
      describedBy: const {'thumbnailExtension'},
    ),
  );

  /// How the preview is cropped, which fits no other picture.
  static const _cropFields = {
    'thumbnailOffsetX': _previewCrop,
    'thumbnailOffsetY': _previewCrop,
    'thumbnailScale': _previewCrop,
  };

  static const _previewCrop = RecordField(
    CloudSyncDetailField.preview,
    show: _unreadable,
  );

  static Object _unreadable(Object? _) => const CloudSyncUnreadableValue();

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
            for (final key in _cropFields.keys) entry[key],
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
  Future<void> apply(List<PortableSyncRecord> records) async {
    final previews = <String, PortableThumbnailMutation>{};
    final keepsCrop = <String>{};
    ({String? entries, String? categories})? replaced;
    try {
      final stored = _itemsById(_storage.getTagLibraryEntriesJson());
      for (final record in records.where((record) => record.kind == 'entry')) {
        final id = _itemId(record);
        final path = stored[id]?['thumbnail'] as String?;
        final preview = await _stagePreview(record, path);
        if (preview != null) {
          previews[id] = preview;
        } else if (await _previews.isKnownDamaged(path)) {
          // The crop came with the picture in the backup, not with this one.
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
        final isEntry = record.kind == 'entry';
        final items = isEntry ? entries : categories;
        final id = _itemId(record);
        if (record.deleted) {
          items.remove(id);
          continue;
        }
        final data = record.data[record.kind]! as Map;
        final current = items[id];
        final preview = previews[id]?.path ?? current?['thumbnail'];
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
    String? existingPath,
  ) async {
    final resource = record.resource;
    if (record.deleted) {
      return _io.stagePortableThumbnail(
        _itemId(record),
        extension: null,
        bytes: null,
        existingPath: existingPath,
      );
    }
    // A device that leaves its previews out of the backup keeps them.
    if (resource == null || !includeThumbnails && existingPath != null) {
      return null;
    }
    return _io.stagePortableThumbnail(
      _itemId(record),
      extension: record.data['thumbnailExtension']! as String,
      bytes: resource.openRead(),
      existingPath: existingPath,
    );
  }

  String _itemId(PortableSyncRecord record) =>
      record.id.substring(record.id.indexOf(':') + 1);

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
