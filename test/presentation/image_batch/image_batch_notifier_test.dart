import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/services/android_foreground_task_service.dart';
import 'package:nai_launcher/data/models/gallery/gallery_index_admission.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_job.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_notifier.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_operation.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_saver.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_source.dart';

import '../../helpers/pending_derivative_copy_saver.dart';
import '../../helpers/recording_foreground_service.dart';
import '../../helpers/scripted_batch_operation.dart';

void main() {
  late PendingDerivativeCopySaver saver;
  late List<ImageBatchJob> pauses;
  late ProviderContainer container;

  void open({
    PendingDerivativeCopySaver? withSaver,
    AndroidForegroundTaskService? foreground,
  }) {
    saver = withSaver ?? PendingDerivativeCopySaver();
    pauses = [];
    container = ProviderContainer(
      overrides: [
        derivativeCopySaverProvider.overrideWithValue(saver.saver),
        if (foreground != null)
          androidForegroundTaskServiceProvider.overrideWithValue(foreground),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(saver.releaseAll);
  }

  ImageBatchNotifier notifier() => container.read(imageBatchProvider.notifier);
  ImageBatchJob job() => container.read(imageBatchProvider)!;
  List<ImageBatchItemStatus> statuses() => [
    for (final item in job().items) item.status,
  ];
  Future<ScriptedBatchOperation> start(ScriptedBatchOperation operation) async {
    expect(notifier().start((_) => operation, onPaused: pauses.add), isTrue);
    await pumpEventQueue();
    return operation;
  }

  const pending = ImageBatchItemStatus.pending;
  const running = ImageBatchItemStatus.running;
  const saved = ImageBatchItemStatus.saved;
  const failed = ImageBatchItemStatus.failed;

  test('images are processed one at a time and saved as they finish', () async {
    open();
    final operation = await start(ScriptedBatchOperation(3));
    expect(operation.rendered, [0]);
    expect(statuses(), [running, pending, pending]);
    expect(job().unfinishedCount, 3);

    operation.complete(0);
    await pumpEventQueue();
    expect(operation.rendered, [0, 1]);
    expect(statuses(), [saved, running, pending]);
    expect(job().items.first.output?.width, 200);
    expect(saver.writes, [saver.outputPathFor('image0_upscaled.png')]);
    expect(saver.admissions, hasLength(1));
    expect(pauses, isEmpty);

    operation.complete(1);
    await pumpEventQueue();
    operation.complete(2);
    await pumpEventQueue();
    expect(job().phase, ImageBatchPhase.ended);
    expect(job().savedCount, 3);
    expect(job().haltedBy, isNull);
    expect(pauses.single, same(job()));
  });

  test('a failed image does not hold up the rest and can be retried', () async {
    open();
    final operation = await start(ScriptedBatchOperation(3));
    operation.complete(0);
    await pumpEventQueue();
    operation.fail(1, StateError('broken'));
    await pumpEventQueue();
    operation.complete(2);
    await pumpEventQueue();
    expect(statuses(), [saved, failed, saved]);
    expect(job().items[1].error, isA<StateError>());
    expect(job().phase, ImageBatchPhase.ended);

    notifier().continueRemaining();
    await pumpEventQueue();
    expect(operation.rendered, [0, 1, 2]);
    notifier().retryFailed();
    await pumpEventQueue();
    expect(operation.rendered, [0, 1, 2, 1]);
    operation.complete(1);
    await pumpEventQueue();
    expect(statuses(), [saved, saved, saved]);
    expect(pauses, hasLength(2));
  });

  test('a halting error leaves the rest untouched until continued', () async {
    open();
    final offline = StateError('offline');
    final operation = await start(ScriptedBatchOperation(3, haltsOn: offline));
    operation.fail(0, offline);
    await pumpEventQueue();
    expect(statuses(), [failed, pending, pending]);
    expect(job().phase, ImageBatchPhase.ended);
    expect(job().haltedBy, same(offline));

    notifier().continueRemaining();
    await pumpEventQueue();
    expect(operation.rendered, [0, 1]);
    expect(job().haltedBy, isNull);
  });

  test('retrying leaves the images that were never reached alone', () async {
    open();
    final offline = StateError('offline');
    final operation = await start(ScriptedBatchOperation(3, haltsOn: offline));
    operation.fail(0, offline);
    await pumpEventQueue();

    notifier().retryFailed();
    await pumpEventQueue();
    operation.complete(0);
    await pumpEventQueue();
    expect(operation.rendered, [0, 0]);
    expect(statuses(), [saved, pending, pending]);
    expect(job().phase, ImageBatchPhase.ended);
  });

  test('a source that cannot be read only fails itself', () async {
    open();
    final sources = [
      DerivativeSource(
        fileName: 'gone.png',
        readBytes: () async => throw StateError('gone'),
        thumbnail: MemoryImage(Uint8List(0)),
      ),
      ...ScriptedBatchOperation.sourcesOf(1),
    ];
    final operation = await start(ScriptedBatchOperation(2, sources: sources));
    expect(statuses(), [failed, running]);
    expect(job().items.first.error, isA<ImageBatchSourceException>());
    expect(operation.rendered, [1]);
  });

  group('stopping', () {
    test('drops the current image when it can be interrupted', () async {
      open();
      final operation = await start(ScriptedBatchOperation(3));
      operation.complete(0);
      await pumpEventQueue();
      notifier().stop();
      expect(job().phase, ImageBatchPhase.stopping);
      await pumpEventQueue();
      expect(statuses(), [saved, pending, pending]);
      expect(job().phase, ImageBatchPhase.ended);
      expect(pauses, hasLength(1));

      notifier().continueRemaining();
      await pumpEventQueue();
      expect(operation.rendered, [0, 1, 1]);
    });

    test('keeps the result of an image that was already paid for', () async {
      open();
      final operation = await start(
        ScriptedBatchOperation(3, canInterrupt: false),
      );
      notifier().stop();
      await pumpEventQueue();
      expect(job().phase, ImageBatchPhase.stopping);
      operation.complete(0);
      await pumpEventQueue();
      expect(statuses(), [saved, pending, pending]);
      expect(job().phase, ImageBatchPhase.ended);
      expect(operation.rendered, [0]);
    });

    test('a failure after the stop request is still reported', () async {
      open();
      final operation = await start(
        ScriptedBatchOperation(2, canInterrupt: false),
      );
      notifier().stop();
      operation.fail(0, StateError('rejected'));
      await pumpEventQueue();
      expect(statuses(), [failed, pending]);
    });
  });

  group('one image per click', () {
    test('waits after every image and sends nothing by itself', () async {
      open();
      final operation = await start(
        ScriptedBatchOperation(3, automatic: false),
      );
      operation.complete(0);
      await pumpEventQueue();
      expect(job().phase, ImageBatchPhase.awaitingUser);
      expect(operation.rendered, [0]);
      expect(pauses, hasLength(1));

      notifier().continueRemaining();
      await pumpEventQueue();
      operation.complete(1);
      await pumpEventQueue();
      expect(job().phase, ImageBatchPhase.awaitingUser);
      expect(operation.rendered, [0, 1]);

      operation.automatic = true;
      notifier().continueRemaining();
      await pumpEventQueue();
      operation.complete(2);
      await pumpEventQueue();
      expect(job().phase, ImageBatchPhase.ended);
      expect(job().savedCount, 3);
    });

    test('allowing it midway does not send the next one by itself', () async {
      open();
      final operation = await start(
        ScriptedBatchOperation(3, automatic: false),
      );
      operation.automatic = true;
      operation.complete(0);
      await pumpEventQueue();
      expect(operation.rendered, [0]);
      expect(job().phase, ImageBatchPhase.awaitingUser);
    });

    test('retrying also takes one image per click', () async {
      open();
      final rejected = StateError('rejected');
      final operation = await start(
        ScriptedBatchOperation(3, automatic: false, haltsOn: rejected),
      );
      operation.fail(0, rejected);
      await pumpEventQueue();
      notifier().continueRemaining();
      await pumpEventQueue();
      operation.fail(1, rejected);
      await pumpEventQueue();
      expect(statuses(), [failed, failed, pending]);

      notifier().retryFailed();
      await pumpEventQueue();
      expect(statuses(), [running, failed, pending]);
      operation.complete(0);
      await pumpEventQueue();
      expect(operation.rendered, [0, 1, 0]);
      expect(statuses(), [saved, failed, pending]);
      expect(job().phase, ImageBatchPhase.awaitingUser);
    });

    test('revoking the permission stops after the current image', () async {
      open();
      final operation = await start(ScriptedBatchOperation(3));
      operation.automatic = false;
      operation.complete(0);
      await pumpEventQueue();
      expect(job().phase, ImageBatchPhase.awaitingUser);
      expect(operation.rendered, [0]);
    });

    test('stopping while waiting ends the batch at once', () async {
      open();
      final operation = await start(
        ScriptedBatchOperation(2, automatic: false),
      );
      operation.complete(0);
      await pumpEventQueue();
      notifier().stop();
      expect(job().phase, ImageBatchPhase.ended);
      expect(job().pendingCount, 1);
    });
  });

  group('retrying', () {
    test(
      'an image that keeps failing never blocks the ones after it',
      () async {
        open();
        final rejected = StateError('rejected');
        final operation = await start(
          ScriptedBatchOperation(3, automatic: false, haltsOn: rejected),
        );
        operation.fail(0, StateError('unreadable'));
        await pumpEventQueue();
        notifier().continueRemaining();
        await pumpEventQueue();
        operation.fail(1, rejected);
        await pumpEventQueue();
        expect(statuses(), [failed, failed, pending]);

        notifier().retryFailed();
        await pumpEventQueue();
        expect(operation.rendered, [0, 1, 0]);
        operation.fail(0, StateError('unreadable'));
        await pumpEventQueue();

        notifier().retryFailed();
        await pumpEventQueue();
        expect(operation.rendered, [0, 1, 0, 1]);
        operation.complete(1);
        await pumpEventQueue();
        expect(statuses(), [failed, saved, pending]);
      },
    );

    test(
      'results that only need saving go first and all in one click',
      () async {
        open();
        final operation = await start(
          ScriptedBatchOperation(4, automatic: false, anlasCost: 3),
        );
        operation.fail(0, StateError('unreadable'));
        await pumpEventQueue();
        saver.writeError = const FileSystemException('disk full');
        for (final index in [1, 2]) {
          notifier().continueRemaining();
          await pumpEventQueue();
          operation.complete(index);
          await pumpEventQueue();
        }
        expect(statuses(), [failed, failed, failed, pending]);
        expect(job().indexesFor(failed), [1, 2]);
        expect(job().anlasCostOf(failed), 0);

        saver.writeError = null;
        notifier().retryFailed();
        await pumpEventQueue();
        expect(statuses(), [failed, saved, saved, pending]);
        expect(operation.rendered, [0, 1, 2]);
        expect(job().phase, ImageBatchPhase.awaitingUser);
        expect(job().anlasCostOf(failed), 3);
      },
    );

    test('a click that also saves results sends one request at most', () async {
      open();
      final operation = await start(ScriptedBatchOperation(3));
      saver.writeError = const FileSystemException('disk full');
      operation.complete(0);
      await pumpEventQueue();
      saver.writeError = null;
      notifier().continueRemaining();
      await pumpEventQueue();
      for (final index in [1, 2]) {
        operation.fail(index, StateError('busy'));
        await pumpEventQueue();
      }
      expect(job().indexesFor(failed), [0, 1, 2]);

      notifier().retryFailed();
      // 点下之后才关掉“允许自动连续”
      operation.automatic = false;
      await pumpEventQueue();
      expect(statuses(), [saved, running, failed]);
      operation.complete(1);
      await pumpEventQueue();
      expect(statuses(), [saved, saved, failed]);
      expect(operation.rendered, [0, 1, 2, 1]);
    });
  });

  group('saving', () {
    test('a result that could not be written is only saved again', () async {
      open();
      saver.writeError = const FileSystemException('disk full');
      final operation = await start(ScriptedBatchOperation(2));
      operation.complete(0);
      await pumpEventQueue();
      expect(statuses(), [failed, pending]);
      expect(
        job().haltedBy,
        isA<ImageBatchSaveException>().having(
          (error) => error.cause,
          'cause',
          same(saver.writeError),
        ),
      );
      expect(saver.writes, isEmpty);

      saver.writeError = null;
      notifier().retryFailed();
      await pumpEventQueue();
      expect(saver.writes, [saver.outputPathFor('image0_upscaled.png')]);
      expect(operation.rendered, [0]);
      expect(statuses(), [saved, pending]);
    });

    test('stopping a retry keeps the results it did not reach', () async {
      open();
      saver.writeError = const FileSystemException('disk full');
      final operation = await start(ScriptedBatchOperation(2, anlasCost: 3));
      operation.complete(0);
      await pumpEventQueue();
      notifier().continueRemaining();
      await pumpEventQueue();
      operation.complete(1);
      await pumpEventQueue();
      expect(statuses(), [failed, failed]);

      saver.writeError = null;
      container.listen(imageBatchProvider, (_, next) {
        if (next!.items.first.status == running) notifier().stop();
      });
      notifier().retryFailed();
      await pumpEventQueue();
      expect(statuses(), [saved, failed]);
      expect(job().hasUnsavedResults, isTrue);
      expect(job().anlasCostOf(failed), 0);

      notifier().retryFailed();
      await pumpEventQueue();
      expect(statuses(), [saved, saved]);
      expect(operation.rendered, [0, 1]);
    });

    test('a result can still be saved after its source is gone', () async {
      open();
      final source = ScriptedBatchOperation.sourcesOf(1).single;
      var sourceExists = true;
      final operation = await start(
        ScriptedBatchOperation(
          1,
          sources: [
            DerivativeSource(
              fileName: source.fileName,
              readBytes: () => sourceExists
                  ? source.readBytes()
                  : throw const FileSystemException('moved'),
              thumbnail: source.thumbnail,
            ),
          ],
        ),
      );
      saver.writeError = const FileSystemException('disk full');
      operation.complete(0);
      await pumpEventQueue();
      expect(statuses(), [failed]);

      sourceExists = false;
      saver.writeError = null;
      notifier().retryFailed();
      await pumpEventQueue();
      expect(statuses(), [saved]);
      expect(operation.rendered, [0]);
    });

    test(
      'without a gallery folder the batch halts and keeps the result',
      () async {
        open(withSaver: PendingDerivativeCopySaver(galleryRootPath: null));
        final operation = await start(ScriptedBatchOperation(2));
        operation.complete(0);
        await pumpEventQueue();
        expect(statuses(), [failed, pending]);
        expect(job().haltedBy, isA<ImageBatchSaveException>());

        notifier().retryFailed();
        await pumpEventQueue();
        expect(operation.rendered, [0]);
        expect(statuses().first, failed);
      },
    );

    test(
      'late follow-up failures are reported on the finished batch',
      () async {
        open();
        final operation = await start(ScriptedBatchOperation(1));
        operation.complete(0);
        await pumpEventQueue();
        expect(job().phase, ImageBatchPhase.ended);
        expect(job().galleryIndexFailed, isFalse);

        saver.indexing.complete(GalleryIndexAdmission.failed);
        saver.publishing.completeError(StateError('media store'));
        await pumpEventQueue();
        expect(job().galleryIndexFailed, isTrue);
        expect(job().systemGalleryFailed, isTrue);
      },
    );
  });

  group('in the background on Android', () {
    late RecordingForegroundService android;

    void openOnAndroid() {
      android = RecordingForegroundService();
      open(foreground: android.service);
    }

    test('the service is held until the last image is done', () async {
      openOnAndroid();
      final operation = await start(ScriptedBatchOperation(2));
      operation.complete(0);
      await pumpEventQueue();
      expect(statuses(), [saved, running]);
      expect(android.calls, ['start imageProcessing']);

      operation.complete(1);
      await pumpEventQueue();
      expect(android.calls, ['start imageProcessing', 'stop']);
    });

    test('an error that halts the batch ends the service', () async {
      openOnAndroid();
      final offline = StateError('offline');
      final operation = await start(
        ScriptedBatchOperation(2, haltsOn: offline),
      );
      operation.fail(0, offline);
      await pumpEventQueue();
      expect(android.calls, ['start imageProcessing', 'stop']);
    });

    test('stopping waits for a request that was already sent', () async {
      openOnAndroid();
      final operation = await start(
        ScriptedBatchOperation(2, canInterrupt: false),
      );
      notifier().stop();
      await pumpEventQueue();
      expect(android.calls, ['start imageProcessing']);

      operation.complete(0);
      await pumpEventQueue();
      expect(android.calls, ['start imageProcessing', 'stop']);
    });

    test('nothing is held while the user has to click', () async {
      openOnAndroid();
      final operation = await start(
        ScriptedBatchOperation(2, automatic: false),
      );
      operation.complete(0);
      await pumpEventQueue();
      expect(job().phase, ImageBatchPhase.awaitingUser);
      expect(android.calls, ['start imageProcessing', 'stop']);

      android.calls.clear();
      notifier().continueRemaining();
      await pumpEventQueue();
      expect(android.calls, ['start imageProcessing']);
      operation.complete(1);
      await pumpEventQueue();
      expect(android.calls, ['start imageProcessing', 'stop']);
    });

    test('a generation at the same time keeps the service', () async {
      openOnAndroid();
      final endGeneration = await android.service.acquire();
      final operation = await start(ScriptedBatchOperation(1));
      operation.complete(0);
      await pumpEventQueue();
      expect(android.calls, [
        'start ai',
        'update ai imageProcessing',
        'update ai',
      ]);

      await endGeneration();
      expect(android.calls.last, 'stop');
    });

    test('the batch runs even if the service does not start', () async {
      openOnAndroid();
      android.failsToStart = true;
      final operation = await start(ScriptedBatchOperation(1));
      operation.complete(0);
      await pumpEventQueue();
      expect(statuses(), [saved]);
      expect(android.calls, ['start imageProcessing']);
    });

    test(
      'stopping at the permission request leaves every image alone',
      () async {
        openOnAndroid();
        android.permission = Completer();
        final operation = await start(ScriptedBatchOperation(2));
        expect(job().phase, ImageBatchPhase.running);
        notifier().stop();
        android.permission!.complete();
        await pumpEventQueue();
        expect(operation.rendered, isEmpty);
        expect(statuses(), [pending, pending]);
        expect(job().phase, ImageBatchPhase.ended);
        expect(android.calls, ['start imageProcessing', 'stop']);
      },
    );

    test('leaving the app at the permission request is harmless', () async {
      openOnAndroid();
      android.permission = Completer();
      final operation = await start(ScriptedBatchOperation(1));
      container.dispose();
      android.permission!.complete();
      await pumpEventQueue();
      expect(operation.rendered, isEmpty);
      expect(android.calls, ['start imageProcessing', 'stop']);
    });
  });

  group('cost of the next click', () {
    test('covers what that click sends', () async {
      open();
      final rejected = StateError('rejected');
      final operation = await start(
        ScriptedBatchOperation(4, anlasCost: 3, haltsOn: rejected),
      );
      operation.fail(0, rejected);
      await pumpEventQueue();
      expect(job().anlasCostOf(pending), 9);
      expect(job().anlasCostOf(failed), 3);

      operation.automatic = false;
      expect(job().anlasCostOf(pending), 3);
    });

    test('leaves out results that only need saving', () async {
      open();
      saver.writeError = const FileSystemException('disk full');
      final operation = await start(ScriptedBatchOperation(2, anlasCost: 3));
      operation.complete(0);
      await pumpEventQueue();
      expect(job().anlasCostOf(failed), 0);
      expect(job().anlasCostOf(pending), 3);
    });
  });

  group('one batch at a time', () {
    test('a running batch is never replaced', () async {
      open();
      final operation = await start(ScriptedBatchOperation(2));
      expect(notifier().start((_) => ScriptedBatchOperation(1)), isFalse);
      notifier().dismiss();
      expect(job().operation, same(operation));
    });

    test('results that were not saved are only dropped on request', () async {
      open();
      saver.writeError = const FileSystemException('disk full');
      final operation = await start(ScriptedBatchOperation(1));
      operation.complete(0);
      await pumpEventQueue();
      expect(job().phase, ImageBatchPhase.ended);
      expect(notifier().start((_) => ScriptedBatchOperation(1)), isFalse);
      expect(job().operation, same(operation));

      notifier().dismiss();
      expect(notifier().start((_) => ScriptedBatchOperation(1)), isTrue);
    });

    test('an ended batch gives way or can be dismissed', () async {
      open();
      final operation = await start(ScriptedBatchOperation(1));
      operation.complete(0);
      await pumpEventQueue();
      final next = await start(ScriptedBatchOperation(1));
      expect(job().operation, same(next));

      next.complete(0);
      await pumpEventQueue();
      notifier().dismiss();
      expect(container.read(imageBatchProvider), isNull);
    });
  });
}
