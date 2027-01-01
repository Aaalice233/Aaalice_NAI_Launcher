import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/webdav_cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/webdav_backend_config.dart';
import 'package:nai_launcher/core/cloud_sync/telemetry.dart';

import 'backend_test_support.dart';
import 'cloud_sync_backend_contract.dart';
import 'fake_cloud_providers.dart';
import 'large_folder_sync_contract.dart';
import 'transfer_outage_contract.dart';
import 'upload_outage_contract.dart';
import 'webdav_fake_api.dart';
import '../packed_snapshot_contract.dart';
import '../uploaded_object_proof_contract.dart';

void main() {
  test(
    'packed configuration roundtrip preserves legacy WebDAV backups',
    () async {
      final api = FakeWebDavApi();
      await verifyPackedSnapshotRoundTrip(
        _backend(RecordingAdapter(api.handle)),
        _backend(RecordingAdapter(api.handle)),
      );
    },
  );

  test('paged manifests roundtrip through WebDAV', () async {
    final api = FakeWebDavApi();
    await verifyPagedSnapshotRoundTrip(
      _backend(RecordingAdapter(api.handle)),
      _backend(RecordingAdapter(api.handle)),
    );
  });

  test('objects without a PUT ETag commit but issue no proof', () async {
    final api = FakeWebDavApi()..omitPutEtag = true;
    final backend = _backend(RecordingAdapter(api.handle));
    final bytes = Uint8List.fromList(utf8.encode('no put etag'));
    final objectId = sha256.convert(bytes).toString();

    final committed = await backend.putObject(
      objectId,
      bytes,
      sha256: objectId,
    );

    expect(committed.revision, startsWith('"stateful-'));
    expect(backend.verifiedObjectProofs([objectId]), isEmpty);
  });

  test('uploaded objects stay trusted in the next session', () async {
    final adapter = RecordingAdapter(FakeWebDavApi().handle);
    await verifyUploadedObjectProofsSurviveRestart(
      createBackend: () => _backend(adapter),
      objectDownloads: () => adapter.requests
          .where(
            (request) =>
                request.method == 'GET' &&
                request.uri.path.contains('/objects/'),
          )
          .length,
    );
  });

  runCloudSyncBackendContract(
    provider: 'WebDAV',
    createBackend: _statefulBackend,
    expectations: const CloudSyncBackendContractExpectations(
      mode: CloudBackendMode.bidirectional,
    ),
  );

  runCloudUploadRejectionContract(
    provider: 'WebDAV',
    createBackend: (rejection) {
      final api = FakeWebDavApi();
      return _backend(
        RecordingAdapter(
          (request) =>
              request.method == 'PUT' ? rejection : api.handle(request),
        ),
      );
    },
    rejections: const {
      TestHttpResponse(413): CloudBackendErrorKind.payloadTooLarge,
      TestHttpResponse(507): CloudBackendErrorKind.quota,
    },
  );

  for (final provider in [fakeWebDav, fakeNutstore]) {
    runLargeFolderSyncContract(provider);
    runUploadOutageContract(provider);
    runTransferOutageContract(provider);
  }

  test('default backend reads only the isolated v3 namespace', () async {
    final adapter = RecordingAdapter((request) {
      expect(request.uri.path, '/sync/aaalice-sync-v3/HEAD.json');
      return const TestHttpResponse(404);
    });
    final backend = WebDavCloudSyncBackend(
      baseUri: Uri.parse('https://dav.example/sync/'),
      username: 'alice',
      password: 'secret',
      dio: Dio()..httpClientAdapter = adapter,
    );

    expect(await backend.readHead(), isNull);
    expect(
      adapter.requests.any(
        (request) => request.uri.path.startsWith('/sync/aaalice-sync/'),
      ),
      isFalse,
    );
  });

  test('treats missing-parent GET conflict as an empty namespace', () async {
    final adapter = RecordingAdapter((request) {
      expect(request.method, 'GET');
      expect(request.uri.path, '/sync/aaalice-sync/HEAD.json');
      return const TestHttpResponse(409);
    });

    expect(await _backend(adapter).readHead(), isNull);
  });

  test('records every redirected and retried HTTP attempt', () async {
    var redirectedAttempts = 0;
    late int requestBytes;
    final finalResponse = _davResponse([_davFile('/sync/', collection: true)]);
    final adapter = RecordingAdapter((request) {
      requestBytes = (request.data as Uint8List).length;
      if (request.uri.path == '/sync/') {
        return const TestHttpResponse(307, '', {
          'location': ['/sync/redirected/'],
        });
      }
      redirectedAttempts++;
      return redirectedAttempts == 1
          ? const TestHttpResponse(503, 'retry')
          : finalResponse;
    });
    final logs = <String>[];

    await runZoned(
      () => CloudSyncTelemetry.trace(
        'webdav-test',
        _backend(adapter).validateConnectionReadOnly,
      ),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => logs.add(line),
      ),
    );

    final metrics = logs.singleWhere(
      (line) => line.contains('operation=webdav-test'),
    );
    expect(adapter.requests, hasLength(4));
    expect(metrics, contains('requests=4'));
    expect(
      metrics,
      contains(
        'bytesRead=${utf8.encode('retry').length + utf8.encode(finalResponse.body as String).length}',
      ),
    );
    expect(metrics, contains('bytesWritten=${requestBytes * 4}'));
  });

  test('read-only connection validation never mutates WebDAV', () async {
    final adapter = RecordingAdapter((request) {
      if (request.method == 'PROPFIND') {
        expect(request.uri.path, '/sync/');
        expect(request.headers['Depth'], '0');
        return _davResponse([_davFile('/sync/', collection: true)]);
      }
      if (request.method == 'GET' && request.uri.path.endsWith('/HEAD.json')) {
        return const TestHttpResponse(200, '{"snapshotId":"existing"}');
      }
      fail('Unexpected ${request.method} ${request.uri}');
    });
    final backend = _backend(adapter);

    await backend.validateConnectionReadOnly();
    final head = await backend.readHead();

    expect(head, isNotNull);
    expect(adapter.requests.map((request) => request.method), [
      'PROPFIND',
      'GET',
    ]);
    expect(
      adapter.requests.map((request) => request.method),
      isNot(contains(anyOf('MKCOL', 'PUT', 'DELETE'))),
    );
  });

  test(
    'capability probe verifies both CAS conditions and never uses LOCK',
    () async {
      final values = <String, Uint8List>{};
      final etags = <String, String>{};
      var revision = 0;
      final adapter = RecordingAdapter((request) {
        if (request.method == 'MKCOL') return const TestHttpResponse(201);
        final path = request.uri.path;
        if (request.method == 'DELETE') {
          values.remove(path);
          etags.remove(path);
          return const TestHttpResponse(204);
        }
        if (request.method == 'PROPFIND') {
          final body = utf8.decode(request.data! as Uint8List);
          expect(body, isNot(contains('allprop')));
          if (request.headers['Depth'] == '1' &&
              request.uri.path.endsWith('/snapshots/')) {
            expect(body, contains('<d:prop><d:resourcetype/></d:prop>'));
            expect(body, isNot(contains('getetag')));
          }
          return _davResponse([
            for (final key in values.keys.where((key) => key.endsWith('.json')))
              _davFile(key),
          ]);
        }
        if (request.method == 'GET') {
          final value = values[path];
          if (value == null) return const TestHttpResponse(404);
          return TestHttpResponse(200, latin1.decode(value), {
            'etag': [etags[path]!],
          });
        }
        if (request.method == 'HEAD') {
          if (!values.containsKey(path)) return const TestHttpResponse(404);
          return TestHttpResponse(200, '', {
            'etag': [etags[path]!],
          });
        }
        if (request.method == 'PUT') {
          final ifNoneMatch = request.headers['If-None-Match'];
          final ifMatch = request.headers['If-Match'];
          if (ifNoneMatch == '*' && values.containsKey(path)) {
            return const TestHttpResponse(412);
          }
          if (ifMatch != null && ifMatch != etags[path]) {
            return const TestHttpResponse(412);
          }
          values[path] = Uint8List.fromList(request.data as List<int>);
          etags[path] = '"v${++revision}"';
          return TestHttpResponse(201, '', {
            'etag': [etags[path]!],
          });
        }
        fail('Unexpected ${request.method} ${request.uri}');
      });
      final backend = _backend(adapter);

      final capability = await backend.testCapability();

      expect(capability.mode, CloudBackendMode.bidirectional);
      expect(
        adapter.requests.map((request) => request.method),
        isNot(contains('LOCK')),
      );
      expect(
        adapter.requests
            .where((request) => request.method == 'PUT')
            .map((request) => request.data),
        everyElement(isA<Uint8List>()),
      );
      expect(
        adapter.requests
            .where((request) => request.method == 'PUT')
            .map((request) => request.headers),
        contains(
          predicate(
            (headers) => headers is Map && headers['If-Match'] == '"v1"',
          ),
        ),
      );
      expect(
        adapter.requests
            .where((request) => request.method == 'MKCOL')
            .map((request) => request.headers['Content-Length']),
        everyElement('0'),
      );
    },
  );

  test('failed If-Match semantics downgrade to manual backup only', () async {
    final values = <String, Uint8List>{};
    final etags = <String, String>{};
    var revision = 0;
    final adapter = RecordingAdapter((request) {
      final path = request.uri.path;
      if (request.method == 'MKCOL') return const TestHttpResponse(201);
      if (request.method == 'DELETE') {
        if (request.headers['If-Match'] != null &&
            request.headers['If-Match'] != etags[path]) {
          return const TestHttpResponse(412);
        }
        values.remove(path);
        etags.remove(path);
        return const TestHttpResponse(204);
      }
      if (request.method == 'GET') {
        final value = values[path];
        if (value == null) return const TestHttpResponse(404);
        return TestHttpResponse(200, latin1.decode(value), {
          'etag': [etags[path]!],
        });
      }
      if (request.method == 'HEAD') {
        return values.containsKey(path)
            ? TestHttpResponse(200, '', {
                'etag': [etags[path]!],
              })
            : const TestHttpResponse(404);
      }
      if (request.method == 'PROPFIND') {
        return _davResponse([
          for (final path in values.keys.where(
            (path) => path.endsWith('.json'),
          ))
            _davFile(path),
        ]);
      }
      if (request.method == 'PUT') {
        values[path] = Uint8List.fromList(request.data as List<int>);
        final etag = '"v${++revision}"';
        etags[path] = etag;
        return TestHttpResponse(201, '', {
          'etag': [etag],
        });
      }
      return const TestHttpResponse(200);
    });

    final result = await _backend(adapter).testCapability();

    expect(result.mode, CloudBackendMode.manualBackupOnly);
    expect(result.message, contains('If-Match'));
    expect(values, isEmpty);
  });

  test('manual immutable PUT retries a transient provider failure', () async {
    var putAttempts = 0;
    Uint8List? stored;
    final adapter = RecordingAdapter((request) {
      if (request.method == 'PROPFIND') {
        return _davResponse([_davFile(request.uri.path, collection: true)]);
      }
      if (request.method == 'MKCOL') return const TestHttpResponse(405);
      if (request.method == 'GET') {
        return stored == null
            ? const TestHttpResponse(404)
            : TestHttpResponse(200, stored!, const {
                'etag': ['"stored"'],
              });
      }
      if (request.method == 'PUT') {
        putAttempts++;
        if (putAttempts == 1) return const TestHttpResponse(503);
        stored = Uint8List.fromList(request.data as List<int>);
        return const TestHttpResponse(201, '', {
          'etag': ['"stored"'],
        });
      }
      fail('Unexpected ${request.method} ${request.uri}');
    });
    final backend = _backend(adapter);
    await backend.validateConnectionReadOnly();
    final bytes = Uint8List.fromList([1, 2, 3]);

    final result = await backend.putObject(
      sha256.convert(bytes).toString(),
      bytes,
      sha256: sha256.convert(bytes).toString(),
    );

    expect(result.revision, '"stored"');
    expect(putAttempts, 2);
  });

  test(
    'immutable write rejects a mismatched declared hash before IO',
    () async {
      final adapter = RecordingAdapter((request) {
        fail('Unexpected ${request.method} ${request.uri}');
      });
      final bytes = Uint8List.fromList([1, 2, 3]);

      await expectLater(
        _backend(adapter).putObject(
          'mismatched',
          bytes,
          sha256: sha256.convert([4, 5, 6]).toString(),
        ),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.conflict,
          ),
        ),
      );
      expect(adapter.requests, isEmpty);
    },
  );

  test(
    'immutable manifest uses If-None-Match and accepts identical retry',
    () async {
      final bytes = Uint8List.fromList(utf8.encode('{"snapshot":1}'));
      final hash = sha256.convert(bytes).toString();
      var putCount = 0;
      final adapter = RecordingAdapter((request) {
        if (request.method == 'MKCOL') return const TestHttpResponse(405);
        if (request.method == 'PROPFIND') {
          return _davResponse([_davFile(request.uri.path, collection: true)]);
        }
        if (request.method == 'PUT') {
          putCount++;
          return const TestHttpResponse(412);
        }
        if (request.method == 'GET') {
          return TestHttpResponse(200, utf8.decode(bytes), {
            'etag': ['"same"'],
          });
        }
        fail('Unexpected request');
      });

      final result = await _backend(
        adapter,
      ).putSnapshotManifest('2026-01-01T00-00-00Z', bytes, sha256: hash);

      expect(result.revision, '"same"');
      expect(putCount, 1);
      final put = adapter.requests.firstWhere(
        (request) => request.method == 'PUT',
      );
      expect(put.headers['If-None-Match'], '*');
      expect(put.uri.path, endsWith('/snapshots/2026-01-01T00-00-00Z.json'));
    },
  );

  test('missing PUT ETag falls back to one strong ETag read', () async {
    final adapter = RecordingAdapter((request) {
      if (request.method == 'MKCOL') return const TestHttpResponse(201);
      if (request.method == 'PUT') return const TestHttpResponse(201);
      if (request.method == 'HEAD') {
        return const TestHttpResponse(200, '', {
          'etag': ['"verified"'],
        });
      }
      fail('Unexpected ${request.method}');
    });
    final bytes = Uint8List.fromList([1, 2, 3]);
    final hash = sha256.convert(bytes).toString();

    final result = await _backend(
      adapter,
    ).putObject('no-response-etag', bytes, sha256: hash);

    expect(result.revision, '"verified"');
    expect(adapter.requests.map((request) => request.method), [
      'MKCOL',
      'MKCOL',
      'PUT',
      'HEAD',
    ]);
  });

  test('falls back to Depth-0 PROPFIND when HEAD omits ETag', () async {
    final adapter = RecordingAdapter((request) {
      if (request.method == 'MKCOL') return const TestHttpResponse(201);
      if (request.method == 'PUT') return const TestHttpResponse(201);
      if (request.method == 'HEAD') return const TestHttpResponse(200);
      if (request.method == 'PROPFIND') {
        final body = utf8.decode(request.data! as Uint8List);
        expect(body, contains('<d:prop><d:getetag/></d:prop>'));
        expect(body, isNot(contains('allprop')));
        expect(body, isNot(contains('resourcetype')));
        return _davResponse([
          _davFile('/sync/aaalice-sync/HEAD.json', etagValue: 'nutstore-v1'),
        ]);
      }
      fail('Unexpected ${request.method} ${request.uri}');
    });

    final result = await _backend(
      adapter,
    ).commitHead(Uint8List.fromList([1, 2, 3]), expectedRevision: null);

    expect(result.revision, '"nutstore-v1"');
    expect(
      adapter.requests
          .firstWhere((request) => request.method == 'PROPFIND')
          .headers['Depth'],
      '0',
    );
  });

  test('reuses recently verified collections across object uploads', () async {
    final adapter = RecordingAdapter((request) {
      if (request.method == 'MKCOL') return const TestHttpResponse(405);
      if (request.method == 'PROPFIND') {
        return _davResponse([_davFile(request.uri.path, collection: true)]);
      }
      if (request.method == 'PUT') {
        return const TestHttpResponse(201, '', {
          'etag': ['"object"'],
        });
      }
      fail('Unexpected ${request.method} ${request.uri}');
    });
    final backend = _backend(adapter);
    final bytes = Uint8List.fromList([1]);
    final hash = sha256.convert(bytes).toString();

    await backend.putObject('object-a', bytes, sha256: hash);
    await backend.putObject('object-b', bytes, sha256: hash);

    expect(
      adapter.requests.where((request) => request.method == 'MKCOL'),
      hasLength(2),
    );
    expect(
      adapter.requests
          .where((request) => request.method == 'MKCOL')
          .map((request) => request.headers['Content-Length']),
      everyElement('0'),
    );
  });

  test('coalesces concurrent collection creation', () async {
    final firstMkcol = Completer<void>();
    var mkcols = 0;
    final adapter = RecordingAdapter((request) async {
      if (request.method == 'MKCOL') {
        mkcols++;
        if (mkcols == 1) await firstMkcol.future;
        return const TestHttpResponse(201);
      }
      if (request.method == 'PUT') {
        return const TestHttpResponse(201, '', {
          'etag': ['"created"'],
        });
      }
      fail('Unexpected ${request.method} ${request.uri}');
    });
    final backend = _backend(adapter);
    final bytes = Uint8List.fromList([1]);
    final hash = sha256.convert(bytes).toString();

    final uploads = [
      backend.putObject('concurrent-a', bytes, sha256: hash),
      backend.putObject('concurrent-b', bytes, sha256: hash),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(mkcols, 1);
    firstMkcol.complete();
    await Future.wait(uploads);

    expect(
      adapter.requests.where((request) => request.method == 'MKCOL'),
      hasLength(2),
    );
  });

  test('uses one strict Depth-1 object inventory', () async {
    final bytes = Uint8List.fromList(utf8.encode('abc'));
    final objectId = sha256.convert(bytes).toString();
    final adapter = RecordingAdapter((request) {
      if (request.method == 'MKCOL') return const TestHttpResponse(201);
      if (request.method == 'PROPFIND') {
        expect(request.uri.path, endsWith('/objects/'));
        expect(request.headers['Depth'], '1');
        final body = utf8.decode(request.data as Uint8List);
        expect(body, contains('<d:resourcetype/>'));
        expect(body, contains('<d:getetag/>'));
        expect(body, contains('<d:getcontentlength/>'));
        expect(body, isNot(contains('allprop')));
        return _davResponse([
          _davFile(request.uri.path, collection: true, etag: false),
          _davFile('${request.uri.path}$objectId', contentLength: 3),
          _davFile(
            '${request.uri.path}weak',
            etagValue: 'W/"weak"',
            contentLength: 3,
          ),
          _davFile('${request.uri.path}missing', etag: false, contentLength: 3),
        ]);
      }
      if (request.method == 'GET') {
        expect(request.uri.path, endsWith(objectId));
        return TestHttpResponse(200, bytes);
      }
      fail('Unexpected ${request.method} ${request.uri}');
    });

    final backend = _backend(adapter);
    final existing = await backend.findExistingObjects({
      objectId: 3,
      'weak': 3,
      'missing': 3,
    });
    final cached = await backend.findExistingObjects({objectId: 3});

    expect(existing, {objectId});
    expect(cached, {objectId});
    expect(
      adapter.requests.where((request) => request.method == 'PROPFIND'),
      hasLength(2),
    );
    expect(
      adapter.requests.where((request) => request.method == 'GET'),
      hasLength(1),
    );
  });

  test('inventory ignores what is no object of this backup', () async {
    final adapter = RecordingAdapter((request) {
      if (request.method == 'MKCOL') return const TestHttpResponse(201);
      if (request.method == 'PROPFIND') {
        final folder = request.uri.path;
        return _davResponse([
          _davFile('${folder}without-size', contentLength: -1),
          _davFile('${folder}copy%20(1)', contentLength: 3),
          _davFile('${folder}notes/', collection: true, etag: false),
        ]);
      }
      fail('Unexpected ${request.method}');
    });

    expect(
      await _backend(adapter).findExistingObjects(const {'same': 3}),
      isEmpty,
    );
  });

  test('inventory rejects duplicates and foreign files', () async {
    Future<void> expectRejected(List<String> entries) async {
      final adapter = RecordingAdapter((request) {
        if (request.method == 'MKCOL') return const TestHttpResponse(201);
        if (request.method == 'PROPFIND') return _davResponse(entries);
        fail('Unexpected ${request.method}');
      });
      await expectLater(
        _backend(adapter).findExistingObjects(const {'same': 3}),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.invalidResponse,
          ),
        ),
      );
    }

    const objects = '/sync/aaalice-sync/objects';
    await expectRejected([
      _davFile('$objects/same', contentLength: 3),
      _davFile('$objects/same', contentLength: 3),
    ]);
    // Following one of these would send the credentials somewhere else.
    for (final href in [
      '$objects/nested/same',
      '/sync/aaalice-sync/snapshots/same',
      '$objects/same?version=1',
      'http://dav.example:443$objects/same',
      'https://dav.example:8443$objects/same',
      'https://mallory.example$objects/same',
      'https://mallory@dav.example$objects/same',
    ]) {
      await expectRejected([_davFile(href, contentLength: 3)]);
    }
  });

  test(
    'inventory upload path avoids per-object GET and repeated MKCOL',
    () async {
      final adapter = RecordingAdapter((request) {
        if (request.method == 'MKCOL') return const TestHttpResponse(201);
        if (request.method == 'PROPFIND') {
          return _davResponse([
            _davFile(request.uri.path, collection: true, etag: false),
          ]);
        }
        if (request.method == 'PUT') {
          expect(request.headers['If-None-Match'], '*');
          return const TestHttpResponse(201, '', {
            'etag': ['"created"'],
          });
        }
        fail('Unexpected ${request.method} ${request.uri}');
      });
      final backend = _backend(adapter);
      final bytes = Uint8List.fromList([1, 2, 3]);
      final hash = sha256.convert(bytes).toString();

      expect(
        await backend.findExistingObjects(const {'first': 3, 'second': 3}),
        isEmpty,
      );
      await Future.wait([
        backend.putObject('first', bytes, sha256: hash),
        backend.putObject('second', bytes, sha256: hash),
      ]);

      expect(adapter.requests.map((request) => request.method), [
        'MKCOL',
        'MKCOL',
        'PROPFIND',
        'PUT',
        'PUT',
      ]);
    },
  );

  test(
    'Nutstore 400 for an existing collection is verified before upload',
    () async {
      var puts = 0;
      final adapter = RecordingAdapter((request) {
        if (request.method == 'MKCOL') return const TestHttpResponse(400);
        if (request.method == 'PROPFIND') {
          expect(request.headers['Depth'], '0');
          expect(request.data, isA<Uint8List>());
          return _davResponse([_davFile(request.uri.path, collection: true)]);
        }
        if (request.method == 'PUT') {
          puts++;
          return const TestHttpResponse(201, '', {
            'etag': ['"object"'],
          });
        }
        fail('Unexpected ${request.method} ${request.uri}');
      });
      final bytes = Uint8List.fromList([1, 2, 3]);

      await _backend(adapter).putObject(
        'nutstore-object',
        bytes,
        sha256: sha256.convert(bytes).toString(),
      );

      expect(puts, 1);
      expect(
        adapter.requests.where((request) => request.method == 'PROPFIND'),
        hasLength(2),
      );
    },
  );

  test('MKCOL 400 is not ignored when the target is a file', () async {
    final adapter = RecordingAdapter((request) {
      if (request.method == 'MKCOL') return const TestHttpResponse(400);
      if (request.method == 'PROPFIND') {
        return _davResponse([_davFile(request.uri.path)]);
      }
      fail('PUT must not run for a non-collection target');
    });
    final bytes = Uint8List.fromList([1]);

    await expectLater(
      _backend(adapter).putObject(
        'unsafe-object',
        bytes,
        sha256: sha256.convert(bytes).toString(),
      ),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.statusCode,
          'statusCode',
          400,
        ),
      ),
    );
  });

  test(
    'PROPFIND parses DAV files, excludes collections, and limits ids',
    () async {
      final adapter = RecordingAdapter(
        (request) => const TestHttpResponse(
          207,
          '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
          '<d:response><d:href>/sync/snapshots/2025.json</d:href>'
          '<d:propstat><d:prop><d:resourcetype/></d:prop>'
          '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
          '<d:response><d:href>/sync/snapshots/2026.json</d:href>'
          '<d:propstat><d:prop><d:resourcetype/></d:prop>'
          '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
          '<d:response><d:href>/sync/snapshots/2099.json/</d:href>'
          '<d:propstat><d:prop><d:resourcetype><d:collection/>'
          '</d:resourcetype></d:prop>'
          '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
          '</d:multistatus>',
        ),
      );

      expect(await _backend(adapter).listSnapshotIds(limit: 1), ['2026']);
      expect(adapter.requests.single.method, 'PROPFIND');
      expect(adapter.requests.single.headers['Depth'], '1');
      final body = utf8.decode(adapter.requests.single.data! as Uint8List);
      expect(body, contains('<d:prop><d:resourcetype/></d:prop>'));
      expect(body, isNot(contains('allprop')));
      expect(body, isNot(contains('getetag')));
      expect(await _backend(adapter).listSnapshotIds(limit: 0), isEmpty);
      expect(adapter.requests, hasLength(1));
    },
  );

  test('maps quota response without exposing response secrets', () async {
    const secret = 'malicious-password-echo';
    final adapter = RecordingAdapter(
      (_) => const TestHttpResponse(
        507,
        '<html>Authorization: Basic $secret</html>',
      ),
    );

    await expectLater(
      _backend(adapter).deleteNamespace(),
      throwsA(
        isA<CloudBackendException>()
            .having((error) => error.kind, 'kind', CloudBackendErrorKind.quota)
            .having(
              (error) => error.message,
              'message',
              allOf(isNot(contains(secret)), isNot(contains('Authorization'))),
            ),
      ),
    );
  });

  test(
    'cross-host redirect is rejected before Authorization can leak',
    () async {
      final adapter = RecordingAdapter(
        (_) => const TestHttpResponse(302, '', {
          'location': ['https://evil.example/steal'],
        }),
      );

      await expectLater(
        _backend(adapter).readHead(),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.redirectRejected,
          ),
        ),
      );
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.uri.host, 'dav.example');
    },
  );

  test('requires HTTPS unless insecure HTTP is explicitly allowed', () {
    WebDavCloudSyncBackend create({bool allowInsecureHttp = false}) =>
        WebDavCloudSyncBackend(
          baseUri: Uri.parse('http://127.0.0.1:8080/dav'),
          username: 'local',
          password: 'secret',
          allowInsecureHttp: allowInsecureHttp,
        );

    expect(create, throwsArgumentError);
    expect(() => create(allowInsecureHttp: true), returnsNormally);
  });

  test('insecure HTTP opt-in survives config serialization', () {
    final config = WebDavBackendConfig(
      baseUri: Uri.parse('http://localhost:8080/dav'),
      namespace: 'local/sync',
      allowInsecureHttp: true,
    );

    final restored = WebDavBackendConfig.fromJson(config.toJson());

    expect(restored.allowInsecureHttp, isTrue);
    expect(restored.baseUri, config.baseUri);
    expect(restored.namespace, 'local/sync');
    expect(
      () => WebDavCloudSyncBackend.fromConfig(
        config: restored,
        username: 'local',
        password: 'secret',
      ),
      returnsNormally,
    );
  });

  test(
    'namespace cleanup accepts collection hrefs without trailing slash',
    () async {
      final adapter = RecordingAdapter((request) {
        if (request.method != 'PROPFIND') {
          fail('Unexpected ${request.method} ${request.uri}');
        }
        final body = utf8.decode(request.data! as Uint8List);
        expect(
          body,
          contains('<d:prop><d:resourcetype/><d:getetag/></d:prop>'),
        );
        expect(body, isNot(contains('allprop')));
        expect(body, isNot(contains('getcontentlength')));
        if (request.uri.path.endsWith('/aaalice-sync/')) {
          return _davResponse([
            _davFile('/sync/aaalice-sync', collection: true, etag: false),
            _davFile(
              '/sync/aaalice-sync/objects',
              collection: true,
              etag: false,
            ),
            _davFile(
              '/sync/aaalice-sync/snapshots',
              collection: true,
              etag: false,
            ),
          ]);
        }
        return _davResponse([
          _davFile(
            request.uri.path.replaceFirst(RegExp(r'/$'), ''),
            collection: true,
            etag: false,
          ),
        ]);
      });

      await _backend(adapter).deleteNamespace();

      expect(
        adapter.requests.map((request) => request.method),
        everyElement('PROPFIND'),
      );
    },
  );

  test('a namespace is deleted however long its listing is', () async {
    // Long paths fill the listing with fewer files to delete one by one.
    final namespace = List.filled(4, 'folder' * 20).join('/');
    final api = FakeWebDavApi();
    for (var index = 0; index < 5500; index++) {
      final id = sha256.convert(utf8.encode('$index'));
      api.putFile('/sync/$namespace/objects/$id', [index & 0xff]);
    }
    for (var index = 0; index < 30; index++) {
      api.putFile('/sync/$namespace/snapshots/s$index.json', [index]);
    }
    api.putFile('/sync/$namespace/HEAD.json', [1]);
    api.loseNextDeleteResponse = true;
    var longestListing = 0;
    final backend = _backend(
      RecordingAdapter((request) {
        final response = api.handle(request);
        if (response.body case final String listing) {
          longestListing = max(longestListing, listing.length);
        }
        return response;
      }),
      namespace: namespace,
    );

    expect(await backend.listSnapshotIds(), hasLength(20));
    await backend.deleteNamespace();

    expect(api.paths, isEmpty);
    expect(longestListing, greaterThan(maxCloudListingResponseBytes));
  });

  test('a backup whose HEAD cannot be deleted stays complete', () async {
    final api = FakeWebDavApi()
      ..putFile('/sync/aaalice-sync/HEAD.json', [1])
      ..putFile('/sync/aaalice-sync/snapshots/s1.json', [2])
      ..putFile('/sync/aaalice-sync/objects/${'a' * 64}', [3]);
    final backend = _backend(
      RecordingAdapter(
        (request) =>
            request.method == 'DELETE' && request.uri.path.endsWith('HEAD.json')
            ? const TestHttpResponse(403)
            : api.handle(request),
      ),
    );

    await expectLater(
      backend.deleteNamespace(),
      throwsA(isA<CloudBackendException>()),
    );

    expect(api.paths, hasLength(3));
  });

  test('objects are looked up when the server cannot list them', () async {
    final api = FakeWebDavApi();
    final stored = Uint8List.fromList(utf8.encode('stored'));
    final storedId = '${sha256.convert(stored)}';
    api.putFile('/sync/aaalice-sync/objects/$storedId', stored);
    final backend = _backend(
      RecordingAdapter((request) {
        final response = api.handle(request);
        return request.method == 'PROPFIND' && request.headers['Depth'] == '1'
            ? TestHttpResponse(
                response.status,
                (response.body as String).substring(0, 300),
              )
            : response;
      }),
    );

    final existing = await backend.findExistingObjects({
      storedId: stored.length,
      'f' * 64: 1,
    });

    expect(existing.existingObjectIds, {storedId});
  });
}

TestHttpResponse _davResponse(
  List<String> responses, {
  bool includeDate = true,
}) => TestHttpResponse(
  207,
  '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">${responses.join()}</d:multistatus>',
  includeDate
      ? const {
          'date': ['Thu, 12 Mar 2026 12:00:00 GMT'],
        }
      : const {},
);

String _davFile(
  String href, {
  bool old = false,
  bool etag = true,
  bool modified = true,
  bool collection = false,
  bool ok = true,
  String? etagValue,
  int contentLength = 10,
}) {
  final name = Uri.parse(href).pathSegments.last;
  return '<d:response><d:href>$href</d:href><d:propstat>'
      '<d:status>HTTP/1.1 ${ok ? '200 OK' : '404 Not Found'}</d:status><d:prop>'
      '${etag ? '<d:getetag>${etagValue != null && etagValue.startsWith('W/') ? etagValue : '"${etagValue ?? name}"'}</d:getetag>' : ''}'
      '${modified ? '<d:getlastmodified>${old ? 'Sun, 01 Mar 2026 12:00:00 GMT' : 'Tue, 10 Mar 2026 12:00:00 GMT'}</d:getlastmodified>' : ''}'
      '<d:getcontentlength>$contentLength</d:getcontentlength>'
      '<d:resourcetype>${collection ? '<d:collection/>' : ''}</d:resourcetype>'
      '</d:prop></d:propstat></d:response>';
}

WebDavCloudSyncBackend _backend(
  RecordingAdapter adapter, {
  String namespace = 'aaalice-sync',
}) => WebDavCloudSyncBackend(
  baseUri: Uri.parse('https://dav.example/sync/'),
  username: 'alice',
  password: 'secret',
  namespace: namespace,
  dio: Dio()..httpClientAdapter = adapter,
);

WebDavCloudSyncBackend _statefulBackend() {
  final api = FakeWebDavApi();
  return _backend(RecordingAdapter(api.handle));
}
