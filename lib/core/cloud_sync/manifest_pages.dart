import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import 'models.dart';
import 'operation.dart';

enum SnapshotManifestPageKind {
  records('records'),
  packs('packs'),
  pageIndex('index');

  const SnapshotManifestPageKind(this.wireName);
  final String wireName;
}

/// Bounded, content-addressed page of a schema 4 paged [SnapshotManifest].
class SnapshotManifestPage {
  SnapshotManifestPage({
    required this.kind,
    List<SnapshotRecordRef> records = const [],
    Map<String, List<String>> packs = const {},
    List<SnapshotManifestPageRef> pages = const [],
    this.version = cloudSyncPagedSchemaVersion,
  }) : records = UnmodifiableListView(List.of(records)),
       packs = Map.unmodifiable(
         packs.map(
           (id, entries) => MapEntry(id, List<String>.unmodifiable(entries)),
         ),
       ),
       pages = UnmodifiableListView(List.of(pages)) {
    if (version != cloudSyncPagedSchemaVersion) {
      throw const CloudFormatException('unsupported manifest page version');
    }
    switch (kind) {
      case SnapshotManifestPageKind.records:
        if (this.records.isEmpty ||
            this.packs.isNotEmpty ||
            this.pages.isNotEmpty) {
          throw const CloudFormatException('invalid records manifest page');
        }
        for (var index = 1; index < this.records.length; index++) {
          if (this.records[index - 1].recordId.compareTo(
                this.records[index].recordId,
              ) >=
              0) {
            throw const CloudFormatException(
              'manifest page records are not canonical',
            );
          }
        }
      case SnapshotManifestPageKind.packs:
        if (this.packs.isEmpty ||
            this.records.isNotEmpty ||
            this.pages.isNotEmpty) {
          throw const CloudFormatException('invalid packs manifest page');
        }
        String? previousKey;
        final seenMembers = <String>{};
        for (final entry in this.packs.entries) {
          if (!_shaPattern.hasMatch(entry.key) || entry.value.length < 2) {
            throw const CloudFormatException('invalid manifest page pack');
          }
          if (previousKey != null && previousKey.compareTo(entry.key) >= 0) {
            throw const CloudFormatException(
              'manifest page packs are not canonical',
            );
          }
          previousKey = entry.key;
          for (final member in entry.value) {
            if (!_shaPattern.hasMatch(member) || !seenMembers.add(member)) {
              throw const CloudFormatException(
                'invalid or duplicate manifest page pack member',
              );
            }
          }
        }
      case SnapshotManifestPageKind.pageIndex:
        if (this.pages.isEmpty ||
            this.records.isNotEmpty ||
            this.packs.isNotEmpty) {
          throw const CloudFormatException('invalid index manifest page');
        }
        final seen = <String>{};
        for (final page in this.pages) {
          if (!seen.add(page.objectId)) {
            throw const CloudFormatException('duplicate manifest page ref');
          }
        }
    }
  }

  final int version;
  final SnapshotManifestPageKind kind;
  final List<SnapshotRecordRef> records;
  final Map<String, List<String>> packs;
  final List<SnapshotManifestPageRef> pages;

  factory SnapshotManifestPage.decode(
    List<int> bytes, {
    int maxBytes = maxCloudManifestBytes,
  }) {
    if (bytes.length > maxBytes || bytes.length > maxCloudManifestBytes) {
      throw const CloudFormatException('manifest page is too large');
    }
    try {
      return SnapshotManifestPage.fromJson(jsonDecode(utf8.decode(bytes)));
    } on CloudFormatException {
      rethrow;
    } catch (error) {
      throw CloudFormatException('invalid manifest page JSON: $error');
    }
  }

  factory SnapshotManifestPage.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const CloudFormatException('expected JSON object');
    }
    final rawKind = value['kind'];
    if (rawKind is! String) {
      throw const CloudFormatException('manifest page kind must be a string');
    }
    final kind = SnapshotManifestPageKind.values
        .where((item) => item.wireName == rawKind)
        .firstOrNull;
    if (kind == null) {
      throw const CloudFormatException('unsupported manifest page kind');
    }
    final payloadKey = switch (kind) {
      SnapshotManifestPageKind.records => 'records',
      SnapshotManifestPageKind.packs => 'packs',
      SnapshotManifestPageKind.pageIndex => 'pages',
    };
    final json = strictJsonMap(value, {'version', 'kind', payloadKey});
    final version = json['version'];
    if (version is! int) {
      throw const CloudFormatException('version must be an integer');
    }
    switch (kind) {
      case SnapshotManifestPageKind.records:
        final rawRecords = json['records'];
        if (rawRecords is! List) {
          throw const CloudFormatException('records must be an array');
        }
        return SnapshotManifestPage(
          version: version,
          kind: kind,
          records: rawRecords.map(SnapshotRecordRef.fromJson).toList(),
        );
      case SnapshotManifestPageKind.packs:
        final rawPacks = json['packs'];
        if (rawPacks is! Map<String, dynamic>) {
          throw const CloudFormatException('packs must be an object');
        }
        final decoded = <String, List<String>>{};
        for (final entry in rawPacks.entries) {
          final members = entry.value;
          if (members is! List || members.any((item) => item is! String)) {
            throw const CloudFormatException(
              'pack entries must be object ids',
            );
          }
          decoded[entry.key] = members.cast<String>();
        }
        return SnapshotManifestPage(
          version: version,
          kind: kind,
          packs: decoded,
        );
      case SnapshotManifestPageKind.pageIndex:
        final rawPages = json['pages'];
        if (rawPages is! List) {
          throw const CloudFormatException('pages must be an array');
        }
        return SnapshotManifestPage(
          version: version,
          kind: kind,
          pages: rawPages.map(SnapshotManifestPageRef.fromJson).toList(),
        );
    }
  }

  Map<String, Object> toJson() => {
    'version': version,
    'kind': kind.wireName,
    switch (kind) {
      SnapshotManifestPageKind.records => 'records',
      SnapshotManifestPageKind.packs => 'packs',
      SnapshotManifestPageKind.pageIndex => 'pages',
    }: switch (kind) {
      SnapshotManifestPageKind.records =>
        records.map((record) => record.toJson()).toList(),
      SnapshotManifestPageKind.packs => packs,
      SnapshotManifestPageKind.pageIndex =>
        pages.map((page) => page.toJson()).toList(),
    },
  };

  Uint8List encode({int maxBytes = maxCloudManifestBytes}) {
    final limit = maxBytes < maxCloudManifestBytes
        ? maxBytes
        : maxCloudManifestBytes;
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(toJson())));
    if (bytes.length > limit) {
      throw const CloudFormatException('manifest page is too large');
    }
    return bytes;
  }
}

class EncodedPagedManifest {
  EncodedPagedManifest({
    required this.root,
    required this.rootBytes,
    required Map<String, Uint8List> pages,
  }) : pages = Map.unmodifiable(pages);

  final SnapshotManifest root;
  final Uint8List rootBytes;
  final Map<String, Uint8List> pages;
}

class PagedSnapshotManifestCodec {
  const PagedSnapshotManifestCodec._();

  static const maxPageDepth = 8;

  static EncodedPagedManifest encodePaged({
    required String snapshotId,
    required DateTime createdAt,
    required List<SnapshotRecordRef> records,
    Map<String, List<String>> packs = const {},
    int maxPageBytes = maxCloudManifestBytes,
  }) {
    if (maxPageBytes <= 0 || maxPageBytes > maxCloudManifestBytes) {
      throw const CloudFormatException('invalid manifest page byte budget');
    }
    // Validate the full logical manifest up front so cross-page invariants
    // (canonical order, shared object sizes, pack integrity) hold before
    // splitting into bounded pages.
    final logical = SnapshotManifest(
      snapshotId: snapshotId,
      createdAt: createdAt,
      records: records,
      packs: packs,
    );

    final pagesById = <String, Uint8List>{};
    final leafRefs = <SnapshotManifestPageRef>[];

    void addPage(SnapshotManifestPage page) {
      final bytes = page.encode(maxBytes: maxPageBytes);
      final sha = crypto.sha256.convert(bytes).toString();
      pagesById[sha] = bytes;
      leafRefs.add(SnapshotManifestPageRef(objectId: sha, size: bytes.length));
    }

    // 1. Paginate records into bounded canonical 'records' pages.
    const recordsEnvelopeOverhead = 43; // {"version":4,"kind":"records","records":[]}
    var recordGroup = <SnapshotRecordRef>[];
    var groupBytes = recordsEnvelopeOverhead;
    for (final ref in logical.records) {
      final refBytes = utf8.encode(jsonEncode(ref.toJson())).length;
      final addedBytes = refBytes + (recordGroup.isEmpty ? 0 : 1);
      if (recordsEnvelopeOverhead + refBytes > maxPageBytes) {
        throw const CloudFormatException(
          'single manifest record exceeds page byte limit',
        );
      }
      if (recordGroup.isNotEmpty && groupBytes + addedBytes > maxPageBytes) {
        addPage(
          SnapshotManifestPage(
            kind: SnapshotManifestPageKind.records,
            records: recordGroup,
          ),
        );
        recordGroup = [ref];
        groupBytes = recordsEnvelopeOverhead + refBytes;
      } else {
        recordGroup.add(ref);
        groupBytes += addedBytes;
      }
    }
    if (recordGroup.isNotEmpty) {
      addPage(
        SnapshotManifestPage(
          kind: SnapshotManifestPageKind.records,
          records: recordGroup,
        ),
      );
    }

    // 2. Paginate packs into bounded canonical 'packs' pages.
    const packsEnvelopeOverhead = 39; // {"version":4,"kind":"packs","packs":{}}
    final sortedPackKeys = logical.packs.keys.toList()..sort();
    var packGroup = <String, List<String>>{};
    var packGroupBytes = packsEnvelopeOverhead;
    for (final key in sortedPackKeys) {
      final members = logical.packs[key]!;
      final entryBytes =
          utf8.encode(jsonEncode(key)).length +
          1 +
          utf8.encode(jsonEncode(members)).length;
      final addedBytes = entryBytes + (packGroup.isEmpty ? 0 : 1);
      if (packsEnvelopeOverhead + entryBytes > maxPageBytes) {
        throw const CloudFormatException(
          'single manifest pack exceeds page byte limit',
        );
      }
      if (packGroup.isNotEmpty && packGroupBytes + addedBytes > maxPageBytes) {
        addPage(
          SnapshotManifestPage(
            kind: SnapshotManifestPageKind.packs,
            packs: packGroup,
          ),
        );
        packGroup = {key: members};
        packGroupBytes = packsEnvelopeOverhead + entryBytes;
      } else {
        packGroup[key] = members;
        packGroupBytes += addedBytes;
      }
    }
    if (packGroup.isNotEmpty) {
      addPage(
        SnapshotManifestPage(
          kind: SnapshotManifestPageKind.packs,
          packs: packGroup,
        ),
      );
    }

    // 3. Wrap page refs into bounded 'index' pages until root fits maxPageBytes.
    var currentRefs = leafRefs;
    var depth = 0;
    while (true) {
      final candidateRoot = SnapshotManifest(
        version: cloudSyncPagedSchemaVersion,
        snapshotId: snapshotId,
        createdAt: createdAt,
        liveRecordCount: logical.liveRecordCount,
        pages: currentRefs,
      );
      final candidateBytes = Uint8List.fromList(
        utf8.encode(jsonEncode(candidateRoot.toJson())),
      );
      if (candidateBytes.length <= maxPageBytes) {
        return EncodedPagedManifest(
          root: candidateRoot,
          rootBytes: candidateBytes,
          pages: pagesById,
        );
      }
      depth++;
      if (depth > maxPageDepth || currentRefs.length <= 1) {
        throw const CloudFormatException('manifest index depth exceeded');
      }
      currentRefs = _groupIntoIndexPages(
        currentRefs,
        pagesById: pagesById,
        maxPageBytes: maxPageBytes,
      );
    }
  }

  static List<SnapshotManifestPageRef> _groupIntoIndexPages(
    List<SnapshotManifestPageRef> refs, {
    required Map<String, Uint8List> pagesById,
    required int maxPageBytes,
  }) {
    const indexEnvelopeOverhead = 39; // {"version":4,"kind":"index","pages":[]}
    final nextRefs = <SnapshotManifestPageRef>[];
    var group = <SnapshotManifestPageRef>[];
    var groupBytes = indexEnvelopeOverhead;

    void flush() {
      final page = SnapshotManifestPage(
        kind: SnapshotManifestPageKind.pageIndex,
        pages: group,
      );
      final bytes = page.encode(maxBytes: maxPageBytes);
      final sha = crypto.sha256.convert(bytes).toString();
      pagesById[sha] = bytes;
      nextRefs.add(SnapshotManifestPageRef(objectId: sha, size: bytes.length));
    }

    for (final ref in refs) {
      final refBytes = utf8.encode(jsonEncode(ref.toJson())).length;
      final addedBytes = refBytes + (group.isEmpty ? 0 : 1);
      if (indexEnvelopeOverhead + refBytes > maxPageBytes) {
        throw const CloudFormatException(
          'single manifest index ref exceeds page byte limit',
        );
      }
      if (group.isNotEmpty && groupBytes + addedBytes > maxPageBytes) {
        flush();
        group = [ref];
        groupBytes = indexEnvelopeOverhead + refBytes;
      } else {
        group.add(ref);
        groupBytes += addedBytes;
      }
    }
    if (group.isNotEmpty) flush();
    return nextRefs;
  }

  static Future<SnapshotManifest> assembleFromPages({
    required SnapshotManifest root,
    required Future<Uint8List> Function(SnapshotManifestPageRef ref) loadPage,
    OperationToken? token,
    int maxPageBytes = maxCloudManifestBytes,
  }) async {
    if (!root.isPaged) {
      throw const CloudFormatException('manifest is not paged');
    }
    final seenPageIds = <String>{};
    final records = <SnapshotRecordRef>[];
    final packs = <String, List<String>>{};

    Future<void> visit(List<SnapshotManifestPageRef> refs, int depth) async {
      if (depth > maxPageDepth) {
        throw const CloudFormatException('manifest page depth exceeded');
      }
      for (final ref in refs) {
        await token?.checkpoint();
        if (!seenPageIds.add(ref.objectId)) {
          throw const CloudFormatException(
            'duplicate or cyclic manifest page reference',
          );
        }
        final bytes = await loadPage(ref);
        ref.verifyBytes(bytes);
        final page = SnapshotManifestPage.decode(bytes, maxBytes: maxPageBytes);
        switch (page.kind) {
          case SnapshotManifestPageKind.records:
            records.addAll(page.records);
          case SnapshotManifestPageKind.packs:
            for (final entry in page.packs.entries) {
              if (packs.containsKey(entry.key)) {
                throw const CloudFormatException('duplicate pack across pages');
              }
              packs[entry.key] = entry.value;
            }
          case SnapshotManifestPageKind.pageIndex:
            await visit(page.pages, depth + 1);
        }
      }
    }

    await visit(root.pages, 0);
    final assembled = SnapshotManifest(
      version: cloudSyncSchemaVersion,
      snapshotId: root.snapshotId,
      createdAt: root.createdAt,
      records: records,
      packs: packs,
    );
    if (assembled.liveRecordCount != root.liveRecordCount) {
      throw const CloudFormatException('paged manifest live record count mismatch');
    }
    return assembled;
  }
}

final RegExp _shaPattern = RegExp(r'^[0-9a-f]{64}$');
