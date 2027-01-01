import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class PortableThumbnailMutation {
  PortableThumbnailMutation(
    this.path,
    this._target,
    this._backups, [
    this._moved = const {},
  ]);

  final String? path;
  final File? _target;
  final Map<File, File> _backups;
  final Map<File, File> _moved;

  Future<void> commit() async {
    for (final backup in _backups.values) {
      if (await backup.exists()) await _delete(backup);
    }
  }

  Future<void> rollback() async {
    if (_target != null && await _target.exists()) await _delete(_target);
    for (final entry in [..._moved.entries, ..._backups.entries]) {
      if (await entry.value.exists() && !await entry.key.exists()) {
        await entry.value.rename(entry.key.path);
      }
    }
  }
}

// Windows only deletes write-protected files if asked for any entity.
Future<void> _delete(File file) => file.delete(recursive: true);

// A folder that was moved can have a link in its old place.
Future<bool> _isSameFile(String one, String other) async =>
    p.equals(one, other) ||
    await File(one).exists() &&
        await File(other).exists() &&
        await FileSystemEntity.identical(one, other);

/// Which of the library's own thumbnails the entries show.
class TagLibraryThumbnailLinks {
  /// Thumbnails that an undo is [returning] count as shown until the [update]
  /// of their entry: an interrupted one may have moved them back already.
  TagLibraryThumbnailLinks(
    Map<String, String?> paths, {
    Map<String, String> returning = const {},
  }) {
    paths.forEach(_add);
    returning.forEach(_add);
  }

  final _paths = <String, List<String>>{};
  final _entryIds = <String, Set<String>>{};

  Iterable<String> get paths => _paths.values.flattened;

  void update(String entryId, String? path) {
    _paths.remove(entryId);
    _add(entryId, path);
  }

  void _add(String entryId, String? path) {
    if (path == null || !TagLibraryPortableThumbnailStore.owns(path)) return;
    (_paths[entryId] ??= []).add(path);
    (_entryIds[p.basename(path)] ??= {}).add(entryId);
  }

  /// Whether an entry other than [exceptBy] shows the file at [path], or would
  /// if the user had not moved the documents folder.
  Future<bool> isShown(String path, {String? exceptBy}) async {
    final name = p.basename(path);
    final sameName = [
      for (final entryId in _entryIds[name] ?? const <String>{})
        if (entryId != exceptBy)
          ...?_paths[entryId]?.where((shown) => p.basename(shown) == name),
    ];
    for (final shown in sameName) {
      if (await _isSameFile(shown, path) || !await File(shown).exists()) {
        return true;
      }
    }
    return false;
  }

  /// Whether an entry other than [exceptBy] shows a file called [name], or did
  /// before an [update], which may be undone.
  bool isTaken(String name, {required String exceptBy}) =>
      _entryIds[name]?.any((entryId) => entryId != exceptBy) ?? false;
}

class TagLibraryPortableThumbnailStore {
  const TagLibraryPortableThumbnailStore();

  static const directoryName = 'tag_library_thumbnails';

  static final _entryIdPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,191}$');
  static final _extensionPattern = RegExp(r'^\.(png|jpe?g|webp|gif|bmp)$');
  static final _temporaryPattern = RegExp(r'^(.+)\.cloud-(backup|import)-\d+$');
  static const _keptSuffix = '.cloud-undo';

  /// Entries can also show images from elsewhere. Those are the user's, and
  /// nothing here may change them.
  static bool owns(String path) => p.basename(p.dirname(path)) == directoryName;

  static bool isValidEntryId(String value) => _entryIdPattern.hasMatch(value);

  static bool isSupportedExtension(String value) =>
      _extensionPattern.hasMatch(value.toLowerCase());

  static Future<Directory> resolveDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    return Directory(p.join(appDir.path, directoryName));
  }

  /// Replaces the file at [existingPath], unless it is the user's or another
  /// entry shows it as well. With [keepsExisting] it is only renamed, so that
  /// [restore] can return it until [discardKept].
  Future<PortableThumbnailMutation> stage(
    String entryId, {
    required String? extension,
    required Stream<List<int>>? bytes,
    String? existingPath,
    bool keepsExisting = false,
    TagLibraryThumbnailLinks? links,
  }) async {
    if (!isValidEntryId(entryId)) {
      throw const FormatException('Invalid tag library entry ID');
    }
    final safeExtension = extension?.toLowerCase();
    if (safeExtension != null && !isSupportedExtension(safeExtension)) {
      throw const FormatException('Unsupported tag library thumbnail');
    }
    if ((safeExtension == null) != (bytes == null)) {
      throw ArgumentError('Thumbnail extension and bytes must match');
    }
    final directory = await resolveDirectory();
    await directory.create(recursive: true);
    final token = DateTime.now().microsecondsSinceEpoch;
    final target = safeExtension == null
        ? null
        : links?.isTaken('$entryId$safeExtension', exceptBy: entryId) ?? false
        ? _alternative(directory, entryId, token, safeExtension)
        : File(p.join(directory.path, '$entryId$safeExtension'));
    final existing = await _filesOf(entryId, directory, existingPath, links);
    final shown = p.basename(existingPath ?? '');
    final backups = <File, File>{};
    final kept = <File, File>{};
    File? staged;
    try {
      for (final file in existing) {
        keepsExisting && p.equals(p.basename(file.path), shown)
            ? await _move(file, _keptSuffix, kept)
            : await _move(file, '.cloud-backup-$token', backups);
      }
      if (target != null) {
        staged = File('${target.path}.cloud-import-$token');
        final sink = staged.openWrite(mode: FileMode.writeOnly);
        try {
          await sink.addStream(bytes!);
          await sink.flush();
        } finally {
          await sink.close();
        }
        await staged.rename(target.path);
      }
      return PortableThumbnailMutation(target?.path, target, backups, kept);
    } catch (_) {
      if (staged != null && await staged.exists()) await staged.delete();
      // Until everything has worked, the target may still be the original.
      await PortableThumbnailMutation(null, null, backups, kept).rollback();
      rethrow;
    }
  }

  /// Undoes a [stage] that replaced the file at [path] with the one at
  /// [existingPath], even if it was interrupted. If the entry never [hadFile],
  /// only the path returns. Returns null without changing anything if the file
  /// is lost.
  Future<PortableThumbnailMutation?> restore(
    String entryId, {
    required String? path,
    required bool hadFile,
    String? existingPath,
    TagLibraryThumbnailLinks? links,
  }) async {
    final directory = await resolveDirectory();
    final kept = hadFile && owns(path!)
        ? await _find(path, directory, _keptSuffix)
        : null;
    final inPlace = hadFile && kept == null
        ? await _find(path!, directory)
        : null;
    if (hadFile && kept == null) {
      if (inPlace == null) return null;
      // By then the file at [existingPath] is the new one.
      if (existingPath != null &&
          await _isSameFile(inPlace.path, existingPath)) {
        return null;
      }
    }
    final token = DateTime.now().microsecondsSinceEpoch;
    final backups = <File, File>{};
    final returned = <File, File>{};
    File? copy;
    try {
      for (final file in await _filesOf(
        entryId,
        directory,
        existingPath,
        links,
      )) {
        if (inPlace != null && await _isSameFile(file.path, inPlace.path)) {
          continue;
        }
        await _move(file, '.cloud-backup-$token', backups);
      }
      if (kept != null) {
        final place = p.withoutExtension(kept.path);
        if (await File(place).exists()) {
          // Never replaces what somebody has put there since.
          copy = _alternative(directory, entryId, token, p.extension(place));
          await kept.copy(copy.path);
        } else {
          returned[kept] = await kept.rename(place);
        }
      }
      return PortableThumbnailMutation(
        (copy ?? returned[kept] ?? inPlace)?.path ?? path,
        copy,
        backups,
        returned,
      );
    } catch (_) {
      await PortableThumbnailMutation(null, copy, backups, returned).rollback();
      rethrow;
    }
  }

  /// Deletes everything that [stage] kept, in the folders of [paths] as well.
  /// A file that an entry misses returns instead: the change that took it away
  /// was interrupted. Returns false if some have to wait for the next time,
  /// because they are open elsewhere.
  Future<bool> discardKept(
    Iterable<String> paths, {
    required TagLibraryThumbnailLinks links,
  }) async {
    final folders = {
      (await resolveDirectory()).path,
      for (final path in paths.followedBy(links.paths))
        if (owns(path)) p.dirname(path),
    };
    var isDone = true;
    for (final folder in folders.map(Directory.new)) {
      try {
        if (!await folder.exists()) continue;
        await for (final file in folder.list()) {
          if (file is! File || p.extension(file.path) != _keptSuffix) continue;
          final original = p.withoutExtension(file.path);
          if (!await _discard(file, original, links)) isDone = false;
        }
      } on FileSystemException {
        isDone = false;
      }
    }
    return isDone;
  }

  /// Clears up after interrupted changes to [entryIds]: deletes thumbnails and
  /// temporary files of theirs, or at the former [paths], that no entry shows.
  Future<void> deleteInterrupted(
    Set<String> entryIds, {
    required Iterable<String> paths,
    required TagLibraryThumbnailLinks links,
  }) async {
    final directory = await resolveDirectory();
    final former = paths.where(owns).toSet();
    // An interrupted undo may have returned some to entries edited since.
    for (final path in former) {
      if (p.equals(p.dirname(path), directory.path)) continue;
      if (await File(path).exists() && !await links.isShown(path)) {
        await _discard(File(path), null, links);
      }
    }
    if (!await directory.exists()) return;
    final formerNames = former.map(p.basename).toSet();
    await for (final entity in directory.list()) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      final temporary = _temporaryPattern.firstMatch(name);
      final original = temporary?[1] ?? name;
      // First, because looking at every file of a large library takes long.
      if (!formerNames.contains(original) &&
          !_isNamedAfter(entryIds, original)) {
        continue;
      }
      if (temporary == null && await links.isShown(entity.path)) continue;
      await _discard(
        entity,
        temporary?[2] == 'backup' ? p.join(directory.path, original) : null,
        links,
      );
    }
  }

  /// Deletes [file], or moves it back to [original] if an entry shows that and
  /// misses it. Returns false if it is open elsewhere.
  static Future<bool> _discard(
    File file,
    String? original,
    TagLibraryThumbnailLinks links,
  ) async {
    try {
      if (original != null &&
          !await File(original).exists() &&
          await links.isShown(original)) {
        await file.rename(original);
      } else {
        await _delete(file);
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Where a file goes while another entry has the one with the usual name.
  /// Entry IDs never contain the separator.
  static File _alternative(
    Directory directory,
    String entryId,
    int token,
    String extension,
  ) => File(p.join(directory.path, '$entryId~$token$extension'));

  static bool _isNamedAfter(Set<String> entryIds, String name) =>
      entryIds.contains(p.basenameWithoutExtension(name).split('~').first) &&
      isSupportedExtension(p.extension(name));

  /// The library's own files that no other entry shows.
  static Future<List<File>> _filesOf(
    String entryId,
    Directory directory,
    String? existingPath,
    TagLibraryThumbnailLinks? links,
  ) async {
    final files = {
      if (existingPath != null && owns(existingPath))
        p.normalize(existingPath): File(existingPath),
      if (await directory.exists())
        await for (final entity in directory.list())
          if (entity is File && _isNamedAfter({entryId}, entity.path))
            p.normalize(entity.path): entity,
    };
    return [
      for (final file in files.values)
        if (!(await links?.isShown(file.path, exceptBy: entryId) ?? false))
          file,
    ];
  }

  static Future<void> _move(
    File file,
    String suffix,
    Map<File, File> moved,
  ) async {
    if (!await file.exists()) return;
    final destination = File('${file.path}$suffix');
    // Windows does not replace write-protected files.
    if (await destination.exists()) await _delete(destination);
    moved[file] = await file.rename(destination.path);
  }

  // The user can move the documents folder at any time.
  static Future<File?> _find(
    String path,
    Directory directory, [
    String suffix = '',
  ]) async {
    for (final original in {
      path,
      if (owns(path)) p.join(directory.path, p.basename(path)),
    }) {
      final file = File('$original$suffix');
      if (await file.exists()) return file;
    }
    return null;
  }
}
