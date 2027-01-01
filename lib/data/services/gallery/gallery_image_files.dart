import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/file_system_error_summary.dart';

/// 一次枚举到的图片；[unreadDirectories] 没能读全，其中的图可能没列出来。
typedef GalleryFileSnapshot = ({
  List<File> files,
  List<Directory> unreadDirectories,
});

class GalleryImageFiles {
  const GalleryImageFiles({this.listDirectory = _listDirectory});

  final Stream<FileSystemEntity> Function(Directory) listDirectory;

  static Stream<FileSystemEntity> _listDirectory(Directory directory) =>
      directory.list(followLinks: false);

  static bool _hasImageExtension(String path) => const {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
  }.contains(p.extension(path).toLowerCase());

  static bool isVisibleDirectory(String root, String path) =>
      p.equals(root, path) ||
      (p.isWithin(root, path) &&
          !p.split(p.relative(path, from: root)).any(_isHidden));

  static bool _isHidden(String name) => name.startsWith('.');

  static bool accepts(String root, String path) =>
      _hasImageExtension(path) && isVisibleDirectory(root, p.dirname(path));

  static const _statConcurrency = 64;

  /// 按输入顺序返回文件属性，读取抛错的位置为 null。
  static Future<List<FileStat?>> stat(List<File> files) async {
    final stats = List<FileStat?>.filled(files.length, null);
    for (var start = 0; start < files.length; start += _statConcurrency) {
      final end = min(start + _statConcurrency, files.length);
      await Future.wait([
        for (var index = start; index < end; index++)
          _statOrNull(files[index]).then((stat) => stats[index] = stat),
      ]);
    }
    return stats;
  }

  static Future<FileStat?> _statOrNull(File file) async {
    try {
      return await file.stat();
    } catch (_) {
      return null;
    }
  }

  Future<List<File>> list(
    Directory root, {
    Directory? folder,
    void Function(Directory directory, int directImages)? onDirectory,
    void Function(Directory directory)? onIncompleteDirectory,
  }) async {
    final files = <File>[];
    final start = folder ?? root;
    if (!isVisibleDirectory(root.path, start.path)) return files;
    final pending = [start];
    final skippedByError = <String, int>{};
    var skippedCount = 0;
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      var directImages = 0;
      try {
        await for (final entry in listDirectory(current)) {
          if (entry is File && _hasImageExtension(entry.path)) {
            directImages++;
            files.add(entry);
          } else if (entry is Directory && !_isHidden(p.basename(entry.path))) {
            pending.add(entry);
          }
        }
      } on FileSystemException catch (error) {
        if (identical(current, start)) rethrow;
        onIncompleteDirectory?.call(current);
        skippedCount++;
        skippedByError.update(
          fileSystemErrorSummary(error),
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
      onDirectory?.call(current, directImages);
    }
    if (skippedCount > 0) {
      AppLogger.w(
        '跳过 $skippedCount 个无法读取的图库目录: $skippedByError',
        'GalleryImageFiles',
      );
    }
    return files;
  }
}
