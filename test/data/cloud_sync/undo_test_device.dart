import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/compressed_preview_cache.dart';
import 'package:nai_launcher/data/cloud_sync/verified_blob_store.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';
import 'package:nai_launcher/data/services/tag_library_portable_thumbnail_store.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../core/cloud_sync/record_review.dart';
import 'library_test_device.dart';
import 'review/review_test_device.dart' show MarkingCompressor, MemorySettings;

/// A device, and a cloud with changes to everything that a pull can change.
/// Preparing them takes longer than most tests, so these [startOver] instead.
class OutdatedDevice {
  OutdatedDevice._(this.cloud, this.here);

  static Future<OutdatedDevice> prepare() async {
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = DocumentsOfZone();
    final cloud = LibraryTestCloud(
      await Directory.systemTemp.createTemp('undone-pull-'),
    );
    final here = UndoTestDevice(cloud, Directory('${cloud.root.path}/here'));
    final there = UndoTestDevice(cloud, Directory('${cloud.root.path}/there'));
    for (final device in [here, there]) {
      device
        ..notes['shared'] = 'v1'
        ..writeSkill('edited', 'v1')
        ..putEntry('replaced', preview: 'my photo')
        ..putEntry('deleted', preview: 'my drawing')
        ..putEntry('untouched', preview: 'my sketch')
        ..putEntry('lost', preview: 'my draft')
        ..putEntry('renamed')
        ..putEntry('bare');
    }
    there.putEntry('downloaded', preview: 'their sketch');
    await there.coordinator.uploadLocal();
    await here.coordinator.pullEverything();
    File(here.entries['lost']!['thumbnail']! as String).deleteSync();
    there
      ..notes['shared'] = 'v2'
      ..writeSkill('edited', 'v2')
      ..writeSkill('added', 'v1')
      ..putEntry('replaced', preview: 'their photo')
      ..putEntry('bare', name: 'their name', preview: 'their first')
      ..putEntry('downloaded', preview: 'their new sketch')
      ..putEntry('lost', preview: 'their draft')
      ..putEntry('added', preview: 'their own')
      ..putEntry('renamed', name: 'another name')
      ..removeEntry('deleted')
      ..hasDictionary = true;
    await there.coordinator.uploadLocal();
    final outdated = OutdatedDevice._(cloud, here)
      .._previousPaths = previousPaths
      .._published = cloud.head!
      .._restart = here.remember();
    there.notes['later'] = 'v1';
    await there.coordinator.uploadLocal();
    outdated._newer = cloud.head!;
    cloud.head = outdated._published;
    outdated.writesOfPull = await here.countWrites(outdated.pull);
    return outdated;
  }

  final LibraryTestCloud cloud;
  final UndoTestDevice here;
  late final int writesOfPull;
  late final PathProviderPlatform _previousPaths;
  late final CloudHeadRead _published;
  late final CloudHeadRead _newer;
  late final void Function() _restart;

  Future<Object?> pull() => here.coordinator.pullEverything();

  /// Goes back to what [pull] receives, after a later backup.
  Future<Object?> restore() {
    isBackupLatest = false;
    return here.coordinator.restoreEverything(
      SnapshotHead.decode(_published.bytes).snapshotId,
    );
  }

  /// Finishes or undoes what was killed.
  Future<Object?> settle() => here.coordinator.recoverPending();

  void startOver() {
    _restart();
    cloud.offline = null;
    isBackupLatest = true;
  }

  /// Whether what [pull] receives is still the latest. Otherwise a killed one
  /// is undone and not tried again.
  set isBackupLatest(bool value) => cloud.head = value ? _published : _newer;

  /// Kills [pull] after so many [writes], by default its last one, and makes
  /// it outdated.
  Future<void> killPull({int? writes}) async {
    await here.killAfterWrites(writes ?? writesOfPull, pull);
    isBackupLatest = false;
  }

  /// Kills [pull] once it has moved previews away, but before the entries refer
  /// to the new ones, and makes it outdated.
  Future<void> killPullWithoutPreviews() async {
    await here.killWhileWriting(
      pull,
      isDue: () =>
          here.previewOf('deleted') == null &&
          here.previews.containsKey('bare.jpg'),
    );
    isBackupLatest = false;
  }

  Future<void> dispose() async {
    PathProviderPlatform.instance = _previousPaths;
    await cloud.root.delete(recursive: true);
  }
}

/// A device that also holds entries with real preview files and the question
/// whether to install the dictionary.
class UndoTestDevice extends LibraryTestDevice {
  UndoTestDevice(super.backend, super.root);

  late final _settings = _Settings(this);
  bool backsUpPreviews = true;
  bool hasDictionary = false;
  int _picked = 0;

  /// Runs when an operation takes its notes, before it writes anything.
  void Function()? onNoting;

  /// Runs when an operation is over, before it deletes what it kept.
  Future<void> Function()? onDiscarding;

  Directory get documents => Directory('${root.path}/documents');

  /// Images of the user's, which entries can show as well.
  Directory get pictures => Directory('${root.path}/pictures');

  /// The library from before the user moved the documents folder.
  Directory get formerLibrary => Directory(
    p.join(
      root.path,
      'former documents',
      TagLibraryPortableThumbnailStore.directoryName,
    ),
  );

  bool get isAsking =>
      _settings.values[StorageKeys.cloudSyncPendingFfdkjInstall] == true;

  set isAsking(bool value) =>
      _settings.values[StorageKeys.cloudSyncPendingFfdkjInstall] = value;

  Map<String, Map<String, Object?>> get entries => {
    for (final entry
        in jsonDecode(_settings.getTagLibraryEntriesJson() ?? '[]') as List)
      (entry as Map)['id'] as String: entry.cast<String, Object?>(),
  };

  set entries(Map<String, Map<String, Object?>> entries) =>
      _settings.values[StorageKeys.tagLibraryEntriesData] = jsonEncode(
        entries.values.toList(),
      );

  String? previewOf(String id) => switch (entries[id]!['thumbnail']) {
    final String path when File(path).existsSync() => File(
      path,
    ).readAsStringSync(),
    _ => null,
  };

  /// Everything a pull can change on this device.
  Map<String, Object?> get state => {
    ...content,
    'entries': entries,
    'files': {
      for (final folder in [skillFolder, ..._imageFolders])
        for (final file in _filesIn(folder))
          p.relative(file.path, from: root.path): file.readAsStringSync(),
    },
    'question': isAsking,
  };

  /// Content of all preview files, including any that no entry refers to.
  Map<String, String> get previews => imagesIn(documents);

  Map<String, String> imagesIn(Directory folder) => {
    for (final file in _filesIn(folder))
      p.basename(file.path): file.readAsStringSync(),
  };

  List<File> get undoNotes => [
    for (final file in filesIn('undo'))
      if (p.basename(file.path) == 'notes.json') file,
  ];

  Directory get undoFolder => Directory('${root.path}/undo');

  /// Replaced previews that an undo would return.
  List<File> get keptPreviews => [
    for (final file in images)
      if (file.path.endsWith('.cloud-undo')) file,
  ];

  /// Everything in any folder that an entry can show a file from.
  List<File> get images => [
    for (final folder in _imageFolders) ..._filesIn(folder),
  ];

  List<Directory> get _imageFolders => [documents, pictures, formerLibrary];

  /// Like the app: a picked image is copied under a name of its own, and the
  /// file it replaces is deleted unless it is the user's.
  void putEntry(String id, {String? name, String? preview, bool bare = false}) {
    final all = entries;
    final entry = all[id] ??= {'id': id, 'name': id, 'content': id};
    if (name != null) entry['name'] = name;
    if (preview != null || bare) {
      if (entry.remove('thumbnail') case final String old
          when TagLibraryPortableThumbnailStore.owns(old) &&
              File(old).existsSync()) {
        File(old).deleteSync();
      }
    }
    if (preview != null) {
      final file = File(
        p.join(
          documents.path,
          TagLibraryPortableThumbnailStore.directoryName,
          'picked-${_picked++}.png',
        ),
      );
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(preview);
      entry['thumbnail'] = file.path;
    }
    entries = all;
  }

  void removeEntry(String id) {
    putEntry(id, bare: true);
    entries = entries..remove(id);
  }

  /// Lets the entry show its preview from a file in [folder].
  void movePreview(String id, Directory folder) {
    final all = entries;
    final preview = File(all[id]!['thumbnail']! as String);
    folder.createSync(recursive: true);
    final moved = p.join(folder.path, p.basename(preview.path));
    all[id]!['thumbnail'] = preview.renameSync(moved).path;
    entries = all;
  }

  /// Leaves the entry with a file that nobody can decode, and a crop for it.
  void damagePreview(String id) {
    final all = entries;
    File(all[id]!['thumbnail']! as String).writeAsStringSync('broken');
    all[id]!['thumbnailScale'] = 3.0;
    entries = all;
  }

  Future<void> killAfterWrites(
    int count,
    Future<Object?> Function() operation,
  ) {
    var writes = 0;
    return killWhileWriting(operation, isDue: () => ++writes >= count);
  }

  Future<int> countWrites(Future<Object?> Function() operation) async {
    var writes = 0;
    onWritten = () async => writes++;
    await operation();
    onWritten = null;
    return writes;
  }

  /// Returns what puts this device back to how it is now.
  void Function() remember() {
    final folders = [
      for (final folder
          in root.listSync(recursive: true).whereType<Directory>())
        folder.path,
    ];
    final files = {
      for (final file in _filesIn(root))
        file.path: (file.readAsBytesSync(), file.lastModifiedSync()),
    };
    final settings = {..._settings.values};
    final notes = {...this.notes};
    final backedUpSkills = {...this.backedUpSkills};
    final backsUpPreviews = this.backsUpPreviews;
    return () {
      root.deleteSync(recursive: true);
      for (final folder in folders) {
        Directory(folder).createSync(recursive: true);
      }
      for (final MapEntry(key: path, value: (bytes, modified))
          in files.entries) {
        File(path)
          ..writeAsBytesSync(bytes)
          ..setLastModifiedSync(modified);
      }
      _settings.values
        ..clear()
        ..addAll(settings);
      this.notes
        ..clear()
        ..addAll(notes);
      this.backedUpSkills
        ..clear()
        ..addAll(backedUpSkills);
      this.backsUpPreviews = backsUpPreviews;
      onWritten = null;
      onNoting = null;
      onDiscarding = null;
    };
  }

  List<File> filesIn(String folder) =>
      _filesIn(Directory('${root.path}/$folder'));

  static List<File> _filesIn(Directory folder) => folder.existsSync()
      ? folder.listSync(recursive: true).whereType<File>().toList()
      : const [];

  @override
  List<CloudSyncDataAdapter> buildAdapters() => [
    ...super.buildAdapters(),
    UserTagLibraryCloudSyncAdapter(
      _settings,
      _PreviewFiles(this),
      previewCache: CompressedPreviewCache(root, VerifiedBlobStore(root)),
      includeThumbnails: backsUpPreviews,
      thumbnailCompressor: MarkingCompressor(() {}),
    ),
    FfdkjInstallIntentAdapter(_settings, isInstalled: () => hasDictionary),
  ];
}

class _Settings extends MemorySettings {
  _Settings(this.device);

  final LibraryTestDevice device;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    await super.setSetting(key, value);
    await device.onWritten?.call();
  }

  @override
  Future<void> deleteSetting(String key) async {
    await super.deleteSetting(key);
    await device.onWritten?.call();
  }
}

class _PreviewFiles extends TagLibraryIOService {
  _PreviewFiles(this.device) : super(portableThumbnails: _Thumbnails(device));

  final UndoTestDevice device;

  @override
  Future<int?> thumbnailLength(String? filePath) async {
    if (await device.pendingPhase == JournalPhase.prepared) {
      device.onNoting?.call();
    }
    return super.thumbnailLength(filePath);
  }
}

/// Keeps the previews of every device in a folder of its own.
class _Thumbnails extends TagLibraryPortableThumbnailStore {
  const _Thumbnails(this.device);

  final UndoTestDevice device;

  @override
  Future<PortableThumbnailMutation> stage(
    String entryId, {
    required String? extension,
    required Stream<List<int>>? bytes,
    String? existingPath,
    bool keepsExisting = false,
    TagLibraryThumbnailLinks? links,
  }) => _write(
    () => super.stage(
      entryId,
      extension: extension,
      bytes: bytes,
      existingPath: existingPath,
      keepsExisting: keepsExisting,
      links: links,
    ),
  );

  @override
  Future<PortableThumbnailMutation?> restore(
    String entryId, {
    required String? path,
    required bool hadFile,
    String? existingPath,
    TagLibraryThumbnailLinks? links,
  }) => _write(
    () => super.restore(
      entryId,
      path: path,
      hadFile: hadFile,
      existingPath: existingPath,
      links: links,
    ),
  );

  @override
  Future<bool> discardKept(
    Iterable<String> paths, {
    required TagLibraryThumbnailLinks links,
  }) async {
    await device.onDiscarding?.call();
    return _inDocuments(() => super.discardKept(paths, links: links));
  }

  @override
  Future<void> deleteInterrupted(
    Set<String> entryIds, {
    required Iterable<String> paths,
    required TagLibraryThumbnailLinks links,
  }) => _write(
    () => super.deleteInterrupted(entryIds, paths: paths, links: links),
  );

  Future<T> _write<T>(Future<T> Function() write) async {
    final result = await _inDocuments(write);
    await device.onWritten?.call();
    return result;
  }

  Future<T> _inDocuments<T>(Future<T> Function() action) =>
      runZoned(action, zoneValues: {DocumentsOfZone: device.documents.path});
}

class DocumentsOfZone extends PathProviderPlatform {
  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Zone.current[DocumentsOfZone] as String;
}
