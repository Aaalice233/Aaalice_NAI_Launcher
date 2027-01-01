import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:nai_launcher/core/cloud_sync/backend/backend_http.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/github_cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/google_drive_cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/onedrive_cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/webdav_cloud_sync_backend.dart';

import 'backend_test_support.dart';
import 'github_fake_api.dart';
import 'google_drive_fake_api.dart';
import 'onedrive_fake_api.dart';
import 'webdav_fake_api.dart';

/// One storage service in memory. [open] starts it with some stored objects and
/// [connect] opens a session of the production code, as after an app restart.
/// [refusal] answers a client that has sent too many requests. [readsBack]
/// tells that the app reads every file before and after it writes it, and
/// [keepsHalves] that the service stores a file while it arrives.
typedef FakeCloudProvider = ({
  String name,
  HttpClientAdapter Function(Map<String, Uint8List> objects) open,
  bool Function(RequestOptions request) isUpload,
  bool Function(RequestOptions request) isDownload,
  bool Function(RequestOptions request) isHeadWrite,
  TestHttpResponse refusal,
  bool readsBack,
  bool keepsHalves,
  Future<CloudSyncBackend> Function(Dio dio, {BackendHttpSleeper? sleeper})
  connect,
});

/// Whether [request] carries HEAD, which names the manifest by its hash.
bool _uploadsHead(RequestOptions request) => switch (request.data) {
  final List<int> bytes when bytes.length < 4096 =>
    latin1.decode(bytes).contains('"manifestSha256"'),
  _ => false,
};

final fakeCloudProviders = [
  fakeGitHub,
  fakeGoogleDrive,
  fakeOneDrive,
  fakeWebDav,
  fakeNutstore,
];

final FakeCloudProvider fakeGitHub = (
  name: 'GitHub',
  open: (objects) => FakeGitHubApi(
    initialFiles: {
      for (final object in objects.entries)
        'cloud/objects/${object.key}': object.value,
    },
  ),
  isUpload: (request) =>
      request.method == 'POST' && request.uri.path.endsWith('/git/blobs'),
  isDownload: (request) =>
      request.method == 'GET' &&
      (request.uri.path.contains('/git/blobs/') ||
          request.uri.path.contains('/contents/')),
  isHeadWrite: (request) => request.method == 'PATCH',
  refusal: const TestHttpResponse(
    403,
    '{"message": "API rate limit exceeded"}',
    {
      'x-ratelimit-remaining': ['0'],
      'retry-after': ['0'],
    },
  ),
  readsBack: false,
  keepsHalves: false,
  connect: (dio, {sleeper}) => _tested(
    GitHubCloudSyncBackend(
      owner: 'alice',
      repository: 'private',
      branch: 'sync',
      token: 'token',
      namespace: 'cloud',
      apiBaseUri: Uri.parse('https://api.github.test/'),
      dio: dio,
      sleeper: sleeper,
    ),
  ),
);

final FakeCloudProvider fakeGoogleDrive = (
  name: 'Google Drive',
  open: (objects) {
    final api = FakeDriveApi();
    for (final object in objects.entries) {
      api.addFile(
        name: 'aaalice-cloud-sync-object-${object.key}',
        type: 'object',
        bytes: object.value,
      );
    }
    return api;
  },
  isUpload: (request) => request.uri.path.startsWith('/upload/'),
  isDownload: (request) => request.uri.queryParameters['alt'] == 'media',
  isHeadWrite: (request) =>
      request.uri.path.startsWith('/upload/') && _uploadsHead(request),
  refusal: const TestHttpResponse(
    403,
    '{"error": {"errors": [{"reason": "rateLimitExceeded"}]}}',
    {
      'retry-after': ['0'],
    },
  ),
  readsBack: false,
  keepsHalves: false,
  connect: (dio, {sleeper}) => _tested(
    GoogleDriveCloudSyncBackend(
      accessTokenProvider: () async => 'access-token-secret',
      namespace: 'cloud',
      apiBaseUri: Uri.parse('https://google.test/'),
      dio: dio,
      sleeper: sleeper,
    ),
  ),
);

final FakeCloudProvider fakeOneDrive = (
  name: 'OneDrive',
  open: (objects) {
    final api = FakeOneDriveApi(pageSize: 200);
    for (final object in objects.entries) {
      api.putFile('cloud/objects/${object.key}', object.value);
    }
    return api;
  },
  isUpload: (request) => request.method == 'PUT',
  isDownload: (request) => request.uri.path.endsWith('/content'),
  isHeadWrite: (request) =>
      request.uri.path.endsWith('HEAD.json:/createUploadSession') ||
      (request.method == 'PUT' && _uploadsHead(request)),
  refusal: const TestHttpResponse(
    429,
    '{"error": {"code": "activityLimitReached"}}',
    {
      'retry-after': ['0'],
    },
  ),
  readsBack: false,
  keepsHalves: false,
  connect: (dio, {sleeper}) => _tested(
    OneDriveCloudSyncBackend(
      accessTokenProvider: () async => 'token',
      namespace: 'cloud',
      graphBaseUri: Uri.parse('https://graph.microsoft.test/v1.0/'),
      dio: dio,
      sleeper: sleeper,
    ),
  ),
);

final fakeWebDav = _webDav(
  'WebDAV',
  FakeWebDavApi.new,
  refusalStatus: 429,
  readsBack: false,
  connect: _tested,
);

final fakeNutstore = _webDav(
  'Nutstore',
  FakeWebDavApi.nutstore,
  refusalStatus: 503,
  readsBack: true,
  // The app only tests a WebDAV server when the user asks for it.
  connect: (backend) async {
    await backend.validateConnectionReadOnly();
    return backend;
  },
);

Future<T> _tested<T extends CloudSyncBackend>(T backend) async {
  await backend.testCapability();
  return backend;
}

FakeCloudProvider _webDav(
  String name,
  FakeWebDavApi Function() start, {
  required int refusalStatus,
  required bool readsBack,
  required Future<CloudSyncBackend> Function(WebDavCloudSyncBackend backend)
  connect,
}) => (
  name: name,
  open: (objects) {
    final api = start();
    for (final object in objects.entries) {
      api.putFile('/sync/cloud/objects/${object.key}', object.value);
    }
    return RecordingAdapter(api.handle);
  },
  isUpload: (request) =>
      request.method == 'PUT' && request.uri.path.contains('/objects/'),
  isDownload: (request) => request.method == 'GET',
  isHeadWrite: (request) =>
      request.method == 'PUT' && request.uri.path.endsWith('/HEAD.json'),
  refusal: TestHttpResponse(refusalStatus, '', const {
    'retry-after': ['0'],
  }),
  readsBack: readsBack,
  keepsHalves: true,
  connect: (dio, {sleeper}) => connect(
    WebDavCloudSyncBackend(
      baseUri: Uri.parse('https://dav.example/sync/'),
      username: 'alice',
      password: 'secret',
      namespace: 'cloud',
      dio: dio,
      sleeper: sleeper,
    ),
  ),
);
