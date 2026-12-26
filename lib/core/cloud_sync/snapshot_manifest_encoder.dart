import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import 'models.dart';

/// Published form of a manifest: its document and the pages it refers to.
class EncodedSnapshotManifest {
  const EncodedSnapshotManifest({
    required this.version,
    required this.bytes,
    this.pages = const {},
  });

  final int version;
  final List<int> bytes;

  /// Page bytes by object id.
  final Map<String, Uint8List> pages;
}

class SnapshotManifestEncoder {
  const SnapshotManifestEncoder._();

  /// Room for the JSON around the entries of one page.
  static const _pageEnvelopeBytes = 64;

  /// Pages a manifest only when it does not fit in one document, so smaller
  /// backups stay readable for clients without paging support.
  static EncodedSnapshotManifest encode(SnapshotManifest manifest) {
    final inline = manifest.encode();
    if (inline.length <= maxCloudManifestBytes) {
      return EncodedSnapshotManifest(version: manifest.version, bytes: inline);
    }
    final pages = <String, Uint8List>{
      for (final bytes in _paginate(manifest).map((page) => page.encode()))
        crypto.sha256.convert(bytes).toString(): bytes,
    };
    final index = PagedSnapshotManifest(
      snapshotId: manifest.snapshotId,
      createdAt: manifest.createdAt,
      liveRecordCount: manifest.liveRecordCount,
      pages: [
        for (final page in pages.entries)
          SnapshotManifestPageRef(objectId: page.key, size: page.value.length),
      ],
    );
    final bytes = index.encode();
    if (bytes.length > maxCloudManifestBytes) {
      throw const CloudFormatException('manifest is too large');
    }
    return EncodedSnapshotManifest(
      version: index.version,
      bytes: bytes,
      pages: pages,
    );
  }

  static Iterable<SnapshotManifestPage> _paginate(
    SnapshotManifest manifest,
  ) sync* {
    final records = _split(manifest.records, (record) => record.toJson());
    yield* records.map(SnapshotManifestPage.records);
    final packs = _split(
      manifest.packs.entries,
      (pack) => [pack.key, pack.value],
    );
    yield* packs.map(
      (group) => SnapshotManifestPage.packs(Map.fromEntries(group)),
    );
  }

  /// Groups [items] so that the JSON of every group fits in one page.
  static Iterable<List<T>> _split<T>(
    Iterable<T> items,
    Object Function(T item) toJson,
  ) sync* {
    var group = <T>[];
    var length = _pageEnvelopeBytes;
    for (final item in items) {
      final itemLength = utf8.encode(jsonEncode(toJson(item))).length + 1;
      if (group.isNotEmpty && length + itemLength > maxCloudManifestBytes) {
        yield group;
        group = [];
        length = _pageEnvelopeBytes;
      }
      group.add(item);
      length += itemLength;
    }
    if (group.isNotEmpty) yield group;
  }
}
