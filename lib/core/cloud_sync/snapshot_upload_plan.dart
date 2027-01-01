import 'data_source.dart';
import 'models.dart';
import 'operation.dart';
import 'snapshot_layout.dart';
import 'snapshot_manifest_encoder.dart';
import 'snapshot_object_packer.dart';

/// Prepares immutable upload artifacts before any remote writes.
class SnapshotUploadPlan {
  const SnapshotUploadPlan({
    required this.manifest,
    required this.version,
    required this.manifestBytes,
    required this.payloads,
  });

  final SnapshotManifest manifest;

  /// Schema of [manifestBytes], repeated by the HEAD that publishes them.
  final int version;
  final List<int> manifestBytes;

  /// Objects to upload before the manifest, including its pages.
  final Map<String, CloudSyncPayload> payloads;

  static Future<SnapshotUploadPlan> prepare({
    required CloudSyncDataSource dataSource,
    required CloudSyncSnapshotData snapshot,
    required String snapshotId,
    required SnapshotLayout previousLayout,
    required DateTime Function() now,
    required OperationToken token,
  }) async {
    final records = snapshot.records.values.toList()
      ..sort((left, right) => left.id.compareTo(right.id));
    final refs = [for (final record in records) _reference(record)];
    final payloads = <String, CloudSyncPayload>{};
    for (final record in records) {
      final payload = record.payload;
      if (payload != null) payloads.putIfAbsent(payload.sha256, () => payload);
    }
    final appendOnly = switch (dataSource) {
      final CloudSyncAppendOnlyRecords source =>
        await source.appendOnlyRecordIds(snapshot),
      _ => const <String>{},
    };
    final manifest = SnapshotManifest(
      snapshotId: snapshotId,
      createdAt: now().toUtc(),
      records: refs,
      packs: await SnapshotObjectPacker.pack(
        refs,
        payloads,
        token,
        previous: previousLayout,
        appendOnly: appendOnly,
      ),
    );
    final encoded = SnapshotManifestEncoder.encode(
      manifest,
      previousPageStarts: previousLayout.pageStarts,
      appendOnly: appendOnly,
    );
    // Stored before the upload, so that starting over after an interruption
    // arrives at the same packs and finds them in the cloud.
    if (dataSource case final CloudSyncLayoutStore store) {
      await store.writeLayout(
        SnapshotLayout.of(
          manifest,
          pageStarts: encoded.pageStarts,
        ).withSinglesOf(previousLayout),
      );
    }
    return SnapshotUploadPlan(
      manifest: manifest,
      version: encoded.version,
      manifestBytes: encoded.bytes,
      payloads: {
        ...payloads,
        for (final page in encoded.pages.entries)
          page.key: CloudSyncPayload(
            length: page.value.length,
            sha256: page.key,
            openRead: () => Stream.value(page.value),
          ),
      },
    );
  }

  static SnapshotRecordRef _reference(CloudSyncRecord record) =>
      SnapshotRecordRef(
        recordId: record.id,
        kind: record.kind,
        binary: record.binary,
        deleted: record.deleted,
        objectId: record.payload?.sha256,
        size: record.payload?.length,
        tombstoneIdentity: record.tombstoneIdentity,
      );
}
