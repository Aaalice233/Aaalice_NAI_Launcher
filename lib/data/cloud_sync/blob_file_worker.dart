import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/item_batches.dart';

/// Size and times of a file. They change whenever it is written.
typedef BlobFileState = ({int size, int modified, int changed});

/// Work on the file of one blob.
class BlobFileRequest {
  /// Makes sure that the file holds [content], whose hash is [sha256].
  BlobFileRequest.store(Uint8List this.content, this.sha256, {this.known})
    : length = content.length,
      wantsContent = false;

  const BlobFileRequest.check({
    required this.length,
    required this.sha256,
    this.known,
    this.wantsContent = false,
  }) : content = null;

  final Uint8List? content;
  final int length;
  final String sha256;

  /// Whether the result has to include what the file holds.
  final bool wantsContent;

  /// The state in which the content of the file has been verified.
  final BlobFileState? known;

  int get _bytesInMemory => content != null || wantsContent ? length : 0;
}

/// An intact blob has a [state], a damaged one a [failure], a missing one none.
class BlobFileResult {
  const BlobFileResult({
    this.state,
    this.content,
    this.failure,
    this.isWritten = false,
    this.isHashed = false,
  });

  final BlobFileState? state;
  final Uint8List? content;
  final String? failure;
  final bool isWritten;
  final bool isHashed;

  bool get isIntact => state != null;
}

typedef _Job = ({
  List<BlobFileRequest> requests,
  Completer<List<BlobFileResult>> results,
});

/// Works on small files in a background isolate, where synchronous calls cost a
/// fraction of the asynchronous ones. Jobs that arrive during a batch form the
/// next one, so there is only one writer: several would wait for each other when
/// Windows moves their files between directories.
class BlobFileWorker {
  BlobFileWorker(this._directory, this._temporary);

  final Directory _directory;
  final Directory _temporary;
  final List<_Job> _waiting = [];
  bool _isRunning = false;

  /// Does [requests] and returns their results in the same order.
  Future<List<BlobFileResult>> run(List<BlobFileRequest> requests) {
    if (requests.isEmpty) return Future.value(const []);
    final results = Completer<List<BlobFileResult>>();
    _waiting.add((requests: requests, results: results));
    if (!_isRunning) {
      _isRunning = true;
      scheduleMicrotask(_runWaiting);
    }
    return results.future;
  }

  Future<void> _runWaiting() async {
    while (_waiting.isNotEmpty) {
      final batch = _takeBatch();
      try {
        final results = await _inBackground(_directory.path, _temporary.path, [
          for (final job in batch) ...job.requests,
        ]);
        var start = 0;
        for (final job in batch) {
          final end = start + job.requests.length;
          job.results.complete(results.sublist(start, end));
          start = end;
        }
      } catch (error, stackTrace) {
        for (final job in batch) {
          job.results.completeError(error, stackTrace);
        }
      }
    }
    _isRunning = false;
  }

  List<_Job> _takeBatch() {
    var count = 0;
    var bytes = 0;
    for (final job in _waiting) {
      bytes += job.requests.fold(0, (sum, it) => sum + it._bytesInMemory);
      if (count > 0 && bytes > maxBatchBytes) break;
      count++;
    }
    final batch = _waiting.sublist(0, count);
    _waiting.removeRange(0, count);
    return batch;
  }

  // Static, so that the closure takes nothing but its arguments along.
  static Future<List<BlobFileResult>> _inBackground(
    String directory,
    String temporary,
    List<BlobFileRequest> requests,
  ) => Isolate.run(() {
    if (requests.any((request) => request.content != null)) {
      Directory(directory).createSync(recursive: true);
      Directory(temporary).createSync(recursive: true);
    }
    final random = Random.secure();
    // Requests for the same blob often come together, before the first of them
    // has told whether it is intact.
    final verified = <String, BlobFileState>{};
    BlobFileResult work(BlobFileRequest request) {
      final file = File('$directory/${request.sha256}');
      final known = verified[request.sha256] ?? request.known;
      final result = request.content == null
          ? _check(file, request, known)
          : _store(
              file,
              request,
              known,
              File(
                '$temporary/${DateTime.now().microsecondsSinceEpoch}-'
                '${random.nextInt(1 << 32).toRadixString(16)}',
              ),
            );
      if (result.state case final state?) verified[request.sha256] = state;
      return result;
    }

    return requests.map(work).toList();
  });

  static BlobFileResult _store(
    File target,
    BlobFileRequest request,
    BlobFileState? known,
    File temporary,
  ) {
    // Most of a library is stored already and needs no file written.
    final existing = _check(target, request, known);
    if (existing.isIntact) return existing;
    try {
      temporary
        ..writeAsBytesSync(request.content!)
        ..renameSync(target.path);
    } on FileSystemException {
      if (temporary.existsSync()) temporary.deleteSync();
      // Another process may have stored the same content meanwhile.
      final stored = _check(target, request, known);
      if (!stored.isIntact) rethrow;
      return stored;
    }
    return BlobFileResult(state: _stateOf(target.statSync()), isWritten: true);
  }

  static BlobFileResult _check(
    File file,
    BlobFileRequest request,
    BlobFileState? known,
  ) {
    final stat = file.statSync();
    if (stat.type == FileSystemEntityType.notFound) {
      return const BlobFileResult();
    }
    if (stat.type != FileSystemEntityType.file || stat.size != request.length) {
      return const BlobFileResult(failure: 'verified blob is truncated');
    }
    final state = _stateOf(stat);
    final isVerified = state == known;
    if (isVerified && !request.wantsContent) {
      return BlobFileResult(state: state);
    }
    final content = file.readAsBytesSync();
    if (content.length != request.length) {
      return const BlobFileResult(
        failure: 'verified blob changed while it was read',
      );
    }
    if (!isVerified && '${sha256.convert(content)}' != request.sha256) {
      return const BlobFileResult(
        failure: 'verified blob checksum mismatch',
        isHashed: true,
      );
    }
    return BlobFileResult(
      state: state,
      content: request.wantsContent ? content : null,
      isHashed: !isVerified,
    );
  }

  static BlobFileState _stateOf(FileStat stat) => (
    size: stat.size,
    modified: stat.modified.microsecondsSinceEpoch,
    changed: stat.changed.microsecondsSinceEpoch,
  );
}
