import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/github_cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';

import '../record_review.dart';
import '../sync_test_device.dart';
import 'github_fake_api.dart';

void main() {
  late Directory root;
  late _InterruptibleApi api;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-github-');
    api = _InterruptibleApi(FakeGitHubApi());
  });
  tearDown(() => root.delete(recursive: true));

  GitHubCloudSyncBackend connect() => GitHubCloudSyncBackend(
    owner: 'alice',
    repository: 'private',
    branch: 'sync',
    token: 'github_pat_secret',
    apiBaseUri: Uri.parse('https://api.github.test/'),
    dio: Dio()..httpClientAdapter = api,
  );

  SyncTestDevice device(String name, Map<String, String> items) =>
      SyncTestDevice(connect(), Directory('${root.path}/$name'), items);

  Future<Map<String, String>> cloudItems() async {
    final reader = device('reader', const {});
    await reader.coordinator.pullEverything();
    return reader.items;
  }

  /// Cancels once every object and the manifest are staged.
  Future<void> cancelBeforeCommit(SyncTestDevice device) async {
    final token = OperationToken();
    await expectLater(
      device.coordinator.uploadLocal(
        token: token,
        onProgress: (progress) {
          if (progress.phase == SyncPhase.committing) token.cancel();
        },
      ),
      throwsA(isA<OperationCancelledException>()),
    );
  }

  for (final restarted in [false, true]) {
    final session = restarted ? 'after a restart' : 'in the same session';
    test('a push that broke off while publishing succeeds $session', () async {
      final here = device('here', {'a': '1', 'b': '2'});
      api.offline = (request) =>
          request.method == 'POST' && request.uri.path.endsWith('/git/trees');
      await expectLater(
        here.coordinator.uploadLocal(),
        throwsA(_networkFailure),
      );
      api.offline = null;
      if (restarted) here.restart(backend: connect());

      final published = await here.coordinator.uploadLocal();

      expect(await connect().listSnapshotIds(), [published.snapshotId]);
      expect(await cloudItems(), here.items);
    });
  }

  test('a push whose publishing answer got lost is recognised', () async {
    final here = device('here', {'a': '1'});
    api.losesAnswer = (request) =>
        request.method == 'PATCH' && request.uri.path.contains('/git/refs/');
    await expectLater(here.coordinator.uploadLocal(), throwsA(_networkFailure));
    api.losesAnswer = null;
    final published = await connect().listSnapshotIds();
    expect(published, hasLength(1));

    await here.coordinator.recoverPending();

    expect(
      (await here.source.readBase())!.records,
      (await here.source.captureLocal()).records,
    );
    expect(await here.journal.read(), isNull);
    expect(await connect().listSnapshotIds(), published);
  });

  group('a first push that broke off before it created the branch', () {
    late SyncTestDevice here;

    setUp(() async {
      api = _InterruptibleApi(
        FakeGitHubApi(emptyRepository: true, defaultBranch: 'main'),
      );
      here = device('here', {'a': '1'});
      api.offline = (request) =>
          request.method == 'POST' && request.uri.path.endsWith('/git/refs');
      await expectLater(
        here.coordinator.uploadLocal(),
        throwsA(isA<CloudBackendException>()),
      );
      api.offline = null;
    });

    test('is made up for by the next one', () async {
      expect(await connect().readHead(), isNull);
      here.restart(backend: connect());

      await here.coordinator.uploadLocal();

      expect(await cloudItems(), here.items);
    });

    test('never hides what others have added to the repository', () async {
      api.github.advanceBranchAfterNextTreeBaseRead = true;
      expect(await connect().readHead(), isNull);

      await expectLater(
        connect().readHead(),
        throwsA(
          isA<CloudBackendException>().having(
            (error) => error.kind,
            'kind',
            CloudBackendErrorKind.notFound,
          ),
        ),
      );
    });
  });

  test('a cancelled push never reaches the branch', () async {
    final here = device('here', {'a': 'cancelled'});
    await cancelBeforeCommit(here);

    here.items['a'] = 'pushed';
    final published = await here.coordinator.uploadLocal();

    expect(await connect().listSnapshotIds(), [published.snapshotId]);
    expect(
      api.github.files.keys.where((path) => path.contains('/objects/')),
      hasLength(1),
    );
    expect(await cloudItems(), here.items);
  });

  test('a push after a cancelled one sees the branch as it is now', () async {
    final here = device('here', {'a': 'here'});
    await cancelBeforeCommit(here);
    await device('there', {'a': 'there'}).coordinator.uploadLocal();

    await here.coordinator.uploadLocal();

    expect(await cloudItems(), here.items);
  });
}

class _InterruptibleApi implements HttpClientAdapter {
  _InterruptibleApi(this.github);

  final FakeGitHubApi github;
  bool Function(RequestOptions request)? offline;

  /// Selects requests that take effect although their answer never arrives.
  bool Function(RequestOptions request)? losesAnswer;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final disconnected = DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
    if (offline?.call(options) ?? false) throw disconnected;
    final answer = await github.fetch(options, requestStream, cancelFuture);
    if (losesAnswer?.call(options) ?? false) throw disconnected;
    return answer;
  }

  @override
  void close({bool force = false}) {}
}

final Matcher _networkFailure = isA<CloudBackendException>().having(
  (error) => error.kind,
  'kind',
  CloudBackendErrorKind.network,
);
