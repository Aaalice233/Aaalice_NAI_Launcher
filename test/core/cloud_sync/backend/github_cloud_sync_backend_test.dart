import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/backend_http.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/github_api_client.dart';
import 'package:nai_launcher/core/cloud_sync/backend/github_backend_support.dart';
import 'package:nai_launcher/core/cloud_sync/backend/github_cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/telemetry.dart';

import '../virtual_clock.dart';
import 'backend_test_support.dart';
import 'cloud_sync_backend_contract.dart';
import 'fake_cloud_providers.dart';
import 'github_fake_api.dart';
import 'large_folder_sync_contract.dart';
import 'lossy_connection.dart';
import 'transfer_outage_contract.dart';
import 'upload_outage_contract.dart';

void main() {
  test('malformed Git blob SHA never bypasses content validation', () {
    expect(
      GitHubBackendSupport.matchesGitBlobSha(Uint8List.fromList([1]), 'bad'),
      isFalse,
    );
  });

  runCloudSyncBackendContract(
    provider: 'GitHub',
    createBackend: () => _backend(FakeGitHubApi()),
    expectations: const CloudSyncBackendContractExpectations(
      mode: CloudBackendMode.bidirectional,
    ),
  );

  runCloudUploadRejectionContract(
    provider: 'GitHub',
    createBackend: (rejection) => _backend(
      UploadRejectingAdapter(
        FakeGitHubApi(),
        rejection,
        isUpload: (request) => request.method == 'POST',
      ),
    ),
    rejections: const {
      TestHttpResponse(413): CloudBackendErrorKind.payloadTooLarge,
    },
  );

  runLargeFolderSyncContract(fakeGitHub);
  runUploadOutageContract(fakeGitHub);
  runTransferOutageContract(
    fakeGitHub,
    openUntouched: () =>
        FakeGitHubApi(emptyRepository: true, defaultBranch: 'main'),
  );

  test('files are looked up one by one if no listing gets through', () async {
    final bytes = Uint8List.fromList([1, 2, 3]);
    final objectId = sha256.convert(bytes).toString();
    final clock = VirtualClock();
    final connection = LossyConnection(
      fakeGitHub.open({objectId: bytes}),
      clock,
    );
    final backend = _backend(connection, sleeper: clock.sleep);
    connection.cutsOff = (request) => request.uri.path.contains('/git/trees/');

    await OperationToken().runInScope(
      () => clock.outageWait().run(() async {
        await backend.findExistingObjects({objectId: bytes.length});
        await backend.putObject(objectId, bytes, sha256: objectId);
      }),
    );

    expect(connection.requests.where(fakeGitHub.isUpload), isEmpty);
    expect(clock.now, lessThan(const Duration(seconds: 3)));
  });

  test('default backend writes only the isolated v3 namespace', () async {
    final api = FakeGitHubApi();
    final backend = GitHubCloudSyncBackend(
      owner: 'alice',
      repository: 'private',
      branch: 'sync',
      token: 'github_pat_secret',
      apiBaseUri: Uri.parse('https://api.github.test/'),
      dio: Dio()..httpClientAdapter = api,
    );

    await _uploadSnapshot(backend, 'isolated', expectedRevision: null);

    expect(api.files.keys, contains('aaalice-sync-v3/HEAD.json'));
    expect(
      api.files.keys.any(
        (path) =>
            path == 'aaalice-sync/HEAD.json' ||
            path.startsWith('aaalice-sync/objects/') ||
            path.startsWith('aaalice-sync/snapshots/'),
      ),
      isFalse,
    );
  });

  test('connection check does not create probe commits', () async {
    final api = FakeGitHubApi();

    final capability = await _backend(api).testCapability();

    expect(capability.mode, CloudBackendMode.bidirectional);
    expect(capability.supportsHistory, isTrue);
    expect(capability.supportsDelete, isTrue);
    expect(
      api.files.keys.any((path) => path.contains('.capability-')),
      isFalse,
    );
    expect(
      api.requests.where(
        (request) => request.method == 'PATCH' || request.method == 'PUT',
      ),
      isEmpty,
    );
  });

  test(
    'public repositories get a privacy warning without blocking use',
    () async {
      final capability = await _backend(
        FakeGitHubApi(repositoryPrivate: false),
      ).testCapability();

      expect(capability.warnings, [CloudBackendWarning.githubPublicRepository]);
    },
  );

  test('concurrent immutable uploads share one staging session', () async {
    final api = FakeGitHubApi();
    final backend = _backend(api);
    final first = Uint8List.fromList([1]);
    final second = Uint8List.fromList([2]);
    final firstId = sha256.convert(first).toString();
    final secondId = sha256.convert(second).toString();

    await Future.wait([
      backend.putObject(firstId, first, sha256: firstId),
      backend.putObject(secondId, second, sha256: secondId),
    ]);
    final manifest = Uint8List.fromList(utf8.encode('{}'));
    await backend.putSnapshotManifest(
      'snapshot',
      manifest,
      sha256: sha256.convert(manifest).toString(),
    );
    await backend.commitHead(
      Uint8List.fromList(utf8.encode('{}')),
      expectedRevision: null,
    );

    expect(
      api.files.keys,
      containsAll(['cloud/objects/$firstId', 'cloud/objects/$secondId']),
    );
  });

  test('初次与第二次同步均以单一 commit 原子发布完整 snapshot', () async {
    final api = FakeGitHubApi();
    final backend = _backend(api);

    final first = await _uploadSnapshot(backend, 's1', expectedRevision: null);
    expect(
      api.files.keys,
      containsAll(<String>[
        'cloud/objects/s1.0',
        'cloud/snapshots/s1.json',
        'cloud/HEAD.json',
      ]),
    );

    final second = await _uploadSnapshot(
      backend,
      's2',
      expectedRevision: first.revision,
    );
    expect(second.revision, endsWith(':${api.branch}'));
    expect(
      api.files.keys,
      containsAll(<String>[
        'cloud/objects/s1.0',
        'cloud/objects/s2.0',
        'cloud/snapshots/s2.json',
      ]),
    );
    expect(api.snapshotCommitCount, 2);
    expect(
      api.requests.where(
        (request) =>
            request.method == 'PUT' &&
            request.uri.path.contains('/contents/cloud/objects'),
      ),
      isEmpty,
    );
  });

  test('HEAD blob 未变但 branch 已推进时拒绝旧 revision', () async {
    final api = FakeGitHubApi();
    final initial = await _uploadSnapshot(
      _backend(api),
      's1',
      expectedRevision: null,
    );
    final initialCommit = initial.revision.split(':').last;

    api.advanceBranchAfterNextBranchRead = true;
    await _backend(api).readHead();
    expect(api.branch, isNot(initialCommit));
    final blobUploadsBeforeCommit = api.requests
        .where(
          (request) =>
              request.method == 'POST' &&
              request.uri.path.endsWith('/git/blobs'),
        )
        .length;

    await expectLater(
      _backend(api).commitHead(
        Uint8List.fromList(utf8.encode('stale-head')),
        expectedRevision: initial.revision,
      ),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.kind,
          'kind',
          CloudBackendErrorKind.conflict,
        ),
      ),
    );
    expect(
      api.requests.where(
        (request) =>
            request.method == 'POST' && request.uri.path.endsWith('/git/blobs'),
      ),
      hasLength(blobUploadsBeforeCommit),
    );
  });

  test('并发 branch 更新使非 force ref CAS 失败且不暴露半套文件', () async {
    final api = FakeGitHubApi();
    final backend = _backend(api);
    await backend.putObject(
      's1.0',
      Uint8List.fromList([1]),
      sha256: sha256.convert([1]).toString(),
    );
    await backend.putSnapshotManifest(
      's1',
      Uint8List.fromList([2]),
      sha256: sha256.convert([2]).toString(),
    );
    api.conflictNextRefUpdate = true;

    await expectLater(
      backend.commitHead(Uint8List.fromList([3]), expectedRevision: null),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.kind,
          'kind',
          CloudBackendErrorKind.conflict,
        ),
      ),
    );
    expect(api.files.keys, isNot(contains('cloud/objects/s1.0')));
    expect(api.files.keys, isNot(contains('cloud/HEAD.json')));
  });

  test('deleteNamespace 由单一 tree commit 原子删除多级 namespace 且不 force', () async {
    final api = FakeGitHubApi(
      initialFiles: {
        'parent/cloud/HEAD.json': Uint8List.fromList([1]),
        'parent/cloud/objects/a': Uint8List.fromList([2]),
        'parent/kept.txt': Uint8List.fromList([3]),
        'unrelated.txt': Uint8List.fromList([4]),
      },
    );

    await _backend(api, namespace: 'parent/cloud').deleteNamespace();

    expect(api.files.keys, containsAll(['parent/kept.txt', 'unrelated.txt']));
    expect(
      api.files.keys.where((path) => path.startsWith('parent/cloud/')),
      isEmpty,
    );
    final patches = api.requests.where((request) => request.method == 'PATCH');
    expect(patches, hasLength(1));
    expect(
      jsonDecode(patches.single.data as String),
      containsPair('force', false),
    );
    expect(
      api.requests.where((request) => request.method == 'DELETE'),
      isEmpty,
    );
  });

  test('按固定 commit 直接读取文件，不下载目录清单', () async {
    final wanted = Uint8List.fromList([1, 2, 3, 4]);
    final api = FakeGitHubApi(
      initialFiles: {
        'cloud/HEAD.json': Uint8List.fromList([5]),
        'cloud/objects/item': wanted,
      },
    );
    final backend = _backend(api);

    final head = await backend.readHead();
    final read = await backend.readObject('item');

    expect(head!.bytes, [5]);
    expect(read!.bytes, wanted);
    expect(
      api.requests.where((request) => request.uri.path.contains('/git/')),
      isEmpty,
    );
    expect(
      api.requests
          .where((request) => request.uri.path.contains('/contents/'))
          .map((request) => request.uri.queryParameters['ref']),
      ['c0', 'c0'],
    );
  });

  test(
    'immutable retry reads base revision and does not stage duplicate blob',
    () async {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final api = FakeGitHubApi(initialFiles: {'cloud/objects/item': bytes});

      final result = await _backend(
        api,
      ).putObject('item', bytes, sha256: sha256.convert(bytes).toString());

      expect(result.revision, hasLength(40));
      expect(
        api.requests.where(
          (request) =>
              request.method == 'POST' &&
              request.uri.path.endsWith('/git/blobs'),
        ),
        isEmpty,
      );
    },
  );

  for (final (description, hideFiles)
      in <(String, void Function(FakeGitHubApi))>[
        ('cannot be listed', (api) => api.objectListingStatus = 502),
        ('is listed in part', (api) => api.maxListedEntries = 3),
      ]) {
    group('when the object directory $description', () {
      final objects = {
        for (var index = 0; index < 5; index++)
          '${sha256.convert([index])}': Uint8List.fromList([index]),
      };
      final expected = objects.map((id, bytes) => MapEntry(id, bytes.length));
      late FakeGitHubApi api;

      setUp(() {
        api = FakeGitHubApi(
          initialFiles: {
            for (final MapEntry(key: id, value: bytes) in objects.entries)
              'cloud/objects/$id': bytes,
          },
        );
      });

      GitHubCloudSyncBackend connect() => _backend(api, sleeper: (_) async {});

      Future<void> publish(Set<String> existing) async {
        final backend = connect();
        final found = await backend.findExistingObjects(expected);
        expect(found.existingObjectIds, existing);
        for (final MapEntry(key: id, value: bytes) in objects.entries) {
          if (found.contains(id)) continue;
          await backend.putObject(id, bytes, sha256: id);
        }
        await backend.commitHead(
          Uint8List.fromList([9]),
          expectedRevision: null,
        );
      }

      test('published files are looked up before an upload', () async {
        hideFiles(api);

        await publish({
          if (api.maxListedEntries case final listed?)
            ...objects.keys.take(listed),
        });

        expect(api.files, hasLength(objects.length + 1));
        expect(
          api.requests.where(
            (request) =>
                request.method == 'POST' &&
                request.uri.path.endsWith('/git/blobs'),
          ),
          hasLength(1),
          reason: 'only HEAD is new',
        );
      });

      test('checked files are neither read nor uploaded again', () async {
        final proofs = (await connect().findExistingObjects(
          expected,
        )).verifiedRevisions;
        hideFiles(api);
        api.requests.clear();

        final existing = await connect().findExistingObjects(
          expected,
          trustedRevisions: proofs,
        );

        expect(existing.existingObjectIds, objects.keys.toSet());
        expect(
          api.requests.where(
            (request) =>
                request.uri.path.contains('/git/blobs') ||
                request.uri.path.contains('/contents/'),
          ),
          isEmpty,
        );
      });
    });
  }

  group('a commit that this GitHub server does not know yet', () {
    late FakeGitHubApi api;
    late List<Duration> waits;

    setUp(() {
      api = FakeGitHubApi(
        initialFiles: {
          'cloud/HEAD.json': Uint8List.fromList([1]),
        },
      );
      waits = [];
    });

    GitHubCloudSyncBackend connect() =>
        _backend(api, sleeper: (delay) async => waits.add(delay));

    test('is waited for', () async {
      api.readsBeforeReplication = 1;

      expect((await connect().readHead())!.bytes, [1]);
      expect(waits, const [Duration(seconds: 2)]);
    });

    test('never counts as a cloud without a backup', () async {
      api.readsBeforeReplication = 3;

      await expectLater(
        connect().readHead(),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.network,
          ),
        ),
      );
      expect(waits, const [Duration(seconds: 2), Duration(seconds: 5)]);
    });
  });

  test('a commit with thousands of files is built in steps', () async {
    final api = FakeGitHubApi();
    final backend = _backend(api);
    final objects = {
      for (var index = 0; index < 2500; index++)
        sha256.convert(utf8.encode('$index')).toString(): Uint8List.fromList(
          utf8.encode('$index'),
        ),
    };
    await backend.findExistingObjects({
      for (final entry in objects.entries) entry.key: entry.value.length,
    });
    await Future.wait([
      for (final entry in objects.entries)
        backend.putObject(entry.key, entry.value, sha256: entry.key),
    ]);

    await backend.commitHead(Uint8List.fromList([9]), expectedRevision: null);

    final trees = api.requests.where(
      (request) =>
          request.method == 'POST' && request.uri.path.endsWith('/git/trees'),
    );
    expect(
      [
        for (final request in trees)
          ((jsonDecode(request.data as String) as Map)['tree'] as List).length,
      ],
      [1000, 1000, 501],
    );
    expect(api.snapshotCommitCount, 1);
    expect(api.files, hasLength(objects.length + 1));
  });

  test(
    'a backup hidden by a shortened listing does not count as absent',
    () async {
      final api = FakeGitHubApi(
        initialFiles: {
          for (var index = 0; index < 5; index++)
            'project-$index/file': Uint8List.fromList([index]),
          'cloud/HEAD.json': Uint8List.fromList([1]),
          'cloud/snapshots/s1.json': Uint8List.fromList([2]),
        },
      )..maxListedEntries = 3;
      final backend = _backend(api);

      await expectLater(
        backend.deleteNamespace(),
        throwsA(isA<CloudUnreadableResponseException>()),
      );
      await expectLater(
        backend.listSnapshotIds(),
        throwsA(isA<CloudUnreadableResponseException>()),
      );

      expect(api.files.keys, contains('cloud/HEAD.json'));
    },
  );

  test('a listing may be cut anywhere on its way', () async {
    final objects = {
      for (final text in ['first', 'second', 'third'])
        if (utf8.encode(text) case final bytes)
          sha256.convert(bytes).toString(): bytes,
    };
    final api = FakeGitHubApi(
      initialFiles: {
        for (final MapEntry(key: objectId, value: bytes) in objects.entries)
          'cloud/objects/$objectId': bytes,
        'cloud/说明/日本語.md': Uint8List.fromList([1]),
      },
    );

    for (final pieceBytes in [1, 2, 3, 5, 64]) {
      api.pieceBytes = pieceBytes;
      final existing = await _backend(api).findExistingObjects(
        objects.map((objectId, bytes) => MapEntry(objectId, bytes.length)),
      );
      expect(existing.existingObjectIds, objects.keys.toSet());
    }
  });

  test('a shortened history is not passed off as complete', () async {
    final api = FakeGitHubApi(
      initialFiles: {
        for (var index = 0; index < 5; index++)
          'cloud/snapshots/s$index.json': Uint8List.fromList([index]),
      },
    )..maxListedEntries = 3;

    await expectLater(
      _backend(api).listSnapshotIds(),
      throwsA(isA<CloudUnreadableResponseException>()),
    );
  });

  test('a folder named like a manifest is no backup', () async {
    final api = FakeGitHubApi(
      initialFiles: {
        'cloud/snapshots/s1.json': Uint8List.fromList([1]),
        'cloud/snapshots/s2.json/notes': Uint8List.fromList([2]),
      },
    );

    expect(await _backend(api).listSnapshotIds(), ['s1']);
  });

  group('files stored by an interrupted upload', () {
    final objects = [
      for (var index = 0; index < 3; index++)
        Uint8List.fromList(utf8.encode('interrupted-$index')),
    ];
    final expected = {
      for (final bytes in objects)
        sha256.convert(bytes).toString(): bytes.length,
    };

    int blobUploads(FakeGitHubApi api) => api.requests
        .where(
          (request) =>
              request.method == 'POST' &&
              request.uri.path.endsWith('/git/blobs'),
        )
        .length;

    /// Stores every object without publishing and returns their proofs.
    Future<Map<String, String>> interruptUpload(FakeGitHubApi api) async {
      final backend = _backend(api);
      await backend.findExistingObjects(expected);
      for (final bytes in objects) {
        final objectId = sha256.convert(bytes).toString();
        await backend.putObject(objectId, bytes, sha256: objectId);
      }
      return backend.verifiedObjectProofs(expected.keys);
    }

    Future<CloudObjectInventoryResult> publish(
      GitHubCloudSyncBackend backend,
      Map<String, String> proofs,
    ) async {
      final existing = await backend.findExistingObjects(
        expected,
        trustedRevisions: proofs,
      );
      for (final bytes in objects) {
        final objectId = sha256.convert(bytes).toString();
        if (existing.contains(objectId)) continue;
        await backend.putObject(objectId, bytes, sha256: objectId);
      }
      await backend.commitHead(
        Uint8List.fromList(utf8.encode('head')),
        expectedRevision: null,
      );
      return existing;
    }

    Matcher containsEveryObject() => containsAll([
      for (final objectId in expected.keys) 'cloud/objects/$objectId',
    ]);

    test('are published without uploading them again', () async {
      final api = FakeGitHubApi();
      final proofs = await interruptUpload(api);
      final uploads = blobUploads(api);

      final existing = await publish(_backend(api), proofs);

      expect(existing, expected.keys.toSet());
      expect(existing.verifiedRevisions, proofs);
      expect(blobUploads(api), uploads + 1, reason: 'only HEAD is new');
      expect(api.files.keys, containsEveryObject());
      expect(api.snapshotCommitCount, 1);
    });

    test('are uploaded again once GitHub has dropped them', () async {
      final api = FakeGitHubApi();
      final proofs = await interruptUpload(api);
      api.collectUnreachableBlobs();
      final waits = <Duration>[];

      final existing = await publish(
        _backend(api, sleeper: (delay) async => waits.add(delay)),
        proofs,
      );

      expect(existing, isEmpty);
      expect(waits, const [Duration(seconds: 2), Duration(seconds: 5)]);
      expect(api.files.keys, containsEveryObject());
    });

    test(
      'are uploaded again when a proof names a blob of another size',
      () async {
        final api = FakeGitHubApi();
        final proofs = await interruptUpload(api);
        final other = Uint8List.fromList(utf8.encode('another, longer file'));
        final otherId = sha256.convert(other).toString();
        final writer = _backend(api);
        await writer.putObject(otherId, other, sha256: otherId);
        final affected = expected.keys.first;

        final existing = await publish(_backend(api), {
          ...proofs,
          affected: writer.verifiedObjectProofs([otherId])[otherId]!,
        });

        expect(existing, isEmpty);
        expect(api.files['cloud/objects/$affected'], objects.first);
      },
    );

    test('are waited for while GitHub is still replicating them', () async {
      final api = FakeGitHubApi();
      final proofs = await interruptUpload(api);
      final uploads = blobUploads(api);
      api.treesBeforeReplication = 1;
      final waits = <Duration>[];

      await publish(
        _backend(api, sleeper: (delay) async => waits.add(delay)),
        proofs,
      );

      expect(waits, const [Duration(seconds: 2)]);
      expect(blobUploads(api), uploads + 1);
      expect(api.files.keys, containsEveryObject());
    });

    test('are uploaded when the stored tree does not show them', () async {
      final api = FakeGitHubApi();
      final proofs = await interruptUpload(api);
      final uploads = blobUploads(api);
      api
        ..maxListedEntries = 0
        ..reportsShortenedListings = false;

      await publish(_backend(api), proofs);

      expect(blobUploads(api), uploads + objects.length + 1);
      expect(api.files.keys, containsEveryObject());
    });

    test('are published although the directory cannot be listed', () async {
      final api = FakeGitHubApi();
      final proofs = await interruptUpload(api);
      final uploads = blobUploads(api);
      api.objectListingStatus = 502;

      await publish(_backend(api, sleeper: (_) async {}), proofs);

      expect(blobUploads(api), uploads + 1, reason: 'only HEAD is new');
      expect(api.files.keys, containsEveryObject());
    });

    test('are ignored when they belong to another repository', () async {
      final api = FakeGitHubApi();
      final proofs = {
        for (final MapEntry(key: id, value: proof) in (await interruptUpload(
          api,
        )).entries)
          id: proof.replaceFirst('alice/private', 'alice/other'),
      };
      final uploads = blobUploads(api);

      final existing = await publish(_backend(api), proofs);

      expect(existing, isEmpty);
      expect(blobUploads(api), uploads + objects.length + 1);
    });

    test('never reach the commit of a later upload that omits them', () async {
      final api = FakeGitHubApi();
      final backend = _backend(api);
      await backend.findExistingObjects(expected);
      final abandoned = objects.first;
      final abandonedId = sha256.convert(abandoned).toString();
      await backend.putObject(abandonedId, abandoned, sha256: abandonedId);

      await backend.findExistingObjects(const {});
      await backend.commitHead(
        Uint8List.fromList(utf8.encode('head')),
        expectedRevision: null,
      );

      expect(api.files.keys, ['cloud/HEAD.json']);
    });
  });

  test(
    'N objects use one inventory and only C new object blob uploads',
    () async {
      final existingA = Uint8List.fromList([1]);
      final existingB = Uint8List.fromList([2]);
      final newA = Uint8List.fromList([3]);
      final newB = Uint8List.fromList([4]);
      final payloads = [existingA, existingB, newA, newB];
      final ids = [
        for (final bytes in payloads) sha256.convert(bytes).toString(),
      ];
      final api = FakeGitHubApi(
        initialFiles: {
          'cloud/objects/${ids[0]}': existingA,
          'cloud/objects/${ids[1]}': existingB,
        },
      );
      final backend = _backend(api);
      final inventory = backend as CloudObjectInventoryBackend;

      final existing = await inventory.findExistingObjects({
        for (var index = 0; index < payloads.length; index++)
          ids[index]: payloads[index].length,
      });
      expect(existing, {ids[0], ids[1]});
      for (var index = 0; index < payloads.length; index++) {
        if (existing.contains(ids[index])) continue;
        await backend.putObject(
          ids[index],
          payloads[index],
          sha256: ids[index],
        );
      }
      final manifest = Uint8List.fromList([5]);
      await backend.putSnapshotManifest(
        's1',
        manifest,
        sha256: sha256.convert(manifest).toString(),
      );
      await backend.commitHead(Uint8List.fromList([6]), expectedRevision: null);

      expect(
        api.requests.where(
          (request) =>
              request.method == 'GET' &&
              Uri.decodeComponent(request.uri.path).endsWith(':cloud/objects/'),
        ),
        hasLength(1),
      );
      expect(
        api.requests.where(
          (request) =>
              request.method == 'GET' &&
              request.uri.path.contains('/contents/cloud/objects/'),
        ),
        isEmpty,
      );
      expect(
        api.requests.where(
          (request) =>
              request.method == 'POST' &&
              request.uri.path.endsWith('/git/blobs'),
        ),
        hasLength(4),
        reason: '2 new objects plus manifest and HEAD',
      );
    },
  );

  test(
    'readObject remains pinned to the commit read before a branch race',
    () async {
      final original = Uint8List.fromList([1, 2, 3]);
      final replacement = Uint8List.fromList([9, 8, 7]);
      final api = FakeGitHubApi(initialFiles: {'cloud/objects/item': original})
        ..advanceBranchAfterNextBranchRead = true
        ..filesForNextBranchAdvance = {'cloud/objects/item': replacement};

      final read = await _backend(api).readObject('item');

      expect(read!.bytes, original);
      expect(api.requests.last.uri.queryParameters['ref'], 'c0');
    },
  );

  test(
    '403 rate limit is classified without exposing response headers',
    () async {
      final adapter = RecordingAdapter(
        (_) => const TestHttpResponse(403, '{}', {
          'x-ratelimit-remaining': ['0'],
          'x-ratelimit-reset': ['1893456000'],
          'x-oauth-scopes': ['secret-scope-value'],
        }),
      );

      await expectLater(
        _backend(adapter, sleeper: (_) async {}).readObject('item'),
        throwsA(
          isA<CloudBackendException>()
              .having(
                (error) => error.kind,
                'kind',
                CloudBackendErrorKind.rateLimited,
              )
              .having(
                (error) => error.message,
                'message',
                isNot(contains('secret-scope-value')),
              ),
        ),
      );
    },
  );

  test('rejects oversized GitHub JSON before buffering its body', () async {
    final adapter = RecordingAdapter(
      (_) => const TestHttpResponse(200, '', {
        'content-length': ['6000000'],
      }),
    );

    await expectLater(
      _backend(adapter).readObject('item'),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.kind,
          'kind',
          CloudBackendErrorKind.invalidResponse,
        ),
      ),
    );
  });

  test('downloads a valid 4 MiB GitHub file using raw media type', () async {
    final bytes = Uint8List(maxCloudObjectResponseBytes);
    final adapter = RecordingAdapter((request) {
      final path = request.uri.path;
      if (path.endsWith('/branches/sync')) {
        return TestHttpResponse(
          200,
          jsonEncode({
            'commit': {'sha': 'fixed-commit'},
          }),
        );
      }
      expect(path, endsWith('/contents/cloud/objects/item'));
      expect(request.headers['Accept'], 'application/vnd.github.raw+json');
      return TestHttpResponse(200, bytes);
    });

    final read = await _backend(adapter).readObject('item');

    expect(read, isNotNull);
    expect(read!.bytes, hasLength(maxCloudObjectResponseBytes));
  });

  test('bounds secondary rate-limit Retry-After before retrying', () async {
    var attempts = 0;
    final sleeps = <Duration>[];
    final adapter = RecordingAdapter((_) {
      attempts++;
      if (attempts < 3) {
        return const TestHttpResponse(
          403,
          '{"message":"secondary rate limit"}',
          {
            'retry-after': ['120'],
            'x-ratelimit-remaining': ['42'],
          },
        );
      }
      return const TestHttpResponse(200, '{}');
    });

    final result = await GitHubApiClient(
      owner: 'alice',
      repository: 'private',
      branch: 'sync',
      token: 'token',
      apiBaseUri: Uri.parse('https://api.github.test/'),
      dio: Dio()..httpClientAdapter = adapter,
      sleeper: (delay) async => sleeps.add(delay),
    ).repositoryInfo();

    expect(result, isEmpty);
    expect(attempts, 3);
    expect(sleeps, [const Duration(seconds: 30), const Duration(seconds: 30)]);
  });

  test('does not retry an ordinary permission 403', () async {
    final adapter = RecordingAdapter(
      (_) =>
          const TestHttpResponse(403, '{"message":"Resource not accessible"}', {
            'x-ratelimit-remaining': ['42'],
          }),
    );

    await expectLater(
      _backend(adapter, sleeper: (_) async {}).readObject('item'),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.kind,
          'kind',
          CloudBackendErrorKind.authorization,
        ),
      ),
    );
    expect(adapter.requests, hasLength(1));
  });

  test(
    'telemetry records each failed HTTP attempt and response bytes',
    () async {
      final adapter = RecordingAdapter(
        (_) => const TestHttpResponse(503, 'fail'),
      );

      final log = await _captureTelemetryLog(
        'github-failed-attempts',
        () => expectLater(
          _backend(adapter).readObject('item'),
          throwsA(isA<CloudBackendException>()),
        ),
      );

      expect(adapter.requests, hasLength(3));
      expect(log, contains('requests=3'));
      expect(log, contains('bytesRead=12'));
      expect(log, contains('bytesWritten=0'));
    },
  );

  test('telemetry records encoded GitHub request body bytes', () async {
    final api = FakeGitHubApi();
    final bytes = Uint8List.fromList([1, 2, 3]);

    final log = await _captureTelemetryLog(
      'github-request-bytes',
      () => _backend(api).putObject(
        sha256.convert(bytes).toString(),
        bytes,
        sha256: sha256.convert(bytes).toString(),
      ),
    );

    final upload = api.requests.singleWhere(
      (request) =>
          request.method == 'POST' && request.uri.path.endsWith('/git/blobs'),
    );
    final encodedRequestBytes = utf8.encode(upload.data as String).length;
    expect(log, contains('requests=${api.requests.length}'));
    expect(log, contains('bytesWritten=$encodedRequestBytes'));
  });

  test('rejects unsafe repository namespaces', () {
    for (final namespace in ['/absolute', 'empty//segment', 'dot/./segment']) {
      expect(
        () => GitHubCloudSyncBackend(
          owner: 'alice',
          repository: 'private',
          branch: 'sync',
          token: 'token',
          namespace: namespace,
        ),
        throwsArgumentError,
      );
    }
  });
}

Future<String> _captureTelemetryLog(
  String operation,
  Future<void> Function() action,
) async {
  final output = <String>[];
  await runZoned(
    () => CloudSyncTelemetry.trace(operation, action),
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, line) => output.add(line),
    ),
  );
  return output.join('\n');
}

Future<CloudCommitResult> _uploadSnapshot(
  GitHubCloudSyncBackend backend,
  String id, {
  required String? expectedRevision,
}) async {
  final object = Uint8List.fromList(utf8.encode('object-$id'));
  final manifest = Uint8List.fromList(utf8.encode('manifest-$id'));
  await backend.putObject(
    '$id.0',
    object,
    sha256: sha256.convert(object).toString(),
  );
  await backend.putSnapshotManifest(
    id,
    manifest,
    sha256: sha256.convert(manifest).toString(),
  );
  return backend.commitHead(
    Uint8List.fromList(utf8.encode('head-$id')),
    expectedRevision: expectedRevision,
  );
}

GitHubCloudSyncBackend _backend(
  HttpClientAdapter adapter, {
  BackendHttpSleeper? sleeper,
  String namespace = 'cloud',
}) => GitHubCloudSyncBackend(
  owner: 'alice',
  repository: 'private',
  branch: 'sync',
  token: 'github_pat_secret',
  namespace: namespace,
  apiBaseUri: Uri.parse('https://api.github.test/'),
  dio: Dio()..httpClientAdapter = adapter,
  sleeper: sleeper,
);
