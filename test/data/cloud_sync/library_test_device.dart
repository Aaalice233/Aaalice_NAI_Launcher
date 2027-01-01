import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/skill_archive_service.dart';
import 'package:nai_launcher/core/agent/skill_catalog.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/gallery_album_cloud_sync_adapter.dart';
import 'package:nai_launcher/data/models/gallery/gallery_album.dart';

import '../../core/cloud_sync/record_review.dart';
import '../../core/cloud_sync/sync_test_device.dart';

/// The cloud shared by every [device] of one user.
class LibraryTestCloud extends UnreliableHeadBackend {
  LibraryTestCloud(this.root);

  final Directory root;

  /// Runs once, right before the next manifest is uploaded.
  Future<Object?> Function()? duringUpload;

  LibraryTestDevice device(String name) =>
      LibraryTestDevice(this, Directory('${root.path}/$name'));

  /// Two installations of the same library, published once.
  Future<(LibraryTestDevice, LibraryTestDevice)> syncedDevices(
    void Function(LibraryTestDevice device) fill,
  ) async {
    final here = device('here');
    final there = device('there');
    fill(here);
    fill(there);
    await here.coordinator.uploadLocal();
    await there.coordinator.pullEverything();
    return (here, there);
  }

  /// What a new installation receives.
  Future<Map<String, Map<String, String?>>> download() async {
    final reader = device('reader');
    await reader.coordinator.pullEverything();
    return reader.content;
  }

  @override
  Future<CloudCommitResult> putSnapshotManifest(
    String snapshotId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    final hook = duringUpload;
    duringUpload = null;
    await hook?.call();
    return super.putSnapshotManifest(
      snapshotId,
      bytes,
      sha256: sha256,
      payloadVerified: payloadVerified,
    );
  }
}

/// One installation syncing notes, albums and Skills through the real data
/// source. Its maps and files outlive a restart; every [coordinator] starts
/// from them like a freshly launched app.
class LibraryTestDevice {
  LibraryTestDevice(this.backend, this.root);

  final CloudSyncBackend backend;
  final Directory root;
  final notes = <String, String>{};
  final albums = <String, GalleryAlbum>{};
  final backedUpSkills = <String>{};

  /// Encodes Skills like another version of the zip library.
  var packsDifferently = false;

  /// Lists album members in an order of its own, like every gallery database.
  var listsImagesBackwards = false;

  /// IDs of the adapters whose content is not part of the backup.
  final excluded = <String>{};

  /// Runs before notes are checked, both for a backup and for a local write.
  Future<void> Function()? onChecking;

  /// Runs after every local write, before the next one.
  Future<void> Function()? onWritten;

  Directory get skillFolder => Directory('${root.path}/skills');

  JournalStore get journal => JournalStore(File('${root.path}/journal.json'));

  Future<JournalPhase?> get pendingPhase async => (await journal.read())?.phase;

  /// Everything a sync can change on this installation.
  Map<String, Map<String, String?>> get content => {
    'notes': {...notes},
    'albums': {
      for (final album in albums.values)
        album.id: '${album.name} in ${album.parentId ?? 'root'}',
    },
    'skills': {for (final name in _installedSkills) name: readSkill(name)},
  };

  void putAlbum(
    String id, {
    String? name,
    String? parent,
    List<String> images = const [],
  }) => albums[id] = GalleryAlbum(
    id: id,
    name: name ?? id,
    parentId: parent,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
    pendingPaths: images,
  );

  /// Follows the gallery database: nested albums move up to the root.
  void deleteAlbum(String id) => writeAlbums(const [], {id});

  /// Follows the gallery database: one transaction that keeps the tree valid.
  void writeAlbums(List<GalleryAlbumCloudImport> imports, Set<String> deleted) {
    final next = {
      for (final album in albums.values)
        if (!deleted.contains(album.id))
          album.id: deleted.contains(album.parentId)
              ? album.copyWith(parentId: null)
              : album,
      for (final item in imports)
        item.album.id: item.album.copyWith(pendingPaths: item.imagePaths),
    };
    for (final album in next.values) {
      final seen = <String>{};
      for (String? id = album.id; id != null; id = next[id]!.parentId) {
        if (!next.containsKey(id)) {
          throw ArgumentError('Album parent does not exist: $id');
        }
        if (!seen.add(id)) throw ArgumentError('Album cycle at $id');
      }
    }
    albums
      ..clear()
      ..addAll(next);
  }

  void writeSkill(String name, String body, {bool backedUp = true}) {
    File('${skillFolder.path}/$name/SKILL.md')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('---\nname: $name\ndescription: $name\n---\n$body\n');
    if (backedUp) backedUpSkills.add(name);
  }

  String? readSkill(String name) {
    final file = File('${skillFolder.path}/$name/SKILL.md');
    if (!file.existsSync()) return null;
    return file.readAsStringSync().split('---\n').last.trim();
  }

  Iterable<String> get _installedSkills => skillFolder.existsSync()
      ? [
          for (final entity in skillFolder.listSync())
            if (File('${entity.path}/SKILL.md').existsSync())
              entity.uri.pathSegments.lastWhere((part) => part.isNotEmpty),
        ]
      : const [];

  SyncCoordinator get coordinator {
    final adapters = buildAdapters();
    return SyncCoordinator(
      backend: backend,
      dataSource: AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry(
          adapters,
          activeAdapterIds: {
            for (final adapter in adapters)
              if (!excluded.contains(adapter.id)) adapter.id,
          },
        ),
        root: root,
      ),
      journalStore: journal,
    );
  }

  List<CloudSyncDataAdapter> buildAdapters() => [
    _NotesAdapter(this),
    GalleryAlbumCloudSyncAdapter(
      readAlbums: () async => [
        for (final album in albums.values)
          listsImagesBackwards
              ? album.copyWith(
                  pendingPaths: album.pendingPaths.reversed.toList(),
                )
              : album,
      ],
      readMemberPaths: () async => const {},
      getRootPath: () async => null,
      applyAlbums: (imports, deleted) async {
        writeAlbums(imports, deleted);
        await onWritten?.call();
      },
    ),
    AgentSkillsCloudSyncAdapter(
      roots: skillRoots,
      selectedSkillIds: selectedSkillIds,
      archiveService: _ObservedInstaller(this),
    ),
  ];

  List<SkillRoot> get skillRoots => [
    SkillRoot(source: SkillSource.workspace, path: skillFolder.path),
  ];

  Set<String> get selectedSkillIds => {
    for (final name in backedUpSkills) '${SkillSource.workspace.name}:$name',
  };

  List<SkillCatalogEntry> get skillEntries => [
    for (final name in _installedSkills)
      SkillCatalogEntry(
        id: name,
        skill: HarnessSkill(
          name: name,
          description: name,
          content: '',
          filePath: '${skillFolder.path}/$name/SKILL.md',
        ),
        source: SkillSource.workspace,
        safePath: name,
        enabled: true,
      ),
  ];

  /// Runs [operation] until its first local write, or the first after which it
  /// [isDue], and never lets it continue, as if the process had been killed.
  Future<void> killWhileWriting(
    Future<Object?> Function() operation, {
    bool Function()? isDue,
  }) => killAt((hang) {
    onWritten = hang == null
        ? null
        : () async {
            if (isDue?.call() ?? true) await hang();
          };
  }, operation);

  /// Kills [operation] while its records are checked for the local write.
  Future<void> killWhileChecking(Future<Object?> Function() operation) =>
      killAt((hang) {
        onChecking = hang == null
            ? null
            : () async {
                if (await pendingPhase != null) await hang();
              };
      }, operation);

  /// Kills [operation] where it calls the function that is passed to [install].
  Future<void> killAt(
    void Function(Future<void> Function()? hang) install,
    Future<Object?> Function() operation,
  ) async {
    final reached = Completer<void>();
    install(() {
      if (!reached.isCompleted) reached.complete();
      return Completer<void>().future;
    });
    unawaited(operation());
    await reached.future;
    install(null);
  }
}

class _NotesAdapter extends ValidatingCloudSyncDataAdapter {
  _NotesAdapter(this.device);

  final LibraryTestDevice device;

  @override
  String get id => 'notes';

  @override
  Set<String> get allowedKinds => const {'note'};

  @override
  Stream<PortableSyncRecord> exportRecords() => Stream.fromIterable([
    for (final entry in device.notes.entries)
      PortableSyncRecord(
        adapterId: id,
        id: entry.key,
        kind: 'note',
        data: {'text': entry.value},
      ),
  ]);

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {
    await device.onChecking?.call();
    await super.preflight(records);
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    for (final record in records) {
      if (record.deleted) {
        device.notes.remove(record.id);
      } else {
        device.notes[record.id] = record.data['text']! as String;
      }
      await device.onWritten?.call();
    }
  }
}

class _ObservedInstaller extends SkillArchiveService {
  const _ObservedInstaller(this.device);

  final LibraryTestDevice device;

  @override
  Future<Uint8List> exportSkills(
    List<({String name, File manifest})> selectedSkills,
  ) async {
    final bytes = await super.exportSkills(selectedSkills);
    // Modification time in the header of the first file.
    if (device.packsDifferently) bytes[10] ^= 1;
    return bytes;
  }

  @override
  Future<void> install({
    required Uint8List bytes,
    required Directory targetDirectory,
    Set<String> replaceSkillNames = const {},
    DateTime? installedAt,
  }) async {
    await super.install(
      bytes: bytes,
      targetDirectory: targetDirectory,
      replaceSkillNames: replaceSkillNames,
      installedAt: installedAt,
    );
    await device.onWritten?.call();
  }

  @override
  Future<void> uninstall({
    required Directory targetDirectory,
    required String name,
  }) async {
    await super.uninstall(targetDirectory: targetDirectory, name: name);
    await device.onWritten?.call();
  }
}
