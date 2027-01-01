import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/google_drive_cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/outage_wait.dart';

import 'backend_test_support.dart';
import 'cloud_sync_backend_contract.dart';
import 'fake_cloud_providers.dart';
import 'google_drive_fake_api.dart';
import 'large_folder_sync_contract.dart';
import 'transfer_outage_contract.dart';
import 'upload_outage_contract.dart';
import '../packed_snapshot_contract.dart';
import '../uploaded_object_proof_contract.dart';
import '../virtual_clock.dart';

void main() {
  runCloudSyncBackendContract(
    provider: 'Google Drive',
    createBackend: () => _backend(FakeDriveApi()),
    expectations: const CloudSyncBackendContractExpectations(
      mode: CloudBackendMode.manualBackupOnly,
    ),
  );

  runCloudUploadRejectionContract(
    provider: 'Google Drive',
    createBackend: (rejection) => _backend(
      UploadRejectingAdapter(
        FakeDriveApi(),
        rejection,
        isUpload: (request) => request.uri.path.startsWith('/upload/'),
      ),
    ),
    rejections: const {
      TestHttpResponse(413): CloudBackendErrorKind.payloadTooLarge,
      TestHttpResponse(
        403,
        '{"error":{"errors":[{"reason":"storageQuotaExceeded"}]}}',
      ): CloudBackendErrorKind.quota,
    },
  );

  runLargeFolderSyncContract(fakeGoogleDrive);
  runUploadOutageContract(fakeGoogleDrive);
  runTransferOutageContract(fakeGoogleDrive);

  test('paged manifests roundtrip through Google Drive', () async {
    final api = FakeDriveApi();
    await verifyPagedSnapshotRoundTrip(_backend(api), _backend(api));
  });

  test('uploaded objects stay trusted in the next session', () async {
    final api = FakeDriveApi();
    await verifyUploadedObjectProofsSurviveRestart(
      createBackend: () => _backend(api),
      objectDownloads: () => _mediaDownloads(api).length,
    );
  });

  test('cancellation interrupts the private access-token wait', () async {
    final tokenResult = Completer<String>();
    final adapter = RecordingAdapter(
      (_) => const TestHttpResponse(200, '{"files":[]}'),
    );
    final backend = GoogleDriveCloudSyncBackend(
      accessTokenProvider: () => tokenResult.future,
      namespace: 'cloud',
      apiBaseUri: Uri.parse('https://google.test/'),
      dio: Dio()..httpClientAdapter = adapter,
    );
    final operation = OperationToken();
    final capability = operation.runInScope(backend.testCapability);

    operation.cancel();

    await expectLater(capability, throwsA(isA<OperationCancelledException>()));
    expect(adapter.requests, isEmpty);
    tokenResult.complete('late-token');
  });

  test(
    'capability is explicitly manual-only and warns about missing CAS',
    () async {
      final api = FakeDriveApi();

      final capability = await _backend(api).testCapability();

      expect(capability.mode, CloudBackendMode.manualBackupOnly);
      expect(capability.supportsBidirectional, isFalse);
      expect(capability.warnings, [CloudBackendWarning.googleDriveWeakCas]);
      expect(
        api.requests.single.uri.queryParameters['spaces'],
        'appDataFolder',
      );
    },
  );

  test('readObject rejects content stored under the wrong hash id', () async {
    final api = FakeDriveApi();
    final expectedId = sha256.convert(const [1, 2, 3]).toString();
    api.addFile(
      name: 'aaalice-cloud-sync-object-$expectedId',
      type: 'object',
      bytes: Uint8List.fromList(const [9, 9, 9]),
    );

    await expectLater(
      _backend(api).readObject(expectedId),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.kind,
          'kind',
          CloudBackendErrorKind.conflict,
        ),
      ),
    );
  });

  test(
    'uploads and downloads hidden deterministic appDataFolder records',
    () async {
      final api = FakeDriveApi();
      final backend = _backend(api);
      final object = Uint8List.fromList([1, 2, 3, 4]);
      final manifest = Uint8List.fromList(utf8.encode('{"snapshot":"s1"}'));

      await backend.putObject(
        's1.0',
        object,
        sha256: sha256.convert(object).toString(),
      );
      await backend.putSnapshotManifest(
        's1',
        manifest,
        sha256: sha256.convert(manifest).toString(),
      );

      expect((await backend.readObject('s1.0'))!.bytes, object);
      expect((await backend.readSnapshotManifest('s1'))!.bytes, manifest);
      expect(
        api.files.values.map((file) => file.name),
        containsAll([
          'aaalice-cloud-sync-object-s1.0',
          'aaalice-cloud-sync-snapshot-s1.json',
        ]),
      );
      for (final file in api.files.values) {
        expect(file.parents, ['appDataFolder']);
        expect(file.appProperties['protocol'], 'aaalice-cloud-sync-v2');
        expect(file.appProperties['namespace'], hasLength(64));
      }
    },
  );

  test('builds one complete paginated protocol inventory', () async {
    final bytes = Uint8List.fromList([1]);
    final objectId = sha256.convert(bytes).toString();
    final api = FakeDriveApi(forceSingleItemPages: true)
      ..addFile(
        name: 'aaalice-cloud-sync-object-$objectId',
        type: 'object',
        bytes: bytes,
      )
      ..addFile(
        name: 'aaalice-cloud-sync-snapshot-s3.json',
        type: 'manifest',
        bytes: Uint8List.fromList([3]),
      )
      ..addFile(
        name: 'aaalice-cloud-sync-snapshot-s2.json',
        type: 'manifest',
        bytes: Uint8List.fromList([2]),
      );
    final backend = _backend(api);

    expect(await backend.findExistingObjects({objectId: 1}), {objectId});
    expect(await backend.listSnapshotIds(limit: 2), ['s3', 's2']);

    final lists = api.requests
        .where((request) => request.uri.path == '/drive/v3/files')
        .toList();
    expect(lists, hasLength(3));
    expect(lists.last.uri.queryParameters['pageToken'], isNotNull);
    for (final request in lists) {
      expect(request.uri.queryParameters['pageSize'], '1000');
      expect(
        request.uri.queryParameters['fields'],
        'nextPageToken,files(id,name,size,md5Checksum,modifiedTime,version,appProperties)',
      );
      final query = request.uri.queryParameters['q']!;
      expect(
        query,
        contains("key='protocol' and value='aaalice-cloud-sync-v2'"),
      );
      expect(query, contains("key='namespace' and value='"));
      expect(query, isNot(contains("key='recordType'")));
      expect(query, isNot(contains('name =')));
    }
  });

  test('each operation builds at most one fresh inventory', () async {
    final api = FakeDriveApi();
    final backend = _backend(api);

    await OperationToken().runInScope(() async {
      await backend.readHead();
      await backend.findExistingObjects(const {'missing': 1});
      await backend.listSnapshotIds();
    });
    expect(
      api.requests.where((request) => request.uri.path == '/drive/v3/files'),
      hasLength(1),
    );

    await OperationToken().runInScope(backend.readHead);
    expect(
      api.requests.where((request) => request.uri.path == '/drive/v3/files'),
      hasLength(2),
    );
  });

  test('concurrent readers share one inventory listing', () async {
    final bytes = Uint8List.fromList([1]);
    final objectId = sha256.convert(bytes).toString();
    final api = FakeDriveApi()
      ..addFile(
        name: 'aaalice-cloud-sync-object-$objectId',
        type: 'object',
        bytes: bytes,
      );
    final backend = _backend(api);

    final results = await Future.wait([
      backend.findExistingObjects({objectId: 1}),
      backend.findExistingObjects({objectId: 1}),
    ]);

    expect(results, everyElement({objectId}));
    expect(
      api.requests.where((request) => request.uri.path == '/drive/v3/files'),
      hasLength(1),
    );
  });

  test('rejects a repeated Drive pagination token', () async {
    final adapter = RecordingAdapter(
      (_) => const TestHttpResponse(
        200,
        '{"files":[],"nextPageToken":"repeated"}',
      ),
    );

    await expectLater(
      _backend(adapter).listSnapshotIds(),
      throwsA(isA<CloudBackendException>()),
    );
    expect(adapter.requests, hasLength(2));
  });

  test(
    'identical immutable duplicates are verified, different ones conflict',
    () async {
      final same = Uint8List.fromList([7, 8, 9]);
      final api = FakeDriveApi()
        ..addFile(
          name: 'aaalice-cloud-sync-object-item',
          type: 'object',
          bytes: same,
        )
        ..addFile(
          name: 'aaalice-cloud-sync-object-item',
          type: 'object',
          bytes: Uint8List.fromList(same),
        );
      final backend = _backend(api);

      final result = await backend.putObject(
        'item',
        same,
        sha256: sha256.convert(same).toString(),
      );
      expect(result.revision, isNotEmpty);
      expect(
        api.requests.where((request) => request.method == 'POST'),
        isEmpty,
      );

      api.addFile(
        name: 'aaalice-cloud-sync-object-item',
        type: 'object',
        bytes: Uint8List.fromList([0]),
      );
      await expectLater(
        _backend(api).readObject('item'),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.conflict,
          ),
        ),
      );
    },
  );

  test('mutable duplicate names conflict instead of pretending CAS', () async {
    final api = FakeDriveApi()
      ..addFile(
        name: 'aaalice-cloud-sync-HEAD.json',
        type: 'head',
        bytes: Uint8List.fromList([1]),
      )
      ..addFile(
        name: 'aaalice-cloud-sync-HEAD.json',
        type: 'head',
        bytes: Uint8List.fromList([1]),
      );

    await expectLater(
      _backend(api).readHead(),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.kind,
          'kind',
          CloudBackendErrorKind.conflict,
        ),
      ),
    );
  });

  test(
    'inventory rejects duplicate names and mismatched expected size',
    () async {
      final duplicateApi = FakeDriveApi()
        ..addFile(
          name: 'aaalice-cloud-sync-object-item',
          type: 'object',
          bytes: Uint8List.fromList([1]),
        )
        ..addFile(
          name: 'aaalice-cloud-sync-object-item',
          type: 'object',
          bytes: Uint8List.fromList([1]),
        );

      await expectLater(
        _backend(duplicateApi).findExistingObjects({'item': 1}),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.conflict,
          ),
        ),
      );

      final wrongSizeApi = FakeDriveApi()
        ..addFile(
          name: 'aaalice-cloud-sync-object-item',
          type: 'object',
          bytes: Uint8List.fromList([1, 2]),
        );
      await expectLater(
        _backend(wrongSizeApi).findExistingObjects({'item': 1}),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.conflict,
          ),
        ),
      );
    },
  );

  test(
    'inventory and create responses remove re-listing and readback',
    () async {
      final api = FakeDriveApi();
      final backend = _backend(api);
      final first = Uint8List.fromList([1, 2]);
      final second = Uint8List.fromList([3, 4, 5]);

      expect(
        await backend.findExistingObjects({
          'first': first.length,
          'second': second.length,
        }),
        isEmpty,
      );
      await backend.putObject(
        'first',
        first,
        sha256: sha256.convert(first).toString(),
      );
      await backend.putObject(
        'second',
        second,
        sha256: sha256.convert(second).toString(),
      );

      expect(api.requests, hasLength(3));
      expect(api.requests.map((request) => request.method), [
        'GET',
        'POST',
        'POST',
      ]);
      expect(
        api.requests.where((request) => request.uri.path == '/drive/v3/files'),
        hasLength(1),
      );
    },
  );

  for (final sameOperation in [true, false]) {
    final when = sameOperation ? 'the same operation' : 'the next operation';
    test('a file whose create response got lost is found in $when', () async {
      final bytes = Uint8List.fromList([8, 6, 7, 5]);
      final hash = sha256.convert(bytes).toString();
      final api = FakeDriveApi()..loseNextCreateResponse = true;
      final backend = _backend(api);
      Future<CloudCommitResult> put() =>
          backend.putObject('ambiguous', bytes, sha256: hash);
      Iterable<RequestOptions> requests(String method, String path) => api
          .requests
          .where((request) => request.method == method)
          .where((request) => request.uri.path == path);

      final first = OperationToken();
      await expectLater(
        first.runInScope(put),
        throwsA(isA<CloudBackendException>()),
      );
      expect(api.files, hasLength(1));

      final second = sameOperation ? first : OperationToken();
      final retried = await second.runInScope(put);

      expect(retried.revision, isNotEmpty);
      expect(api.files, hasLength(1));
      expect(requests('POST', '/upload/drive/v3/files'), hasLength(1));
      expect(requests('GET', '/drive/v3/files'), hasLength(2));
    });
  }

  group('uploads at the same time', () {
    late _GatedDrive drive;
    late CloudSyncBackend backend;

    setUp(() async {
      drive = _GatedDrive();
      backend = await fakeGoogleDrive.connect(
        Dio()..httpClientAdapter = drive,
        sleeper: (_) async {},
      );
    });

    Future<void> put(String id) {
      final bytes = Uint8List.fromList(utf8.encode(id));
      return backend.putObject(
        id,
        bytes,
        sha256: sha256.convert(bytes).toString(),
      );
    }

    Future<void> putInVain(String id) =>
        expectLater(put(id), throwsA(isA<CloudConnectionLostException>()));

    Iterable<String> stored(String id) => drive.api.files.values
        .map((file) => file.name)
        .where((name) => name.endsWith('-$id'));

    /// Makes another upload read a new listing, which ends after [meanwhile].
    Future<void> duringListing(Future<void> Function() meanwhile) async {
      final isListing = Completer<void>();
      final mayEnd = Completer<void>();
      drive
        ..losesAnswerTo.add('lost')
        ..beforeListingEnds = () {
          isListing.complete();
          return mayEnd.future;
        };
      await Future.wait([
        putInVain('lost').then((_) => put('other')),
        isListing.future.then((_) => meanwhile()).then((_) {
          mayEnd.complete();
        }),
      ]);
    }

    test('one whose answer got lost is found once Drive lists it', () async {
      final clock = VirtualClock();
      drive.losesAnswerTo.add('lost');
      drive.api.isListed = (file) =>
          !file.name.endsWith('-lost') ||
          clock.now >= const Duration(seconds: 4);
      final outage = OutageWait(
        elapsed: () => clock.now,
        sleep: (delay) async {
          // Reads a new listing while the lost file is still missing there.
          await put('other');
          await clock.sleep(delay);
        },
      );

      await OperationToken().runInScope(
        () => outage.run(() async {
          await backend.readHead();
          await put('lost');
        }),
      );

      expect(stored('lost'), hasLength(1));
    });

    test('one whose answer got lost too late is not sent again', () async {
      final clock = VirtualClock();
      const lostAt = Duration(seconds: 58);
      drive.losesAnswerTo.add('lost');
      drive.api.isListed = (file) =>
          !file.name.endsWith('-lost') ||
          clock.now >= lostAt + const Duration(seconds: 4);
      final outage = clock.outageWait();

      await OperationToken().runInScope(
        () => outage.run(() async {
          await backend.readHead();
          // Another upload lost the connection a while ago.
          outage.recordLoss();
          await clock.sleep(lostAt);
          await put('lost').onError<CloudConnectionLostException>((_, _) {});
        }),
      );

      expect(stored('lost'), hasLength(1));
    });

    test('a listing from before a lost answer is outdated', () async {
      await OperationToken().runInScope(() async {
        await backend.readHead();
        final isStoring = Completer<void>();
        drive
          ..losesAnswerTo.add('late')
          ..beforeStoring['late'] = () => isStoring.future;
        final late = putInVain('late');
        await duringListing(() {
          isStoring.complete();
          return late;
        });

        await put('late');
      });

      expect(stored('late'), hasLength(1));
    });

    test('a listing gains what has been stored in the meantime', () async {
      await OperationToken().runInScope(() async {
        await backend.readHead();
        final isStoring = Completer<void>();
        drive.beforeStoring['late'] = () => isStoring.future;
        final late = put('late');
        await duringListing(() {
          isStoring.complete();
          return late;
        });

        expect(await backend.readObject('late'), isNotNull);
      });
    });

    test('a new listing does not bring back what was deleted', () async {
      drive.losesAnswerTo.add('lost');

      await OperationToken().runInScope(() async {
        await put('deleted');
        await backend.deleteNamespace();
        await putInVain('lost');

        expect(await backend.readObject('deleted'), isNull);
      });
    });
  });

  test('lost mutable create response retries as a CAS conflict', () async {
    final api = FakeDriveApi()..loseNextCreateResponse = true;
    final backend = _backend(api);

    await expectLater(
      OperationToken().runInScope(
        () =>
            backend.commitHead(Uint8List.fromList([1]), expectedRevision: null),
      ),
      throwsA(isA<CloudBackendException>()),
    );
    await expectLater(
      OperationToken().runInScope(
        () =>
            backend.commitHead(Uint8List.fromList([1]), expectedRevision: null),
      ),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.kind,
          'kind',
          CloudBackendErrorKind.conflict,
        ),
      ),
    );

    expect(api.files, hasLength(1));
    expect(
      api.requests.where((request) => request.method == 'POST'),
      hasLength(1),
    );
  });

  test('429 list response is retried before upload', () async {
    final api = FakeDriveApi()
      ..remainingRateLimits = 1
      ..rateLimitPath = '/drive/v3/files';
    final bytes = Uint8List.fromList([4, 2]);

    await _backend(
      api,
    ).putObject('retry', bytes, sha256: sha256.convert(bytes).toString());

    expect(api.rateLimitResponses, 1);
    expect(
      api.requests.where((request) => request.method == 'POST'),
      hasLength(1),
    );
  });

  test('403 user rate limit is retried for idempotent reads', () async {
    var attempts = 0;
    final adapter = RecordingAdapter((_) {
      attempts++;
      if (attempts == 1) {
        return const TestHttpResponse(
          403,
          '{"error":{"errors":[{"reason":"userRateLimitExceeded"}]}}',
          {
            'retry-after': ['0'],
          },
        );
      }
      return const TestHttpResponse(200, '{"files":[]}');
    });

    expect(await _backend(adapter).listSnapshotIds(), isEmpty);
    expect(attempts, 2);
  });

  test('create and update writes are never retried', () async {
    final createApi = FakeDriveApi()
      ..remainingRateLimits = 2
      ..rateLimitPath = '/upload/drive/v3/files';
    final bytes = Uint8List.fromList([4, 2]);
    await expectLater(
      _backend(
        createApi,
      ).putObject('no-retry', bytes, sha256: sha256.convert(bytes).toString()),
      throwsA(isA<CloudBackendException>()),
    );
    expect(
      createApi.requests.where((request) => request.method == 'POST'),
      hasLength(1),
    );

    final updateApi = FakeDriveApi()
      ..addFile(
        name: 'aaalice-cloud-sync-HEAD.json',
        type: 'head',
        bytes: Uint8List.fromList([1]),
      );
    final backend = _backend(updateApi);
    final head = await backend.readHead();
    updateApi
      ..remainingRateLimits = 2
      ..rateLimitPath = '/upload/drive/v3/files/file-1';
    await expectLater(
      backend.commitHead(
        Uint8List.fromList([2]),
        expectedRevision: head!.revision,
      ),
      throwsA(isA<CloudBackendException>()),
    );
    expect(
      updateApi.requests.where((request) => request.method == 'PATCH'),
      hasLength(1),
    );
  });

  test(
    'HEAD revision only rejects an already-stale read before best-effort write',
    () async {
      final api = FakeDriveApi();
      final backend = _backend(api);
      final first = await backend.commitHead(
        Uint8List.fromList([1]),
        expectedRevision: null,
      );
      await backend.commitHead(
        Uint8List.fromList([2]),
        expectedRevision: first.revision,
      );

      await expectLater(
        backend.commitHead(
          Uint8List.fromList([3]),
          expectedRevision: first.revision,
        ),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.conflict,
          ),
        ),
      );
      expect((await backend.testCapability()).supportsBidirectional, isFalse);
    },
  );

  test('HEAD revision ignores Drive version bumps without new bytes', () async {
    final api = FakeDriveApi()
      ..addFile(
        name: 'aaalice-cloud-sync-HEAD.json',
        type: 'head',
        bytes: Uint8List.fromList([1]),
      );
    final before = await _backend(api).readHead();

    api.files.values.single.version++;
    final after = await _backend(api).readHead();
    await _backend(
      api,
    ).commitHead(Uint8List.fromList([2]), expectedRevision: before!.revision);

    expect(after!.revision, before.revision);
    expect(api.files.values.single.bytes, [2]);
  });

  test('object trust proofs survive Drive version bumps', () async {
    final bytes = Uint8List.fromList([3, 4]);
    final objectId = sha256.convert(bytes).toString();
    final api = FakeDriveApi()
      ..addFile(
        name: 'aaalice-cloud-sync-object-$objectId',
        type: 'object',
        bytes: bytes,
      );

    final first = await _backend(
      api,
    ).findExistingObjects({objectId: bytes.length});
    final downloadsAfterFirst = _mediaDownloads(api).length;
    api.files.values.single.version++;
    final second = await _backend(api).findExistingObjects({
      objectId: bytes.length,
    }, trustedRevisions: first.verifiedRevisions);

    expect(second, {objectId});
    expect(second.verifiedRevisions, first.verifiedRevisions);
    expect(_mediaDownloads(api), hasLength(downloadsAfterFirst));
  });

  test(
    'legacy Drive trust proofs stay valid only while the version is unchanged',
    () async {
      final bytes = Uint8List.fromList([5, 6]);
      final objectId = sha256.convert(bytes).toString();
      final api = FakeDriveApi()
        ..addFile(
          name: 'aaalice-cloud-sync-object-$objectId',
          type: 'object',
          bytes: bytes,
        );
      final file = api.files.values.single;
      final checksum = md5.convert(bytes).toString();
      final legacyProof =
          'google-drive:${file.id}:${file.id}:${file.version}:'
          '2026-01-01T00:00:00Z:$checksum';

      final migrated = await _backend(api).findExistingObjects(
        {objectId: bytes.length},
        trustedRevisions: {objectId: legacyProof},
      );
      expect(_mediaDownloads(api), isEmpty);
      expect(
        migrated.verifiedRevisions[objectId],
        'google-drive:${file.id}:${file.id}:$checksum',
      );

      file.version++;
      await _backend(api).findExistingObjects(
        {objectId: bytes.length},
        trustedRevisions: {objectId: legacyProof},
      );
      expect(_mediaDownloads(api), hasLength(1));
    },
  );
}

Iterable<RequestOptions> _mediaDownloads(FakeDriveApi api) => api.requests
    .where((request) => request.uri.queryParameters['alt'] == 'media');

GoogleDriveCloudSyncBackend _backend(HttpClientAdapter adapter) =>
    GoogleDriveCloudSyncBackend(
      accessTokenProvider: () async => 'access-token-secret',
      namespace: 'cloud',
      apiBaseUri: Uri.parse('https://google.test/'),
      dio: Dio()..httpClientAdapter = adapter,
    );

/// Drive over a connection that can lose answers and hold requests up.
class _GatedDrive implements HttpClientAdapter {
  final api = FakeDriveApi();

  /// Objects whose upload is stored without the app learning about it.
  final Set<String> losesAnswerTo = {};
  final Map<String, Future<void> Function()> beforeStoring = {};

  /// Runs once after a listing has read the files.
  Future<void> Function()? beforeListingEnds;

  static final _objectName = RegExp(r'"name":"[^"]*-([a-z]+)"');

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    String? uploaded;
    if (options.method == 'POST') {
      final body = utf8.decode(options.data as Uint8List, allowMalformed: true);
      uploaded = _objectName.firstMatch(body)?.group(1);
      await beforeStoring.remove(uploaded)?.call();
    }
    final answer = await api.fetch(options, requestStream, cancelFuture);
    if (losesAnswerTo.remove(uploaded)) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'answer lost',
      );
    }
    if (options.method == 'GET' && options.uri.path == '/drive/v3/files') {
      final gate = beforeListingEnds;
      beforeListingEnds = null;
      await gate?.call();
    }
    return answer;
  }

  @override
  void close({bool force = false}) => api.close(force: force);
}
