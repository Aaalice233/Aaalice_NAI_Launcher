import 'dart:io';

import 'operation.dart';

/// Limits for small items that are worked on at once. Phones have less memory
/// to spare.
const maxBatchItems = 512;
final maxBatchBytes = (Platform.isAndroid ? 1 : 4) * 1024 * 1024;

/// Runs [action] for a batch of [items] at a time and returns the results in
/// order. [token] can pause or cancel this between two batches, and [onBatch]
/// learns how many items each of them had.
Future<List<R>> mapInBatches<T, R>(
  Iterable<T> items,
  Future<R> Function(T item) action, {
  int Function(T item)? bytesOf,
  OperationToken? token,
  void Function(int count)? onBatch,
}) async {
  final results = <R>[];
  for (final batch in _batchesOf(items, bytesOf)) {
    await token?.checkpoint();
    results.addAll(await Future.wait(batch.map(action)));
    onBatch?.call(batch.length);
  }
  return results;
}

Iterable<List<T>> _batchesOf<T>(
  Iterable<T> items,
  int Function(T item)? bytesOf,
) sync* {
  var batch = <T>[];
  var bytes = 0;
  for (final item in items) {
    final size = bytesOf?.call(item) ?? 0;
    if (batch.length == maxBatchItems ||
        batch.isNotEmpty && bytes + size > maxBatchBytes) {
      yield batch;
      batch = [];
      bytes = 0;
    }
    batch.add(item);
    bytes += size;
  }
  if (batch.isNotEmpty) yield batch;
}
