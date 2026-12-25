import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/webdav_cloud_sync_backend.dart';

import 'backend_test_support.dart';
import 'webdav_fake_api.dart';

/// Servers whose conditional writes are missing or were never tested. Saving a
/// connection does not test them, so this is how the app uses every server.
void main() {
  final objects = {
    for (var index = 0; index < 5; index++)
      if (utf8.encode('object $index') case final bytes)
        '${sha256.convert(bytes)}': bytes,
  };
  final sizes = objects.map((id, bytes) => MapEntry(id, bytes.length));

  Future<WebDavCloudSyncBackend> connect(RecordingAdapter adapter) async {
    final backend = WebDavCloudSyncBackend(
      baseUri: Uri.parse('https://dav.example/sync/'),
      username: 'alice',
      password: 'secret',
      namespace: 'cloud',
      dio: Dio()..httpClientAdapter = adapter,
    );
    await backend.validateConnectionReadOnly();
    adapter.requests.clear();
    return backend;
  }

  Future<Map<String, String>> upload(RecordingAdapter adapter) async {
    final backend = await connect(adapter);
    for (final MapEntry(key: id, value: bytes) in objects.entries) {
      await backend.putObject(id, bytes, sha256: id);
    }
    return backend.verifiedObjectProofs(objects.keys);
  }

  Iterable<RequestOptions> sent(RecordingAdapter adapter, String method) =>
      adapter.requests.where((request) => request.method == method);

  for (final (description, entityTag)
      in <(String, String Function(String revision))>[
        ('with quotes', (revision) => '"$revision"'),
        ('without quotes', (revision) => revision),
      ]) {
    test('files with ETags $description are only checked once', () async {
      final api = FakeWebDavApi(entityTag: entityTag);
      final adapter = RecordingAdapter(api.handle);
      final proofs = await upload(adapter);
      expect(proofs.keys, objects.keys);

      final backend = await connect(adapter);
      final existing = await backend.findExistingObjects(
        sizes,
        trustedRevisions: proofs,
      );

      expect(existing.existingObjectIds, objects.keys.toSet());
      expect(existing.verifiedRevisions, proofs);
      expect(sent(adapter, 'GET'), isEmpty);
    });
  }

  test('files that were already there are only checked once', () async {
    final api = FakeWebDavApi.nutstore();
    for (final MapEntry(key: id, value: bytes) in objects.entries) {
      api.putFile('/sync/cloud/objects/$id', bytes);
    }
    final adapter = RecordingAdapter(api.handle);
    final proofs = await upload(adapter);
    expect(sent(adapter, 'GET'), hasLength(objects.length));
    expect(sent(adapter, 'PUT'), isEmpty);

    final existing = await (await connect(
      adapter,
    )).findExistingObjects(sizes, trustedRevisions: proofs);

    expect(existing.existingObjectIds, objects.keys.toSet());
  });

  test('downloaded files count as checked', () async {
    final adapter = RecordingAdapter(FakeWebDavApi.nutstore().handle);
    await upload(adapter);
    final backend = await connect(adapter);

    await backend.readObject(objects.keys.first);

    expect(backend.verifiedObjectProofs(objects.keys).keys, [
      objects.keys.first,
    ]);
  });

  for (final (description, entityTag)
      in <(String, String? Function(String revision))>[
        ('weak ETags', (revision) => 'W/"$revision"'),
        ('no ETags', (_) => null),
      ]) {
    test('files with $description are read again every time', () async {
      final adapter = RecordingAdapter(
        FakeWebDavApi(entityTag: entityTag).handle,
      );
      expect(await upload(adapter), isEmpty);

      final backend = await connect(adapter);
      expect(await backend.findExistingObjects(sizes), isEmpty);
      expect(sent(adapter, 'PROPFIND'), isEmpty);
      await backend.putObject(
        objects.keys.first,
        objects.values.first,
        sha256: objects.keys.first,
      );

      expect(sent(adapter, 'GET'), hasLength(1));
      expect(sent(adapter, 'PUT'), isEmpty);
    });
  }

  test('files that changed or vanished since are not relied on', () async {
    final api = FakeWebDavApi.nutstore();
    final adapter = RecordingAdapter(api.handle);
    final proofs = await upload(adapter);
    final [rewritten, missing, ...unchanged] = objects.keys.toList();
    api
      ..putFile('/sync/cloud/objects/$rewritten', objects[rewritten]!)
      ..removeFile('/sync/cloud/objects/$missing');

    final existing = await (await connect(
      adapter,
    )).findExistingObjects(sizes, trustedRevisions: proofs);

    expect(existing.existingObjectIds, unchanged.toSet());
  });

  test('a listing that cannot be read costs no upload', () async {
    final api = FakeWebDavApi.nutstore();
    final adapter = RecordingAdapter(
      (request) => request.headers['Depth'] == '1'
          ? const TestHttpResponse(403)
          : api.handle(request),
    );
    final proofs = await upload(adapter);
    final backend = await connect(adapter);

    final existing = await backend.findExistingObjects(
      sizes,
      trustedRevisions: proofs,
    );
    expect(existing, isEmpty);
    for (final MapEntry(key: id, value: bytes) in objects.entries) {
      await backend.putObject(id, bytes, sha256: id);
    }

    expect(sent(adapter, 'PUT'), isEmpty);
  });

  for (final (reason, answer) in const [
    (
      'a rate limit',
      TestHttpResponse(429, '', {
        'retry-after': ['0'],
      }),
    ),
    (
      'an unavailable service',
      TestHttpResponse(503, '', {
        'retry-after': ['0'],
      }),
    ),
    ('expired credentials', TestHttpResponse(401)),
    ('a lost connection', null),
  ]) {
    test('$reason ends the push instead of repeating every check', () async {
      final api = FakeWebDavApi.nutstore();
      var fails = false;
      final adapter = RecordingAdapter((request) {
        if (!fails) return api.handle(request);
        return answer ??
            (throw DioException.connectionError(
              requestOptions: request,
              reason: 'offline',
            ));
      });
      final proofs = await upload(adapter);
      final backend = await connect(adapter);
      fails = true;

      await expectLater(
        backend.findExistingObjects(sizes, trustedRevisions: proofs),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.statusCode,
            'statusCode',
            answer?.status,
          ),
        ),
      );
      expect(sent(adapter, 'GET'), isEmpty);
    });
  }

  for (final (description, path) in const [
    ('conflict copy', '/sync/cloud/objects/copy%20(1).bin'),
    ('subfolder', '/sync/cloud/objects/notes/todo.txt'),
  ]) {
    test('a $description between the objects repeats no check', () async {
      final api = FakeWebDavApi.nutstore();
      final adapter = RecordingAdapter(api.handle);
      final proofs = await upload(adapter);
      api.putFile(path, [1]);

      final existing = await (await connect(
        adapter,
      )).findExistingObjects(sizes, trustedRevisions: proofs);

      expect(existing.existingObjectIds, objects.keys.toSet());
    });
  }

  test('another account or folder does not share the checks', () async {
    final adapter = RecordingAdapter(FakeWebDavApi.nutstore().handle);
    final proofs = await upload(adapter);

    final existing = await (await connect(adapter)).findExistingObjects(
      sizes,
      trustedRevisions: proofs.map(
        (id, proof) => MapEntry(id, proof.replaceFirst('/cloud/', '/other/')),
      ),
    );

    expect(existing, isEmpty);
    expect(sent(adapter, 'PROPFIND'), isEmpty);
  });

  test('only an object may replace different content', () async {
    final api = FakeWebDavApi.nutstore()
      ..putFile('/sync/cloud/snapshots/taken.json', [1]);
    final manifest = Uint8List.fromList([2]);

    await expectLater(
      (await connect(RecordingAdapter(api.handle))).putSnapshotManifest(
        'taken',
        manifest,
        sha256: '${sha256.convert(manifest)}',
      ),
      throwsA(
        isA<CloudBackendException>().having(
          (error) => error.kind,
          'kind',
          CloudBackendErrorKind.conflict,
        ),
      ),
    );
  });
}
