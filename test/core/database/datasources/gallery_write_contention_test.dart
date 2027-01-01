import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_fts_index.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';

import '../../../helpers/gallery_database_sandbox.dart';

const _rounds = 3;
const _imagesPerRound = 20;
const _singleWrites = 24;

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_write_contention_');

  late GalleryImageRepository images;
  late GalleryMetadataRepository metadata;
  late GalleryAlbumRepository albums;
  late GalleryFavoriteTagRepository favoriteTags;
  late GalleryQuery query;

  setUp(() async {
    await sandbox.failFastOnWriteLock();
    final gateway = PoolGalleryGateway();
    final context = GalleryStoreContext();
    final ftsIndex = GalleryFtsIndex(gateway: gateway, context: context);
    images = SqliteGalleryImageRepository(gateway: gateway, context: context);
    metadata = SqliteGalleryMetadataRepository(
      gateway: gateway,
      context: context,
      images: images,
      ftsIndex: ftsIndex,
    );
    albums = SqliteGalleryAlbumRepository(gateway: gateway, context: context);
    favoriteTags = SqliteGalleryFavoriteTagRepository(
      gateway: gateway,
      context: context,
    );
    query = SqliteGalleryQuery(
      gateway: gateway,
      context: context,
      ftsIndex: ftsIndex,
    );
  });

  Future<int> addImage(String name) => images.upsertImage(
    filePath: 'G:/gallery/$name.png',
    fileName: '$name.png',
    fileSize: 1,
    createdAt: DateTime(2026),
    modifiedAt: DateTime(2026),
  );

  Future<List<int>> seedImages(String prefix) async => [
    for (var i = 0; i < _rounds * _imagesPerRound; i++)
      await addImage('${prefix}_$i'),
  ];

  List<T> roundSlice<T>(List<T> values, int round) =>
      values.sublist(round * _imagesPerRound, (round + 1) * _imagesPerRound);

  /// 批量操作与另一条连接上连续的单条写入并发，撞上写锁的一方立刻抛错。
  Future<void> runBesideSingleWrites(
    Future<void> Function(int round) batchOperation,
  ) => Future.wait([
    () async {
      for (var round = 0; round < _rounds; round++) {
        await batchOperation(round);
      }
    }(),
    () async {
      for (var i = 0; i < _singleWrites; i++) {
        await addImage('single_$i');
      }
    }(),
  ]);

  test('批量标记删除不卡住并发的单条写入', () async {
    await seedImages('deleted');

    await runBesideSingleWrites(
      (round) => images.batchMarkAsDeleted([
        for (var i = 0; i < _imagesPerRound; i++)
          'G:/gallery/deleted_${round * _imagesPerRound + i}.png',
      ]),
    );

    expect(await images.countImages(), _singleWrites);
  });

  test('批量写元数据不卡住并发的单条写入', () async {
    final imageIds = await seedImages('meta');

    await runBesideSingleWrites(
      (round) => metadata.batchUpsertMetadata([
        for (final imageId in roundSlice(imageIds, round))
          MapEntry(imageId, NaiImageMetadata(prompt: 'prompt $imageId')),
      ]),
    );

    final stored = await metadata.getMetadataByImageIds(imageIds);
    expect(stored.values.map((record) => record?.prompt), [
      for (final imageId in imageIds) 'prompt $imageId',
    ]);
  });

  test('批量加入相簿不卡住并发的单条写入', () async {
    final imageIds = await seedImages('album');
    final albumId = await albums.createAlbum(name: '收录');

    await runBesideSingleWrites(
      (round) => albums.addImagesToAlbum(albumId, roundSlice(imageIds, round)),
    );

    expect(
      await albums.getAlbumImageIdsWithDescendants(albumId),
      imageIds.toSet(),
    );
  });

  test('整体替换图片标签不卡住并发的单条写入', () async {
    final imageIds = await seedImages('tagged');

    await runBesideSingleWrites((round) async {
      for (final imageId in roundSlice(imageIds, round)) {
        await favoriteTags.setImageTags(imageId, ['shared', 'r$round']);
      }
    });

    expect(await favoriteTags.getImageTags(imageIds.last), [
      'r${_rounds - 1}',
      'shared',
    ]);
  });

  test('统计面板的只读聚合不卡住并发的单条写入', () async {
    await seedImages('stats');

    await runBesideSingleWrites((_) => query.getDashboardStatistics());

    final snapshot = await query.getDashboardStatistics();
    expect(snapshot.totalImages, _rounds * _imagesPerRound + _singleWrites);
  });
}
