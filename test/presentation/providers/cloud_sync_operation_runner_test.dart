import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_operation_runner.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_ui_provider.dart';

import '../../core/cloud_sync/coordinator_test_backend.dart';
import '../../data/cloud_sync/review/review_test_device.dart';

void main() {
  test(
    'pending preview blocks every operation that could replace it',
    () async {
      const pending = CloudSyncPreviewView(changes: []);
      var state = const CloudSyncUiState(pendingPreview: pending);
      final runner = CloudSyncOperationRunner(
        coordinator: () => fail('It got past the pending preview.'),
        readState: () => state,
        writeState: (value) => state = value,
        recordError: (_, {bool resetActivity = false}) {},
        readPendingFfdkjIntent: () => false,
        persistSyncState: (_, _) async {},
      );

      await expectLater(runner.previewInitial(), throwsStateError);
      await expectLater(
        runner.previewRestore('older-snapshot', OperationToken()),
        throwsStateError,
      );
      expect(state.pendingPreview, same(pending));
    },
  );

  group('pulling', () {
    late Directory root;
    late ReviewTestDevice here;
    late ReviewTestDevice there;
    late CloudSyncUiState state;
    late CloudSyncOperationRunner runner;
    late List<String> saved;
    late List<Object> errors;
    late bool isAskingToInstall;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('operation-runner-');
      final backend = CoordinatorTestBackend();
      ReviewTestDevice device(String name) =>
          ReviewTestDevice(backend, Directory('${root.path}/$name'));
      here = device('here');
      there = device('there');
      state = const CloudSyncUiState(remoteExists: true);
      saved = [];
      errors = [];
      isAskingToInstall = false;
      runner = CloudSyncOperationRunner(
        coordinator: () => here.coordinator,
        readState: () => state,
        writeState: (value) => state = value,
        recordError: (error, {bool resetActivity = false}) {
          errors.add(error);
          if (resetActivity) {
            state = state.copyWith(
              activityStatus: CloudSyncActivityStatus.idle,
              clearProgress: true,
            );
          }
        },
        readPendingFfdkjIntent: () => isAskingToInstall,
        persistSyncState: (revision, _) async => saved.add(revision),
      );

      there
        ..put(fixedTags, 'a')
        ..put(fixedTags, 'b');
      await there.push();
    });
    tearDown(() => root.delete(recursive: true));

    Future<CloudSyncPullReport?> pull() => runner.pull(OperationToken());
    String idOf(String title) => state.pendingPreview!.items
        .singleWhere((item) => item.title == title)
        .id;
    void expectIdle() {
      expect(state.activityStatus, CloudSyncActivityStatus.idle);
      expect(state.progress, isNull);
    }

    test('additions are made at once and counted', () async {
      final report = await pull();

      expect((report!.applied, report.kept), (2, 0));
      expect(here.models(fixedTags).keys, ['a', 'b']);
      expect(state.pendingPreview, isNull);
      expect(state.lastSync, isNotNull);
      expect(saved, [state.remoteRevision]);
      expectIdle();

      expect((await pull())!.applied, 0);
    });

    test('the dictionary question follows every outcome', () async {
      isAskingToInstall = true;
      await pull();
      expect(state.pendingFfdkjInstall, isTrue);

      // An interrupted pull was undone, but nothing else is finished yet.
      isAskingToInstall = false;
      there.put(fixedTags, 'a', {'content': 'new a'});
      await there.push();
      expect(await pull(), isNull);
      expect(state.pendingFfdkjInstall, isFalse);
      await runner.discardPreview();

      state = state.copyWith(pendingFfdkjInstall: true);
      here.backend.head = null;
      await expectLater(pull(), throwsA(anything));
      expect(state.pendingFfdkjInstall, isFalse);
    });

    test('additions wait as well once the sync record was lost', () async {
      await pull();
      expect(state.pendingPreview, isNull);
      there.put(fixedTags, 'c');
      await there.push();
      Directory('${here.root.path}/base')
          .listSync(recursive: true)
          .whereType<File>()
          .forEach((file) => file.writeAsBytesSync(const []));

      expect(await pull(), isNull);

      expect(state.pendingPreview!.isBaseLost, isTrue);
      expect(state.pendingPreview!.items.map((item) => item.title), ['c']);
      expect(here.models(fixedTags).keys, ['a', 'b']);
      expect(errors, isEmpty);
      expectIdle();
    });

    test('anything else waits and then follows the choice', () async {
      await pull();
      saved.clear();
      final lastSync = state.lastSync;
      there
        ..put(fixedTags, 'a', {'content': 'new a'})
        ..put(fixedTags, 'b', {'content': 'new b'})
        ..put(fixedTags, 'c');
      await there.push();
      final before = here.data;

      expect(await pull(), isNull);
      final preview = state.pendingPreview!;
      expect(preview.purpose, CloudSyncPreviewPurpose.pull);
      expect(preview.items, hasLength(3));
      expect(here.data, before);
      expect(saved, isEmpty);
      expect(state.lastSync, lastSync);
      expectIdle();

      final accepted = {idOf('a'), idOf('b')};
      here.put(fixedTags, 'b', {'content': 'edited meanwhile'});
      final report = await runner.confirmPreview(
        preview,
        accepted,
        OperationToken(),
      );
      expect((report.applied, report.kept), (1, 1));
      expect(here.field(fixedTags, 'a', 'content'), 'new a');
      expect(here.field(fixedTags, 'b', 'content'), 'edited meanwhile');
      expect(here.models(fixedTags).keys, isNot(contains('c')));
      expect(state.pendingPreview, isNull);
      expect(saved, [state.remoteRevision]);
      expectIdle();
    });

    test('calling it off changes nothing', () async {
      here.put(fixedTags, 'a', {'content': 'mine'});
      final before = here.data;
      expect(await pull(), isNull);
      final preview = state.pendingPreview!;

      await runner.discardPreview();
      expect(state.pendingPreview, isNull);
      expect(state.lastSync, isNull);
      expect(saved, isEmpty);
      expect(here.data, before);
      await expectLater(
        runner.confirmPreview(preview, {'fixed-tag/a'}, OperationToken()),
        throwsA(isA<CloudPreviewStaleException>()),
      );
      expect(here.data, before);
    });

    test('a review the cloud has moved on from is dropped', () async {
      here.put(fixedTags, 'a', {'content': 'mine'});
      expect(await pull(), isNull);
      final preview = state.pendingPreview!;
      there.put(fixedTags, 'a', {'content': 'even newer'});
      await there.push();
      final before = here.data;

      await expectLater(
        runner.confirmPreview(preview, {idOf('a')}, OperationToken()),
        throwsA(isA<CloudPreviewStaleException>()),
      );
      expect(errors.single, isA<CloudPreviewStaleException>());
      expect(state.pendingPreview, isNull);
      expect(here.data, before);
      expectIdle();
    });

    test('a pull that fails leaves nothing to confirm', () async {
      here.put(fixedTags, 'a', {'content': 'mine'});
      final before = here.data;
      final token = OperationToken()..cancel();

      await expectLater(runner.pull(token), throwsA(isA<Object>()));
      expect(errors, hasLength(1));
      expect(state.pendingPreview, isNull);
      expect(here.data, before);
      expectIdle();
    });

    test('a restore shows its changes and publishes the choice', () async {
      await pull();
      final older = state.remoteRevision!;
      here
        ..put(fixedTags, 'a', {'content': 'newer'})
        ..put(fixedTags, 'c')
        ..remove(fixedTags, 'b');
      await here.push();

      expect(await runner.previewRestore(older, OperationToken()), isNull);
      final preview = state.pendingPreview!;
      expect(preview.purpose, CloudSyncPreviewPurpose.restore);
      expect(preview.snapshotId, older);
      expect(
        {for (final item in preview.items) item.title: item.kind},
        {
          'a': CloudSyncItemChangeKind.modified,
          'b': CloudSyncItemChangeKind.added,
          'c': CloudSyncItemChangeKind.deleted,
        },
      );
      expectIdle();

      final report = await runner.confirmPreview(preview, {
        idOf('a'),
        idOf('b'),
      }, OperationToken());
      expect(report.applied, 2);
      expect(here.field(fixedTags, 'a', 'content'), 'a content');
      expect(here.models(fixedTags).keys, containsAll(['a', 'b', 'c']));
      expect(state.remoteRevision, isNot(older));
      expect(state.pendingPreview, isNull);

      final same = await runner.previewRestore(
        state.remoteRevision!,
        OperationToken(),
      );
      expect(same!.applied, 0);
      expect(state.pendingPreview, isNull);
      expectIdle();
    });
  });
}
