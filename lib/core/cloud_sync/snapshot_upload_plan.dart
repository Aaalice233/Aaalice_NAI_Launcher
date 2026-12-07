import 'dart:convert';
import 'dart:typed_data';

import 'data_source.dart';
import 'models.dart';
import 'operation.dart';
import 'snapshot_object_packer.dart';

/// Prepares and validates immutable upload artifacts before any remote writes.
class SnapshotUploadPlan {
  SnapshotUploadPlan(
    this.manifest,
    this.manifestBytes,
    this.payloads, {
    int? manifestVersion,
    Map<String, Uint8List> manifestPages = const {},
  }) : manifestVersion = manifestVersion ?? manifest.version,
       manifestPages = Map.unmodifiable(manifestPages);

  /// Logical manifest containing all records and packs.
  final SnapshotManifest manifest;

  /// Encoded root manifest bytes uploaded to `snapshots/<snapshotId>.json`.
  final List<int> manifestBytes;

  /// Schema version of the encoded root manifest and HEAD (`2`, `3`, or `4`).
  final int manifestVersion;

  /// Content-addressed manifest pages for schema 4 paged manifests.
  final Map<String, Uint8List> manifestPages;

  /// Content-addressed payloads uploaded under `objects/<sha256>`, including
  /// any schema 4 manifest pages.
  final Map<String, CloudSyncPayload> payloads;

  static String pageArtifactName(String objectId) => 'page-$objectId.json';

  static Future<SnapshotUploadPlan> prepare({
    required CloudSyncDataSource dataSource,
    required CloudSyncSnapshotData snapshot,
    required String operationId,
    required String snapshotId,
    required DateTime Function() now,
    required OperationToken token,
    String? expectedManifestSha256,
    int maxManifestBytes = maxCloudManifestBytes,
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
      'manifest.json',
    );
    if (persisted != null) {
      if (persisted.length <= maxManifestBytes) {
        final root = SnapshotManifest.decode(persisted);
        if (!root.isPaged) {
          if (root.snapshotId != snapshotId || !_sameRefs(root.records, refs)) {
            throw const CloudFormatException(
              'pending manifest does not match staged snapshot',
            );
          }
          await SnapshotObjectPacker.restore(root.packs, payloads, token);
          return SnapshotUploadPlan(root, persisted, payloads);
        }
        final manifestPages = <String, Uint8List>{};
        final assembled = await PagedSnapshotManifestCodec.assembleFromPages(
          root: root,
          token: token,
          maxPageBytes: maxManifestBytes,
          loadPage: (ref) async {
            final pageBytes = await dataSource.readUploadArtifact(
              operationId,
              pageArtifactName(ref.objectId),
            );
            if (pageBytes == null) {
              throw CloudFormatException(
                'pending manifest page ${ref.objectId} is missing',
              );
            }
            final typed = Uint8List.fromList(pageBytes);
            manifestPages[ref.objectId] = typed;
            return typed;
          },
        );
        if (assembled.snapshotId != snapshotId ||
            !_sameRefs(assembled.records, refs)) {
          throw const CloudFormatException(
            'pending manifest does not match staged snapshot',
          );
        }
        await SnapshotObjectPacker.restore(assembled.packs, payloads, token);
        _attachPagePayloads(payloads, manifestPages);
        return SnapshotUploadPlan(
          assembled,
          persisted,
          payloads,
          manifestVersion: root.version,
          manifestPages: manifestPages,
        );
      }

      // Already-written oversized legacy artifact on disk. If the journal
      // already pinned this unreadable manifest SHA for upload/commit, fail
      // closed so HEAD is never published pointing at an unreadable manifest.
      if (expectedManifestSha256 != null) {
        throw const CloudFormatException('manifest is too large');
      }
      final legacy = SnapshotManifest.decodeLegacyOversized(persisted);
      if (legacy.snapshotId != snapshotId || !_sameRefs(legacy.records, refs)) {
        throw const CloudFormatException(
          'pending manifest does not match staged snapshot',
        );
      }
      await SnapshotObjectPacker.restore(legacy.packs, payloads, token);
      final paged = PagedSnapshotManifestCodec.encodePaged(
        snapshotId: legacy.snapshotId,
        createdAt: legacy.createdAt,
        records: legacy.records,
        packs: legacy.packs,
        maxPageBytes: maxManifestBytes,
      );
      await dataSource.deleteUploadArtifact(operationId, 'manifest.json');
      await _persistPagedArtifacts(dataSource, operationId, paged);
      _attachPagePayloads(payloads, paged.pages);
      return SnapshotUploadPlan(
        legacy,
        paged.rootBytes,
        payloads,
        manifestVersion: paged.root.version,
        manifestPages: paged.pages,
      );
    }

    final packs = await SnapshotObjectPacker.pack(refs, payloads, token);
    final createdAt = now().toUtc();
    final manifest = SnapshotManifest(
      snapshotId: snapshotId,
      createdAt: createdAt,
      records: refs,
      packs: packs,
    );
    final inlineBytes = utf8.encode(jsonEncode(manifest.toJson()));
    if (inlineBytes.length <= maxManifestBytes) {
      await dataSource.writeUploadArtifact(
        operationId,
        'manifest.json',
        inlineBytes,
      );
      return SnapshotUploadPlan(manifest, inlineBytes, payloads);
    }

    final paged = PagedSnapshotManifestCodec.encodePaged(
      snapshotId: snapshotId,
      createdAt: createdAt,
      records: refs,
      packs: packs,
      maxPageBytes: maxManifestBytes,
    );
    await _persistPagedArtifacts(dataSource, operationId, paged);
    _attachPagePayloads(payloads, paged.pages);
    return SnapshotUploadPlan(
      manifest,
      paged.rootBytes,
      payloads,
      manifestVersion: paged.root.version,
      manifestPages: paged.pages,
    );
  }

  static Future<void> _persistPagedArtifacts(
    CloudSyncDataSource dataSource,
    String operationId,
    EncodedPagedManifest paged,
  ) async {
    for (final entry in paged.pages.entries) {
      await dataSource.writeUploadArtifact(
        operationId,
        pageArtifactName(entry.key),
        entry.value,
      );
    }
    await dataSource.writeUploadArtifact(
      operationId,
      'manifest.json',
      paged.rootBytes,
    );
  }

  static void _attachPagePayloads(
    Map<String, CloudSyncPayload> payloads,
    Map<String, Uint8List> manifestPages,
  ) {
    for (final entry in manifestPages.entries) {
      final bytes = entry.value;
      payloads.putIfAbsent(
        entry.key,
        () => CloudSyncPayload(
          length: bytes.length,
          sha256: entry.key,
          openRead: () => Stream.value(bytes),
        ),
      );
    }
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
