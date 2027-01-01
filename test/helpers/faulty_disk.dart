import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Runs [attempt] once for every change that [fault] can prevent, and once
/// without any. It returns whether it still succeeded.
Future<void> atEveryChange(
  DiskFault fault,
  Future<bool> Function(FaultyDisk disk, String reason) attempt,
) async {
  for (final order in DeletionOrder.values) {
    final outcomes = <bool>{};
    for (var at = 1, isOver = false; !isOver; at++) {
      final disk = FaultyDisk(fault, at, order);
      final reason = '${fault.name} at change $at, ${order.name}';
      outcomes.add(await attempt(disk, reason));
      isOver = !disk.wasReached;
    }
    expect(outcomes, {false, true});
  }
}

/// What happens to an operation when it changes a file or folder.
enum DiskFault {
  kill('it is killed'),
  failOnce('a change fails', failures: 1),
  failTwice('two changes in a row fail', failures: 2),
  failOn('changes keep failing');

  const DiskFault(this.label, {this.failures});

  final String label;

  /// Null if there is no end to them.
  final int? failures;
}

/// File systems empty a folder in any order.
enum DeletionOrder { firstEntryFirst, secondEntryFirst }

/// Interrupts an operation right before change number [at] to its files.
base class FaultyDisk extends IOOverrides {
  FaultyDisk(this.fault, this.at, this.order);

  final DiskFault fault;
  final int at;
  final DeletionOrder order;
  final _killed = Completer<void>();
  var _changes = 0;

  bool get wasReached => _changes >= at;

  /// Returns the error of [operation], if it has one. Ends early if it is
  /// killed.
  Future<Object?> run(Future<void> Function() operation) async {
    try {
      await Future.any([
        _killed.future,
        IOOverrides.runWithIOOverrides(operation, this),
      ]);
      return null;
    } on Object catch (error) {
      return error;
    }
  }

  Future<void> beforeChange() async {
    _changes++;
    final failures = fault.failures;
    if (!wasReached || failures != null && _changes >= at + failures) return;
    if (fault != DiskFault.kill) {
      throw const FileSystemException('File in use');
    }
    _killed.complete();
    await Completer<void>().future;
  }

  @override
  Directory createDirectory(String path) => _Folder(path, this);

  @override
  File createFile(String path) => _File(path, this);
}

class _Folder extends Fake implements Directory {
  _Folder(this.path, this._disk);

  @override
  final String path;
  final FaultyDisk _disk;

  T _real<T>(T Function(Directory folder) use) =>
      Zone.root.run(() => use(Directory(path)));

  @override
  Future<bool> exists() async => _real((folder) => folder.existsSync());

  @override
  Future<String> resolveSymbolicLinks() async =>
      _real((folder) => folder.resolveSymbolicLinksSync());

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => Stream.fromIterable(
    _real(
      (folder) =>
          folder.listSync(recursive: recursive, followLinks: followLinks),
    ),
  );

  @override
  Future<Directory> create({bool recursive = false}) async {
    await _disk.beforeChange();
    _real((folder) => folder.createSync(recursive: recursive));
    return this;
  }

  @override
  Future<Directory> createTemp([String? prefix]) async {
    await _disk.beforeChange();
    final folder = _real((folder) => folder.createTempSync(prefix));
    return _disk.createDirectory(folder.path);
  }

  @override
  Future<Directory> rename(String newPath) async {
    await _disk.beforeChange();
    _real((folder) => folder.renameSync(newPath));
    return this;
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    final entities = _real((folder) => folder.listSync(followLinks: false))
      ..sort((a, b) => a.path.compareTo(b.path));
    final start = min(_disk.order.index, entities.length);
    for (final entity
        in entities.skip(start).followedBy(entities.take(start))) {
      await (entity is Directory
              ? _disk.createDirectory(entity.path)
              : _disk.createFile(entity.path))
          .delete(recursive: true);
    }
    await _disk.beforeChange();
    _real((folder) => folder.deleteSync());
    return this;
  }
}

class _File extends Fake implements File {
  _File(this.path, this._disk);

  @override
  final String path;
  final FaultyDisk _disk;

  T _real<T>(T Function(File file) use) => Zone.root.run(() => use(File(path)));

  @override
  Future<bool> exists() async => _real((file) => file.existsSync());

  @override
  Future<Uint8List> readAsBytes() async =>
      _real((file) => file.readAsBytesSync());

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    await _disk.beforeChange();
    _real((file) => file.writeAsStringSync(contents, flush: flush));
    return this;
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    await _disk.beforeChange();
    _real((file) => file.deleteSync());
    return this;
  }
}
