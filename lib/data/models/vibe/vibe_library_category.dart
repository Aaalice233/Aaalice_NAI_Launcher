import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:uuid/uuid.dart';

import '../../../core/extensions/list_sort_extensions.dart';

part 'vibe_library_category.freezed.dart';
part 'vibe_library_category.g.dart';

/// Vibe 库分类数据模型
///
/// 用于组织 Vibe 库条目，支持无限层级嵌套
@HiveType(typeId: 21)
@freezed
abstract class VibeLibraryCategory with _$VibeLibraryCategory {
  const VibeLibraryCategory._();

  const factory VibeLibraryCategory({
    /// 唯一标识
    @HiveField(0) required String id,

    /// 分类名称
    @HiveField(1) required String name,

    /// 父分类ID (null 表示根级分类)
    @HiveField(2) String? parentId,

    /// 排序顺序
    @HiveField(3) @Default(0) int sortOrder,

    /// 创建时间
    @HiveField(4) required DateTime createdAt,
  }) = _VibeLibraryCategory;

  factory VibeLibraryCategory.fromJson(Map<String, dynamic> json) =>
      _$VibeLibraryCategoryFromJson(json);

  /// 创建新分类
  factory VibeLibraryCategory.create({
    required String name,
    String? parentId,
    int sortOrder = 0,
  }) {
    return VibeLibraryCategory(
      id: const Uuid().v4(),
      name: name.trim(),
      parentId: parentId,
      sortOrder: sortOrder,
      createdAt: DateTime.now(),
    );
  }

  /// 是否为根级分类
  bool get isRoot => parentId == null;

  /// 显示名称
  String get displayName => name.isNotEmpty ? name : '未命名分类';

  /// 更新名称
  VibeLibraryCategory updateName(String newName) {
    return copyWith(name: newName.trim());
  }

  /// 移动到新父分类
  VibeLibraryCategory moveTo(String? newParentId) {
    return copyWith(parentId: newParentId);
  }
}

/// Vibe 库分类列表扩展
extension VibeLibraryCategoryListExtension on List<VibeLibraryCategory> {
  /// 获取根级分类
  List<VibeLibraryCategory> get rootCategories =>
      where((c) => c.parentId == null).toList();

  /// 获取指定父分类的子分类
  List<VibeLibraryCategory> getChildren(String parentId) =>
      where((c) => c.parentId == parentId).toList();

  /// 按排序顺序排列
  List<VibeLibraryCategory> sortedByOrder() {
    final sorted = [...this];
    sorted.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return sorted;
  }

  /// 按名称排序
  List<VibeLibraryCategory> sortedByName() {
    return [...this]..sortByKey((category) => category.name.toLowerCase());
  }

  /// 构建分类树
  Map<String?, List<VibeLibraryCategory>> buildTree() {
    final tree = <String?, List<VibeLibraryCategory>>{};
    for (final category in this) {
      final parentId = category.parentId;
      tree.putIfAbsent(parentId, () => []).add(category);
    }
    for (final children in tree.values) {
      children.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    }
    return tree;
  }

  /// 获取分类路径（按 ID 哈希表 O(C + depth) 解析，避免重复线性查找和头部插入）
  List<VibeLibraryCategory> getPath(String categoryId) {
    final byId = <String, VibeLibraryCategory>{
      for (final category in this) category.id: category,
    };
    final reversedPath = <VibeLibraryCategory>[];
    final visited = <String>{};
    String? currentId = categoryId;

    while (currentId != null) {
      if (!visited.add(currentId)) {
        throw StateError('检测到分类循环引用: $currentId');
      }
      final category = byId[currentId];
      if (category == null) {
        throw ArgumentError('分类不存在: $currentId');
      }
      reversedPath.add(category);
      currentId = category.parentId;
    }

    return reversedPath.reversed.toList(growable: false);
  }

  /// 获取分类路径字符串
  String getPathString(String categoryId, {String separator = ' / '}) {
    try {
      return getPath(categoryId).map((c) => c.displayName).join(separator);
    } catch (_) {
      return '';
    }
  }

  /// 以 O(C) 单遍构建全部分类的路径标签映射（id -> "父级 / 子级"）。
  ///
  /// 与 [getPathString] 语义完全一致：祖先缺失或存在循环引用时返回 `''`。
  Map<String, String> buildPathLabelMap({String separator = ' / '}) {
    if (isEmpty) return const {};
    final byId = <String, VibeLibraryCategory>{
      for (final category in this) category.id: category,
    };
    final resolved = <String, String>{};
    final visiting = <String>{};

    String resolve(String id) {
      final cached = resolved[id];
      if (cached != null) return cached;
      final category = byId[id];
      if (category == null || !visiting.add(id)) {
        return '';
      }
      final parentId = category.parentId;
      final String label;
      if (parentId == null) {
        label = category.displayName;
      } else {
        final parentLabel = resolve(parentId);
        label = parentLabel.isEmpty
            ? ''
            : '$parentLabel$separator${category.displayName}';
      }
      visiting.remove(id);
      resolved[id] = label;
      return label;
    }

    for (final category in this) {
      resolve(category.id);
    }
    return resolved;
  }

  /// 检查是否存在循环引用
  bool wouldCreateCycle(String categoryId, String? newParentId) {
    if (newParentId == null) return false;
    if (categoryId == newParentId) return true;

    final byId = <String, VibeLibraryCategory>{
      for (final category in this) category.id: category,
    };
    final visited = <String>{};
    String? currentId = newParentId;
    while (currentId != null) {
      if (currentId == categoryId) return true;
      if (!visited.add(currentId)) return true;
      currentId = byId[currentId]?.parentId;
    }

    return false;
  }

  /// 获取所有后代分类ID（单遍建邻接表 O(C)）
  Set<String> getDescendantIds(String categoryId) {
    final childrenByParent = <String?, List<String>>{};
    for (final category in this) {
      childrenByParent
          .putIfAbsent(category.parentId, () => <String>[])
          .add(category.id);
    }
    final descendants = <String>{};
    final stack = <String>[...?childrenByParent[categoryId]];

    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (descendants.add(id)) {
        final children = childrenByParent[id];
        if (children != null) {
          stack.addAll(children);
        }
      }
    }

    return descendants;
  }

  /// 更新排序顺序
  List<VibeLibraryCategory> reindex() {
    return asMap()
        .entries
        .map((e) => e.value.copyWith(sortOrder: e.key))
        .toList();
  }

  /// 搜索分类
  List<VibeLibraryCategory> search(String query) {
    if (query.isEmpty) return this;
    final lowerQuery = query.toLowerCase();
    return where((c) => c.name.toLowerCase().contains(lowerQuery)).toList();
  }
}
