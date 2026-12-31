import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_layout.dart';

import '../memory_sync_device.dart';
import '../packed_snapshot_contract.dart';
import 'backend_test_support.dart';
import 'fake_cloud_providers.dart';

/// Files of older backups that the current one no longer uses.
const _leftoverFiles = 50000;

/// Images stored one by one. The benchmark raises this to a backup that by
/// itself consists of as many files.
const _images = int.fromEnvironment(
  'CLOUD_SYNC_BENCHMARK_IMAGES',
  defaultValue: 600,
);

/// Only images of more than half a pack in total stay stored one by one.
const _imageBytes = 1024;

/// More than one changed setting ever uploads: its pack, the manifest pages that
/// mention it, the manifest and HEAD.
const _uploadsPerChange = 8;

/// Some services are read before and after each upload, and HEAD is read a few
/// times.
const _downloadsPerChange = 3 * _uploadsPerChange;

/// One page lists far more images than this.
const _imagesPerManifestPage = 2000;

/// Pushes and pulls a backup whose folder mostly holds files of older ones.
void runLargeFolderSyncContract(FakeCloudProvider provider) {
  group('large folder', () {
    late Directory root;
    late Map<String, Uint8List> leftovers;

    setUpAll(() {
      leftovers = {
        for (var index = 0; index < _leftoverFiles; index++)
          if (utf8.encode('leftover $index') case final bytes)
            '${sha256.convert(bytes)}': bytes,
      };
    });
    setUp(() async {
      root = await Directory.systemTemp.createTemp('cloud-sync-large-');
    });
    tearDown(() => root.delete(recursive: true));

    test('${provider.name} syncs beside $_leftoverFiles other files', () async {
      final connection = InterruptedConnection(
        provider.open(leftovers),
        isUpload: provider.isUpload,
        isDownload: provider.isDownload,
      );
      Future<CloudSyncBackend> connect() async {
        final backend = await provider.connect(
          Dio()..httpClientAdapter = connection,
        );
        connection
          ..uploads = 0
          ..downloads = 0;
        return backend;
      }

      final desktop = MemorySyncDevice(root, 'desktop', connect);
      final phone = MemorySyncDevice(root, 'phone', connect);

      desktop.put([configRecord('setting', 0)]);
      await desktop.push();

      desktop.put([
        for (var index = 0; index < _images; index++) _image(index),
      ]);
      // As if an earlier release had uploaded them, which never packed images.
      desktop.storage.layout = SnapshotLayout(
        singles: {
          for (final record in desktop.records.values) record.payload!.sha256,
        },
      );
      const interruptedAfter = _images * 3 ~/ 5;
      connection.uploadsLeft = interruptedAfter;
      await expectLater(desktop.push(), throwsA(isA<CloudBackendException>()));
      connection.uploadsLeft = null;
      await desktop.push();
      const remaining =
          _images - interruptedAfter + _images ~/ _imagesPerManifestPage;
      expect(connection.uploads, lessThan(remaining + _uploadsPerChange));
      // Images that the interrupted push stored are not read again.
      expect(
        connection.downloads,
        lessThan(
          (provider.readsBack ? 2 * remaining : 0) + _downloadsPerChange,
        ),
      );

      desktop.put([configRecord('setting', 1)]);
      await desktop.push();
      expect(connection.uploads, lessThan(_uploadsPerChange));
      expect(connection.downloads, lessThan(_downloadsPerChange));

      await phone.pull();
      expect(phone.records, desktop.records);
    });
  });
}

CloudSyncRecord _image(int index) => CloudSyncRecord(
  id: 'image-$index',
  kind: 'resource',
  binary: true,
  deleted: false,
  bytes: Uint8List(_imageBytes)..buffer.asByteData().setUint32(0, index + 1),
);
