import 'dart:async';
import 'dart:io';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/database/datasources/gallery_data_source.dart';
import '../../../core/database/database.dart';
import '../../../core/exceptions/gallery_exceptions.dart';
import '../../../core/utils/app_logger.dart';
import '../../models/gallery/gallery_index_admission.dart';
import '../../models/gallery/local_image_record.dart';
import '../../models/gallery/nai_image_metadata.dart';
import 'gallery_filter_service.dart';
import 'local_gallery_service.dart';
import 'local_gallery_service_impl.dart';

export 'gallery_path_utils.dart';
export 'gallery_scan_coordinator.dart'
    show
        GalleryStartupIndexAction,
        chooseStartupIndexAction,
        shouldRunRefreshIndexScan;
export 'local_gallery_query.dart' show isFavoriteOnlyFastFilter;
export 'local_gallery_service.dart';
export 'local_gallery_service_impl.dart';

part 'unified_gallery_service.g.dart';

@Riverpod(keepAlive: true)
class GalleryService extends _$GalleryService {
  GalleryService({
    LocalGalleryService Function() createService = _createService,
  }) : _create = createService;

  final LocalGalleryService Function() _create;
  LocalGalleryService? _service;
  Future<void>? _initialization;

  @override
  LocalGalleryService build() {
    unawaited(ensureInitialized());
    ref.onDispose(() {
      _service?.dispose();
      _service = null;
      _initialization = null;
    });
    return const _PlaceholderGalleryService();
  }

  Future<void> ensureInitialized() {
    return _initialization ??= Future<void>.microtask(_initializeService);
  }

  static LocalGalleryService _createService() {
    final dataSource = DatabaseManager.instance
        .getDataSource<GalleryDataSource>('gallery');
    if (dataSource == null) {
      throw const GalleryDatabaseException(
        message: 'GalleryDataSource not available',
      );
    }
    return LocalGalleryServiceImpl(
      dataSource: dataSource,
      filterService: GalleryFilterService(dataSource),
    );
  }

  Future<void> _initializeService() async {
    if (!ref.mounted) return;
    try {
      final service = _create();
      _service = service;
      await service.initialize();
      if (!ref.mounted) {
        await service.dispose();
        if (identical(_service, service)) {
          _service = null;
        }
        return;
      }
      state = service;
    } on GalleryPermissionDeniedException catch (error) {
      AppLogger.e('Gallery permission denied', error, null, 'GalleryService');
      if (ref.mounted) {
        state = ErrorGalleryService(error: '无法访问图片文件夹: ${error.message}');
      }
    } on GalleryScanException catch (error) {
      AppLogger.e('Gallery scan failed', error, null, 'GalleryService');
      if (ref.mounted) {
        state = ErrorGalleryService(error: '扫描图片失败: ${error.message}');
      }
    } catch (error) {
      AppLogger.e(
        'Failed to initialize gallery service',
        error,
        null,
        'GalleryService',
      );
      if (ref.mounted) {
        state = ErrorGalleryService(error: '画廊初始化失败: $error');
      }
    } finally {
      if (ref.mounted && state is ErrorGalleryService) {
        await _service?.dispose();
        _service = null;
        _initialization = null;
      }
    }
  }
}

/// Shared forwarding skeleton for unavailable [LocalGalleryService] states
/// (initializing placeholder or terminal initialization error).
abstract class _UnavailableGalleryService implements LocalGalleryService {
  const _UnavailableGalleryService();

  Never _throwUnavailable();

  @override
  bool get isInitialized => false;
  @override
  int get filteredCount => 0;
  @override
  int get totalCount => 0;
  @override
  FilterCriteria get currentFilter => const FilterCriteria();

  @override
  int imageCountInFolder(String path) => _throwUnavailable();
  @override
  Future<List<File>> initialize() => _throwUnavailable();
  @override
  Future<List<LocalImageRecord>> getPage(int page, {int? pageSize}) =>
      _throwUnavailable();
  @override
  Future<LocalGalleryQueryPage> queryPage({
    required int page,
    int pageSize = 50,
    FilterCriteria criteria = const FilterCriteria(),
    bool includeFilePathMatches = false,
  }) => _throwUnavailable();
  @override
  Future<int?> getImageIdByPath(String filePath) => _throwUnavailable();
  @override
  Future<void> applyFilter(FilterCriteria criteria) => _throwUnavailable();
  @override
  Future<bool> toggleFavorite(String filePath) => _throwUnavailable();
  @override
  Future<bool> isFavorite(String filePath) => _throwUnavailable();
  @override
  Future<int> getFavoriteCount() => _throwUnavailable();
  @override
  Future<NaiImageMetadata?> getMetadata(String filePath) => _throwUnavailable();
  @override
  Future<void> refresh({bool scan = true}) => _throwUnavailable();
  @override
  Future<GalleryIndexAdmission> addNewImageImmediately(
    String filePath, {
    NaiImageMetadata? metadata,
  }) => _throwUnavailable();
  @override
  Future<int> removeDeletedImagesImmediately(List<String> filePaths) =>
      _throwUnavailable();
  @override
  Future<void> setSearchQuery(String query) => _throwUnavailable();
  @override
  Future<void> setDateRange(DateTime? start, DateTime? end) =>
      _throwUnavailable();
  @override
  Future<void> setShowFavoritesOnly(bool value) => _throwUnavailable();
  @override
  Future<void> setPageSize(int size) => _throwUnavailable();
  @override
  Future<void> clearFilters() => _throwUnavailable();
  @override
  Future<void> dispose() async {}
  @override
  Future<List<LocalImageRecord>> getRecordsByPaths(List<String> paths) =>
      _throwUnavailable();
  @override
  Future<List<String>> getFilteredImagePaths() => _throwUnavailable();
}

class ErrorGalleryService extends _UnavailableGalleryService {
  const ErrorGalleryService({required this.error});

  final String error;

  @override
  Never _throwUnavailable() => throw GalleryDatabaseException(message: error);
}

class _PlaceholderGalleryService extends _UnavailableGalleryService {
  const _PlaceholderGalleryService();

  @override
  Never _throwUnavailable() => throw const GalleryNotInitializedException(
    message: 'Gallery service is initializing, please wait...',
  );
}
