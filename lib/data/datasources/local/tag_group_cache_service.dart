import 'dart:convert';

import 'package:hive_ce/hive_ce.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/utils/app_logger.dart';
import '../../models/prompt/tag_group.dart';

part 'tag_group_cache_service.g.dart';

/// Tag Group 持久化缓存服务
///
/// 使用 Hive 存储完整的 TagGroup 数据（包含所有标签，不进行热度过滤）
/// 用于支持热度滑块的实时过滤功能
class TagGroupCacheService {
  static const String _boxName = 'tag_group_full_cache';

  /// 最大递归深度，防止循环引用导致无限递归
  static const int _maxRecursionDepth = 10;

  LazyBox<dynamic>? _box;
  Future<void>? _initFuture;
  bool _isInitialized = false;

  /// 初始化服务（使用 LazyBox 按需读盘，避免启动时全量常驻内存）
  Future<void> init() async {
    if (_isInitialized && _box != null && _box!.isOpen) return;
    _box = await Hive.openLazyBox<dynamic>(_boxName);
    _isInitialized = true;
    AppLogger.d('TagGroupCacheService initialized', 'TagGroupCache');
  }

  /// 确保已初始化（线程安全）
  Future<void> _ensureInit() async {
    if (_isInitialized && _box != null && _box!.isOpen) return;

    final future = _initFuture ??= init().whenComplete(() {
      _initFuture = null;
    });
    await future;
  }

  /// 检查服务是否已初始化
  bool get isInitialized => _isInitialized && _box != null && _box!.isOpen;

  /// 生成缓存 key
  String _cacheKey(String groupTitle) {
    // 使用 base64 编码避免特殊字符问题
    return 'group_${base64Url.encode(utf8.encode(groupTitle))}';
  }

  /// 保存 TagGroup 到持久化缓存
  ///
  /// 如果保存失败会抛出异常。调用方可捕获异常进行处理。
  Future<void> saveTagGroup(String groupTitle, TagGroup group) async {
    await _ensureInit();
    try {
      final key = _cacheKey(groupTitle);
      final json = jsonEncode(group.toJson());
      await _box?.put(key, json);

      AppLogger.d(
        'Saved TagGroup to cache: $groupTitle (${group.tagCount} tags)',
        'TagGroupCache',
      );
    } catch (e, stack) {
      AppLogger.e(
        'Failed to save TagGroup: $groupTitle',
        e,
        stack,
        'TagGroupCache',
      );
      rethrow; // 重新抛出异常让调用方处理
    }
  }

  /// 批量保存 TagGroup
  ///
  /// 如果保存失败会抛出异常。调用方可捕获异常进行处理。
  Future<void> saveTagGroups(Map<String, TagGroup> groups) async {
    await _ensureInit();
    try {
      for (final entry in groups.entries) {
        final key = _cacheKey(entry.key);
        final json = jsonEncode(entry.value.toJson());
        await _box?.put(key, json);
      }

      AppLogger.d(
        'Saved ${groups.length} TagGroups to cache',
        'TagGroupCache',
      );
    } catch (e, stack) {
      AppLogger.e('Failed to batch save TagGroups', e, stack, 'TagGroupCache');
      rethrow;
    }
  }

  /// 从持久化缓存按需读取 TagGroup
  Future<TagGroup?> getTagGroup(String groupTitle) async {
    await _ensureInit();
    try {
      final key = _cacheKey(groupTitle);
      final json = await _box?.get(key) as String?;
      if (json != null) {
        final data = jsonDecode(json) as Map<String, dynamic>;
        return TagGroup.fromJson(data);
      }
    } catch (e) {
      AppLogger.e(
        'Failed to load TagGroup: $groupTitle',
        e,
        null,
        'TagGroupCache',
      );
    }
    return null;
  }

  /// 批量读取 TagGroup
  Future<Map<String, TagGroup>> getTagGroups(List<String> groupTitles) async {
    final result = <String, TagGroup>{};
    for (final title in groupTitles) {
      final group = await getTagGroup(title);
      if (group != null) {
        result[title] = group;
      }
    }
    return result;
  }

  /// 获取所有已缓存的 TagGroup
  Future<Map<String, TagGroup>> getAllCachedGroups() async {
    await _ensureInit();
    final result = <String, TagGroup>{};

    try {
      final keys =
          _box?.keys.where((k) => k.toString().startsWith('group_')) ?? [];
      for (final key in keys) {
        final json = await _box?.get(key) as String?;
        if (json != null) {
          final data = jsonDecode(json) as Map<String, dynamic>;
          final group = TagGroup.fromJson(data);
          result[group.title] = group;
        }
      }
    } catch (e) {
      AppLogger.e('Failed to load all cached groups', e, null, 'TagGroupCache');
    }

    return result;
  }

  /// 检查缓存是否存在（同步方法）
  ///
  /// 注意：此方法仅检查已初始化的 Hive LazyBox 键索引。
  /// 如果服务尚未初始化，将返回 false（即使磁盘上存在缓存）。
  /// 对于需要确保检查磁盘缓存的场景，请使用 [hasCachedAsync]。
  bool hasCached(String groupTitle) {
    if (!_isInitialized || _box == null || !_box!.isOpen) {
      return false;
    }
    final key = _cacheKey(groupTitle);
    return _box!.containsKey(key);
  }

  /// 检查缓存是否存在（异步方法，确保已初始化）
  ///
  /// 此方法会先确保服务已初始化，然后再检查缓存。
  /// 在需要可靠检查磁盘缓存的场景下使用此方法。
  Future<bool> hasCachedAsync(String groupTitle) async {
    await _ensureInit();
    final key = _cacheKey(groupTitle);
    return _box?.containsKey(key) ?? false;
  }

  /// 获取符合热度阈值的标签数量（同步方法，惰性存储不保留内存副本，始终返回 null）
  ///
  /// 请使用 [getFilteredTagCountsAsync] 按需从持久化存储计算。
  int? getFilteredTagCount(String groupTitle, int minPostCount) => null;

  /// 批量获取过滤后的标签数量（同步方法，惰性存储不保留内存副本，始终返回空映射）
  ///
  /// 请使用 [getFilteredTagCountsAsync] 按需从持久化存储计算。
  Map<String, int> getFilteredTagCounts(
    List<String> groupTitles,
    int minPostCount,
  ) => const {};

  /// 异步批量获取过滤后的标签数量（包含子组）
  ///
  /// [includeChildren] 是否包含子组的标签
  Future<Map<String, int>> getFilteredTagCountsAsync(
    List<String> groupTitles,
    int minPostCount, {
    bool includeChildren = true,
  }) async {
    final result = <String, int>{};
    final processedGroups = <String>{};

    for (final title in groupTitles) {
      final count = await _calculateFilteredCount(
        title,
        minPostCount,
        includeChildren,
        processedGroups,
        0, // 初始深度
      );
      result[title] = count;
    }

    return result;
  }

  /// 递归计算过滤后的标签数量（包含子组）
  ///
  /// [depth] 当前递归深度，用于防止无限递归
  Future<int> _calculateFilteredCount(
    String groupTitle,
    int minPostCount,
    bool includeChildren,
    Set<String> processedGroups,
    int depth,
  ) async {
    // 防止无限递归
    if (depth >= _maxRecursionDepth) {
      AppLogger.w(
        'Max recursion depth reached for group: $groupTitle',
        'TagGroupCache',
      );
      return 0;
    }

    // 防止重复计算（循环引用保护）
    if (processedGroups.contains(groupTitle)) {
      return 0;
    }
    processedGroups.add(groupTitle);

    final group = await getTagGroup(groupTitle);
    if (group == null) {
      return 0;
    }

    // 计算当前组的过滤数量
    int count = group.getTagCountAboveThreshold(minPostCount);

    // 递归计算子组
    if (includeChildren && group.hasChildren) {
      for (final childTitle in group.childGroupTitles) {
        count += await _calculateFilteredCount(
          childTitle,
          minPostCount,
          includeChildren, // 使用传入的参数，而非硬编码
          processedGroups,
          depth + 1,
        );
      }
    }

    return count;
  }

  /// 获取符合热度阈值的标签列表（同步方法，惰性存储不保留内存副本，始终返回 null）
  ///
  /// 请使用 [getTagGroup] 按需读取后过滤。
  List<TagGroupEntry>? getFilteredTags(String groupTitle, int minPostCount) =>
      null;

  /// 清除指定组的缓存
  Future<void> removeTagGroup(String groupTitle) async {
    await _ensureInit();
    final key = _cacheKey(groupTitle);
    await _box?.delete(key);
  }

  /// 清除所有缓存
  Future<void> clearCache() async {
    await _ensureInit();
    await _box?.clear();
    AppLogger.d('TagGroup cache cleared', 'TagGroupCache');
  }

  /// 关闭惰性 Box（测试或释放资源时使用）
  Future<void> close() async {
    if (_box != null && _box!.isOpen) {
      await _box!.close();
    }
    _box = null;
    _isInitialized = false;
    _initFuture = null;
  }

  /// 获取缓存统计信息（逐条惰性读取，不常驻整表到内存）
  Future<Map<String, dynamic>> getCacheStats() async {
    await _ensureInit();
    var groupCount = 0;
    var totalTags = 0;

    try {
      final keys =
          _box?.keys.where((k) => k.toString().startsWith('group_')) ?? [];
      for (final key in keys) {
        final json = await _box?.get(key) as String?;
        if (json == null) continue;
        final data = jsonDecode(json) as Map<String, dynamic>;
        final group = TagGroup.fromJson(data);
        groupCount++;
        totalTags += group.tagCount;
      }
    } catch (e) {
      AppLogger.e('Failed to compute tag group stats', e, null, 'TagGroupCache');
    }

    return {
      'groupCount': groupCount,
      'totalTags': totalTags,
      'memoryCacheSize': 0,
    };
  }
}

/// Provider
@Riverpod(keepAlive: true)
TagGroupCacheService tagGroupCacheService(Ref ref) {
  return TagGroupCacheService();
}
