import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/change_review.dart';
import '../models/gallery/gallery_album.dart';
import '../services/gallery/gallery_album_sidecar_service.dart';
import 'cloud_sync_data_adapter.dart';
import 'portable_sync_record.dart';
import 'review/record_review_section.dart';
import 'review/record_shape.dart';
import 'review/review_section.dart';

/// 单次云恢复中的相簿定义与相对成员路径。
class GalleryAlbumCloudImport {
  const GalleryAlbumCloudImport({
    required this.album,
    required this.imagePaths,
  });

  final GalleryAlbum album;
  final List<String> imagePaths;
}

/// 图库相簿云同步适配器
///
/// 同步相簿定义与成员引用（相对图库根目录的路径），不同步图片本体；
/// 与在线收藏等适配器一致无条件参与同步。旧数据格式（v1）不含
/// coverPath / description 字段时按缺省处理。
class GalleryAlbumCloudSyncAdapter extends ValidatingCloudSyncDataAdapter
    implements CloudSyncReviewableAdapter, CloudSyncRollbackAdapter {
  GalleryAlbumCloudSyncAdapter({
    required this.readAlbums,
    required this.readMemberPaths,
    required this.applyAlbums,
    required this.getRootPath,
  });

  final Future<List<GalleryAlbum>> Function() readAlbums;
  final Future<Map<String, List<String>>> Function() readMemberPaths;
  final Future<void> Function(
    List<GalleryAlbumCloudImport> imports,
    Set<String> deletedAlbumIds,
  )
  applyAlbums;
  final Future<String?> Function() getRootPath;

  @override
  String get id => 'gallery-albums';

  @override
  Set<String> get allowedKinds => const {'album'};

  @override
  List<ReviewSection> get reviewSections => [
    RecordReviewSection(
      CloudSyncItemCategory.galleryAlbums,
      id,
      (_) => RecordShape(
        CloudSyncItemType.galleryAlbum,
        title: (album) => shortTitle(album['name']),
        // 数据库里已有的相簿保留原来的创建时间
        writtenOver: (album, before) => {
          ...album,
          'createdAt': before['createdAt'],
        },
        fields: const {
          'name': RecordField(CloudSyncDetailField.name),
          'description': RecordField(CloudSyncDetailField.description),
          'images': RecordField(
            CloudSyncDetailField.images,
            compare: _asSet,
            show: _count,
          ),
          // 没有设置图库目录的设备导不出封面
          'coverPath': RecordField(
            CloudSyncDetailField.cover,
            mayBeOmitted: true,
          ),
        },
        container: RecordContainer(
          'parentId',
          (albumId) => '$id/${_portableId(albumId)}',
        ),
        orderKey: 'sortOrder',
        ignoredKeys: const {'albumId', 'createdAt', 'updatedAt'},
      ),
    ),
  ];

  // 成员先后只取决于加入时间，不算改动
  static Object? _asSet(Object? images) =>
      images is Iterable ? images.toSet() : images;

  static Object? _count(Object? images) =>
      images is Iterable ? images.length : null;

  @override
  Stream<PortableSyncRecord> exportRecords() async* {
    final albums = await readAlbums();
    if (albums.isEmpty) return;
    final memberPaths = await readMemberPaths();
    final rootPath = await getRootPath();

    for (final album in albums) {
      // 只上传图库根目录内的规范化相对路径；无法相对化的路径跳过并记录，
      // 绝不上传设备绝对路径（可能泄露盘符、用户名）
      final images = [
        for (final path in memberPaths[album.id] ?? const <String>[])
          if (rootPath != null && rootPath.isNotEmpty)
            GalleryAlbumSidecarService.toRelativePath(rootPath, path),
        ...album.pendingPaths,
      ].whereType<String>().toList();
      final coverPath =
          album.coverPath == null || rootPath == null || rootPath.isEmpty
          ? null
          : GalleryAlbumSidecarService.toRelativePath(
              rootPath,
              album.coverPath!,
            );
      yield PortableSyncRecord(
        adapterId: id,
        id: _portableId(album.id),
        kind: 'album',
        data: {
          'albumId': album.id,
          'name': album.name,
          'description': album.description,
          'parentId': album.parentId,
          'sortOrder': album.sortOrder,
          'coverPath': coverPath,
          'createdAt': album.createdAt.millisecondsSinceEpoch,
          'updatedAt': album.updatedAt.millisecondsSinceEpoch,
          'images': images,
        },
      );
    }
  }

  @override
  Map<String, Object?> tombstoneData(PortableSyncRecord record) => {
    'albumId': record.data['albumId'],
  };

  @override
  void validateRecord(PortableSyncRecord record) {
    final albumId = record.data['albumId'];
    if (albumId is! String || albumId.isEmpty) {
      throw const CloudSyncPreflightException('Album record lacks albumId');
    }
    if (record.id != _portableId(albumId)) {
      throw const CloudSyncPreflightException('Album identity mismatch');
    }
    if (record.deleted) return;
    if (record.data['name'] is! String) {
      throw const CloudSyncPreflightException('Album record lacks name');
    }
    if (record.data['parentId'] is! String?) {
      throw const CloudSyncPreflightException(
        'Album parentId must be a string',
      );
    }
    if (record.data['images'] is! List) {
      throw const CloudSyncPreflightException('Album record lacks images');
    }
    final images = (record.data['images']! as List).whereType<String>();
    for (final imagePath in images) {
      if (!GalleryAlbumSidecarService.isValidRelativeMemberPath(imagePath)) {
        throw CloudSyncPreflightException(
          'Album member path is not a normalized relative path: $imagePath',
        );
      }
    }
    final coverPath = record.data['coverPath'];
    if (coverPath is String &&
        !GalleryAlbumSidecarService.isValidRelativeMemberPath(coverPath)) {
      throw const CloudSyncPreflightException(
        'Album cover path is not a normalized relative path',
      );
    }
  }

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {
    await super.preflight(records);

    final incoming = _incomingParents(records);
    final parentOf = await _parentsAfterWriting(records, incoming);
    for (final albumId in incoming.keys) {
      final problem = _parentProblem(albumId, parentOf);
      if (problem != null) throw CloudSyncPreflightException(problem);
    }
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) =>
      _write(records, _incomingParents(records));

  /// 中断之后父相簿可能已被用户删除或移到子相簿下，
  /// 放不回原位的相簿移到根级，与删除父相簿时一致。
  @override
  Future<void> rollback(List<PortableSyncRecord> records) async {
    final incoming = _incomingParents(records);
    final parentOf = await _parentsAfterWriting(records, incoming);
    for (final albumId in incoming.keys) {
      if (_parentProblem(albumId, parentOf) != null) parentOf[albumId] = null;
    }
    await _write(records, parentOf);
  }

  static Map<String, String?> _incomingParents(
    List<PortableSyncRecord> records,
  ) => {
    for (final record in records)
      if (!record.deleted)
        record.data['albumId']! as String: record.data['parentId'] as String?,
  };

  /// 写入 [records] 之后各相簿的父相簿。
  /// 父相簿都在本批内时与本机其他相簿无关，不读库。
  Future<Map<String, String?>> _parentsAfterWriting(
    List<PortableSyncRecord> records,
    Map<String, String?> incoming,
  ) async {
    if (incoming.values.nonNulls.every(incoming.containsKey)) {
      return {...incoming};
    }
    final deleted = {
      for (final record in records)
        if (record.deleted) record.data['albumId']! as String,
    };
    return {
      for (final album in await readAlbums())
        if (!deleted.contains(album.id))
          album.id: deleted.contains(album.parentId) ? null : album.parentId,
      ...incoming,
    };
  }

  static String? _parentProblem(String albumId, Map<String, String?> parentOf) {
    final parentId = parentOf[albumId];
    if (parentId != null && !parentOf.containsKey(parentId)) {
      return 'Album parent does not exist: $parentId';
    }
    final seen = <String>{};
    for (
      var current = parentId;
      current != null && seen.add(current);
      current = parentOf[current]
    ) {
      if (current == albumId) {
        return 'Album parent graph contains a cycle at $albumId';
      }
    }
    return null;
  }

  Future<void> _write(
    List<PortableSyncRecord> records,
    Map<String, String?> parentOf,
  ) async {
    final imports = <GalleryAlbumCloudImport>[];
    final deletedAlbumIds = <String>{};
    for (final record in records) {
      final albumId = record.data['albumId']! as String;
      if (record.deleted) {
        deletedAlbumIds.add(albumId);
        continue;
      }

      imports.add(
        GalleryAlbumCloudImport(
          album: GalleryAlbum(
            id: albumId,
            name: record.data['name']! as String,
            description: record.data['description'] as String?,
            parentId: parentOf[albumId],
            sortOrder: (record.data['sortOrder'] as num?)?.toInt() ?? 0,
            coverPath: record.data['coverPath'] as String?,
            createdAt: DateTime.fromMillisecondsSinceEpoch(
              (record.data['createdAt'] as num?)?.toInt() ??
                  DateTime.now().millisecondsSinceEpoch,
            ),
            updatedAt: DateTime.fromMillisecondsSinceEpoch(
              (record.data['updatedAt'] as num?)?.toInt() ??
                  DateTime.now().millisecondsSinceEpoch,
            ),
          ),
          imagePaths: (record.data['images']! as List)
              .whereType<String>()
              .toList(growable: false),
        ),
      );
    }

    await applyAlbums(imports, deletedAlbumIds);
  }

  String _portableId(String albumId) {
    return 'album-${sha256.convert(utf8.encode(albumId)).toString()}';
  }
}
