import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/compressed_preview_cache.dart';
import 'package:nai_launcher/data/cloud_sync/tag_library_thumbnail_compressor.dart';
import 'package:nai_launcher/data/cloud_sync/verified_blob_store.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/tag_library/tag_library_entry.dart';
import 'package:nai_launcher/data/repositories/online_gallery_blacklist_repository.dart';
import 'package:nai_launcher/data/services/fixed_tag/fixed_tag_usage_record_store.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';
import 'package:nai_launcher/data/services/tag_library_portable_thumbnail_store.dart';

import '../../../core/cloud_sync/coordinator_test_backend.dart';

const fixedTags = StorageKeys.fixedTagsData;
const fixedTagLinks = StorageKeys.fixedTagLinksData;
const libraryEntries = StorageKeys.tagLibraryEntriesData;
const libraryCategories = StorageKeys.tagLibraryCategoriesData;

/// One installation with the real adapters over in-memory settings. Settings,
/// previews and the files below [root] outlive [restart]; nothing else does.
class ReviewTestDevice {
  ReviewTestDevice(
    this.backend,
    this.root, {
    this.appSettings = true,
    this.prompts = true,
    this.previews = true,
    this.usageRecords,
  }) {
    restart();
  }

  final CoordinatorTestBackend backend;
  final Directory root;
  bool appSettings;
  bool prompts;
  bool previews;
  final FixedTagUsageRecordStore? usageRecords;

  /// Whether a push compresses previews that already are, as in app version
  /// 4.4.2.
  bool recompressesPreviews = false;
  final settings = MemorySettings();

  /// Content of the preview files on this device, by path. Nothing can read a
  /// picture that starts with `broken`, or with `huge` for lack of memory.
  final Map<String, String> previewFiles = {};
  void Function()? whileStoringPreview;

  /// How many previews this device has compressed for an export or comparison.
  int compressions = 0;
  late AppCloudSyncDataSource source;
  late SyncCoordinator coordinator;
  Completer<void>? _crash;

  JournalStore get journal => JournalStore(File('${root.path}/journal.json'));

  void restart() {
    settings.beforeWrite = null;
    final blobs = VerifiedBlobStore(root);
    source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([
        SettingsCloudSyncAdapter(
          settings,
          includeAppSettings: appSettings,
          includePromptsAndTags: prompts,
        ),
        if (prompts)
          UserTagLibraryCloudSyncAdapter(
            settings,
            _PreviewFiles(previewFiles, () => whileStoringPreview?.call()),
            previewCache: CompressedPreviewCache(root, blobs),
            includeThumbnails: previews,
            thumbnailCompressor: MarkingCompressor(
              () => compressions++,
              recompresses: recompressesPreviews,
            ),
          ),
        GalleryBlacklistCloudSyncAdapter(
          OnlineGalleryBlacklistRepository(settings),
        ),
        AgentSystemPromptCloudSyncAdapter(settings),
        if (usageRecords case final usageRecords?)
          FixedTagUsageCloudSyncAdapter(usageRecords),
      ]),
      root: root,
      blobs: blobs,
    );
    coordinator = SyncCoordinator(
      backend: backend,
      dataSource: source,
      journalStore: journal,
    );
  }

  Map<String, Map<String, Object?>> models(String key) => {
    for (final model
        in jsonDecode(settings.getSetting<String>(key) ?? '[]') as List)
      (model as Map)['id'] as String: Map<String, Object?>.from(model),
  };

  Object? field(String key, String id, String name) => models(key)[id]?[name];

  void put(String key, String id, [Map<String, Object?> fields = const {}]) {
    final all = models(key);
    all[id] = {
      ...all[id] ?? _defaults(key, id, all.length),
      ...fields,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    _store(key, all);
  }

  void remove(String key, String id) => _store(key, models(key)..remove(id));

  /// Writes the whole list like the app does when any entry in it changes. That
  /// fills in what older versions did not store.
  void saveAgain(String key) => _store(key, {
    for (final MapEntry(key: id, value: model) in models(key).entries)
      id: key == fixedTags
          ? FixedTagEntry.fromJson(model).toJson()
          : TagLibraryEntry.fromJson(model).toJson(),
  });

  void _store(String key, Map<String, Map<String, Object?>> models) =>
      settings.values[key] = jsonEncode(models.values.toList());

  static Map<String, Object?> _defaults(String key, String id, int order) => {
    'id': id,
    'name': id,
    'createdAt': '2026-01-01T00:00:00.000',
    'sortOrder': order,
    if (key == fixedTags) ...{
      'content': '$id content',
      'weight': 1.0,
      'position': 'prefix',
      'enabled': true,
      'promptType': 'positive',
      'categoryId': null,
    },
    if (key == libraryEntries) ...{
      'content': '$id content',
      'tags': <String>[],
      'categoryId': null,
      'useCount': 0,
      'lastUsedAt': null,
      'isFavorite': false,
    },
    if (key == libraryCategories) 'parentId': null,
  };

  Map<String, Object?> get data =>
      jsonDecode(jsonEncode(settings.values)) as Map<String, Object?>;

  Future<void> push() => coordinator.uploadLocal();

  /// Pulls and returns what has to be confirmed, or an empty list if the pull
  /// went ahead on its own.
  Future<List<CloudSyncItemChange>> review() async {
    final result = await coordinator.pull();
    return result.outcome == null ? result.review.changes : const [];
  }

  /// Pulls and confirms what is ticked at first.
  Future<SyncOutcome> pullDefaults() async {
    final result = await coordinator.pull();
    return result.outcome ??
        await coordinator.confirmPull(
          CloudSyncSelectionRules(result.review.changes).defaults,
        );
  }

  /// Stops [operation] after so many [writes], as if the process had been
  /// killed.
  Future<void> crashWhileWriting(
    Future<Object?> Function() operation, {
    int writes = 0,
  }) async {
    final crash = _crash = Completer<void>();
    var written = 0;
    settings.beforeWrite = () async {
      if (written++ < writes) return;
      if (!crash.isCompleted) crash.complete();
      return Completer<void>().future;
    };
    unawaited(operation());
    await _crash!.future;
    restart();
  }
}

extension FindChange on List<CloudSyncItemChange> {
  CloudSyncItemChange named(String title) =>
      singleWhere((change) => change.title == title);

  Map<String, String> get kinds => {
    for (final change in this)
      change.title ?? change.type.name:
          '${change.kind.name} ${change.origin.name}'
          '${change.selectedByDefault ? ' ticked' : ''}',
  };
}

class MemorySettings extends LocalStorageService {
  final Map<String, Object?> values = {};
  Future<void> Function()? beforeWrite;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      (values[key] as T?) ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    await beforeWrite?.call();
    values[key] = value;
  }

  @override
  Future<void> setSettings(Map<String, Object?> values) async {
    await beforeWrite?.call();
    this.values.addAll(values);
  }

  @override
  Future<void> deleteSetting(String key) async {
    await beforeWrite?.call();
    values.remove(key);
  }
}

class _PreviewFiles extends TagLibraryIOService {
  _PreviewFiles(this.files, this.whileStoring);

  final Map<String, String> files;
  final void Function() whileStoring;

  static const _keptSuffix = '.cloud-undo';

  @override
  Future<int?> thumbnailLength(String? filePath) async =>
      files[filePath]?.length;

  @override
  Future<String?> thumbnailStamp(String? filePath) async => files[filePath];

  @override
  Future<Uint8List?> readThumbnail(String filePath) async =>
      switch (files[filePath]) {
        final content? => utf8.encode(content),
        null => null,
      };

  @override
  Future<PortableThumbnailMutation?> restorePortableThumbnail(
    String entryId, {
    required String? path,
    required bool hadFile,
    String? existingPath,
    TagLibraryThumbnailLinks? links,
  }) async {
    final original = hadFile
        ? files.remove('$path$_keptSuffix') ?? files.remove(path)
        : null;
    if (hadFile && original == null) return null;
    files.removeWhere(
      (path, _) => path == existingPath || path.startsWith('synced/$entryId.'),
    );
    if (original != null) files[path!] = original;
    return PortableThumbnailMutation(path, null, const {});
  }

  @override
  Future<bool> discardKeptThumbnails(
    Iterable<String> paths, {
    required TagLibraryThumbnailLinks links,
  }) async {
    files.removeWhere((path, _) => path.endsWith(_keptSuffix));
    return true;
  }

  @override
  Future<void> deleteInterruptedThumbnails(
    Set<String> entryIds, {
    required Iterable<String> paths,
    required TagLibraryThumbnailLinks links,
  }) async {}

  @override
  Future<PortableThumbnailMutation> stagePortableThumbnail(
    String entryId, {
    required String? extension,
    required Stream<List<int>>? bytes,
    String? existingPath,
    bool keepsExisting = false,
    TagLibraryThumbnailLinks? links,
  }) async {
    whileStoring();
    final path = extension == null ? null : 'synced/$entryId$extension';
    final existing = files.remove(existingPath);
    if (keepsExisting && existing != null) {
      files['$existingPath$_keptSuffix'] = existing;
    }
    if (path != null) {
      files[path] = utf8.decode(await bytes!.expand((part) => part).toList());
    }
    return PortableThumbnailMutation(path, null, const {});
  }
}

/// Marks previews as compressed instead of decoding real images.
class MarkingCompressor extends TagLibraryThumbnailCompressor {
  const MarkingCompressor(this.onCompress, {this.recompresses = false});

  final void Function() onCompress;
  final bool recompresses;

  @override
  Future<bool> isRecompressed({
    required Uint8List exported,
    required Uint8List backup,
  }) async => listEquals(_compress(exported), backup);

  @override
  Future<CompressedTagThumbnail> compress(Uint8List original) async {
    final content = utf8.decode(original);
    if (content.startsWith('broken') || content.startsWith('huge')) {
      throw UndecodableThumbnailException(
        ranOutOfMemory: content.startsWith('huge'),
      );
    }
    final isCompressed = content.startsWith('small');
    return CompressedTagThumbnail(
      isCompressed && !recompresses ? original : _compress(original),
    );
  }

  /// Like the real one, this changes its own output once more.
  Uint8List _compress(Uint8List bytes) {
    onCompress();
    final content = utf8.decode(bytes);
    return utf8.encode(switch (content) {
      _ when content.startsWith('small ') => 'smaller${content.substring(5)}',
      _ when content.startsWith('smaller ') => content,
      _ => 'small $content',
    });
  }
}
