import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_client.dart';

import '../../core/cloud_sync/record_review.dart';
import 'library_test_device.dart';
import 'review/review_test_device.dart' show FindChange;

void main() {
  late _Cloud cloud;
  late LibraryTestDevice here;
  late LibraryTestDevice there;

  /// Since the last sync, `mine` was edited and `gone` deleted here, while
  /// `theirs` was edited elsewhere and published.
  setUp(() async {
    cloud = _Cloud(await Directory.systemTemp.createTemp('damaged-state-'));
    (here, there) = await cloud.syncedDevices(
      (device) => device.notes.addAll({
        'same': 'v1',
        'mine': 'v1',
        'gone': 'v1',
        'theirs': 'v1',
      }),
    );
    here.notes
      ..['mine'] = 'edited here'
      ..remove('gone');
    there.notes['theirs'] = 'edited there';
    await there.coordinator.uploadLocal();
  });
  tearDown(() => cloud.root.delete(recursive: true));

  const compared = {
    'mine': 'modified local',
    'theirs': 'modified cloud ticked',
    'gone': 'added local',
  };
  const comparedWithoutBase = {
    'mine': 'modified unknown',
    'theirs': 'modified unknown',
    'gone': 'added unknown ticked',
  };

  group('damaged content is replaced', () {
    for (final MapEntry(key: damage, value: harm)
        in <String, void Function(File blob)>{
          'zeroed': (blob) =>
              blob.writeAsBytesSync(List.filled(blob.lengthSync(), 0)),
          'cut off': (blob) => blob.writeAsBytesSync(const []),
          'lost': (blob) => blob.deleteSync(),
        }.entries) {
      test('when it was $damage before a pull', () async {
        here.filesIn('blobs').forEach(harm);

        final PullResult(:review) = await here.coordinator.pull();

        expect(review.changes.kinds, compared);
        expect(review.isBaseLost, isFalse);
        expect((await here.coordinator.pull()).review.changes.kinds, compared);
      });

      test('when it was $damage before a push', () async {
        here.filesIn('blobs').forEach(harm);

        await here.coordinator.uploadLocal();

        final seen = await there.coordinator.pull();
        expect(seen.review.changes.kinds, {
          'mine': 'modified cloud ticked',
          'theirs': 'modified cloud ticked',
          'gone': 'deleted cloud',
        });
      });
    }

    test('only once the cloud can be reached', () async {
      for (final blob in here.filesIn('blobs')) {
        blob.writeAsBytesSync(const []);
      }
      for (final kind in CloudBackendErrorKind.values) {
        cloud.manifestFailure = kind;
        // A repository without access looks as if everything was missing.
        cloud.offline = switch (kind) {
          CloudBackendErrorKind.notFound ||
          CloudBackendErrorKind.conflict => () => true,
          _ => null,
        };
        await expectLater(
          here.coordinator.uploadLocal(),
          throwsA(isA<CloudBackendException>()),
          reason: kind.name,
        );
      }
      cloud
        ..manifestFailure = null
        ..offline = null;

      expect((await here.coordinator.pull()).review.changes.kinds, compared);
    });

    test('only once the answers come from the cloud itself', () async {
      for (final blob in here.filesIn('blobs')) {
        blob.writeAsBytesSync(const []);
      }
      cloud.isBehindSignInPage = true;

      await expectLater(
        here.coordinator.uploadLocal(),
        throwsA(isA<CloudFormatException>()),
      );
      cloud.isBehindSignInPage = false;

      expect((await here.coordinator.pull()).review.changes.kinds, compared);
    });
  });

  group('a sync record that is damaged beyond repair is forgotten', () {
    final damages = <String, void Function()>{
      'its description is damaged': () {
        for (final file in here.filesIn('base', named: 'index.json')) {
          file.writeAsStringSync('{');
        }
      },
      'its reference is empty': () {
        for (final file in here.filesIn('base', named: '.ref')) {
          file.writeAsBytesSync(const []);
        }
      },
      'its reference has no fields': () {
        for (final file in here.filesIn('base', named: '.ref')) {
          file.writeAsStringSync('{}');
        }
      },
      'its copy in the cloud is damaged as well': () {
        for (final blob in here.filesIn('blobs')) {
          blob.writeAsBytesSync(const []);
        }
        cloud.manifestFailure = CloudBackendErrorKind.conflict;
        cloud.intactManifest = SnapshotHead.decode(
          cloud.head!.bytes,
        ).snapshotId;
      },
      'its reference is no text': () {
        for (final file in here.filesIn('base', named: '.ref')) {
          file.writeAsBytesSync(const [0xFF, 0xFE, 0x00]);
        }
      },
      'its mark is missing': () {
        for (final file in here.filesIn('base', named: 'READY')) {
          file.deleteSync();
        }
      },
      'the cloud lost that backup as well': () {
        for (final blob in here.filesIn('blobs')) {
          blob.writeAsBytesSync(const []);
        }
        final head = SnapshotHead.decode(cloud.head!.bytes).snapshotId;
        cloud.objects.removeWhere(
          (id, _) => id.startsWith('snapshot.') && id != 'snapshot.$head',
        );
      },
    };
    for (final MapEntry(key: damage, value: harm) in damages.entries) {
      test('when $damage', () async {
        harm();

        final PullResult(:review, :outcome) = await here.coordinator.pull();

        expect(outcome, isNull);
        expect(review.changes.kinds, comparedWithoutBase);
        expect(review.isBaseLost, isTrue);
        expect(here.notes, {
          'same': 'v1',
          'mine': 'edited here',
          'theirs': 'v1',
        });
      });
    }

    test('and what was deleted here only returns when confirmed', () async {
      await here.coordinator.pullEverything();
      here.notes.remove('gone');
      damages.values.first();

      // Still known after the app was closed over the list.
      for (var attempt = 0; attempt < 2; attempt++) {
        final PullResult(:review, :outcome) = await here.coordinator.pull();
        expect(outcome, isNull);
        expect(review.changes.kinds, {'gone': 'added unknown ticked'});
        expect(here.notes, isNot(contains('gone')));
      }
    });

    test('until the next sync creates a new one', () async {
      damages.values.first();
      await here.coordinator.uploadLocal();
      there.notes['same'] = 'edited there';
      await there.coordinator.uploadLocal();

      final PullResult(:review) = await here.coordinator.pull();

      expect(review.isBaseLost, isFalse);
      expect(review.changes.named('same').origin.name, 'cloud');
      expect(here.filesIn('', named: 'base-lost'), isEmpty);
    });
  });

  group('an interrupted pull whose state was damaged since is given up', () {
    /// Killed after its first note was written.
    setUp(() async {
      await here.killWhileWriting(here.coordinator.pullEverything);
      here.notes['same'] = 'edited after the crash';
    });

    final damages = <String, void Function()>{
      'its journal is empty': () =>
          here.journal.file.writeAsBytesSync(const []),
      'its journal has no fields': () =>
          here.journal.file.writeAsStringSync('{}'),
      'its journal is no text': () =>
          here.journal.file.writeAsBytesSync(const [0xFF, 0xFE]),
      'its recovery point is damaged': () {
        for (final file in here.filesIn('recovery', named: 'index.json')) {
          file.writeAsStringSync('{');
        }
      },
      'its recovery point is gone': () =>
          Directory('${here.root.path}/recovery').deleteSync(recursive: true),
      'its target is damaged': () {
        for (final file in here.filesIn('staging', named: 'index.json')) {
          file.writeAsStringSync('{');
        }
      },
      'the content of both is damaged': () {
        for (final file in here.filesIn('blobs')) {
          file.writeAsBytesSync(List.filled(file.lengthSync(), 0));
        }
      },
      'everything was cut off': () {
        for (final file in here.root.listSync(recursive: true)) {
          if (file is File) file.writeAsBytesSync(const []);
        }
      },
    };
    for (final MapEntry(key: damage, value: harm) in damages.entries) {
      for (final phase in [
        JournalPhase.applyStarted,
        JournalPhase.savingBase,
        JournalPhase.rollbackStarted,
      ]) {
        test('when $damage in ${phase.name}', () async {
          await here.journal.write(
            (await here.journal.read())!.copyWith(phase: phase),
          );
          harm();

          await here.coordinator.uploadLocal();

          expect(here.notes['same'], 'edited after the crash');
          expect(await here.pendingPhase, isNull);
          expect(here.filesIn('staging'), isEmpty);
          expect(here.filesIn('recovery'), isEmpty);
          expect((await cloud.download())['notes'], here.notes);
        });
      }
    }

    test('but not when only the sync record was damaged', () async {
      for (final file in here.filesIn('base')) {
        file.writeAsBytesSync(const []);
      }

      await here.coordinator.recoverPending();

      expect(here.notes, {
        'same': 'edited after the crash',
        'mine': 'edited here',
        'theirs': 'v1',
      });
      expect(await here.pendingPhase, isNull);
    });

    for (final MapEntry(key: name, value: find) in <String, File Function()>{
      'journal': () => here.journal.file,
      'recovery point': () =>
          here.filesIn('recovery', named: 'index.json').single,
      'target': () => here.filesIn('staging', named: 'index.json').single,
    }.entries) {
      test('but not while another program has its $name open', () async {
        final file = find().openSync(mode: FileMode.append)..lockSync();

        await expectLater(
          here.coordinator.uploadLocal(),
          throwsA(isA<FileSystemException>()),
        );
        file.closeSync();

        expect(await here.pendingPhase, JournalPhase.applyStarted);
        expect(here.notes['same'], 'edited after the crash');
        await here.coordinator.uploadLocal();
        expect(await here.pendingPhase, isNull);
        expect(here.notes['same'], 'edited after the crash');
      }, skip: Platform.isWindows ? false : 'Locks do not keep readers out');
    }
  });

  test('a journal of a newer release is left to that release', () async {
    await here.killWhileWriting(here.coordinator.pullEverything);
    final journal = here.journal.file;
    final newer = {
      ...jsonDecode(journal.readAsStringSync()) as Map<String, dynamic>,
      'version': SyncJournal.currentVersion + 1,
    };
    journal.writeAsStringSync(jsonEncode(newer));

    await expectLater(
      here.coordinator.uploadLocal(),
      throwsA(isA<CloudFormatException>()),
    );

    expect(jsonDecode(journal.readAsStringSync()), newer);
    expect(here.filesIn('recovery'), isNotEmpty);
  });

  group('what the user chose not to pull stays untouched', () {
    /// Pulls everything but `gone`, and is killed once that is written.
    setUp(() async {
      final PullResult(:review) = await here.coordinator.pull();
      final coordinator = here.coordinator;
      await coordinator.pull();
      await here.killWhileWriting(
        () => coordinator.confirmPull({review.changes.named('theirs').id}),
      );
      await here.journal.write(
        (await here.journal.read())!.copyWith(phase: JournalPhase.savingBase),
      );
      here.notes['mine'] = 'v1';
    });

    for (final MapEntry(key: damage, value: harm) in <String, void Function()>{
      'is damaged': () {
        for (final file in here.filesIn('next-base', named: 'index.json')) {
          file.writeAsBytesSync(const []);
        }
      },
      'is gone': () =>
          Directory('${here.root.path}/next-base').deleteSync(recursive: true),
    }.entries) {
      test('when the next sync record $damage', () async {
        expect(here.filesIn('next-base'), isNotEmpty);
        harm();
        // Cleans up before the interrupted pull is settled.
        await here.coordinator.previewRestore(
          SnapshotHead.decode(cloud.head!.bytes).snapshotId,
        );

        final PullResult(:review) = await here.coordinator.pull();

        expect(here.notes, isNot(contains('gone')));
        expect(review.changes.kinds, {'gone': 'added local'});
      });
    }
  });

  group('a push whose answer got lost is completed later', () {
    setUp(() async {
      await here.coordinator.pullEverything();
      here.notes['mine'] = 'edited again';
      cloud.losesCommitAnswer = true;
      await expectLater(
        here.coordinator.uploadLocal(),
        throwsA(isA<CloudBackendException>()),
      );
      expect(await here.pendingPhase, JournalPhase.committingHead);
    });

    Future<void> expectCompletedAfter(
      Object? expected,
      void Function() recover,
    ) async {
      await expectLater(here.coordinator.pull(), throwsA(expected));
      expect(await here.pendingPhase, JournalPhase.committingHead);
      recover();
      here.notes['mine'] = 'edited since';

      final PullResult(:review) = await here.coordinator.pull();
      expect(review.changes.kinds, {'mine': 'modified local'});
    }

    test('once the user signed in again', () async {
      cloud.offline = () => throw const CloudDriveOAuthException(
        CloudDriveOAuthFailureCode.invalidGrant,
        'revoked',
      );
      await expectCompletedAfter(
        isA<CloudDriveOAuthException>(),
        () => cloud.offline = null,
      );
    });

    test('once no other program has its files open', () async {
      final file = here
          .filesIn('staging', named: 'index.json')
          .single
          .openSync(mode: FileMode.append);
      file.lockSync();
      await expectCompletedAfter(isA<FileSystemException>(), file.closeSync);
    }, skip: Platform.isWindows ? false : 'Locks do not keep readers out');
  });
}

extension on LibraryTestDevice {
  List<File> filesIn(String folder, {String named = ''}) {
    final directory = Directory('${root.path}/$folder');
    if (!directory.existsSync()) return const [];
    return directory
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith(named))
        .toList();
  }
}

/// Can fail in ways that say nothing about the backup.
class _Cloud extends LibraryTestCloud {
  _Cloud(super.root);

  CloudBackendErrorKind? manifestFailure;
  String? intactManifest;
  var isBehindSignInPage = false;
  var losesCommitAnswer = false;

  static final _signInPage = utf8.encode('<html>Sign in</html>');

  @override
  Future<CloudHeadRead?> readHead() async => isBehindSignInPage
      ? CloudHeadRead(bytes: _signInPage, revision: 'page')
      : await super.readHead();

  @override
  Future<CloudCommitResult> commitHead(
    Uint8List bytes, {
    required String? expectedRevision,
  }) async {
    final result = await super.commitHead(
      bytes,
      expectedRevision: expectedRevision,
    );
    if (!losesCommitAnswer) return result;
    losesCommitAnswer = false;
    throw const CloudBackendException(CloudBackendErrorKind.network, 'lost');
  }

  @override
  Future<CloudObjectRead?> readSnapshotManifest(String snapshotId) async {
    if (manifestFailure case final kind? when snapshotId != intactManifest) {
      throw CloudBackendException(kind, 'simulated ${kind.name}');
    }
    if (isBehindSignInPage) {
      return CloudObjectRead(bytes: _signInPage, revision: 'page');
    }
    return super.readSnapshotManifest(snapshotId);
  }
}
