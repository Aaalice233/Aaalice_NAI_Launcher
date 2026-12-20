import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/gallery/gallery_album.dart';
import '../services/gallery/gallery_album_sidecar_service.dart';
import 'cloud_sync_data_adapter.dart';
import 'portable_sync_record.dart';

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
class GalleryAlbumCloudSyncAdapter extends ValidatingCloudSyncDataAdapter {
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
    _decodeRecord(record);
  }

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {
    final seen = <String>{};
    final decoded = <_DecodedPortableAlbum>[];
    for (final record in records) {
      if (record.adapterId != id || !allowedKinds.contains(record.kind)) {
        throw CloudSyncPreflightException('Record is not allowed by $id');
      }
      if (!seen.add(record.id)) {
        throw CloudSyncPreflightException('Duplicate record ${record.id}');
      }
      ValidatingCloudSyncDataAdapter.rejectSecrets(record.data);
      decoded.add(_decodeRecord(record));
    }

    // Validate against the projected target graph: existing local albums
    // patched with incoming live upserts and deletions, so delta updates to a
    // child album whose parent is unchanged succeed while orphan deletions and
    // cross-delta cycles are caught.
    final parentById = <String, String?>{
      for (final existing in await readAlbums()) existing.id: existing.parentId,
    };
    for (final entry in decoded) {
      switch (entry) {
        case _DeletedPortableAlbum(:final albumId):
          parentById.remove(albumId);
        case _LivePortableAlbum(:final album):
          parentById[album.id] = album.parentId;
      }
    }

    _validateAcyclicParentGraph(parentById);
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    final imports = <GalleryAlbumCloudImport>[];
    final deletedAlbumIds = <String>{};
    for (final record in records) {
      if (record.adapterId != id || !allowedKinds.contains(record.kind)) {
        throw CloudSyncPreflightException('Record is not allowed by $id');
      }
      ValidatingCloudSyncDataAdapter.rejectSecrets(record.data);
      switch (_decodeRecord(record)) {
        case _DeletedPortableAlbum(:final albumId):
          deletedAlbumIds.add(albumId);
        case _LivePortableAlbum(:final album, :final imagePaths):
          imports.add(
            GalleryAlbumCloudImport(album: album, imagePaths: imagePaths),
          );
      }
    }

    await applyAlbums(imports, deletedAlbumIds);
  }

  _DecodedPortableAlbum _decodeRecord(PortableSyncRecord record) {
    if (record.resource != null) {
      throw const CloudSyncPreflightException(
        'Album record must not carry binary resources',
      );
    }
    final albumId = record.data['albumId'];
    if (albumId is! String || albumId.isEmpty) {
      throw const CloudSyncPreflightException('Album record lacks albumId');
    }
    if (record.id != _portableId(albumId)) {
      throw const CloudSyncPreflightException('Album identity mismatch');
    }
    if (record.deleted) {
      return _DeletedPortableAlbum(albumId);
    }

    final name = record.data['name'];
    if (name is! String) {
      throw const CloudSyncPreflightException('Album record lacks name');
    }
    final description = record.data['description'];
    if (description != null && description is! String) {
      throw const CloudSyncPreflightException(
        'Album description must be a string',
      );
    }
    final parentId = record.data['parentId'];
    if (parentId != null && (parentId is! String || parentId.isEmpty)) {
      throw const CloudSyncPreflightException(
        'Album parentId must be a non-empty string',
      );
    }
    final rawSortOrder = record.data['sortOrder'];
    if (rawSortOrder != null && rawSortOrder is! int) {
      throw const CloudSyncPreflightException(
        'Album sortOrder must be an integer',
      );
    }
    final coverPath = record.data['coverPath'];
    if (coverPath != null) {
      if (coverPath is! String) {
        throw const CloudSyncPreflightException(
          'Album coverPath must be a string',
        );
      }
      if (!GalleryAlbumSidecarService.isValidRelativeMemberPath(coverPath)) {
        throw const CloudSyncPreflightException(
          'Album cover path is not a normalized relative path',
        );
      }
    }
    final createdAt = _decodeTimestamp(record.data['createdAt'], 'createdAt');
    final updatedAt = _decodeTimestamp(record.data['updatedAt'], 'updatedAt');

    final rawImages = record.data['images'];
    if (rawImages is! List) {
      throw const CloudSyncPreflightException('Album record lacks images');
    }
    final imagePaths = <String>[];
    for (final item in rawImages) {
      if (item is! String) {
        throw const CloudSyncPreflightException(
          'Album member path must be a string',
        );
      }
      if (!GalleryAlbumSidecarService.isValidRelativeMemberPath(item)) {
        throw CloudSyncPreflightException(
          'Album member path is not a normalized relative path: $item',
        );
      }
      imagePaths.add(item);
    }

    return _LivePortableAlbum(
      album: GalleryAlbum(
        id: albumId,
        name: name,
        description: description as String?,
        parentId: parentId as String?,
        sortOrder: rawSortOrder as int? ?? 0,
        coverPath: coverPath as String?,
        createdAt: createdAt,
        updatedAt: updatedAt,
      ),
      imagePaths: List<String>.unmodifiable(imagePaths),
    );
  }

  static DateTime _decodeTimestamp(Object? value, String field) {
    if (value == null) return DateTime.now();
    if (value is! int ||
        value < -_maxDateTimeEpochMs ||
        value > _maxDateTimeEpochMs) {
      throw CloudSyncPreflightException(
        'Album $field must be a valid millisecond epoch integer',
      );
    }
    return DateTime.fromMillisecondsSinceEpoch(value);
  }

  /// Linear O(A) parent existence and cycle check using iterative 3-color DFS.
  static void _validateAcyclicParentGraph(Map<String, String?> parentById) {
    // 0 / absent = unvisited, 1 = visiting (on current chain), 2 = verified acyclic.
    final state = <String, int>{};
    for (final albumId in parentById.keys) {
      if (state[albumId] == 2) continue;
      final path = <String>[];
      String? current = albumId;
      while (current != null) {
        final nodeState = state[current];
        if (nodeState == 2) break;
        if (nodeState == 1) {
          throw CloudSyncPreflightException(
            'Album parent graph contains a cycle at $albumId',
          );
        }
        state[current] = 1;
        path.add(current);
        final parentId = parentById[current];
        if (parentId != null && !parentById.containsKey(parentId)) {
          throw CloudSyncPreflightException(
            'Album parent does not exist: $parentId',
          );
        }
        current = parentId;
      }
      for (final node in path) {
        state[node] = 2;
      }
    }
  }

  static const int _maxDateTimeEpochMs = 8640000000000000;

  String _portableId(String albumId) {
    return 'album-${sha256.convert(utf8.encode(albumId)).toString()}';
  }
}

sealed class _DecodedPortableAlbum {
  const _DecodedPortableAlbum();
}

final class _DeletedPortableAlbum extends _DecodedPortableAlbum {
  const _DeletedPortableAlbum(this.albumId);

  final String albumId;
}

final class _LivePortableAlbum extends _DecodedPortableAlbum {
  const _LivePortableAlbum({required this.album, required this.imagePaths});

  final GalleryAlbum album;
  final List<String> imagePaths;
}
