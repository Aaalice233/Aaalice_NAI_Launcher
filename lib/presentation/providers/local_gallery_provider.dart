import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' hide AsyncError;

import '../../core/cache/gallery_cache_manager.dart';
import '../../core/exceptions/gallery_exceptions.dart';
import '../../core/utils/app_logger.dart';
import '../../data/models/gallery/gallery_index_admission.dart';
import '../../data/models/gallery/local_image_record.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../core/database/datasources/gallery_data_source.dart';
import '../../data/repositories/gallery_folder_repository.dart';
import '../../data/services/gallery/gallery_filter_service.dart';
import '../../data/services/gallery/gallery_stream_scanner.dart';
import '../../data/services/gallery/local_gallery_query.dart';
import '../../data/services/gallery/scan_state_manager.dart';
import '../../data/services/gallery/unified_gallery_service.dart';
import '../../l10n/app_localizations.dart';
import 'gallery_category_provider.dart';

part 'local_gallery_provider.freezed.dart';
part 'local_gallery_provider.g.dart';

enum LocalGalleryErrorCode {
  permissionDenied,
  scanFailed,
  initializationFailed,
  serviceInitializing,
  databaseFailed,
  refreshFailed,
  filterFailed,
  favoriteFailed,
  rebuildFailed,
}

typedef _GalleryPageRead = ({int page, Completer<AsyncError?> done});

class LocalGalleryError {
  const LocalGalleryError(this.code, {this.details});

  final LocalGalleryErrorCode code;
  final String? details;

  String localized(AppLocalizations l10n) {
    final errorDetails = details ?? '';
    return switch (code) {
      LocalGalleryErrorCode.permissionDenied =>
        l10n.localGallery_errorPermissionDenied,
      LocalGalleryErrorCode.scanFailed => l10n.localGallery_errorScanFailed(
        errorDetails,
      ),
      LocalGalleryErrorCode.initializationFailed =>
        l10n.localGallery_errorInitializationFailed(errorDetails),
      LocalGalleryErrorCode.serviceInitializing =>
        l10n.localGallery_errorServiceInitializing,
      LocalGalleryErrorCode.databaseFailed =>
        l10n.localGallery_errorDatabaseFailed(errorDetails),
      LocalGalleryErrorCode.refreshFailed =>
        l10n.localGallery_errorRefreshFailed(errorDetails),
      LocalGalleryErrorCode.filterFailed => l10n.localGallery_errorFilterFailed(
        errorDetails,
      ),
      LocalGalleryErrorCode.favoriteFailed =>
        l10n.localGallery_errorFavoriteFailed(errorDetails),
      LocalGalleryErrorCode.rebuildFailed =>
        l10n.localGallery_errorRebuildFailed(errorDetails),
    };
  }
}

/// 本地画廊状态
@freezed
abstract class LocalGalleryState with _$LocalGalleryState {
  const factory LocalGalleryState({
    /// 当前页显示的记录
    @Default([]) List<LocalImageRecord> currentImages,
    @Default(0) int currentPage,
    @Default(50) int pageSize,
    @Default(false) bool isLoading,
    @Default(false) bool isIndexing,
    @Default(false) bool isPageLoading,

    /// 过滤条件
    @Default(FilterCriteria()) FilterCriteria filterCriteria,

    /// 分组视图
    @Default(false) bool isGroupedView,
    @Default([]) List<LocalImageRecord> groupedImages,
    @Default(false) bool isGroupedLoading,

    /// 后台扫描进度（0-100，null表示未开始）
    double? backgroundScanProgress,

    /// 扫描阶段
    String? scanPhase,

    /// 当前扫描的文件
    String? scanningFile,

    /// 已扫描文件数
    @Default(0) int scannedCount,

    /// 总文件数
    @Default(0) int totalScanCount,

    /// 是否正在重建索引
    @Default(false) bool isRebuildingIndex,

    /// 错误信息
    LocalGalleryError? error,

    /// 首次索引时检测到的图片数量
    int? firstTimeIndexCount,

    /// 过滤后的总数
    @Default(0) int filteredCount,

    /// 所有文件总数
    @Default(0) int totalCount,

    /// 总页数
    @Default(0) int totalPages,

    /// 是否已初始化
    @Default(false) bool isInitialized,
  }) = _LocalGalleryState;

  const LocalGalleryState._();

  /// 是否有过滤条件
  bool get hasFilters => filterCriteria.hasFilters;

  bool get pageNeedsRetry =>
      isInitialized &&
      !isLoading &&
      (hasFilters ? filteredCount : totalCount) > 0 &&
      (currentImages.isEmpty || error != null);

  /// 是否可以加载更多
  bool get canLoadMore => currentPage < totalPages - 1;

  /// 是否是第一页
  bool get isFirstPage => currentPage == 0;

  /// 是否是最后一页
  bool get isLastPage => currentPage >= totalPages - 1;
}

/// 本地画廊 Notifier（使用统一服务层）
///
/// 职责：
/// 1. 管理 UI 状态
/// 2. 调用统一服务层执行业务逻辑
/// 3. 处理错误并转换为友好的错误消息
@Riverpod(keepAlive: true)
class LocalGalleryNotifier extends _$LocalGalleryNotifier {
  LocalGalleryState? _cachedState;
  LocalGalleryService? _service;
  Future<LocalGalleryService>? _serviceFuture;
  Future<void>? _initialization;
  Future<int>? _favoriteCountLoad;
  DateTime? _lastSynchronizedAt;
  int _filterRequestSerial = 0;
  _GalleryPageRead? _pageRead;
  int _groupRequestSerial = 0;
  final Set<String> _hydratedGroupedKeys = <String>{};
  final Map<String, String> _pendingGroupedHydration = <String, String>{};
  bool _groupedHydrationScheduled = false;
  static const int _initialGroupedHydrationWindow = 60;
  static const int _groupedHydrationBatchSize = 48;
  final Map<String, String> _deferredAdmissions = {};
  final Map<String, String> _deferredRemovals = {};

  DateTime? get lastSynchronizedAt => _lastSynchronizedAt;

  @override
  LocalGalleryState build() {
    ref.onDispose(() {
      _finishPageRead();
      _serviceFuture = null;
      _initialization = null;
      _favoriteCountLoad = null;
    });
    if (_cachedState != null) return _cachedState!;
    return const LocalGalleryState();
  }

  void _setState(LocalGalleryState newState) {
    if (!ref.mounted) return;
    _cachedState = newState;
    state = newState;
  }

  /// 获取共享服务实例，所有调用方等待同一个初始化与延迟变更冲刷完成的 Future。
  Future<LocalGalleryService> getService() {
    final cached = _service;
    if (cached != null) return Future<LocalGalleryService>.value(cached);
    final pending = _serviceFuture;
    if (pending != null) return pending;

    late final Future<LocalGalleryService> operation;
    operation = _prepareService().whenComplete(() {
      if (_service == null && identical(_serviceFuture, operation)) {
        _serviceFuture = null;
      }
    });
    _serviceFuture = operation;
    return operation;
  }

  Future<LocalGalleryService> _prepareService() async {
    if (!ref.mounted) {
      throw StateError('LocalGalleryNotifier disposed before service init');
    }
    await ref.read(galleryServiceProvider.notifier).ensureInitialized();
    if (!ref.mounted) {
      throw StateError('LocalGalleryNotifier disposed during service init');
    }
    final service = ref.read(galleryServiceProvider);
    if (service is ErrorGalleryService) {
      throw GalleryDatabaseException(
        message: 'Gallery service initialization failed: ${service.error}',
      );
    }
    if (!service.isInitialized) {
      throw const GalleryDatabaseException(
        message: 'Gallery service initialization completed without readiness',
      );
    }
    while (_deferredAdmissions.isNotEmpty || _deferredRemovals.isNotEmpty) {
      if (!ref.mounted) {
        throw StateError('LocalGalleryNotifier disposed during deferred flush');
      }
      await _flushDeferredAdmissions(service);
      if (!ref.mounted) {
        throw StateError('LocalGalleryNotifier disposed during deferred flush');
      }
      await _flushDeferredRemovals(service);
    }
    if (!ref.mounted) {
      throw StateError('LocalGalleryNotifier disposed before service ready');
    }
    _service = service;
    return service;
  }

  /// 服务就绪前保存的新图在这里补收录，已被枚举收进去的会返回 alreadyIndexed。
  Future<void> _flushDeferredAdmissions(LocalGalleryService service) async {
    if (_deferredAdmissions.isEmpty) return;

    // 先取空再逐张收录，并发进来的 getService() 不会重复补收录同一批路径。
    final filePaths = _deferredAdmissions.values.toList(growable: false);
    _deferredAdmissions.clear();

    var addedCount = 0;
    for (final filePath in filePaths) {
      try {
        final result = await service.addNewImageImmediately(filePath);
        if (result == GalleryIndexAdmission.added) addedCount++;
      } catch (e) {
        AppLogger.e(
          '[AddNewImages] Failed to admit deferred image: $filePath',
          e,
          null,
          'LocalGalleryNotifier',
        );
      }
    }
    if (addedCount > 0) GalleryCacheManager().invalidateStatistics();
    if (!ref.mounted) return;
    await _updateFolders(service, filePaths);
  }

  /// 在途的初始化枚举可能早于删除，服务就绪后按磁盘现状再移除一次。
  Future<void> _flushDeferredRemovals(LocalGalleryService service) async {
    if (_deferredRemovals.isEmpty) return;

    final filePaths = _deferredRemovals.values.toList(growable: false);
    _deferredRemovals.clear();
    try {
      await service.removeDeletedImagesImmediately(filePaths);
      if (!ref.mounted) return;
      await _updateFolders(service, filePaths);
    } catch (e, stackTrace) {
      AppLogger.e(
        '[RemoveDeletedImages] Failed to apply deferred removals',
        e,
        stackTrace,
        'LocalGalleryNotifier',
      );
    }
  }

  // ============================================================
  // 初始化
  // ============================================================

  /// 初始化画廊
  ///
  /// 1. 初始化服务
  /// 2. 加载首页数据
  /// 3. 在后台执行索引扫描
  Future<void> initialize() {
    if (state.isInitialized && state.error == null) {
      return Future<void>.value();
    }
    final active = _initialization;
    if (active != null) return active;

    late final Future<void> operation;
    operation = _initialize().whenComplete(() {
      if ((!ref.mounted || state.error != null) &&
          identical(_initialization, operation)) {
        _initialization = null;
      }
    });
    _initialization = operation;
    return operation;
  }

  Future<void> _initialize() async {
    if (!ref.mounted) return;
    _setState(
      state.copyWith(
        isLoading: true,
        isIndexing: true,
        isPageLoading: true,
        error: null,
      ),
    );

    try {
      final service = await getService();
      if (!ref.mounted) return;

      // 检测是否为首次大量索引
      final totalCount = service.totalCount;
      final filteredCount = service.filteredCount;
      final isServiceInitialized = service.isInitialized;

      // 【调试日志】追踪计数问题
      AppLogger.d(
        'Gallery init: total=$totalCount, filtered=$filteredCount, '
            'isInitialized=$isServiceInitialized, serviceType=${service.runtimeType}',
        'LocalGalleryNotifier',
      );

      final firstTimeIndexCount = totalCount > 10000 ? totalCount : null;

      _setState(
        state.copyWith(
          totalCount: totalCount,
          filteredCount: service.filteredCount,
          firstTimeIndexCount: firstTimeIndexCount,
          isLoading: false,
          isInitialized: true,
        ),
      );

      // 加载首页
      await loadPage(0);
      if (!ref.mounted) return;

      // 后台扫描（通过服务层自动处理）
      _setState(state.copyWith(isIndexing: false, isPageLoading: false));
      _lastSynchronizedAt = DateTime.now();
    } on GalleryPermissionDeniedException catch (e) {
      if (!ref.mounted) return;
      AppLogger.e('Gallery permission denied', e, null, 'LocalGalleryNotifier');
      _setState(
        state.copyWith(
          error: const LocalGalleryError(
            LocalGalleryErrorCode.permissionDenied,
          ),
          isLoading: false,
          isIndexing: false,
          isPageLoading: false,
        ),
      );
    } on GalleryScanException catch (e) {
      if (!ref.mounted) return;
      AppLogger.e('Gallery scan failed', e, null, 'LocalGalleryNotifier');
      _setState(
        state.copyWith(
          error: LocalGalleryError(
            LocalGalleryErrorCode.scanFailed,
            details: e.message,
          ),
          isLoading: false,
          isIndexing: false,
          isPageLoading: false,
        ),
      );
    } catch (e) {
      if (!ref.mounted) return;
      AppLogger.e(
        'Failed to initialize gallery',
        e,
        null,
        'LocalGalleryNotifier',
      );
      _setState(
        state.copyWith(
          error: LocalGalleryError(
            LocalGalleryErrorCode.initializationFailed,
            details: '$e',
          ),
          isLoading: false,
          isIndexing: false,
          isPageLoading: false,
        ),
      );
    }
  }

  // ============================================================
  // 数据加载
  // ============================================================

  /// 加载指定页面
  ///
  /// [page] 页码（从0开始）
  /// [showLoading] 是否显示加载状态
  Future<void> loadPage(int page, {bool showLoading = true}) async {
    if (!state.isInitialized) {
      AppLogger.w(
        'Gallery not initialized, cannot load page',
        'LocalGalleryNotifier',
      );
      return;
    }

    await _startPageRead(page, showLoading: showLoading);
  }

  Future<AsyncError?> _startPageRead(int page, {bool showLoading = false}) {
    final previous = _pageRead;
    final request = (page: page, done: Completer<AsyncError?>());
    _pageRead = request;
    // 删除调用方也在等这次读取，要让它拿到最终生效的页。
    previous?.done.complete(request.done.future);
    if (showLoading) _setState(state.copyWith(isLoading: true));
    unawaited(_loadRequestedPage(request));
    return request.done.future;
  }

  void _finishPageRead([AsyncError? failure]) {
    final request = _pageRead;
    _pageRead = null;
    request?.done.complete(failure);
  }

  Future<LocalGalleryState> settledPage() async {
    var request = _pageRead;
    while (request != null) {
      await request.done.future;
      request = _pageRead;
    }
    return state;
  }

  Future<void> _loadRequestedPage(_GalleryPageRead request) async {
    AsyncError? failure;
    try {
      final service = await getService();
      if (!ref.mounted || request != _pageRead) return;
      await _readPage(service, request);
    } catch (error, stackTrace) {
      if (!ref.mounted || request != _pageRead) return;
      failure = AsyncError(error, stackTrace);
      AppLogger.e(
        'Failed to load page ${request.page}: ${error.runtimeType}',
        null,
        stackTrace,
        'LocalGalleryNotifier',
      );
      _setState(
        state.copyWith(
          error: switch (error) {
            GalleryNotInitializedException() => const LocalGalleryError(
              LocalGalleryErrorCode.serviceInitializing,
            ),
            _ => LocalGalleryError(
              LocalGalleryErrorCode.databaseFailed,
              details: error.runtimeType.toString(),
            ),
          },
          isLoading: false,
          isPageLoading: false,
        ),
      );
    } finally {
      if (request == _pageRead) _finishPageRead(failure);
    }
  }

  Future<void> _readPage(
    LocalGalleryService service,
    _GalleryPageRead request,
  ) async {
    if (!ref.mounted || request != _pageRead) return;
    final pageSize = state.pageSize;
    final totalItems = state.hasFilters
        ? service.filteredCount
        : service.totalCount;
    final totalPages = (totalItems / pageSize).ceil();
    final lastPage = totalPages > 0 ? totalPages - 1 : 0;
    var page = request.page.clamp(0, lastPage);
    var records = await service.getPage(page, pageSize: pageSize);
    if (!ref.mounted || request != _pageRead) return;
    if (records.isEmpty && page > 0 && page != lastPage) {
      final fallback = await service.getPage(lastPage, pageSize: pageSize);
      if (!ref.mounted || request != _pageRead) return;
      if (fallback.isNotEmpty) {
        page = lastPage;
        records = fallback;
      }
    }
    if (!ref.mounted || request != _pageRead) return;
    _setState(
      state.copyWith(
        currentImages: records,
        currentPage: page,
        error: null,
        totalPages: totalPages,
        filteredCount: service.filteredCount,
        totalCount: service.totalCount,
        isLoading: false,
        isPageLoading: false,
      ),
    );
  }

  /// 加载下一页
  Future<void> loadNextPage() async {
    final page = _pageRead?.page ?? state.currentPage;
    if (page < state.totalPages - 1) await loadPage(page + 1);
  }

  /// 加载上一页
  Future<void> loadPreviousPage() async {
    final page = _pageRead?.page ?? state.currentPage;
    if (page > 0) await loadPage(page - 1);
  }

  /// 刷新画廊
  ///
  /// 执行增量扫描，更新文件列表和索引
  Future<void> refresh({bool scan = true}) async {
    if (!ref.mounted) return;
    _setState(state.copyWith(isLoading: true, error: null));
    if (!state.isInitialized) {
      // 共享服务已被别处初始化时，页面初始化只读它的内存列表，还得真正刷一次磁盘。
      final serviceWasReady = ref.read(galleryServiceProvider).isInitialized;
      await initialize();
      if (!ref.mounted || !serviceWasReady || !state.isInitialized) return;
    }

    try {
      final service = await getService();
      if (!ref.mounted) return;
      await service.refresh(scan: scan);
      if (!ref.mounted) return;

      // 重新应用当前过滤
      await service.applyFilter(state.filterCriteria);
      if (!ref.mounted) return;

      _setState(
        state.copyWith(
          totalCount: service.totalCount,
          filteredCount: service.filteredCount,
          isLoading: false,
        ),
      );

      await _reloadView(_pageRead?.page ?? state.currentPage);
      if (!ref.mounted) return;
      _favoriteCountLoad = null;
      _lastSynchronizedAt = DateTime.now();
    } on GalleryScanException catch (e) {
      if (!ref.mounted) return;
      _setState(
        state.copyWith(
          error: LocalGalleryError(
            LocalGalleryErrorCode.refreshFailed,
            details: e.message,
          ),
          isLoading: false,
        ),
      );
    } catch (e) {
      if (!ref.mounted) return;
      _setState(
        state.copyWith(
          error: LocalGalleryError(
            LocalGalleryErrorCode.refreshFailed,
            details: '$e',
          ),
          isLoading: false,
        ),
      );
    }
  }

  /// 添加新生成的图像到画廊（即时显示优化）
  ///
  /// 用于图像生成后即时显示新保存的图像，不触发全量扫描
  ///
  /// [filePaths] 新图像的文件路径列表
  ///
  /// 返回本批路径中最坏的一项结果，调用方据此决定是否需要全量重扫
  Future<GalleryIndexAdmission> addNewlySavedImages(
    List<String> filePaths,
  ) async {
    if (filePaths.isEmpty) return GalleryIndexAdmission.alreadyIndexed;

    final service = _service;
    // 服务未就绪时收录一张新图要先枚举整个根目录，代价远大于收益；
    // 在途枚举可能已经越过这些文件，所以登记路径等服务就绪后补收录。
    if (service == null) {
      for (final filePath in filePaths) {
        _deferredAdmissions[galleryFilePathKey(filePath)] = filePath;
      }
      return GalleryIndexAdmission.deferred;
    }

    final admission = await _admitImmediately(service, filePaths);
    if (!ref.mounted) return admission;
    await _updateFolders(service, filePaths);
    return admission;
  }

  Future<void> _updateFolders(
    LocalGalleryService service,
    List<String> paths,
  ) {
    if (!ref.mounted) return Future<void>.value();
    return ref
        .read(galleryCategoryNotifierProvider.notifier)
        .updateForImagePaths(paths, service.imageCountInFolder);
  }

  /// 文件已从磁盘删掉后调用：直接移出列表，不为几张图重新枚举整个图库根目录。
  Future<void> removeDeletedImages(List<String> filePaths) async {
    if (filePaths.isEmpty) return;

    final service = _service;
    if (service == null) {
      for (final filePath in filePaths) {
        final key = galleryFilePathKey(filePath);
        _deferredAdmissions.remove(key);
        _deferredRemovals[key] = filePath;
      }
      return;
    }

    final keys = filePaths.map(galleryFilePathKey).toSet();
    bool removed(LocalImageRecord image) =>
        keys.contains(galleryFilePathKey(image.path));
    final visible =
        state.currentImages.any(removed) || state.groupedImages.any(removed);
    if (visible) {
      _finishPageRead();
      ++_groupRequestSerial;
    }
    var mustReload = true;
    try {
      final count = await service.removeDeletedImagesImmediately(filePaths);
      mustReload = count > 0 || visible;
    } finally {
      if (ref.mounted) {
        await Future.wait([
          _updateFolders(service, filePaths),
          if (mustReload) _refreshAfterRemoval(service, removed),
        ]);
      }
    }
  }

  Future<void> _refreshAfterRemoval(
    LocalGalleryService service,
    bool Function(LocalImageRecord) removed,
  ) async {
    if (!ref.mounted) return;
    _favoriteCountLoad = null;
    final count = state.hasFilters ? service.filteredCount : service.totalCount;
    ++_groupRequestSerial;
    final totalPages = (count / state.pageSize).ceil();
    final page = totalPages == 0
        ? 0
        : state.currentPage.clamp(0, totalPages - 1);
    final images = page == state.currentPage && count > 0
        ? state.currentImages.where((image) => !removed(image)).toList()
        : <LocalImageRecord>[];
    _setState(
      state.copyWith(
        totalCount: service.totalCount,
        filteredCount: service.filteredCount,
        totalPages: totalPages,
        currentPage: page,
        currentImages: images,
        groupedImages: count == 0
            ? []
            : state.groupedImages.where((image) => !removed(image)).toList(),
        isLoading: count > 0 && images.isEmpty && state.isInitialized,
        isPageLoading: false,
        isGroupedLoading: count > 0 && state.isGroupedLoading,
        error: null,
      ),
    );
    if (count == 0) {
      _finishPageRead();
      return;
    }
    if (!ref.mounted || !state.isInitialized) return;
    final failure = await _startPageRead(page);
    if (!ref.mounted) return;
    if (state.isGroupedView) await _loadGroupedImages();
    if (failure != null) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }

  Future<GalleryIndexAdmission> _admitImmediately(
    LocalGalleryService service,
    List<String> filePaths,
  ) async {
    var admission = GalleryIndexAdmission.excluded;
    var anyIndexed = false;
    var addedCount = 0;

    try {
      for (final filePath in filePaths) {
        // 尝试即时添加新图像（不等待扫描）
        final result = await service.addNewImageImmediately(filePath);
        if (result == GalleryIndexAdmission.added) addedCount++;
        if (result.isIndexed) anyIndexed = true;
        admission = admission.merge(result);
      }

      if (addedCount > 0) {
        AppLogger.i(
          '[AddNewImages] Added $addedCount new images immediately',
          'LocalGalleryNotifier',
        );

        if (!ref.mounted) return admission;
        // 更新状态计数
        _setState(
          state.copyWith(
            totalCount: service.totalCount,
            filteredCount: service.filteredCount,
          ),
        );
      }

      if (!ref.mounted) return admission;
      // 扫描器抢先收录时同样要重取，否则开着图库会看不到新图。
      final page = _pageRead?.page ?? state.currentPage;
      if (anyIndexed &&
          state.isInitialized &&
          (state.isGroupedView || state.currentPage == 0 || page == 0)) {
        await _reloadView(page);
      }
    } catch (e) {
      AppLogger.e(
        '[AddNewImages] Failed to add new images',
        e,
        null,
        'LocalGalleryNotifier',
      );
      return GalleryIndexAdmission.failed;
    } finally {
      if (addedCount > 0) GalleryCacheManager().invalidateStatistics();
    }

    return admission;
  }

  // ============================================================
  // 过滤和搜索
  // ============================================================

  Future<void> setSearchQuery(String query) async {
    final criteria = state.filterCriteria;
    if (criteria.searchQuery == query) return;

    _setState(
      state.copyWith(
        filterCriteria: criteria.copyWith(searchQuery: query),
        currentPage: 0,
      ),
    );

    await _applyFilters();
  }

  Future<void> setSelectedTags(List<String> tags) async {
    final normalizedTags = _normalizeSelectedTags(tags);
    final criteria = state.filterCriteria;
    if (_sameStringList(criteria.selectedTags, normalizedTags)) return;

    _setState(
      state.copyWith(
        filterCriteria: criteria.copyWith(selectedTags: normalizedTags),
        currentPage: 0,
      ),
    );

    await _applyFilters();
  }

  Future<void> addSelectedTags(
    List<String> tags, {
    bool clearSearchQuery = false,
  }) async {
    final criteria = state.filterCriteria;
    final nextTags = _normalizeSelectedTags([
      ...criteria.selectedTags,
      ...tags,
    ]);

    if (_sameStringList(criteria.selectedTags, nextTags) &&
        (!clearSearchQuery || criteria.searchQuery.isEmpty)) {
      return;
    }

    _setState(
      state.copyWith(
        filterCriteria: criteria.copyWith(
          searchQuery: clearSearchQuery ? '' : criteria.searchQuery,
          selectedTags: nextTags,
        ),
        currentPage: 0,
      ),
    );

    await _applyFilters();
  }

  Future<void> removeSelectedTag(String tag) async {
    final normalizedTag = _normalizeTagKey(tag);
    if (normalizedTag.isEmpty) return;

    final criteria = state.filterCriteria;
    final nextTags = criteria.selectedTags
        .where((item) => _normalizeTagKey(item) != normalizedTag)
        .toList(growable: false);
    if (_sameStringList(criteria.selectedTags, nextTags)) return;

    _setState(
      state.copyWith(
        filterCriteria: criteria.copyWith(selectedTags: nextTags),
        currentPage: 0,
      ),
    );

    await _applyFilters();
  }

  Future<void> setDateRange(DateTime? start, DateTime? end) async {
    final criteria = state.filterCriteria;
    if (criteria.dateStart == start && criteria.dateEnd == end) return;

    _setState(
      state.copyWith(
        filterCriteria: criteria.copyWith(dateStart: start, dateEnd: end),
        currentPage: 0,
      ),
    );

    await _applyFilters();
  }

  Future<void> setShowFavoritesOnly(bool value) async {
    final criteria = state.filterCriteria;
    if (criteria.showFavoritesOnly == value) return;

    _setState(
      state.copyWith(
        filterCriteria: criteria.copyWith(showFavoritesOnly: value),
        currentPage: 0,
      ),
    );

    await _applyFilters();
  }

  Future<void> setPageSize(int size) async {
    if (state.pageSize == size) return;

    _setState(state.copyWith(pageSize: size, currentPage: 0));

    // 更新服务层的分页大小
    try {
      final service = await getService();
      if (!ref.mounted) return;
      await service.setPageSize(size);
    } catch (e) {
      if (!ref.mounted) return;
      AppLogger.d(
        'Failed to update gallery service page size: $e',
        'LocalGallery',
      );
    }

    if (!ref.mounted) return;
    await loadPage(0);
  }

  Future<void> setFilterModel(String? model) async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.copyWith(
          filterModel: model,
          clearFilterModel: model == null,
        ),
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  Future<void> setFilterSampler(String? sampler) async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.copyWith(
          filterSampler: sampler,
          clearFilterSampler: sampler == null,
        ),
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  Future<void> setFilterSteps(int? min, int? max) async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.copyWith(
          filterMinSteps: min,
          filterMaxSteps: max,
          clearFilterMinSteps: min == null,
          clearFilterMaxSteps: max == null,
        ),
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  Future<void> setFilterCfg(double? min, double? max) async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.copyWith(
          filterMinCfg: min,
          filterMaxCfg: max,
          clearFilterMinCfg: min == null,
          clearFilterMaxCfg: max == null,
        ),
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  Future<void> setFilterResolution(String? resolution) async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.copyWith(
          filterResolution: resolution,
          clearFilterResolution: resolution == null,
        ),
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  Future<void> setDimensionRange({
    int? minWidth,
    int? minHeight,
    int? maxWidth,
    int? maxHeight,
  }) async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.copyWith(
          minWidth: minWidth,
          minHeight: minHeight,
          maxWidth: maxWidth,
          maxHeight: maxHeight,
          clearMinWidth: minWidth == null,
          clearMinHeight: minHeight == null,
          clearMaxWidth: maxWidth == null,
          clearMaxHeight: maxHeight == null,
        ),
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  Future<void> setFileSizeRange({int? minBytes, int? maxBytes}) async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.copyWith(
          minFileSize: minBytes,
          maxFileSize: maxBytes,
          clearMinFileSize: minBytes == null,
          clearMaxFileSize: maxBytes == null,
        ),
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  Future<void> setMetadataStatuses(List<String> statuses) async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.copyWith(
          metadataStatuses: statuses,
        ),
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  /// 设置选中的分类
  ///
  /// [categoryId] 分类ID（null表示全部）
  /// [categoryFolderPath] 分类的文件夹路径
  Future<void> setSelectedCategory(
    String? categoryId,
    String? categoryFolderPath, {
    bool refreshFiles = false,
  }) async {
    final criteria = state.filterCriteria;

    // 检查是否有变化
    if (criteria.categoryId == categoryId &&
        criteria.categoryFolderPath == categoryFolderPath) {
      return;
    }

    _setState(
      state.copyWith(
        filterCriteria: criteria.copyWith(
          categoryId: categoryId,
          categoryFolderPath: categoryFolderPath,
          clearCategoryId: categoryId == null,
          clearCategoryFolderPath: categoryFolderPath == null,
        ),
        currentPage: 0,
      ),
    );

    if (refreshFiles) {
      await refresh(scan: false);
    } else {
      await _applyFilters();
    }
  }

  /// 设置选中的相簿
  ///
  /// [albumId] 相簿ID（null 表示取消相簿过滤）；'favorites' 表示收藏相簿。
  Future<void> setSelectedAlbum(String? albumId) async {
    final criteria = state.filterCriteria;

    if (criteria.albumId == albumId) return;

    _setState(
      state.copyWith(
        filterCriteria: criteria.copyWith(
          albumId: albumId,
          clearAlbumId: albumId == null,
        ),
        currentPage: 0,
      ),
    );

    await _applyFilters();
  }

  /// 设置分组视图
  Future<void> setGroupedView(bool value) async {
    if (!value) {
      ++_groupRequestSerial;
      _clearGroupedHydrationState();
    }
    _setState(state.copyWith(isGroupedView: value, isGroupedLoading: false));
    if (value) {
      await _loadGroupedImages();
    } else {
      await _applyFilters();
    }
  }

  void _clearGroupedHydrationState() {
    _hydratedGroupedKeys.clear();
    _pendingGroupedHydration.clear();
    _groupedHydrationScheduled = false;
  }

  /// Lazily schedules rich record hydration for a visible grouped-view item.
  /// Repeated calls for already-hydrated or queued items are O(1) no-ops.
  void ensureGroupedRecordHydrated(String filePath) {
    if (!ref.mounted || !state.isGroupedView) return;
    final key = galleryFilePathKey(filePath);
    if (_hydratedGroupedKeys.contains(key) ||
        _pendingGroupedHydration.containsKey(key)) {
      return;
    }
    _pendingGroupedHydration[key] = filePath;
    if (_groupedHydrationScheduled) return;
    _groupedHydrationScheduled = true;
    final request = _groupRequestSerial;
    Future<void>.microtask(() => _flushGroupedHydration(request));
  }

  /// Hydrates a specific window of grouped-view paths on demand (e.g. after
  /// scrolling or jumping to a date group).
  Future<void> hydrateGroupedPaths(Iterable<String> filePaths) async {
    if (!ref.mounted || !state.isGroupedView) return;
    final request = _groupRequestSerial;
    final toHydrate = <String>[];
    final requestedKeys = <String>[];
    for (final path in filePaths) {
      final key = galleryFilePathKey(path);
      if (_hydratedGroupedKeys.contains(key)) continue;
      _pendingGroupedHydration.remove(key);
      _hydratedGroupedKeys.add(key);
      requestedKeys.add(key);
      toHydrate.add(path);
    }
    if (toHydrate.isEmpty) return;

    try {
      final service = await getService();
      if (!ref.mounted || request != _groupRequestSerial || !state.isGroupedView) {
        return;
      }
      final hydrated = await service.getRecordsByPaths(toHydrate);
      if (!ref.mounted || request != _groupRequestSerial || !state.isGroupedView) {
        return;
      }
      _mergeHydratedGroupedRecords(hydrated);
    } catch (e) {
      for (final key in requestedKeys) {
        _hydratedGroupedKeys.remove(key);
      }
      AppLogger.w(
        'Failed to hydrate grouped image window: $e',
        'LocalGalleryNotifier',
      );
    }
  }

  Future<void> _flushGroupedHydration(int request) async {
    _groupedHydrationScheduled = false;
    if (!ref.mounted || request != _groupRequestSerial || !state.isGroupedView) {
      _pendingGroupedHydration.clear();
      return;
    }
    if (_pendingGroupedHydration.isEmpty) return;

    final batchEntries = _pendingGroupedHydration.entries
        .take(_groupedHydrationBatchSize)
        .toList(growable: false);
    for (final entry in batchEntries) {
      _pendingGroupedHydration.remove(entry.key);
    }
    final batchPaths = [for (final entry in batchEntries) entry.value];

    await hydrateGroupedPaths(batchPaths);

    if (ref.mounted &&
        request == _groupRequestSerial &&
        state.isGroupedView &&
        _pendingGroupedHydration.isNotEmpty &&
        !_groupedHydrationScheduled) {
      _groupedHydrationScheduled = true;
      Future<void>.microtask(() => _flushGroupedHydration(request));
    }
  }

  void _mergeHydratedGroupedRecords(List<LocalImageRecord> hydrated) {
    if (hydrated.isEmpty || state.groupedImages.isEmpty) return;
    final byKey = <String, LocalImageRecord>{
      for (final record in hydrated) galleryFilePathKey(record.path): record,
    };
    var changed = false;
    final next = List<LocalImageRecord>.generate(state.groupedImages.length, (
      index,
    ) {
      final current = state.groupedImages[index];
      final updated = byKey[galleryFilePathKey(current.path)];
      if (updated == null || updated == current) return current;
      changed = true;
      return updated;
    }, growable: false);
    if (changed) {
      _setState(state.copyWith(groupedImages: next));
    }
  }

  Future<void> _reloadView(int page) async {
    if (state.isGroupedView) {
      await _loadGroupedImages();
    } else {
      await loadPage(page, showLoading: false);
    }
  }

  Future<void> _loadGroupedImages() async {
    if (!ref.mounted) return;
    final request = ++_groupRequestSerial;
    _clearGroupedHydrationState();
    _setState(state.copyWith(isGroupedLoading: true));
    try {
      final service = await getService();
      if (!ref.mounted || request != _groupRequestSerial) return;

      if (service is GroupedGallerySummarySource) {
        final summaries = await (service as GroupedGallerySummarySource)
            .getGroupedImageSummaries();
        if (!ref.mounted || request != _groupRequestSerial) return;
        if (summaries.isEmpty) {
          _setState(
            state.copyWith(
              groupedImages: const [],
              isGroupedLoading: false,
              error: null,
            ),
          );
          return;
        }

        // Hydrate only the initial visible window eagerly; remaining groups
        // keep their exact order/counts/modifiedAt from listing stats and
        // hydrate rich records lazily as they become visible.
        final initialCount = min(
          _initialGroupedHydrationWindow,
          summaries.length,
        );
        final initialPaths = [
          for (var i = 0; i < initialCount; i++) summaries[i].path,
        ];
        final hydratedInitial = await service.getRecordsByPaths(initialPaths);
        if (!ref.mounted || request != _groupRequestSerial) return;

        final hydratedByKey = <String, LocalImageRecord>{
          for (final record in hydratedInitial)
            galleryFilePathKey(record.path): record,
        };
        for (final path in initialPaths) {
          _hydratedGroupedKeys.add(galleryFilePathKey(path));
        }

        final merged = List<LocalImageRecord>.generate(summaries.length, (
          index,
        ) {
          if (index >= initialCount) return summaries[index];
          final summary = summaries[index];
          return hydratedByKey[galleryFilePathKey(summary.path)] ?? summary;
        }, growable: false);

        _setState(
          state.copyWith(
            groupedImages: merged,
            isGroupedLoading: false,
            error: null,
          ),
        );
        return;
      }

      // Fallback for test doubles implementing only LocalGalleryService.getPage.
      final allRecords = <LocalImageRecord>[];
      const batchSize = 100;
      var page = 0;
      while (true) {
        final records = await service.getPage(page, pageSize: batchSize);
        if (!ref.mounted || request != _groupRequestSerial) return;
        if (records.isEmpty) break;
        allRecords.addAll(records);
        if (records.length < batchSize) break;
        page++;
      }

      if (!ref.mounted || request != _groupRequestSerial) return;
      _setState(
        state.copyWith(
          groupedImages: allRecords,
          isGroupedLoading: false,
          error: null,
        ),
      );
    } catch (e) {
      if (!ref.mounted || request != _groupRequestSerial) return;
      AppLogger.e(
        'Failed to load grouped images',
        e,
        null,
        'LocalGalleryNotifier',
      );
      _setState(state.copyWith(isGroupedLoading: false));
    }
  }

  Future<void> clearFiltersWithinScope() async {
    _setState(
      state.copyWith(
        filterCriteria: state.filterCriteria.browsingScope,
        currentPage: 0,
      ),
    );
    await _applyFilters();
  }

  /// 应用过滤条件
  Future<void> _applyFilters() async {
    try {
      final service = await getService();
      if (!ref.mounted) return;
      final criteria = state.filterCriteria;
      final requestSerial = ++_filterRequestSerial;

      // 【调试】记录过滤条件详情
      AppLogger.d(
        'Applying filters: hasFilters=${criteria.hasFilters}, search="${criteria.searchQuery}", '
            'dateStart=${criteria.dateStart}, dateEnd=${criteria.dateEnd}, favOnly=${criteria.showFavoritesOnly}, '
            'tags=${criteria.selectedTags}, model=${criteria.filterModel}, sampler=${criteria.filterSampler}, '
            'steps=${criteria.filterMinSteps}-${criteria.filterMaxSteps}, cfg=${criteria.filterMinCfg}-${criteria.filterMaxCfg}, '
            'res=${criteria.filterResolution}, width=${criteria.minWidth}-${criteria.maxWidth}, '
            'height=${criteria.minHeight}-${criteria.maxHeight}, fileSize=${criteria.minFileSize}-${criteria.maxFileSize}, '
            'metaStatuses=${criteria.metadataStatuses}',
        'LocalGalleryNotifier',
      );

      await service.applyFilter(criteria);
      if (!ref.mounted) return;

      if (requestSerial != _filterRequestSerial ||
          state.filterCriteria != criteria) {
        AppLogger.d(
          'Ignoring stale filter result: search="${criteria.searchQuery}", tags=${criteria.selectedTags}',
          'LocalGalleryNotifier',
        );
        return;
      }

      // 【调试】记录过滤结果
      AppLogger.d(
        'Filter result: total=${service.totalCount}, filtered=${service.filteredCount}, '
            'currentFilter=${service.currentFilter.hasFilters}',
        'LocalGalleryNotifier',
      );

      _setState(
        state.copyWith(
          filteredCount: service.filteredCount,
          totalCount: service.totalCount,
        ),
      );

      if (state.isGroupedView) {
        await _loadGroupedImages();
      } else {
        await loadPage(0);
      }
    } on GalleryFilterException catch (e) {
      if (!ref.mounted) return;
      AppLogger.e('Filter failed', e, null, 'LocalGalleryNotifier');
      _setState(
        state.copyWith(
          error: LocalGalleryError(
            LocalGalleryErrorCode.filterFailed,
            details: e.message,
          ),
        ),
      );
    } catch (e) {
      if (!ref.mounted) return;
      AppLogger.e('Failed to apply filters', e, null, 'LocalGalleryNotifier');
    }
  }

  // ============================================================
  // 收藏
  // ============================================================

  Future<bool> toggleFavorite(String filePath) async {
    try {
      final service = await getService();
      if (!ref.mounted) return false;
      final isFav = await service.toggleFavorite(filePath);
      if (!ref.mounted) return isFav;
      final targetKey = galleryFilePathKey(filePath);

      // 更新当前页与分组视图显示
      final updatedImages = state.currentImages.map((record) {
        if (galleryFilePathKey(record.path) == targetKey) {
          return record.copyWith(isFavorite: isFav);
        }
        return record;
      }).toList();
      final updatedGroupedImages = state.groupedImages.isEmpty
          ? state.groupedImages
          : state.groupedImages.map((record) {
              if (galleryFilePathKey(record.path) == targetKey) {
                return record.copyWith(isFavorite: isFav);
              }
              return record;
            }).toList();

      _setState(
        state.copyWith(
          currentImages: updatedImages,
          groupedImages: updatedGroupedImages,
        ),
      );

      // 如果启用了收藏过滤，收藏/取消收藏都要重新应用，保证收藏栏即时增删。
      if (state.filterCriteria.showFavoritesOnly) {
        await _applyFilters();
      }

      _favoriteCountLoad = null;
      return isFav;
    } on GalleryDatabaseException catch (e) {
      if (!ref.mounted) return false;
      AppLogger.e('Toggle favorite failed', e, null, 'LocalGalleryNotifier');
      _setState(
        state.copyWith(
          error: LocalGalleryError(
            LocalGalleryErrorCode.favoriteFailed,
            details: e.message,
          ),
        ),
      );
      return false;
    } catch (e) {
      if (!ref.mounted) return false;
      AppLogger.e('Toggle favorite failed', e, null, 'LocalGalleryNotifier');
      return false;
    }
  }

  Future<bool> isFavorite(String filePath) async {
    try {
      final service = await getService();
      return await service.isFavorite(filePath);
    } catch (e) {
      AppLogger.e('Check favorite failed', e, null, 'LocalGalleryNotifier');
      return false;
    }
  }

  Future<int> getTotalFavoriteCount() {
    final active = _favoriteCountLoad;
    if (active != null) return active;

    late final Future<int> operation;
    operation = () async {
      try {
        final service = await getService();
        return await service.getFavoriteCount();
      } catch (e) {
        if (identical(_favoriteCountLoad, operation)) {
          _favoriteCountLoad = null;
        }
        AppLogger.e(
          'Get favorite count failed',
          e,
          null,
          'LocalGalleryNotifier',
        );
        return 0;
      }
    }();
    _favoriteCountLoad = operation;
    return operation;
  }

  // ============================================================
  // 元数据
  // ============================================================

  Future<NaiImageMetadata?> getMetadata(String filePath) async {
    try {
      final service = await getService();
      return await service.getMetadata(filePath);
    } on GalleryMetadataException catch (e) {
      AppLogger.w('Get metadata failed: ${e.message}', 'LocalGalleryNotifier');
      return null;
    } catch (e) {
      AppLogger.e('Get metadata failed', e, null, 'LocalGalleryNotifier');
      return null;
    }
  }

  Future<List<String>> getFilteredImagePaths() async {
    try {
      final service = await getService();
      return await service.getFilteredImagePaths();
    } catch (e) {
      AppLogger.e(
        'Get filtered image paths failed',
        e,
        null,
        'LocalGalleryNotifier',
      );
      return [];
    }
  }

  // ============================================================
  // 索引管理
  // ============================================================

  bool _shouldCancelRebuild = false;

  /// 重新扫描（全量扫描）
  ///
  /// 使用统一的流式扫描逻辑：
  /// - 检查数据一致性（标记不存在的文件）
  /// - 查漏补缺（新文件、变更文件）
  /// - 提取元数据
  Future<void> performFullScan() async {
    if (state.isRebuildingIndex) {
      _shouldCancelRebuild = true;
      return;
    }

    // 检查是否已有扫描在进行中
    if (ScanStateManager.instance.isScanning) {
      AppLogger.w(
        '[LocalGallery] Scan already in progress, skipping',
        'LocalGalleryNotifier',
      );
      return;
    }

    _shouldCancelRebuild = false;
    _setState(state.copyWith(isRebuildingIndex: true, isLoading: true));

    try {
      final rootPath = await GalleryFolderRepository.instance.getRootPath();
      if (rootPath == null) {
        throw const GalleryScanException(
          message: 'Gallery directory is not configured',
        );
      }

      final dir = Directory(rootPath);
      if (!dir.existsSync()) {
        throw const GalleryScanException(
          message: 'Gallery directory does not exist',
        );
      }

      // 使用统一的流式扫描器
      final dataSource = GalleryDataSource();
      final scanner = GalleryStreamScanner.instance(dataSource: dataSource);

      await scanner.startScanning(
        dir,
        retryMissingMetadata: true,
        retryFailedMetadata: true,
        onFileProcessed: (result, stats) {
          AppLogger.d(
            '[FullScan] Processed: ${result.path.split(Platform.pathSeparator).last}, '
                'stage: ${result.stage}',
            'LocalGalleryNotifier',
          );
        },
      );

      if (!ref.mounted) return;
      if (_shouldCancelRebuild) {
        _shouldCancelRebuild = false;
        _setState(state.copyWith(isRebuildingIndex: false, isLoading: false));
        return;
      }

      // 刷新服务状态
      final service = await getService();
      if (!ref.mounted) return;

      // 刷新状态
      _setState(
        state.copyWith(
          totalCount: service.totalCount,
          filteredCount: service.filteredCount,
          isRebuildingIndex: false,
          isLoading: false,
        ),
      );

      await _reloadView(0);
    } on GalleryCancelledException {
      if (!ref.mounted) return;
      _setState(state.copyWith(isRebuildingIndex: false, isLoading: false));
    } on GalleryScanException catch (e) {
      if (!ref.mounted) return;
      AppLogger.e('Full scan failed', e, null, 'LocalGalleryNotifier');
      _setState(
        state.copyWith(
          error: LocalGalleryError(
            LocalGalleryErrorCode.rebuildFailed,
            details: e.message,
          ),
          isRebuildingIndex: false,
          isLoading: false,
        ),
      );
    } catch (e) {
      if (!ref.mounted) return;
      AppLogger.e('Full scan failed', e, null, 'LocalGalleryNotifier');
      _setState(
        state.copyWith(
          error: LocalGalleryError(
            LocalGalleryErrorCode.rebuildFailed,
            details: '$e',
          ),
          isRebuildingIndex: false,
          isLoading: false,
        ),
      );
    }
  }

  // ============================================================
  // 标签（保持向后兼容）
  // ============================================================

  Future<List<String>> getTags(String filePath) async {
    // 从当前加载的记录中查找
    final record = state.currentImages.firstWhere(
      (r) => r.path == filePath,
      orElse: () =>
          LocalImageRecord(path: filePath, size: 0, modifiedAt: DateTime.now()),
    );
    return record.tags;
  }

  Future<void> setTags(String filePath, List<String> tags) async {
    // 标签操作通过数据源直接处理
    // 这里只更新本地状态
    final updatedImages = state.currentImages.map((record) {
      if (record.path == filePath) {
        return record.copyWith(tags: tags);
      }
      return record;
    }).toList();

    _setState(state.copyWith(currentImages: updatedImages));
  }

  // ============================================================
  // 工具方法
  // ============================================================

  /// 清除错误状态
  void clearError() {
    _setState(state.copyWith(error: null));
  }

  List<String> _normalizeSelectedTags(List<String> tags) {
    final result = <String>[];
    final seen = <String>{};

    for (final tag in tags) {
      final trimmed = tag.trim();
      final key = _normalizeTagKey(trimmed);
      if (key.isEmpty || seen.contains(key)) continue;

      seen.add(key);
      result.add(trimmed);
    }

    return List.unmodifiable(result);
  }

  String _normalizeTagKey(String tag) {
    return tag
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _sameStringList(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;

    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }

    return true;
  }
}
