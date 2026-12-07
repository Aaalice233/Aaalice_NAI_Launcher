import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

/// Append-only line storage that scans a file in bounded chunks.
///
/// A valid final JSON line is preserved even without a trailing newline. An
/// invalid final line is treated as an interrupted append and ignored. No file
/// handle escapes any method, even if a caller stops early or throws.
class SessionJsonlLineStorage {
  const SessionJsonlLineStorage(this.file, {this.chunkSize = 64 * 1024});

  final io.File file;
  final int chunkSize;

  /// Reads at most [maxLines] lines; a null bound reads to the end of file.
  /// A non-positive bound yields nothing and touches no chunk.
  Iterable<String> readCompleteLinesSync({int? maxLines}) =>
      scanCompleteLinesSync(maxLines: maxLines).lines;

  /// Reads complete lines and reports whether an unterminated, syntactically
  /// incomplete crash tail at EOF was ignored.
  ({List<String> lines, bool droppedIncompleteTail}) scanCompleteLinesSync({
    int? maxLines,
  }) {
    final lines = <String>[];
    final result = forEachCompleteLineSync((line, _) {
      lines.add(line);
      return true;
    }, maxLines: maxLines);
    return (
      lines: lines,
      droppedIncompleteTail: result.droppedIncompleteTail,
    );
  }

  /// Streams complete lines one-by-one into [onLine] without accumulating the
  /// full file in memory.
  ///
  /// Returning `false` from [onLine] stops scanning early. The underlying file
  /// handle is always closed in `finally`, even if [onLine] stops early or
  /// throws.
  ({int lineCount, bool droppedIncompleteTail}) forEachCompleteLineSync(
    bool Function(String line, int lineNumber) onLine, {
    int? maxLines,
  }) {
    if (maxLines != null && maxLines <= 0) {
      return (lineCount: 0, droppedIncompleteTail: false);
    }
    if (!file.existsSync()) {
      return (lineCount: 0, droppedIncompleteTail: false);
    }
    var lineCount = 0;
    var droppedIncompleteTail = false;
    final handle = file.openSync();
    final pending = BytesBuilder(copy: false);
    try {
      while (true) {
        final chunk = handle.readSync(chunkSize);
        if (chunk.isEmpty) break;
        var start = 0;
        for (var index = 0; index < chunk.length; index++) {
          if (chunk[index] != 0x0a) continue;
          final String line;
          if (pending.isEmpty) {
            final end = index > start && chunk[index - 1] == 0x0d
                ? index - 1
                : index;
            line = utf8.decode(
              Uint8List.sublistView(chunk, start, end),
              allowMalformed: true,
            );
          } else {
            if (index > start) {
              pending.add(Uint8List.sublistView(chunk, start, index));
            }
            final bytes = pending.takeBytes();
            final length = bytes.isNotEmpty && bytes.last == 0x0d
                ? bytes.length - 1
                : bytes.length;
            line = utf8.decode(
              Uint8List.sublistView(bytes, 0, length),
              allowMalformed: true,
            );
          }
          start = index + 1;
          lineCount++;
          final shouldContinue = onLine(line, lineCount);
          if (!shouldContinue || (maxLines != null && lineCount >= maxLines)) {
            return (lineCount: lineCount, droppedIncompleteTail: false);
          }
        }
        if (start < chunk.length) {
          pending.add(Uint8List.sublistView(chunk, start));
        }
      }
      final tail = pending.takeBytes();
      if (_isCompleteJsonLine(tail)) {
        final length = tail.isNotEmpty && tail.last == 0x0d
            ? tail.length - 1
            : tail.length;
        lineCount++;
        onLine(utf8.decode(Uint8List.sublistView(tail, 0, length)), lineCount);
      } else if (tail.isNotEmpty) {
        droppedIncompleteTail = true;
      }
    } finally {
      handle.closeSync();
    }
    return (lineCount: lineCount, droppedIncompleteTail: droppedIncompleteTail);
  }

  /// Repairs any incomplete tail and appends [value] in a single handle open,
  /// guaranteeing handle closure in `finally`.
  void appendJsonSync(Map<String, dynamic> value) {
    appendJsonBatchSync([value]);
  }

  /// Repairs any incomplete tail once and appends all [values] in a single
  /// handle open, guaranteeing handle closure in `finally`.
  void appendJsonBatchSync(Iterable<Map<String, dynamic>> values) {
    final encoded = BytesBuilder(copy: false);
    for (final value in values) {
      encoded.add(utf8.encode('${jsonEncode(value)}\n'));
    }
    final payload = encoded.takeBytes();
    if (payload.isEmpty) return;

    final handle = file.openSync(mode: io.FileMode.append);
    try {
      _repairIncompleteTailSync(handle);
      handle.setPositionSync(handle.lengthSync());
      handle.writeFromSync(payload);
    } finally {
      handle.closeSync();
    }
  }

  void _repairIncompleteTailSync(io.RandomAccessFile handle) {
    final length = handle.lengthSync();
    if (length == 0) return;
    handle.setPositionSync(length - 1);
    if (handle.readByteSync() == 0x0a) return;

    var end = length;
    while (end > 0) {
      final start = (end - chunkSize).clamp(0, end);
      handle.setPositionSync(start);
      final chunk = handle.readSync(end - start);
      final newline = chunk.lastIndexOf(0x0a);
      if (newline >= 0) {
        final tailStart = start + newline + 1;
        handle.setPositionSync(tailStart);
        final tail = handle.readSync(length - tailStart);
        if (_isCompleteJsonLine(tail)) {
          handle.setPositionSync(length);
          handle.writeByteSync(0x0a);
        } else {
          handle.truncateSync(tailStart);
        }
        return;
      }
      end = start;
    }

    handle.setPositionSync(0);
    final tail = handle.readSync(length);
    if (_isCompleteJsonLine(tail)) {
      handle.setPositionSync(length);
      handle.writeByteSync(0x0a);
    } else {
      handle.truncateSync(0);
    }
  }

  bool _isCompleteJsonLine(Uint8List bytes) {
    if (bytes.isEmpty) return false;
    try {
      jsonDecode(utf8.decode(bytes));
      return true;
    } on FormatException {
      return false;
    }
  }
}
