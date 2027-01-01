import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/datasources/gallery_data_source.dart';
import '../../../core/utils/app_logger.dart';
import '../../models/gallery/local_image_record.dart';
import 'gallery_image_files.dart';
import 'gallery_path_utils.dart';

typedef ExistingFileCacheEntry = (int, int, int, MetadataStatus, DateTime?);

/// 大小与修改时间（毫秒）都相同的文件视为同一张图。
typedef _Signature = (int size, int modifiedAt);

/// 扫描前让索引里的路径跟上磁盘：接上移动或重命名的图，再标记已经不在的图。
///
/// 先改路径再标记删除，中途取消时没处理完的记录保持原样，下一轮还能接上。
class GalleryIndexReconciler {
  GalleryIndexReconciler({
    required GalleryDataSource dataSource,
    required Directory root,
    required List<File> snapshot,
    required List<Directory> unreadDirectories,
    required Map<String, ExistingFileCacheEntry> index,
    required bool Function() isCancelled,
    required void Function() onIndexWritten,
  }) : _dataSource = dataSource,
       _rootPath = p.normalize(p.absolute(root.path)),
       _listedPaths = {for (final file in snapshot) file.path},
       _unreadDirectories = unreadDirectories,
       _index = index,
       _isCancelled = isCancelled,
       _onIndexWritten = onIndexWritten;

  static const _statBatchSize = 64;
  static const _relocationBatchSize = 500;

  final GalleryDataSource _dataSource;
  final String _rootPath;
  final Set<String> _listedPaths;
  final List<Directory> _unreadDirectories;
  final Map<String, ExistingFileCacheEntry> _index;
  final bool Function() _isCancelled;
  final void Function() _onIndexWritten;

  /// 原路径到新路径。同一串连号改名里，腾出位置的总排在占用位置的前面。
  final _relocations = <String, String>{};

  /// 已确认从磁盘上消失的记录。
  final _missing = <String>{};

  /// 可以当作移动来源的记录，按签名分组。
  final _departed = <_Signature, List<String>>{};

  Future<void> reconcile() async {
    final unlisted = [
      for (final path in _index.keys)
        if (!_listedPaths.contains(path)) path,
    ];
    if (unlisted.isEmpty) return;

    final arrivals = {
      for (final path in _listedPaths)
        if (!_index.containsKey(path)) path,
    };
    if (!await _classify(unlisted, arrivals)) return;
    if (!await _matchBySignature(arrivals)) return;
    if (!await _relocate()) return;
    await _markMissingAsDeleted();
  }

  /// 途中取消时返回 false，后面各步相同。
  Future<bool> _classify(List<String> unlisted, Set<String> arrivals) async {
    final stats = await _stat(unlisted);
    if (stats == null) return false;

    final arrivalBySpelling = {
      for (final path in arrivals) _spellingKey(path): path,
    };
    for (final (index, path) in unlisted.indexed) {
      final stat = stats[index];
      if (stat == null || _isUnread(path)) continue;

      if (stat.type != FileSystemEntityType.file) {
        _missing.add(path);
        _addDeparted(path);
        continue;
      }
      // 不区分大小写的文件系统上，只改大小写后用旧拼写仍能读到文件
      final respelled = arrivalBySpelling.remove(_spellingKey(path));
      if (respelled != null) {
        arrivals.remove(respelled);
        _relocations[path] = respelled;
      } else if (!p.isWithin(_rootPath, path)) {
        // 换了图库目录，旧目录里的图由复制过来的那份接替
        _addDeparted(path);
      }
    }
    return true;
  }

  Future<bool> _matchBySignature(Set<String> arrivals) async {
    if (_departed.isEmpty || arrivals.isEmpty) return true;

    final paths = arrivals.toList();
    final stats = await _stat(paths);
    if (stats == null) return false;
    final signatures = <String, _Signature>{
      for (final (index, path) in paths.indexed)
        path: ?_signatureOf(stats[index]),
    };

    // 同名的先配对，剩下唯一的来源才能交给改了名的图
    _pair(signatures, _pickSameName);
    _pair(signatures, _pick);
    return _matchChains(signatures);
  }

  void _pair(
    Map<String, _Signature> arrivals,
    String? Function(List<String> sources, String target) pick,
  ) => arrivals.removeWhere((path, signature) {
    final source = pick(_departed[signature] ?? const [], path);
    if (source == null) return false;
    _claim(source, signature);
    _relocations[source] = path;
    return true;
  });

  /// 连号改名（1→2、2→3、3→4）时只有首尾两个路径变化，中间的路径仍被占用。
  Future<bool> _matchChains(Map<String, _Signature> signatures) async {
    if (_departed.isEmpty || signatures.isEmpty) return true;

    final listed = <_Signature, List<String>>{};
    for (final MapEntry(key: path, value: entry) in _index.entries) {
      if (!_listedPaths.contains(path)) continue;
      listed.putIfAbsent((entry.$1, entry.$2), () => []).add(path);
    }
    for (final MapEntry(key: path, value: signature) in signatures.entries) {
      if (_isCancelled()) return false;
      final chain = await _traceChain(path, signature, listed);
      if (chain == null) continue;
      for (final source in chain.keys) {
        final (size, modifiedAt, _, _, _) = _index[source]!;
        listed[(size, modifiedAt)]?.remove(source);
        _claim(source, (size, modifiedAt));
      }
      _relocations.addAll(chain);
    }
    return true;
  }

  /// 从新出现的图往回找：它原来的位置被谁占了，占位的图又从哪来，直到空出来的路径。
  ///
  /// 找不到头说明原来的位置是原地改过，不是移动。
  Future<Map<String, String>?> _traceChain(
    String arrival,
    _Signature arrivalSignature,
    Map<_Signature, List<String>> listed,
  ) async {
    final chain = <String, String>{};
    var target = arrival;
    var signature = arrivalSignature;
    while (true) {
      final origin = _pick(_departed[signature] ?? const [], target);
      if (origin != null) return chain..[origin] = target;

      final displaced = <String, _Signature>{};
      for (final path in listed[signature] ?? const <String>[]) {
        if (chain.containsKey(path)) continue;
        final occupant = _signatureOf(await File(path).stat());
        if (occupant != null && occupant != signature) {
          displaced[path] = occupant;
        }
      }
      final source = _pick(displaced.keys.toList(), target);
      if (source == null) return null;
      chain[source] = target;
      target = source;
      signature = displaced[source]!;
    }
  }

  Future<bool> _relocate() async {
    for (final batch in _relocations.entries.slices(_relocationBatchSize)) {
      if (_isCancelled()) return false;
      await _dataSource.relocateImages([
        for (final MapEntry(key: source, value: target) in batch)
          (imageId: _index[source]!.$3, filePath: target),
      ]);
      _onIndexWritten();
      for (final MapEntry(key: source, value: target) in batch) {
        _index[target] = _index.remove(source)!;
      }
    }
    if (_relocations.isNotEmpty) {
      AppLogger.i(
        '[StreamScan] Relocated ${_relocations.length} moved records',
        'GalleryIndexReconciler',
      );
    }
    return true;
  }

  Future<void> _markMissingAsDeleted() async {
    final orphaned = [
      for (final path in _missing)
        if (!_relocations.containsKey(path)) path,
    ];
    if (orphaned.isEmpty || _isCancelled()) return;
    await _dataSource.batchMarkAsDeleted(orphaned);
    _onIndexWritten();
    orphaned.forEach(_index.remove);
    AppLogger.i(
      '[StreamScan] Marked ${orphaned.length} orphaned records as deleted',
      'GalleryIndexReconciler',
    );
  }

  /// 途中取消时返回 null。
  Future<List<FileStat?>?> _stat(List<String> paths) async {
    final stats = <FileStat?>[];
    for (final batch in paths.slices(_statBatchSize)) {
      if (_isCancelled()) return null;
      stats.addAll(
        await GalleryImageFiles.stat([for (final path in batch) File(path)]),
      );
    }
    return _isCancelled() ? null : stats;
  }

  /// 读不了的目录里，查不到的文件可能还在。
  bool _isUnread(String path) => _unreadDirectories.any(
    (directory) => p.isWithin(directory.absolute.path, path),
  );

  void _addDeparted(String path) {
    final (size, modifiedAt, _, _, _) = _index[path]!;
    _departed.putIfAbsent((size, modifiedAt), () => []).add(path);
  }

  void _claim(String source, _Signature signature) {
    final sources = _departed[signature];
    if (sources == null) return;
    sources.remove(source);
    if (sources.isEmpty) _departed.remove(signature);
  }

  static _Signature? _signatureOf(FileStat? stat) =>
      stat == null || stat.type != FileSystemEntityType.file
      ? null
      : (stat.size, stat.modified.millisecondsSinceEpoch);

  static String _spellingKey(String path) =>
      normalizeGalleryFilePath(path).toLowerCase();

  static String? _pickSameName(List<String> sources, String target) => sources
      .where((path) => p.equals(p.basename(path), p.basename(target)))
      .singleOrNull;

  /// 来源不唯一又没有同名的，分不清是哪一张，当新图处理。
  static String? _pick(List<String> sources, String target) =>
      _pickSameName(sources, target) ?? sources.singleOrNull;
}
