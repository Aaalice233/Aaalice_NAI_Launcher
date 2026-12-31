import 'data_source.dart';
import 'models.dart';
import 'operation.dart';
import 'snapshot_manifest_encoder.dart';
import 'snapshot_object_packer.dart';

/// A pending upload whose saved manifest no backend accepts. Published releases
/// can leave one behind; nothing of it has been published or applied.
class UnpublishableDraftException extends CloudFormatException {
  const UnpublishableDraftException() : super('pending manifest is too large');
}

/// Prepares and validates immutable upload artifacts before any remote writes.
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

  static const _manifestArtifact = 'manifest.json';
  static String _pageArtifact(String objectId) => 'page-$objectId.json';

  static Future<SnapshotUploadPlan> prepare({
    required CloudSyncDataSource dataSource,
    required CloudSyncSnapshotData snapshot,
    required String operationId,
    required String snapshotId,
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
    final persisted = await dataSource.readUploadArtifact(
      operationId,
      _manifestArtifact,
    );
    if (persisted != null) {
      return _resume(
        persisted,
        dataSource: dataSource,
        operationId: operationId,
        snapshotId: snapshotId,
        refs: refs,
        payloads: payloads,
        token: token,
      );
    }
    final packs = await SnapshotObjectPacker.pack(refs, payloads, token);
    final manifest = SnapshotManifest(
      snapshotId: snapshotId,
      createdAt: now().toUtc(),
      records: refs,
      packs: packs,
    );
    return _persist(dataSource, operationId, manifest, payloads);
  }

  static Future<SnapshotUploadPlan> _resume(
    List<int> persisted, {
    required CloudSyncDataSource dataSource,
    required String operationId,
    required String snapshotId,
    required List<SnapshotRecordRef> refs,
    required Map<String, CloudSyncPayload> payloads,
    required OperationToken token,
  }) async {
    if (persisted.length > maxCloudManifestReadBytes) {
      throw const UnpublishableDraftException();
    }
    final document = SnapshotManifestDocument.decode(persisted);
    final pages = <String, List<int>>{};
    final manifest = await document.resolve((listed) async {
      for (final page in listed) {
        pages[page.objectId] = await _readPage(dataSource, operationId, page);
      }
      return pages.values.toList(growable: false);
    });
    if (manifest.snapshotId != snapshotId ||
        !_sameRefs(manifest.records, refs)) {
      throw const CloudFormatException(
        'pending manifest does not match staged snapshot',
      );
    }
    await SnapshotObjectPacker.restore(manifest.packs, payloads, token);
    return SnapshotUploadPlan(
      manifest: manifest,
      version: document.version,
      manifestBytes: persisted,
      payloads: {...payloads, ..._pagePayloads(pages)},
    );
  }

  static Future<SnapshotUploadPlan> _persist(
    CloudSyncDataSource dataSource,
    String operationId,
    SnapshotManifest manifest,
    Map<String, CloudSyncPayload> payloads,
  ) async {
    final encoded = SnapshotManifestEncoder.encode(manifest);
    // The manifest comes last, so a stored one always has all of its pages.
    for (final page in encoded.pages.entries) {
      await dataSource.writeUploadArtifact(
        operationId,
        _pageArtifact(page.key),
        page.value,
      );
    }
    await dataSource.writeUploadArtifact(
      operationId,
      _manifestArtifact,
      encoded.bytes,
    );
    return SnapshotUploadPlan(
      manifest: manifest,
      version: encoded.version,
      manifestBytes: encoded.bytes,
      payloads: {...payloads, ..._pagePayloads(encoded.pages)},
    );
  }

  static Future<List<int>> _readPage(
    CloudSyncDataSource dataSource,
    String operationId,
    SnapshotManifestPageRef page,
  ) async {
    final bytes = await dataSource.readUploadArtifact(
      operationId,
      _pageArtifact(page.objectId),
    );
    if (bytes == null) {
      throw const CloudFormatException('pending manifest page is missing');
    }
    return bytes;
  }

  static Map<String, CloudSyncPayload> _pagePayloads(
    Map<String, List<int>> pages,
  ) => {
    for (final page in pages.entries)
      page.key: CloudSyncPayload(
        length: page.value.length,
        sha256: page.key,
        openRead: () => Stream.value(page.value),
      ),
  };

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

  static bool _sameRefs(
    List<SnapshotRecordRef> left,
    List<SnapshotRecordRef> right,
  ) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      final a = left[index];
      final b = right[index];
      if (a.recordId != b.recordId ||
          a.kind != b.kind ||
          a.binary != b.binary ||
          a.deleted != b.deleted ||
          a.objectId != b.objectId ||
          a.size != b.size ||
          a.tombstoneIdentity != b.tombstoneIdentity) {
        return false;
      }
    }
    return true;
  }
}
