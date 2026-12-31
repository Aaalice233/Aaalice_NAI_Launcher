import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart' as crypto;

import 'models.dart';

/// Published form of a manifest: its document and the pages it refers to.
class EncodedSnapshotManifest {
  const EncodedSnapshotManifest({
    required this.version,
    required this.bytes,
    this.pages = const {},
    this.pageStarts = const {},
  });

  final int version;
  final List<int> bytes;

  /// Page bytes by object id.
  final Map<String, Uint8List> pages;

  /// The first record or pack of every page.
  final Set<String> pageStarts;
}

class SnapshotManifestEncoder {
  const SnapshotManifestEncoder._();

  /// Room for the JSON around the entries of one page.
  static const _pageEnvelopeBytes = 64;

  /// New pages keep room to grow, so that a few more records change one page
  /// instead of moving the start of every page after it.
  static const _pageTargetBytes = maxCloudManifestBytes * 3 ~/ 4;
  static const _pageMinimumBytes = maxCloudManifestBytes ~/ 4;

  /// Pages a manifest only when it does not fit in one document, so smaller
  /// backups stay readable for clients without paging support. Pages begin at
  /// [previousPageStarts] where possible and are then often unchanged. Records
  /// in [appendOnly] do not share a page with any that can be edited.
  static EncodedSnapshotManifest encode(
    SnapshotManifest manifest, {
    Set<String> previousPageStarts = const {},
    Set<String> appendOnly = const {},
  }) {
    final inline = manifest.encode();
    if (inline.length <= maxCloudManifestBytes) {
      return EncodedSnapshotManifest(version: manifest.version, bytes: inline);
    }
    final pages = <String, Uint8List>{};
    final pageStarts = <String>{};
    for (final page in _pagesOf(manifest, previousPageStarts, appendOnly)) {
      final bytes = page.encode();
      pages[crypto.sha256.convert(bytes).toString()] = bytes;
      pageStarts.add(page.start!);
    }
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
      pageStarts: pageStarts,
    );
  }

  /// What can be edited comes first; what is only ever added begins a new page.
  static Iterable<SnapshotManifestPage> _pagesOf(
    SnapshotManifest manifest,
    Set<String> previousStarts,
    Set<String> appendOnly,
  ) sync* {
    bool isAppendOnly(SnapshotRecordRef record) =>
        appendOnly.contains(record.recordId);
    final additions = manifest.records.where(isAppendOnly);
    for (final records in [
      manifest.records.whereNot(isAppendOnly).toList(),
      _inPackOrder(additions, manifest.packs),
    ]) {
      yield* _paginate(
        records,
        (record) => record.recordId,
        (record) => record.toJson(),
        previousStarts,
      ).map(SnapshotManifestPage.records);
    }
    final addedObjects = {for (final record in additions) ?record.objectId};
    final packs = manifest.packs.entries.groupListsBy(
      (pack) => addedObjects.containsAll(pack.value),
    );
    for (final section in [?packs[false], ?packs[true]]) {
      yield* _paginate(
        section,
        (pack) => pack.key,
        (pack) => [pack.key, pack.value],
        previousStarts,
      ).map((packs) => SnapshotManifestPage.packs(Map.fromEntries(packs)));
    }
  }

  /// Lists new records after all others. By their ids they would spread over
  /// every page.
  static List<SnapshotRecordRef> _inPackOrder(
    Iterable<SnapshotRecordRef> records,
    Map<String, List<String>> packs,
  ) {
    final positions = {
      for (final (index, id) in packs.values.flattened.indexed) id: index,
    };
    return records.sortedBy<num>(
      (record) => positions[record.objectId] ?? positions.length,
    );
  }

  static Iterable<List<T>> _paginate<T>(
    List<T> entries,
    String Function(T entry) idOf,
    Object Function(T entry) toJson,
    Set<String> previousStarts,
  ) sync* {
    final sizes = [
      for (final entry in entries)
        utf8.encode(jsonEncode(toJson(entry))).length + 1,
    ];
    var start = 0;
    var length = _pageEnvelopeBytes;
    for (var index = 0; index < entries.length; index++) {
      if (length >= _pageMinimumBytes &&
          previousStarts.contains(idOf(entries[index]))) {
        yield* _split(entries, sizes, start, index, length);
        start = index;
        length = _pageEnvelopeBytes;
      }
      length += sizes[index];
    }
    if (entries.isNotEmpty) {
      yield* _split(entries, sizes, start, entries.length, length);
    }
  }

  /// Divides a section that outgrew one page into pages of similar size.
  static Iterable<List<T>> _split<T>(
    List<T> entries,
    List<int> sizes,
    int start,
    int end,
    int sectionBytes,
  ) sync* {
    if (sectionBytes <= maxCloudManifestBytes) {
      yield entries.sublist(start, end);
      return;
    }
    final target = sectionBytes ~/ (sectionBytes / _pageTargetBytes).ceil();
    var pageStart = start;
    var length = _pageEnvelopeBytes;
    for (var index = start; index < end; index++) {
      if (index > pageStart &&
          (length >= target || length + sizes[index] > maxCloudManifestBytes)) {
        yield entries.sublist(pageStart, index);
        pageStart = index;
        length = _pageEnvelopeBytes;
      }
      length += sizes[index];
    }
    yield entries.sublist(pageStart, end);
  }
}
