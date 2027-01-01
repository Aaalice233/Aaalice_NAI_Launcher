import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/skill_archive_service.dart';
import 'package:nai_launcher/core/agent/skill_catalog.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter.dart';
import 'package:nai_launcher/data/cloud_sync/portable_sync_record.dart';
import 'package:nai_launcher/data/models/agent/agent_settings.dart';
import 'package:path/path.dart' as p;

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
      restoreRoot = Directory(p.join(temp.path, 'restore'))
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
        await _createSkill(sourceRoot, 'second-skill', body: 'Second body');
        final adapter = AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: sourceRoot.path),
          ],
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
        selectedSkillIds: {remoteEntry.backupId},
      );
      final records = await remoteAdapter.exportRecords().toList();

      final localFile = File('${restoreRoot.path}/shared-skill');
      await localFile.writeAsString('Local file must survive');
      final restoreAdapter = AgentSkillsCloudSyncAdapter(
        roots: [
          SkillRoot(source: SkillSource.workspace, path: restoreRoot.path),
        ],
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
          selectedSkillIds: {remoteEntry.backupId},
        );
        final records = await remoteAdapter.exportRecords().toList();
        await _createSkill(restoreRoot, 'shared-skill', body: 'Local body');
        final restoreAdapter = AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: restoreRoot.path),
          ],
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
          selectedSkillIds: {remoteEntry.backupId},
        ).exportRecords().toList();
        final marker = File(
          '${restoreRoot.path}/.skill-import-pending/transaction.json',
        );
        await marker.parent.create(recursive: true);
        await marker.writeAsString('untouched');
        final restoreAdapter = AgentSkillsCloudSyncAdapter(
          roots: [
            SkillRoot(source: SkillSource.workspace, path: restoreRoot.path),
          ],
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
        await adapter.undo(incoming, null);

        expect(manifest.lastModifiedSync().toUtc(), DateTime.utc(2020));
        expect(restoreRoot.listSync(), hasLength(1));
      });
    }

    test('a rollback replaces nothing that a pull refuses to', () async {
      final backup = await backupOf([
        for (final name in ['restore', 'occupied', 'elsewhere'])
          await _createSkill(sourceRoot, name, body: 'Backup'),
      ]);
      final singleFile = File('${restoreRoot.path}/single-file.md');
      await singleFile.writeAsString(
        '---\nname: restore\ndescription: Local\n---\nLocal\n',
      );
      final occupied = File('${restoreRoot.path}/occupied');
      await occupied.writeAsString('Local');

      await adapterFor(
        {SkillSource.workspace: restoreRoot},
        entries: [_skillEntry('restore', singleFile)],
      ).undo(backup.where((it) => !it.id.contains('elsewhere')).toList(), null);
      await adapterFor({SkillSource.piUser: restoreRoot}).undo(backup, null);

      expect(restoreRoot.listSync(), hasLength(2));
      expect(singleFile.readAsStringSync(), contains('Local'));
      expect(occupied.readAsStringSync(), 'Local');
    });

    test('notes only Skills that are not installed yet', () async {
      final incoming = await backupOf([
        for (final name in ['new', 'same', 'changed'])
          await _createSkill(sourceRoot, name, body: 'Backup'),
      ]);
      await _createSkill(restoreRoot, 'same', body: 'Backup');
      await _createSkill(restoreRoot, 'changed', body: 'Local');
      final adapter = adapterFor({SkillSource.workspace: restoreRoot});
      await adapter.preflight(incoming);

      final notes = await adapter.takeUndoNotes(incoming);

      expect(notes.keys, ['workspace:new']);
    });

    group('undoing a pull', () {
      late AgentSkillsCloudSyncAdapter adapter;
      late CloudSyncUndoNotes notes;
      late List<PortableSyncRecord> replaced;
      late Directory installed;

      setUp(() async {
        final [selection, skill] = await backupOf([
          await _createSkill(
            sourceRoot,
            'demo',
            body: 'Backup',
            resource: 'Backup',
          ),
        ]);
        adapter = adapterFor({SkillSource.workspace: restoreRoot});
        final incoming = [selection, skill];
        await adapter.preflight(incoming);
        notes = await adapter.takeUndoNotes(incoming);
        await adapter.apply(incoming);
        replaced = [
          for (final record in incoming)
            PortableSyncRecord(
              adapterId: record.adapterId,
              id: record.id,
              kind: record.kind,
              deleted: true,
            ),
        ];
        installed = Directory(p.join(restoreRoot.path, 'demo'));
      });

      File helper() => File(p.join(installed.path, 'scripts', 'helper.txt'));

      test('removes the Skill that it installed', () async {
        await adapter.undo(replaced, notes);
        await adapter.undo(replaced, notes);

        expect(restoreRoot.listSync(), isEmpty);
      });

      for (final MapEntry(key: edit, value: change)
          in <String, void Function()>{
            'a file was edited': () => helper().writeAsStringSync('Local'),
            'a file was edited and changed back': () =>
                helper().writeAsStringSync('Backup'),
            'a file was renamed': () =>
                helper().renameSync(p.join(installed.path, 'renamed.txt')),
            'a file was deleted': () => helper().deleteSync(),
            'a file was added': () => File(
              p.join(installed.path, 'scripts', 'added.txt'),
            ).writeAsStringSync('Local'),
            'a file that no backup may hold was added': () => File(
              p.join(installed.path, '.env'),
            ).writeAsStringSync('TOKEN=local'),
            'it is no Skill anymore': () =>
                File(p.join(installed.path, 'SKILL.md')).deleteSync(),
          }.entries) {
        test('leaves it installed if $edit since', () async {
          change();
          final files = {
            for (final file
                in installed.listSync(recursive: true).whereType<File>())
              file.path: file.readAsStringSync(),
          };

          await adapter.undo(replaced, notes);

          expect({
            for (final file
                in restoreRoot.listSync(recursive: true).whereType<File>())
              file.path: file.readAsStringSync(),
          }, files);
        });
      }

      group('where files only keep every other second', () {
        /// Does what FAT32 does to a time.
        void roundTimes() {
          for (final file
              in installed.listSync(recursive: true).whereType<File>()) {
            final time = file.lastModifiedSync().millisecondsSinceEpoch;
            file.setLastModifiedSync(
              DateTime.fromMillisecondsSinceEpoch(time ~/ 2000 * 2000),
            );
          }
        }

        test('removes the Skill that it installed', () async {
          roundTimes();

          await adapter.undo(replaced, notes);

          expect(restoreRoot.listSync(), isEmpty);
        });

        test('leaves it installed if a file was changed back since', () async {
          final written = helper().lastModifiedSync();
          helper().writeAsStringSync('Backup');
          final changed = helper().lastModifiedSync();
          expect(
            changed.difference(written),
            greaterThan(const Duration(seconds: 2)),
          );
          roundTimes();

          await adapter.undo(replaced, notes);

          expect(helper().existsSync(), isTrue);
        });
      });

      test('leaves it installed without the note about it', () async {
        await adapter.undo(replaced, null);
        await adapter.undo(replaced, const {});
        await adapter.undo(const [], notes);

        expect(helper().existsSync(), isTrue);
      });

      test('survives that its folder is not available anymore', () async {
        await adapterFor({
          SkillSource.piUser: restoreRoot,
        }).undo(replaced, notes);

        expect(helper().existsSync(), isTrue);
      });
    });

    for (final source in [SkillSource.workspace, SkillSource.piUser]) {
      test('a pull into ${source.name} is not stopped by folders that it '
          'cannot delete', () async {
        final mine = await _createSkill(
          restoreRoot,
          'changed',
          body: 'Mine',
          source: source,
        );
        final root = SkillRoot(source: source, path: restoreRoot.path);
        final [_, before] = await AgentSkillsCloudSyncAdapter(
          roots: [root],
          selectedSkillIds: {mine.backupId},
        ).exportRecords().toList();
        final incoming = await backupOf([
          for (final name in ['added', 'changed'])
            await _createSkill(
              sourceRoot,
              name,
              body: 'Theirs',
              source: source,
            ),
        ]);
        final added = incoming.firstWhere((it) => it.id.endsWith('added'));
        final adapter = AgentSkillsCloudSyncAdapter(
          roots: [root],
          selectedSkillIds: const {},
          archiveService: const _ArchiveServiceInUse(),
        );
        Map<String, String> installed() => {
          for (final name in ['added', 'changed'])
            if (File(p.join(restoreRoot.path, name, 'SKILL.md')) case final file
                when file.existsSync())
              name: file.readAsStringSync().split('\n').reversed.skip(1).first,
        };

        await adapter.preflight(incoming);
        final notes = await adapter.takeUndoNotes(incoming);
        await adapter.apply(incoming);
        expect(installed(), {'added': 'Theirs', 'changed': 'Theirs'});

        await adapter.undo([
          PortableSyncRecord(
            adapterId: added.adapterId,
            id: added.id,
            kind: added.kind,
            deleted: true,
          ),
          before,
        ], notes);
        expect(installed(), {'changed': 'Mine'});

        await adapter.preflight(incoming);
      });
    }

    test('leaves pending imports of the settings page alone', () async {
      final userRoot = Directory('${temp.path}/user')..createSync();
      Directory pendingIn(Directory root) {
        final folder = Directory('${root.path}/.skill-import-1')..createSync();
        File('${folder.path}/transaction.json').createSync();
        Directory('${folder.path}/backups').createSync();
        return folder;
      }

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
        adapter.undo(backup, null),
        throwsA(isA<CloudSyncPreflightException>()),
      );
      expect(importing.existsSync(), isTrue);

      importing.deleteSync(recursive: true);
      await adapter.undo(backup, null);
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

/// Cannot delete the folder of anything that it is done with.
class _ArchiveServiceInUse extends SkillArchiveService {
  const _ArchiveServiceInUse();

  void _leaveFolder(Directory targetDirectory) => Directory(
    p.join(targetDirectory.path, '.skill-import-1', 'backups'),
  ).createSync(recursive: true);

  @override
  Future<void> recoverInterruptedInstalls(Directory targetDirectory) async {}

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
    _leaveFolder(targetDirectory);
  }

  @override
  Future<void> uninstall({
    required Directory targetDirectory,
    required String name,
  }) async {
    await super.uninstall(targetDirectory: targetDirectory, name: name);
    _leaveFolder(targetDirectory);
  }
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
