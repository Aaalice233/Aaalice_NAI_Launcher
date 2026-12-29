import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/skill_catalog.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter.dart';
import 'package:nai_launcher/data/cloud_sync/portable_sync_record.dart';
import 'package:nai_launcher/data/models/agent/agent_settings.dart';

void main() {
  group('Agent system prompt backup', () {
    test(
      'round-trips only the custom prompt and preserves local settings',
      () async {
        final source = _MemoryStorage();
        await source.setSetting(
          StorageKeys.agentSettingsJson,
          const AgentSettings(
            chat: AgentChatConfig(
              customSystemPrompt: 'Backed up instruction',
              webAccessEnabled: true,
            ),
            skillEnabledOverrides: {'local-skill': false},
          ).encode(),
        );
        final record = (await AgentSystemPromptCloudSyncAdapter(
          source,
        ).exportRecords().toList()).single;
        expect(record.data['version'], 1);
        expect(record.data['customSystemPrompt'], 'Backed up instruction');
        expect(record.data, isNot(contains('modelReference')));
        expect(record.data, isNot(contains('webAccessEnabled')));
        expect(record.data.toString(), isNot(contains('local-skill')));

        final target = _MemoryStorage();
        await target.setSetting(
          StorageKeys.agentSettingsJson,
          const AgentSettings(
            chat: AgentChatConfig(
              customSystemPrompt: 'Old instruction',
              webAccessEnabled: false,
            ),
            skillEnabledOverrides: {'keep-local': false},
          ).encode(),
        );
        await AgentSystemPromptCloudSyncAdapter(target).apply([record]);
        final restored = AgentSettings.decode(
          target.values[StorageKeys.agentSettingsJson]! as String,
        );
        expect(restored.chat.customSystemPrompt, 'Backed up instruction');
        expect(restored.chat.webAccessEnabled, isFalse);
        expect(restored.skillEnabledOverrides, {'keep-local': false});
      },
    );

    test(
      'round-trips a versioned append or override field when present',
      () async {
        final source = _MemoryStorage();
        final sourceDocument = const AgentSettings().toJson();
        final sourceChat = Map<String, dynamic>.from(
          sourceDocument['chat']! as Map,
        );
        sourceChat['customSystemPrompt'] = 'Future mode prompt';
        sourceChat['systemPromptMode'] = 'override';
        sourceDocument['chat'] = sourceChat;
        await source.setSetting(
          StorageKeys.agentSettingsJson,
          jsonEncode(sourceDocument),
        );

        final sourceAdapter = AgentSystemPromptCloudSyncAdapter(source);
        final record = (await sourceAdapter.exportRecords().toList()).single;
        await sourceAdapter.preflight([record]);
        expect(record.data['version'], 1);
        expect(record.data['systemPromptMode'], 'override');

        final target = _MemoryStorage();
        final targetDocument = const AgentSettings().toJson();
        final targetChat = Map<String, dynamic>.from(
          targetDocument['chat']! as Map,
        )..['systemPromptMode'] = 'append';
        targetDocument['chat'] = targetChat;
        await target.setSetting(
          StorageKeys.agentSettingsJson,
          jsonEncode(targetDocument),
        );
        final targetAdapter = AgentSystemPromptCloudSyncAdapter(target);
        await targetAdapter.preflight([record]);
        await targetAdapter.apply([record]);

        final restored =
            jsonDecode(target.values[StorageKeys.agentSettingsJson]! as String)
                as Map<String, dynamic>;
        final restoredChat = restored['chat']! as Map<String, dynamic>;
        expect(restoredChat['customSystemPrompt'], 'Future mode prompt');
        expect(restoredChat['systemPromptMode'], 'override');
      },
    );

    test(
      'old snapshots without Agent records leave local settings intact',
      () async {
        final storage = _MemoryStorage();
        await storage.setSetting(
          StorageKeys.agentSettingsJson,
          const AgentSettings(
            chat: AgentChatConfig(customSystemPrompt: 'Keep me'),
          ).encode(),
        );

        await AgentSystemPromptCloudSyncAdapter(storage).apply(const []);

        expect(
          AgentSettings.decode(
            storage.values[StorageKeys.agentSettingsJson]! as String,
          ).chat.customSystemPrompt,
          'Keep me',
        );
      },
    );
  });

  group('Agent Skill backup', () {
    late Directory temp;
    late Directory sourceRoot;
    late Directory restoreRoot;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('agent-skill-sync-');
      sourceRoot = Directory('${temp.path}/source')
        ..createSync(recursive: true);
      restoreRoot = Directory('${temp.path}/restore')
        ..createSync(recursive: true);
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test(
      'archives only selected Skills with complete folder contents',
      () async {
        final first = await _createSkill(
          sourceRoot,
          'first-skill',
          body: 'First body',
          resource: 'script content',
        );
        final second = await _createSkill(
          sourceRoot,
          'second-skill',
          body: 'Second body',
        );
        final adapter = AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: sourceRoot.path),
          ],
          localEntries: [first, second],
          selectedSkillIds: {first.backupId},
        );

        final records = await adapter.exportRecords().toList();

        expect(records.map((record) => record.id), [
          'selection',
          'workspace:first-skill',
        ]);
        expect(records.last.data['source'], 'workspace');
        expect(records.last.resource, isNotNull);

        final restoreAdapter = AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: restoreRoot.path),
          ],
          localEntries: const [],
          selectedSkillIds: const {},
        );
        await restoreAdapter.preflight(records);
        await restoreAdapter.apply(records);

        expect(
          File('${restoreRoot.path}/first-skill/SKILL.md').readAsStringSync(),
          contains('First body'),
        );
        expect(
          File(
            '${restoreRoot.path}/first-skill/scripts/helper.txt',
          ).readAsStringSync(),
          'script content',
        );
        expect(
          Directory('${restoreRoot.path}/second-skill').existsSync(),
          isFalse,
        );
      },
    );

    test('blocks a non-directory conflict without overwriting', () async {
      final remoteEntry = await _createSkill(
        sourceRoot,
        'shared-skill',
        body: 'Remote body',
      );
      final remoteAdapter = AgentSkillsCloudSyncAdapter(
        roots: [
          SkillRoot(source: SkillSource.workspace, path: sourceRoot.path),
        ],
        localEntries: [remoteEntry],
        selectedSkillIds: {remoteEntry.backupId},
      );
      final records = await remoteAdapter.exportRecords().toList();

      final localFile = File('${restoreRoot.path}/shared-skill');
      await localFile.writeAsString('Local file must survive');
      final restoreAdapter = AgentSkillsCloudSyncAdapter(
        roots: [
          SkillRoot(source: SkillSource.workspace, path: restoreRoot.path),
        ],
        localEntries: const [],
        selectedSkillIds: const {},
      );

      await expectLater(
        restoreAdapter.apply(records),
        throwsA(isA<CloudSyncPreflightException>()),
      );
      expect(localFile.readAsStringSync(), 'Local file must survive');
    });

    test(
      'remote selection replaces a directory through transactional installer',
      () async {
        final remoteEntry = await _createSkill(
          sourceRoot,
          'shared-skill',
          body: 'Remote body wins',
        );
        final remoteAdapter = AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: sourceRoot.path),
          ],
          localEntries: [remoteEntry],
          selectedSkillIds: {remoteEntry.backupId},
        );
        final records = await remoteAdapter.exportRecords().toList();
        final localEntry = await _createSkill(
          restoreRoot,
          'shared-skill',
          body: 'Local body',
        );
        final restoreAdapter = AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: restoreRoot.path),
          ],
          localEntries: [localEntry],
          selectedSkillIds: const {},
        );

        await restoreAdapter.apply(records);

        expect(
          File('${restoreRoot.path}/shared-skill/SKILL.md').readAsStringSync(),
          contains('Remote body wins'),
        );
      },
    );

    test(
      'preflight never recovers an interrupted install transaction',
      () async {
        final remoteEntry = await _createSkill(
          sourceRoot,
          'pending-skill',
          body: 'Remote body',
        );
        final records = await AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: sourceRoot.path),
          ],
          localEntries: [remoteEntry],
          selectedSkillIds: {remoteEntry.backupId},
        ).exportRecords().toList();
        final marker = File(
          '${restoreRoot.path}/.skill-import-pending/marker.txt',
        );
        await marker.parent.create(recursive: true);
        await marker.writeAsString('untouched');
        final restoreAdapter = AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: restoreRoot.path),
          ],
          localEntries: const [],
          selectedSkillIds: const {},
        );

        await expectLater(
          restoreAdapter.preflight(records),
          throwsA(isA<CloudSyncPreflightException>()),
        );
        expect(marker.readAsStringSync(), 'untouched');
      },
    );

    AgentSkillsCloudSyncAdapter adapterFor(
      Map<SkillSource, Directory> roots, {
      List<SkillCatalogEntry> entries = const [],
    }) => AgentSkillsCloudSyncAdapter(
      roots: [
        for (final MapEntry(key: source, value: root) in roots.entries)
          SkillRoot(source: source, path: root.path),
      ],
      localEntries: entries,
      selectedSkillIds: {for (final entry in entries) entry.backupId},
    );

    Future<List<PortableSyncRecord>> backupOf(
      List<SkillCatalogEntry> entries,
    ) => adapterFor({
      for (final entry in entries) entry.source: sourceRoot,
    }, entries: entries).exportRecords().toList();

    test('needs a complete backup but accepts parts of it', () async {
      final [selection, first, second] = await backupOf([
        await _createSkill(sourceRoot, 'first-skill', body: 'First'),
        await _createSkill(sourceRoot, 'second-skill', body: 'Second'),
      ]);
      final adapter = adapterFor({SkillSource.workspace: restoreRoot});

      await adapter.validateSnapshot([selection, first, second]);
      await adapter.validateSnapshot([
        for (final record in [selection, first])
          PortableSyncRecord(
            adapterId: record.adapterId,
            id: record.id,
            kind: record.kind,
            deleted: true,
          ),
      ]);
      for (final incomplete in [
        [selection, first],
        [first, second],
      ]) {
        await expectLater(
          adapter.validateSnapshot(incomplete),
          throwsA(isA<CloudSyncPreflightException>()),
        );
      }

      await adapter.preflight([second]);
      await adapter.apply([second]);
      expect(
        File('${restoreRoot.path}/second-skill/SKILL.md').readAsStringSync(),
        contains('Second'),
      );
    });

    for (final folder in ['demo', 'collection/demo']) {
      test('leaves the same files in $folder alone, however encoded', () async {
        final [_, skill] = await backupOf([
          await _createSkill(
            sourceRoot,
            'demo',
            body: 'Same',
            resource: 'Same',
          ),
        ]);
        final installed = await _createSkill(
          Directory('${restoreRoot.path}/$folder').parent,
          'demo',
          body: 'Same',
          resource: 'Same',
        );
        final manifest = File(installed.skill.filePath)
          ..setLastModifiedSync(DateTime.utc(2020));
        final adapter = adapterFor(
          {SkillSource.workspace: restoreRoot},
          entries: [installed],
        );
        final incoming = [await _reencoded(skill)];

        await adapter.preflight(incoming);
        await adapter.apply(incoming);
        await adapter.rollback(incoming);

        expect(manifest.lastModifiedSync().toUtc(), DateTime.utc(2020));
        expect(restoreRoot.listSync(), hasLength(1));
      });
    }

    test('a rollback replaces nothing that a pull refuses to', () async {
      final backup = await backupOf([
        for (final name in ['single-file', 'occupied', 'elsewhere'])
          await _createSkill(sourceRoot, name, body: 'Backup'),
      ]);
      final singleFile = File('${restoreRoot.path}/single-file.md');
      await singleFile.writeAsString(
        '---\nname: single-file\ndescription: Local\n---\nLocal\n',
      );
      final occupied = File('${restoreRoot.path}/occupied');
      await occupied.writeAsString('Local');

      await adapterFor(
        {SkillSource.workspace: restoreRoot},
        entries: [_skillEntry('single-file', singleFile)],
      ).rollback(backup.where((it) => !it.id.contains('elsewhere')).toList());
      await adapterFor({SkillSource.piUser: restoreRoot}).rollback(backup);

      expect(restoreRoot.listSync(), hasLength(2));
      expect(singleFile.readAsStringSync(), contains('Local'));
      expect(occupied.readAsStringSync(), 'Local');
    });

    test('leaves pending imports of the settings page alone', () async {
      final userRoot = Directory('${temp.path}/user')..createSync();
      Directory pendingIn(Directory root) =>
          Directory('${root.path}/.skill-import-1')..createSync();
      final interrupted = pendingIn(restoreRoot);
      final importing = pendingIn(userRoot);
      final adapter = adapterFor({
        SkillSource.workspace: restoreRoot,
        SkillSource.piUser: userRoot,
      });

      await adapter.exportRecords().drain<void>();

      expect(interrupted.existsSync(), isFalse);
      expect(importing.existsSync(), isTrue);

      final backup = await backupOf([
        await _createSkill(
          sourceRoot,
          'user-skill',
          body: 'Backup',
          source: SkillSource.piUser,
        ),
      ]);
      await expectLater(
        adapter.rollback(backup),
        throwsA(isA<CloudSyncPreflightException>()),
      );
      expect(importing.existsSync(), isTrue);

      importing.deleteSync();
      await adapter.rollback(backup);
      expect(
        File('${userRoot.path}/user-skill/SKILL.md').readAsStringSync(),
        contains('Backup'),
      );
    });
  });
}

Future<SkillCatalogEntry> _createSkill(
  Directory root,
  String name, {
  required String body,
  String? resource,
  SkillSource source = SkillSource.workspace,
}) async {
  final directory = Directory('${root.path}/$name')
    ..createSync(recursive: true);
  final manifest = File('${directory.path}/SKILL.md');
  await manifest.writeAsString(
    '---\nname: $name\ndescription: Test $name\n---\n$body\n',
  );
  if (resource != null) {
    final file = File('${directory.path}/scripts/helper.txt');
    await file.parent.create(recursive: true);
    await file.writeAsString(resource);
  }
  return _skillEntry(name, manifest, source: source);
}

SkillCatalogEntry _skillEntry(
  String name,
  File manifest, {
  SkillSource source = SkillSource.workspace,
}) => SkillCatalogEntry(
  id: name,
  skill: HarnessSkill(
    name: name,
    description: 'Test $name',
    content: '',
    filePath: manifest.path,
  ),
  source: source,
  safePath: '${source.name}:/$name/SKILL.md',
  enabled: true,
);

/// The same files as another version of the zip library would encode them.
Future<PortableSyncRecord> _reencoded(PortableSyncRecord skill) async {
  final resource = skill.resource!;
  final bytes = Uint8List.fromList(
    await resource.openRead().expand((chunk) => chunk).toList(),
  );
  // Modification time in the header of the first file.
  bytes[10] ^= 1;
  return PortableSyncRecord(
    adapterId: skill.adapterId,
    id: skill.id,
    kind: skill.kind,
    data: skill.data,
    resource: PortableSyncResource(
      relativePath: resource.relativePath,
      mediaType: resource.mediaType,
      length: bytes.length,
      openRead: () => Stream.value(bytes),
    ),
  );
}

class _MemoryStorage extends LocalStorageService {
  final values = <String, Object?>{};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      (values[key] as T?) ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    values[key] = value;
  }
}
