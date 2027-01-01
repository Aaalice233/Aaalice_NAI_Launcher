import 'dart:io';
import 'dart:convert';
import 'package:nai_launcher/data/services/dlss/dlss_options.dart';
import 'package:nai_launcher/data/services/dlss/dlss_presets.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/models/online_gallery/gallery_blacklist.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/data/repositories/online_gallery_blacklist_repository.dart';

class _TrackingAdapter extends ValidatingCloudSyncDataAdapter {
  _TrackingAdapter(this.id, {this.reject = false, this.events});

  @override
  final String id;
  final bool reject;
  final List<String>? events;
  var mutations = 0;
  var preflights = 0;

  @override
  Set<String> get allowedKinds => const {'item'};

  @override
  Stream<PortableSyncRecord> exportRecords() => const Stream.empty();

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {
    preflights += records.length;
    events?.add('check $id');
    await super.preflight(records);
    if (reject) throw const CloudSyncPreflightException('rejected');
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    mutations += records.length;
    events?.add('write $id');
  }
}

class _MatchingAdapter extends _TrackingAdapter
    implements CloudSyncSnapshotValidatingAdapter {
  _MatchingAdapter(super.id, {super.events});

  @override
  Stream<PortableSyncRecord> exportRecords() =>
      Stream.value(PortableSyncRecord(adapterId: id, id: 'a', kind: 'item'));

  @override
  Future<void> validateSnapshot(List<PortableSyncRecord> records) async =>
      events?.add('validate $id');
}

class _NotingAdapter extends _TrackingAdapter
    implements CloudSyncKeptContentAdapter {
  _NotingAdapter(super.id, {super.events});

  /// Whether what it kept cannot be deleted yet.
  bool isKeeping = false;

  @override
  Future<CloudSyncUndoNotes> takeUndoNotes(
    List<PortableSyncRecord> records,
  ) async {
    events?.add('note $id');
    return {
      for (final record in records) record.id: {'by': id},
    };
  }

  @override
  Future<void> undo(
    List<PortableSyncRecord> records,
    CloudSyncUndoNotes? notes,
  ) async {
    final ids = [for (final record in records) record.id];
    events?.add('undo $id $ids with ${notes?.keys.toList()}');
  }

  @override
  Future<bool> discardKept(CloudSyncUndoNotes notes) async {
    events?.add('discard $id with ${notes.keys.toList()}');
    return !isKeeping;
  }
}

void main() {
  test(
    'prompt assistant only exports user rules and preserves local model declarations on restore',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'sync-assistant-',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      await Hive.openBox<dynamic>(StorageKeys.settingsBox);
      final storage = LocalStorageService();
      const providers = [
        {
          'id': 'local',
          'modelReasoningFormats': {'gemini-carbon': 'geminiLevel'},
          'modelReasoningFormatIds': {'gemini-carbon': 'local-declaration'},
        },
      ];
      const rules = [
        {'id': 'rule'},
      ];
      await storage.setSetting(
        StorageKeys.promptAssistantConfigJson,
        jsonEncode({'providers': providers, 'rules': rules}),
      );
      final adapter = PromptAssistantProfileCloudSyncAdapter(storage);
      expect((await adapter.exportRecords().single).data, {'rules': rules});
      final restored = PortableSyncRecord(
        adapterId: adapter.id,
        id: 'user-rules',
        kind: 'profile',
        data: const {'rules': []},
      );
      await adapter.apply([restored]);
      expect(
        jsonDecode(
          storage.getSetting<String>(StorageKeys.promptAssistantConfigJson)!,
        ),
        {'providers': providers, 'rules': []},
      );
    },
  );

  test('registry finishes every preflight before any mutation', () async {
    final first = _TrackingAdapter('first');
    final second = _TrackingAdapter('second', reject: true);
    final registry = CloudSyncDataAdapterRegistry([first, second]);
    final records = [
      PortableSyncRecord(adapterId: 'first', id: 'a', kind: 'item'),
      PortableSyncRecord(adapterId: 'second', id: 'b', kind: 'item'),
    ];

    await expectLater(
      registry.apply(records),
      throwsA(isA<CloudSyncPreflightException>()),
    );
    expect(first.mutations, 0);
  });

  test('registry announces the first mutation after the last check', () async {
    final events = <String>[];
    final registry = CloudSyncDataAdapterRegistry([
      _TrackingAdapter('first', events: events),
      _TrackingAdapter('second', events: events),
      _TrackingAdapter('rejecting', events: events, reject: true),
    ]);
    PortableSyncRecord record(String adapterId) =>
        PortableSyncRecord(adapterId: adapterId, id: 'a', kind: 'item');
    Future<void> apply(List<String> adapterIds) => registry.apply(
      adapterIds.map(record),
      beforeWriting: (_) async => events.add('announced'),
    );

    await apply(['first', 'second']);
    expect(events, [
      'check first',
      'check second',
      'announced',
      'write first',
      'write second',
    ]);

    events.clear();
    await expectLater(
      apply(['first', 'rejecting']),
      throwsA(isA<CloudSyncPreflightException>()),
    );
    expect(events, ['check first', 'check rejecting']);
  });

  group('registry hands adapters their notes', () {
    late List<String> events;
    late CloudSyncDataAdapterRegistry registry;

    setUp(() {
      events = [];
      registry = CloudSyncDataAdapterRegistry(
        [
          _TrackingAdapter('plain', events: events),
          _NotingAdapter('first', events: events),
          _NotingAdapter('second', events: events),
          _NotingAdapter('inactive', events: events),
        ],
        activeAdapterIds: {'plain', 'first', 'second'},
      );
    });

    PortableSyncRecord record(String adapterId) =>
        PortableSyncRecord(adapterId: adapterId, id: 'item', kind: 'item');

    test('which they take after the last check of a write', () async {
      late Map<String, CloudSyncUndoNotes> taken;

      await registry.apply(
        [record('plain'), record('first')],
        beforeWriting: (notes) async {
          events.add('announced');
          taken = notes;
        },
      );

      expect(events, [
        'check plain',
        'check first',
        'note first',
        'announced',
        'write plain',
        'write first',
      ]);
      expect(taken, {
        'first': {
          'item': {'by': 'first'},
        },
      });
    });

    test('to undo it, even if none of its records is left', () async {
      await registry.rollback(
        [record('plain'), record('first')],
        undoNotes: {
          'first': const {},
          for (final id in ['second', 'inactive']) id: const {'item': {}},
        },
      );

      expect(events, [
        'write plain',
        'undo first [item] with []',
        'undo second [] with [item]',
      ]);
    });

    test('unless they were lost', () async {
      await registry.rollback([record('first')], undoNotes: null);

      expect(events, ['undo first [item] with null']);
    });

    test('for the last time when a write is over', () async {
      final isDone = await registry.discardKept(const {
        'first': {'item': {}},
      });
      await registry.discardKept(null);

      expect(isDone, isTrue);
      expect(events, [
        'discard first with [item]',
        'discard second with []',
        'discard inactive with []',
        for (final id in ['first', 'second', 'inactive']) 'discard $id with []',
      ]);
    });

    test('until all of them have deleted what they kept', () async {
      (registry.adapter('second')! as _NotingAdapter).isKeeping = true;

      expect(await registry.discardKept(null), isFalse);

      expect(events, [
        for (final id in ['first', 'second', 'inactive']) 'discard $id with []',
      ]);
    });
  });

  test('registry matches records only where all of them are known', () async {
    final events = <String>[];
    final registry = CloudSyncDataAdapterRegistry([
      _TrackingAdapter('plain', events: events),
      _MatchingAdapter('matching', events: events),
    ]);

    final exported = await registry.exportRecords().toList();
    expect(events, ['check plain', 'validate matching', 'check matching']);

    events.clear();
    await registry.validateSnapshot(exported);
    expect(events, ['validate matching']);

    events.clear();
    await registry.apply(exported);
    expect(events, ['check matching', 'write matching']);
  });

  test('registry never refuses a rollback', () async {
    final adapter = _TrackingAdapter('rejecting', reject: true);
    final registry = CloudSyncDataAdapterRegistry([adapter]);

    await registry.rollback([
      PortableSyncRecord(adapterId: 'rejecting', id: 'a', kind: 'item'),
    ], undoNotes: null);

    expect(adapter.mutations, 1);
  });

  test(
    'registry refreshes applied adapter state after every mutation',
    () async {
      final first = _TrackingAdapter('first');
      final second = _TrackingAdapter('second');
      Set<String>? refreshed;
      final registry = CloudSyncDataAdapterRegistry([
        first,
        second,
      ], afterApply: (adapterIds) async => refreshed = adapterIds);

      await registry.apply([
        PortableSyncRecord(adapterId: 'first', id: 'a', kind: 'item'),
        PortableSyncRecord(adapterId: 'second', id: 'b', kind: 'item'),
      ]);

      expect(refreshed, {'first', 'second'});
      expect(first.mutations, 1);
      expect(second.mutations, 1);
    },
  );

  test('secret-looking fields are rejected recursively', () async {
    final adapter = _TrackingAdapter('safe');
    final record = PortableSyncRecord(
      adapterId: 'safe',
      id: 'record',
      kind: 'item',
      data: const {
        'nested': {'apiKey': 'must-not-sync'},
      },
    );
    await expectLater(
      adapter.preflight([record]),
      throwsA(isA<CloudSyncPreflightException>()),
    );
  });

  test('registry preflights every exported record before capture', () async {
    final adapter = _ExportingAdapter([
      PortableSyncRecord(
        adapterId: 'exporter',
        id: 'safe',
        kind: 'item',
        data: const {
          'nested': {'label': 'safe'},
        },
      ),
    ]);
    final records = await CloudSyncDataAdapterRegistry([
      adapter,
    ]).exportRecords().toList();

    expect(records, hasLength(1));
    expect(adapter.preflights, 1);
  });

  test('registry rejects nested secrets even for a permissive adapter', () {
    final adapter = _PermissiveExportAdapter(
      PortableSyncRecord(
        adapterId: 'permissive',
        id: 'unsafe',
        kind: 'item',
        data: const {
          'accounts': [
            {
              'profile': {'password': 'must-not-upload'},
            },
          ],
        },
      ),
    );

    expect(
      CloudSyncDataAdapterRegistry([adapter]).exportRecords().toList(),
      throwsA(isA<CloudSyncPreflightException>()),
    );
  });

  test('settings adapter uses an explicit allowlist and round-trips', () async {
    final directory = await Directory.systemTemp.createTemp('sync-settings-');
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    await Hive.openBox<dynamic>(StorageKeys.settingsBox);
    final storage = LocalStorageService();
    final dlssState = DlssPresetState()
        .create('custom-texture', '质感预设')
        .withOptions(const DlssOptions(scale: 1, detail: 2));
    await storage.setSetting('dlss_options', jsonEncode(dlssState.toJson()));
    await storage.setSetting(StorageKeys.locale, 'ja');
    await storage.setSetting(StorageKeys.shareWatermark, true);
    await storage.setSetting(StorageKeys.accessToken, 'secret-token');
    await storage.setSetting(StorageKeys.imageSavePath, 'D:/private');
    await storage.setSetting(
      StorageKeys.watermarkConfigV1,
      const WatermarkSettings(enabled: true).encode(),
    );
    await storage.setSetting(
      StorageKeys.watermarkLogoPathV1,
      'D:/private/logo.png',
    );
    final adapter = SettingsCloudSyncAdapter(storage);

    final records = await adapter.exportRecords().toList();
    expect(records.map((record) => record.id), contains(StorageKeys.locale));
    expect(
      records.map((record) => record.id),
      isNot(contains(StorageKeys.accessToken)),
    );
    expect(
      records.map((record) => record.id),
      isNot(contains(StorageKeys.imageSavePath)),
    );
    expect(
      records.map((record) => record.id),
      contains(StorageKeys.watermarkConfigV1),
    );
    expect(
      records.map((record) => record.id),
      isNot(contains(StorageKeys.watermarkLogoPathV1)),
    );
    expect(records.every((record) => record.resource == null), isTrue);

    await storage.setSetting(StorageKeys.locale, 'en');
    await storage.setSetting(StorageKeys.shareWatermark, false);
    await storage.deleteSetting('dlss_options');
    await storage.deleteSetting(StorageKeys.watermarkConfigV1);
    await adapter.apply(records);
    final dlssRestored = DlssPresetState.fromJson(
      jsonDecode(storage.getSetting<String>('dlss_options')!)
          as Map<String, dynamic>,
    );
    expect(dlssRestored.toJson(), dlssState.toJson());
    expect(dlssRestored.modified, isTrue);
    expect(storage.getSetting<String>(StorageKeys.locale), 'ja');
    expect(storage.getSetting<bool>(StorageKeys.shareWatermark), isTrue);
    expect(
      WatermarkSettings.decode(
        storage.getSetting<String>(StorageKeys.watermarkConfigV1),
      ).settings.enabled,
      isTrue,
    );
  });

  test('portable preferences and explicit exclusions stay classified', () {
    expect(portableSettingKeys, contains(StorageKeys.themeType));
    expect(portableSettingKeys, contains(StorageKeys.themeMode));
    expect(portableSettingKeys, contains(StorageKeys.lightThemeType));
    expect(portableSettingKeys, contains(StorageKeys.darkThemeType));
    expect(portableSettingKeys, contains(StorageKeys.defaultModel));
    expect(portableSettingKeys, contains(StorageKeys.imageModelMode));
    expect(portableSettingKeys, contains(StorageKeys.shareWatermark));
    expect(portableSettingKeys, contains(StorageKeys.watermarkConfigV1));
    expect(portableSettingKeys, contains(StorageKeys.imageSaveFolderTemplate));
    expect(
      portableSettingKeys,
      contains(StorageKeys.imageSaveFileNameTemplate),
    );
    // The gallery root is a device path and never leaves this machine.
    expect(portableSettingKeys, isNot(contains(StorageKeys.imageSavePath)));
    // Redaction remains local-only, including its original-file associations.
    expect(portableSettingKeys, isNot(contains(StorageKeys.mosaicConfigV1)));
    expect(
      portableSettingKeys,
      isNot(contains(StorageKeys.mosaicDerivativeRegistryV1)),
    );
    expect(
      portableSettingKeys,
      isNot(contains(StorageKeys.watermarkLogoPathV1)),
    );
    expect(
      portableSettingKeys,
      contains(StorageKeys.autocompleteOpenOnTagClick),
    );
    expect(
      portableSettingKeys,
      isNot(contains(StorageKeys.quickTagCloudBrowsingFiltersV1)),
    );
    expect(
      portableOnlineGallerySettingKeys,
      contains(StorageKeys.quickTagCloudBrowsingFiltersV1),
    );
    expect(
      portableOnlineGallerySettingKeys,
      contains(StorageKeys.quickTagCloudContentAccessV1),
    );
    expect(portableSettingKeys, isNot(contains(StorageKeys.proxyManualHost)));
    expect(portableSettingKeys, isNot(contains(StorageKeys.comfyuiServerUrl)));
    expect(
      portableSettingKeys,
      isNot(contains(StorageKeys.vibeLibrarySavePath)),
    );
    expect(
      portableSettingKeys,
      isNot(contains(StorageKeys.onnxTaggerModelDirectory)),
    );
    // MCP 服务器端口、令牌与权限模式绑定本机，跨设备同步会互相踢掉端口。
    // 聊天停靠方式、分栏尺寸与浮窗几何取决于本机窗口，同步到别的设备会错位。
    // 元数据导入对话框记住的勾选、粘贴多角色时记住的导入方式只留在本机。
    for (final key in const [
      StorageKeys.metadataImportLastSelection,
      StorageKeys.pasteCharacterImportMode,
      StorageKeys.mcpServerEnabled,
      StorageKeys.mcpServerPort,
      StorageKeys.mcpServerPermissionMode,
      StorageKeys.mcpServerToken,
      StorageKeys.rightPanelTab,
      StorageKeys.agentChatDockMode,
      StorageKeys.agentChatDockFoldedPane,
      StorageKeys.agentChatDockStackedChatFraction,
      StorageKeys.agentChatDockSideBySideChatWidth,
      StorageKeys.agentChatFloatingEnabled,
      StorageKeys.agentChatFloatingVisible,
      StorageKeys.agentChatFloatingRect,
    ]) {
      expect(portableSettingKeys, isNot(contains(key)), reason: key);
      expect(portablePromptSettingKeys, isNot(contains(key)), reason: key);
      expect(
        portableOnlineGallerySettingKeys,
        isNot(contains(key)),
        reason: key,
      );
    }
  });

  test('settings adapter applies only currently selected groups', () async {
    final directory = await Directory.systemTemp.createTemp(
      'sync-selected-settings-',
    );
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    await Hive.openBox<dynamic>(StorageKeys.settingsBox);
    final storage = LocalStorageService();
    await storage.setSetting(
      StorageKeys.quickTagCloudBrowsingFiltersV1,
      'local-filter',
    );
    final adapter = SettingsCloudSyncAdapter(
      storage,
      includeOnlineGallerySettings: false,
    );

    await adapter.apply([
      PortableSyncRecord(
        adapterId: 'portable-settings',
        id: StorageKeys.locale,
        kind: 'setting',
        data: {'key': StorageKeys.locale, 'value': 'ja'},
      ),
      PortableSyncRecord(
        adapterId: 'portable-settings',
        id: StorageKeys.quickTagCloudBrowsingFiltersV1,
        kind: 'setting',
        data: {
          'key': StorageKeys.quickTagCloudBrowsingFiltersV1,
          'value': 'remote-filter',
        },
      ),
    ]);

    expect(storage.getSetting<String>(StorageKeys.locale), 'ja');
    expect(
      storage.getSetting<String>(StorageKeys.quickTagCloudBrowsingFiltersV1),
      'local-filter',
    );
  });

  test(
    'unified blacklist includes tombstones but excludes backend state',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'sync-blacklist-',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      await Hive.openBox<dynamic>(StorageKeys.settingsBox);
      final repository = OnlineGalleryBlacklistRepository(
        LocalStorageService(),
      );
      await repository.save(
        GalleryBlacklistStore(
          revision: 4,
          desiredTags: const {'keep'},
          tombstones: const {'removed'},
          pendingRemoteDeletions: const {'backend-queue'},
          remoteSnapshots: {
            'account': GalleryBlacklistRemoteSnapshot(
              accountKey: 'account',
              rules: const ['remote'],
              lastSyncAt: DateTime.utc(2025),
            ),
          },
        ),
      );
      final adapter = GalleryBlacklistCloudSyncAdapter(repository);
      final record = (await adapter.exportRecords().toList()).single;

      expect(record.data['desiredTags'], ['keep']);
      expect(record.data['tombstones'], ['removed']);
      expect(record.data, isNot(contains('remoteSnapshots')));
      expect(record.data, isNot(contains('pendingRemoteDeletions')));
      expect(record.data.toString(), isNot(contains('account')));
    },
  );
}

class _ExportingAdapter extends _TrackingAdapter {
  _ExportingAdapter(this.records) : super('exporter');

  final List<PortableSyncRecord> records;

  @override
  Stream<PortableSyncRecord> exportRecords() => Stream.fromIterable(records);
}

class _PermissiveExportAdapter implements CloudSyncDataAdapter {
  _PermissiveExportAdapter(this.record);

  final PortableSyncRecord record;

  @override
  String get id => 'permissive';

  @override
  Stream<PortableSyncRecord> exportRecords() => Stream.value(record);

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {}

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {}
}
