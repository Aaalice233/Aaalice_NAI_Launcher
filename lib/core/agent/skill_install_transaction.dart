import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// What a transaction installs, which of that replaces something, what of those
/// was moved away already, and what still waits to be moved in place.
typedef _Journal = ({
  List<String> names,
  Set<String> replaced,
  Set<String> movedAway,
  Set<String> waiting,
});

/// Moves several Skills in place so that all of them get there or none. Each
/// transaction is a folder that holds a journal from its start to its end.
class SkillInstallTransactionManager {
  const SkillInstallTransactionManager({this.maxNames = 500});

  final int maxNames;

  static const _journalName = 'transaction.json';

  Future<void> writeJournal({
    required Directory transaction,
    required Iterable<String> names,
    required Iterable<String> backedUpNames,
  }) => File(p.join(transaction.path, _journalName)).writeAsString(
    jsonEncode({
      'names': names.toList(),
      'backedUpNames': backedUpNames.toList(),
    }),
    flush: true,
  );

  /// Ends [transaction]. Without its journal, nothing undoes it anymore.
  Future<void> delete(Directory transaction) async {
    try {
      final journal = File(p.join(transaction.path, _journalName));
      if (await journal.exists()) await journal.delete();
      await transaction.delete(recursive: true);
    } on FileSystemException {
      // Another program has a file open. The next recovery deletes the rest.
    }
  }

  Future<void> setModificationTime(List<File> files, DateTime time) async {
    try {
      for (final file in files) {
        await file.setLastModified(time);
      }
    } on FileSystemException {
      // Some network drives refuse this, and a Skill works without it.
    }
  }

  /// Whether an install into [targetDirectory] is running or was interrupted.
  /// The remains of one that is over do not count.
  Future<bool> hasUnfinishedInstall(Directory targetDirectory) async {
    for (final entity in await _transactionsIn(targetDirectory)) {
      if (entity is! Directory || !await _isOver(entity)) return true;
    }
    return false;
  }

  Future<void> recoverInterruptedInstalls(Directory targetDirectory) async {
    for (final entity in await _transactionsIn(targetDirectory)) {
      if (await FileSystemEntity.type(entity.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const FormatException(
          'Skill import transaction must be a regular directory.',
        );
      }
      await recoverTransaction(Directory(entity.path), targetDirectory);
    }
  }

  /// Ends [transaction] and puts everything back to how it was before, unless
  /// all of its Skills got in place.
  Future<void> recoverTransaction(
    Directory transaction,
    Directory targetDirectory,
  ) async {
    if (!await transaction.exists()) return;
    await _validateTransactionRoot(transaction, targetDirectory);
    final journal = await _readJournal(transaction);
    if (journal != null) await _undo(journal, transaction, targetDirectory);
    await delete(transaction);
  }

  /// 4.4.2 marked a transaction as committed before it deleted all of it.
  static Future<bool> _isOver(Directory transaction) async =>
      await _typeOf(p.join(transaction.path, _journalName)) ==
          FileSystemEntityType.notFound ||
      await _typeOf(p.join(transaction.path, 'committed')) ==
          FileSystemEntityType.file;

  /// Null if there is nothing to undo.
  Future<_Journal?> _readJournal(Directory transaction) async {
    if (await _isOver(transaction)) return null;
    final file = File(p.join(transaction.path, _journalName));
    final backups = Directory(p.join(transaction.path, 'backups'));
    // Both are there until a transaction is over, but 4.4.2 may have been
    // interrupted while it deleted them in any order.
    if (!await _isPresent(
          file.path,
          FileSystemEntityType.file,
          orElse: 'Invalid Skill import transaction journal.',
        ) ||
        !await _isPresent(
          backups.path,
          FileSystemEntityType.directory,
          orElse: 'Invalid Skill import backup directory.',
        )) {
      return null;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(await file.readAsBytes()));
    } on FormatException {
      // Nothing is moved before the journal is written completely.
      if (!await backups.list(followLinks: false).isEmpty) rethrow;
      return null;
    }
    if (decoded is! Map ||
        decoded.keys.any((key) => key != 'names' && key != 'backedUpNames') ||
        decoded['names'] is! List ||
        decoded['backedUpNames'] is! List) {
      throw const FormatException('Invalid Skill import transaction.');
    }
    final names = _validatedNames(decoded['names'] as List);
    final replaced = _validatedNames(decoded['backedUpNames'] as List).toSet();
    if (!names.toSet().containsAll(replaced)) {
      throw const FormatException('Invalid Skill import transaction names.');
    }
    final stagedPath = p.join(transaction.path, 'staged');
    final waiting = {
      if (await _isPresent(
        stagedPath,
        FileSystemEntityType.directory,
        orElse: 'Invalid Skill import staging directory.',
      ))
        for (final name in names)
          if (await _isPresent(
            p.join(stagedPath, name),
            FileSystemEntityType.directory,
            orElse: 'Invalid staged Skill.',
          ))
            name,
    };
    final movedAway = <String>{};
    await for (final entity in backups.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (!replaced.contains(name)) {
        throw const FormatException('Unexpected Skill import backup.');
      }
      final type = await _typeOf(entity.path);
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.directory) {
        throw const FormatException('Invalid Skill import backup entity.');
      }
      movedAway.add(name);
    }
    return (
      names: names,
      replaced: replaced,
      movedAway: movedAway,
      waiting: waiting,
    );
  }

  /// Takes the moves of an install back, last one first. Each step leaves what
  /// an interrupted install does, so this can itself be interrupted.
  ///
  /// Once all Skills got in place, the user may have edited them. Then only the
  /// old version of one that is gone comes back. Either the user deleted it, or
  /// 4.4.2 did and was interrupted before it put the old version back.
  Future<void> _undo(
    _Journal journal,
    Directory transaction,
    Directory targetDirectory,
  ) async {
    final (:names, :replaced, :movedAway, :waiting) = journal;
    for (final name in names.reversed) {
      final destination = Directory(p.join(targetDirectory.path, name));
      final isMovedAway = movedAway.contains(name);
      // Otherwise, whatever is there does not come from this transaction.
      final isInstalled =
          !waiting.contains(name) && (isMovedAway || !replaced.contains(name));
      if (await _typeOf(destination.path) == FileSystemEntityType.directory) {
        if (isInstalled && waiting.isNotEmpty) {
          await renameEntity(
            destination.path,
            p.join(transaction.path, 'staged', name),
          );
        } else if (isMovedAway &&
            !await File(p.join(destination.path, 'SKILL.md')).exists()) {
          // Not a Skill, such as the rest of one that 4.4.2 was deleting. In
          // `staged`, it would look as if the install had not been complete.
          final aside = await transaction.createTemp('removed-');
          await renameEntity(destination.path, p.join(aside.path, name));
        }
      }
      if (isMovedAway &&
          await _typeOf(destination.path) == FileSystemEntityType.notFound) {
        await renameEntity(
          p.join(transaction.path, 'backups', name),
          destination.path,
        );
      }
    }
  }

  /// The last one comes first, as it may have moved away what another put in
  /// place.
  static Future<List<FileSystemEntity>> _transactionsIn(
    Directory targetDirectory,
  ) async {
    if (!await targetDirectory.exists()) return const [];
    return [
      await for (final entity in targetDirectory.list(followLinks: false))
        if (p.basename(entity.path).startsWith('.skill-import-')) entity,
    ]..sort((a, b) => b.path.compareTo(a.path));
  }

  static Future<FileSystemEntityType> _typeOf(String path) =>
      FileSystemEntity.type(path, followLinks: false);

  /// Throws if there is something of another [type] at [path].
  static Future<bool> _isPresent(
    String path,
    FileSystemEntityType type, {
    required String orElse,
  }) async {
    final actual = await _typeOf(path);
    if (actual == FileSystemEntityType.notFound) return false;
    if (actual != type) throw FormatException(orElse);
    return true;
  }

  Future<void> _validateTransactionRoot(
    Directory transaction,
    Directory targetDirectory,
  ) async {
    if (await FileSystemEntity.type(transaction.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FormatException(
        'Skill import transaction must be a regular directory.',
      );
    }
    final targetRoot = await targetDirectory.resolveSymbolicLinks();
    final transactionRoot = await transaction.resolveSymbolicLinks();
    if (p.dirname(p.normalize(p.absolute(transaction.path))) !=
            p.normalize(p.absolute(targetDirectory.path)) ||
        !p.isWithin(targetRoot, transactionRoot)) {
      throw const FormatException('Skill import transaction escapes target.');
    }
  }

  List<String> _validatedNames(List<Object?> values) {
    final names = <String>[];
    for (final value in values) {
      if (value is! String ||
          !RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$').hasMatch(value) ||
          value.contains('--')) {
        throw const FormatException('Invalid Skill import transaction name.');
      }
      names.add(value);
    }
    if (names.length != names.toSet().length || names.length > maxNames) {
      throw const FormatException('Invalid Skill import transaction names.');
    }
    return names;
  }

  Future<void> renameEntity(String source, String destination) async {
    final type = await FileSystemEntity.type(source, followLinks: false);
    switch (type) {
      case FileSystemEntityType.directory:
        await Directory(source).rename(destination);
        return;
      case FileSystemEntityType.file:
        await File(source).rename(destination);
        return;
      case FileSystemEntityType.link:
        throw FileSystemException(
          'Symbolic links cannot be moved by Skill transactions.',
          source,
        );
      case FileSystemEntityType.notFound:
        throw FileSystemException(
          'Import transaction entity is missing.',
          source,
        );
      default:
        throw FileSystemException(
          'Unsupported import transaction entity.',
          source,
        );
    }
  }
}
