import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/item_batches.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';

void main() {
  /// Runs [items] and returns how many were done from one report to the next.
  Future<List<int>> batchSizes(
    List<int> items, {
    int Function(int item)? bytesOf,
  }) async {
    final sizes = <int>[];
    var started = 0;
    var completed = 0;
    final results = await mapInBatches(
      items,
      (item) async {
        started++;
        await Future<void>.delayed(Duration.zero);
        return item * 2;
      },
      bytesOf: bytesOf,
      onProgress: (count) {
        expect(count, started);
        sizes.add(count - completed);
        completed = count;
      },
    );
    expect(results, [for (final item in items) item * 2]);
    return sizes;
  }

  test('batches are limited by their number of items', () async {
    final items = List.generate(maxBatchItems * 2 + 1, (index) => index);

    expect(await batchSizes(items), [maxBatchItems, maxBatchItems, 1]);
  });

  test('batches are limited by their size, except for a single item', () async {
    final sizes = [
      maxBatchBytes * 3,
      maxBatchBytes ~/ 2,
      maxBatchBytes ~/ 2,
      1,
      maxBatchBytes * 3,
      1,
      1,
    ];

    expect(
      await batchSizes(
        List.generate(sizes.length, (index) => index),
        bytesOf: (index) => sizes[index],
      ),
      [1, 2, 1, 1, 2],
    );
  });

  test('nothing to do is no batch at all', () async {
    expect(await batchSizes(const []), isEmpty);
  });

  test('a cancelled operation starts no further batch', () async {
    final token = OperationToken();
    final started = <int>[];

    await expectLater(
      mapInBatches(
        List.generate(maxBatchItems * 3, (index) => index),
        (item) async => started.add(item),
        token: token,
        onProgress: (_) => token.cancel(),
      ),
      throwsA(isA<OperationCancelledException>()),
    );

    expect(started, hasLength(maxBatchItems));
  });

  test('a paused operation continues where it stopped', () async {
    final token = OperationToken();
    final paused = Completer<void>();
    final started = <int>[];

    final results = mapInBatches(
      List.generate(maxBatchItems + 1, (index) => index),
      (item) async => started.add(item),
      token: token,
      onProgress: (completed) {
        if (paused.isCompleted) return;
        token.pause();
        paused.complete();
      },
    );
    await paused.future;
    await Future<void>.delayed(Duration.zero);
    expect(started, hasLength(maxBatchItems));

    token.resume();
    await results;
    expect(started, hasLength(maxBatchItems + 1));
  });

  test('work without a token is not cancelled with its operation', () async {
    final operation = OperationToken();

    final results = await operation.runInScope(
      () => mapInBatches(
        List.generate(maxBatchItems + 1, (index) => index),
        (item) async => item,
        onProgress: (_) => operation.cancel(),
      ),
    );

    expect(results, hasLength(maxBatchItems + 1));
  });
}
