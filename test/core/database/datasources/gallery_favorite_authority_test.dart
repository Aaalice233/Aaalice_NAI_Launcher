import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';

import '../../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_favorite_authority_');

  Future<int?> rawIsFavoriteColumn(int imageId) async {
    final pool = ConnectionPoolHolder.instance;
    final db = await pool.acquire();
    try {
      final rows = await db.query(
        GalleryTables.images,
        columns: ['is_favorite'],
        where: 'id = ?',
        whereArgs: [imageId],
      );
      if (rows.isEmpty) return null;
      return (rows.first['is_favorite'] as num?)?.toInt();
    } finally {
      await pool.release(db);
    }
  }

  Future<bool> hasFavoriteTableRow(int imageId) async {
    final pool = ConnectionPoolHolder.instance;
    final db = await pool.acquire();
    try {
      final rows = await db.query(
        GalleryTables.favorites,
        where: 'image_id = ?',
        whereArgs: [imageId],
      );
      return rows.isNotEmpty;
    } finally {
      await pool.release(db);
    }
  }

  test(
    'toggleFavorite keeps gallery_favorites and gallery_images.is_favorite '
    'synchronized, and rescan upserts omitting isFavorite never reset it',
    () async {
      final ds = sandbox.dataSource;
      const path = 'gallery/fav_sync.png';
      final now = DateTime(2026, 6, 1);

      final imageId = await ds.upsertImage(
        filePath: path,
        fileName: 'fav_sync.png',
        fileSize: 128,
        createdAt: now,
        modifiedAt: now,
      );

      // Prime image cache before toggling to verify cache invalidation too.
      expect((await ds.getImageById(imageId))?.isFavorite, isFalse);

      expect(await ds.toggleFavorite(imageId), isTrue);
      expect(await hasFavoriteTableRow(imageId), isTrue);
      expect(await rawIsFavoriteColumn(imageId), equals(1));
      expect(await ds.isFavorite(imageId), isTrue);
      expect((await ds.getImageById(imageId))?.isFavorite, isTrue);
      expect((await ds.queryFavoriteImages()).single.isFavorite, isTrue);

      // Rescan via upsertImageWithMetadata (omits isFavorite) must preserve both projections.
      final rescanId = await ds.upsertImageWithMetadata(
        filePath: path,
        fileName: 'fav_sync.png',
        fileSize: 256,
        createdAt: now,
        modifiedAt: now.add(const Duration(seconds: 10)),
        metadata: const NaiImageMetadata(prompt: '1girl, favorite_kept'),
        statusWithoutMetadata: MetadataStatus.failed,
        lastScannedAt: now.add(const Duration(seconds: 20)),
      );
      expect(rescanId, equals(imageId));
      expect(await hasFavoriteTableRow(imageId), isTrue);
      expect(await rawIsFavoriteColumn(imageId), equals(1));
      expect(await ds.isFavorite(imageId), isTrue);
      expect((await ds.getImageById(imageId))?.isFavorite, isTrue);

      // Plain upsertImage omitting isFavorite must also preserve both projections.
      await ds.upsertImage(
        filePath: path,
        fileName: 'fav_sync.png',
        fileSize: 512,
        createdAt: now,
        modifiedAt: now.add(const Duration(seconds: 30)),
      );
      expect(await hasFavoriteTableRow(imageId), isTrue);
      expect(await rawIsFavoriteColumn(imageId), equals(1));
      expect((await ds.getImageById(imageId))?.isFavorite, isTrue);

      // batchUpsertImages with default isFavorite=false must not silently wipe favorites.
      await ds.batchUpsertImages([
        GalleryImageRecord(
          filePath: path,
          fileName: 'fav_sync.png',
          fileSize: 512,
          createdAt: now,
          modifiedAt: now.add(const Duration(seconds: 40)),
          indexedAt: now.add(const Duration(seconds: 40)),
          dateYmd: 20260601,
        ),
      ]);
      expect(await hasFavoriteTableRow(imageId), isTrue);
      expect(await rawIsFavoriteColumn(imageId), equals(1));
      expect((await ds.getImageById(imageId))?.isFavorite, isTrue);

      // Toggling off clears both projections.
      expect(await ds.toggleFavorite(imageId), isFalse);
      expect(await hasFavoriteTableRow(imageId), isFalse);
      expect(await rawIsFavoriteColumn(imageId), equals(0));
      expect(await ds.isFavorite(imageId), isFalse);
      expect((await ds.getImageById(imageId))?.isFavorite, isFalse);
    },
  );

  test(
    'explicit isFavorite in upsertImage stays synchronized with gallery_favorites',
    () async {
      final ds = sandbox.dataSource;
      const path = 'gallery/explicit_fav.png';
      final now = DateTime(2026, 6, 2);

      final imageId = await ds.upsertImage(
        filePath: path,
        fileName: 'explicit_fav.png',
        fileSize: 100,
        createdAt: now,
        modifiedAt: now,
        isFavorite: true,
      );

      expect(await hasFavoriteTableRow(imageId), isTrue);
      expect(await rawIsFavoriteColumn(imageId), equals(1));
      expect(await ds.isFavorite(imageId), isTrue);
      expect((await ds.getImageById(imageId))?.isFavorite, isTrue);
      expect(await ds.getFavoriteCount(), equals(1));

      await ds.upsertImage(
        filePath: path,
        fileName: 'explicit_fav.png',
        fileSize: 100,
        createdAt: now,
        modifiedAt: now,
        isFavorite: false,
      );

      expect(await hasFavoriteTableRow(imageId), isFalse);
      expect(await rawIsFavoriteColumn(imageId), equals(0));
      expect(await ds.isFavorite(imageId), isFalse);
      expect((await ds.getImageById(imageId))?.isFavorite, isFalse);
      expect(await ds.getFavoriteCount(), equals(0));
    },
  );

  test('updateFilePath clears is_deleted=0 so renamed rows stay visible', () async {
    final ds = sandbox.dataSource;
    final now = DateTime(2026, 6, 3);
    final imageId = await ds.upsertImage(
      filePath: 'gallery/old_name.png',
      fileName: 'old_name.png',
      fileSize: 100,
      createdAt: now,
      modifiedAt: now,
    );
    await ds.markAsDeleted('gallery/old_name.png');
    expect(await ds.getImageById(imageId), isNull);

    await ds.updateFilePath(
      imageId,
      'gallery/new_name.png',
      newFileName: 'new_name.png',
    );

    final restored = await ds.getImageById(imageId);
    expect(restored, isNotNull);
    expect(restored!.filePath, equals('gallery/new_name.png'));
    expect(restored.isDeleted, isFalse);
    expect(await ds.getImageIdByPath('gallery/new_name.png'), equals(imageId));
  });
}
