import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/data/models/gallery/gallery_index_admission.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/presentation/providers/gallery_album_provider.dart';
import 'package:nai_launcher/presentation/providers/gallery_category_provider.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';

import '../../helpers/gallery_database_sandbox.dart';
import '../../helpers/gallery_folder_notifications.dart';

void main() {
  group('LocalGalleryNotifier readiness barrier & disposal', () {
    test(
      'concurrent getService() callers wait until deferred admissions and '
      'removals finish flushing',
      () async {
        final admissionStarted = Completer<void>();
        final releaseAdmission = Completer<void>();
        final service = _GatedAdmissionService(
          onAdmit: (path) async {
            if (!admissionStarted.isCompleted) {
              admissionStarted.complete();
              await releaseAdmission.future;
            }
            return GalleryIndexAdmission.added;
          },
        );
        final folders = RecordingGalleryFolders();
        final container = ProviderContainer(
          overrides: [
            galleryCategoryNotifierProvider.overrideWith(() => folders),
            galleryServiceProvider.overrideWith(
              () => _StubGalleryService(service),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(localGalleryNotifierProvider.notifier);
        await notifier.addNewlySavedImages([r'G:\gallery\first_deferred.png']);

        var firstCompleted = false;
        var secondCompleted = false;
        final first = notifier.getService().then((value) {
          firstCompleted = true;
          return value;
        });

        await admissionStarted.future;

        // Second caller arrives while first caller is flushing deferred admissions.
        final second = notifier.getService().then((value) {
          secondCompleted = true;
          return value;
        });

        // Another deferred admission arrives mid-flush and must not be stranded.
        final midFlushAdmission = await notifier.addNewlySavedImages([
          r'G:\gallery\mid_flush.png',
        ]);
        expect(midFlushAdmission, GalleryIndexAdmission.deferred);

        await pumpEventQueue();
        expect(firstCompleted, isFalse);
        expect(
          secondCompleted,
          isFalse,
          reason: 'Concurrent getService() must not bypass in-flight deferred flush',
        );

        releaseAdmission.complete();
        final resolved = await Future.wait([first, second]);
        expect(identical(resolved[0], service), isTrue);
        expect(identical(resolved[1], service), isTrue);
        expect(service.admitted, [
          r'G:\gallery\first_deferred.png',
          r'G:\gallery\mid_flush.png',
        ]);
      },
    );

    test(
      'disposing ProviderContainer while initialize() is awaiting service '
      'completes without post-dispose ref or state errors',
      () async {
        final initGate = Completer<void>();
        final service = _GatedAdmissionService();
        final folders = RecordingGalleryFolders();
        final container = ProviderContainer(
          overrides: [
            galleryCategoryNotifierProvider.overrideWith(() => folders),
            galleryServiceProvider.overrideWith(
              () => _StubGalleryService(service, gate: initGate.future),
            ),
          ],
        );

        final notifier = container.read(localGalleryNotifierProvider.notifier);
        final initFuture = notifier.initialize();
        await Future<void>.delayed(Duration.zero);

        container.dispose();
        initGate.complete();

        await expectLater(initFuture, completes);
        await pumpEventQueue();
      },
    );
  });

  group('GalleryAlbumNotifier lifecycle guards', () {
    final sandbox = useGalleryDatabaseSandbox('gallery_album_lifecycle_');

    test(
      'disposing ProviderContainer before initial _load() microtask finishes '
      'does not throw post-dispose state errors',
      () async {
        final container = ProviderContainer();
        final notifier = container.read(galleryAlbumNotifierProvider.notifier);
        container.dispose();
        await expectLater(notifier.whenLoaded(), completes);
        await pumpEventQueue();
      },
    );

    test(
      'disposing ProviderContainer during removeImagesByPaths() does not '
      'read ref or write state after dispose',
      () async {
        final ds = sandbox.dataSource;
        const path = 'gallery/album_item.png';
        final now = DateTime(2026, 6, 10);
        final imageId = await ds.upsertImage(
          filePath: path,
          fileName: 'album_item.png',
          fileSize: 64,
          createdAt: now,
          modifiedAt: now,
        );
        final albumId = await ds.albums.createAlbum(name: 'Disposable');
        await ds.albums.addImagesToAlbum(albumId, [imageId]);

        final container = ProviderContainer();
        final notifier = container.read(galleryAlbumNotifierProvider.notifier);
        await notifier.whenLoaded();

        final removal = notifier.removeImagesByPaths(albumId, [path]);
        container.dispose();

        await expectLater(removal, completion(1));
        await pumpEventQueue();
      },
    );

    test(
      'stale earlier _load() completing after a newer refresh() does not '
      'overwrite fresher albums',
      () async {
        final load1 = Completer<List<GalleryAlbumRecord>>();
        final load2 = Completer<List<GalleryAlbumRecord>>();
        var callCount = 0;
        final mockAlbums = _MockAlbumRepository();
        final mockDataSource = _MockGalleryDataSource();
        when(() => mockDataSource.albums).thenReturn(mockAlbums);
        when(() => mockAlbums.getAlbums()).thenAnswer((_) {
          callCount++;
          return callCount == 1 ? load1.future : load2.future;
        });

        final container = ProviderContainer(
          overrides: [
            galleryAlbumNotifierProvider.overrideWith(
              () => GalleryAlbumNotifier(dataSource: mockDataSource),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(galleryAlbumNotifierProvider.notifier);
        await pumpEventQueue();
        expect(callCount, equals(1));

        final newerRefresh = notifier.refresh();
        expect(callCount, equals(2));

        final freshAlbum = GalleryAlbumRecord(
          id: 'fresh',
          name: 'Fresh Album',
          createdAt: DateTime(2026, 6, 12),
          updatedAt: DateTime(2026, 6, 12),
        );
        final staleAlbum = GalleryAlbumRecord(
          id: 'stale',
          name: 'Stale Album',
          createdAt: DateTime(2026, 6, 11),
          updatedAt: DateTime(2026, 6, 11),
        );

        load2.complete([freshAlbum]);
        await newerRefresh;
        expect(
          container
              .read(galleryAlbumNotifierProvider)
              .albums
              .map((a) => a.id),
          equals(['fresh']),
        );

        load1.complete([staleAlbum]);
        await notifier.whenLoaded();
        await pumpEventQueue();
        expect(
          container
              .read(galleryAlbumNotifierProvider)
              .albums
              .map((a) => a.id),
          equals(['fresh']),
        );
      },
    );
  });
}

class _MockGalleryDataSource extends Mock implements GalleryDataSource {}

class _MockAlbumRepository extends Mock implements GalleryAlbumRepository {}

class _GatedAdmissionService extends Mock implements LocalGalleryService {
  _GatedAdmissionService({this.onAdmit});

  final Future<GalleryIndexAdmission> Function(String path)? onAdmit;
  final List<String> admitted = [];

  @override
  bool get isInitialized => true;

  @override
  int get totalCount => admitted.length;

  @override
  int get filteredCount => admitted.length;

  @override
  FilterCriteria get currentFilter => const FilterCriteria();

  @override
  Future<GalleryIndexAdmission> addNewImageImmediately(
    String filePath, {
    NaiImageMetadata? metadata,
  }) async {
    final result = onAdmit != null
        ? await onAdmit!(filePath)
        : GalleryIndexAdmission.added;
    admitted.add(filePath);
    return result;
  }

  @override
  Future<List<LocalImageRecord>> getPage(int page, {int? pageSize}) async =>
      const [];

  @override
  Future<void> dispose() async {}
}

class _PendingGalleryService extends Mock implements LocalGalleryService {
  @override
  bool get isInitialized => false;
}

class _StubGalleryService extends GalleryService {
  _StubGalleryService(this.service, {this.gate});

  final LocalGalleryService service;
  final Future<void>? gate;
  Future<void>? _initialization;

  @override
  LocalGalleryService build() => _PendingGalleryService();

  @override
  Future<void> ensureInitialized() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    if (gate != null) await gate;
    if (!ref.mounted) return;
    state = service;
  }
}
