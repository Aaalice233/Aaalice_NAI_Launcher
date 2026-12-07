import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/data/datasources/local/pool_cache_service.dart';
import 'package:nai_launcher/data/datasources/local/tag_group_cache_service.dart';
import 'package:nai_launcher/data/models/prompt/pool_post.dart';
import 'package:nai_launcher/data/models/prompt/tag_group.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveDir;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp(
      'tag_group_and_pool_cache_service_test_',
    );
    Hive.init(hiveDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (await hiveDir.exists()) {
      await hiveDir.delete(recursive: true);
    }
  });

  TagGroup makeGroup(
    String title, {
    List<String> children = const [],
    List<TagGroupEntry>? tags,
  }) {
    return TagGroup(
      id: title.hashCode & 0x7fffffff,
      title: title,
      displayName: TagGroup.titleToDisplayName(title),
      childGroupTitles: children,
      tags:
          tags ??
          const [
            TagGroupEntry(
              name: 'blonde_hair',
              postCount: 12000,
              hasPostCount: true,
            ),
            TagGroupEntry(
              name: 'silver_hair',
              postCount: 500,
              hasPostCount: true,
            ),
          ],
      originalTagCount: 2,
      lastUpdated: DateTime.utc(2026, 8, 26),
    );
  }

  List<PoolPost> makePosts(int count, {int startId = 1}) {
    return [
      for (var i = 0; i < count; i++)
        PoolPost(
          postId: startId + i,
          generalTags: ['tag_${startId + i}', 'solo'],
        ),
    ];
  }

  group('TagGroupCacheService lazy storage', () {
    const boxName = 'tag_group_full_cache';

    void expectLazyBoxOpen() {
      expect(Hive.isBoxOpen(boxName), isTrue);
      expect(() => Hive.box<dynamic>(boxName), throwsA(isA<HiveError>()));
      expect(Hive.lazyBox<dynamic>(boxName).isOpen, isTrue);
    }

    test(
      'opens lazily, migrates legacy eager Box records, and retains zero memory map',
      () async {
        const legacyTitle = 'tag_group:hair_color';
        final legacyGroup = makeGroup(legacyTitle);
        final legacyKey = 'group_${base64Url.encode(utf8.encode(legacyTitle))}';

        // Simulate an older build writing through an eager Hive.openBox.
        final legacyBox = await Hive.openBox<dynamic>(boxName);
        await legacyBox.put(legacyKey, jsonEncode(legacyGroup.toJson()));
        await legacyBox.close();

        final service = TagGroupCacheService();
        addTearDown(service.close);

        await service.init();
        expect(service.isInitialized, isTrue);
        expectLazyBoxOpen();

        expect(service.hasCached(legacyTitle), isTrue);
        expect(await service.hasCachedAsync(legacyTitle), isTrue);

        final loaded = await service.getTagGroup(legacyTitle);
        expect(loaded, isNotNull);
        expect(loaded!.title, legacyTitle);
        expect(loaded.tags.map((t) => t.name), ['blonde_hair', 'silver_hair']);

        // Write and read many groups; verify no in-memory map accumulates entries.
        final batch = <String, TagGroup>{
          for (var i = 0; i < 40; i++)
            'tag_group:group_$i': makeGroup('tag_group:group_$i'),
        };
        await service.saveTagGroups(batch);
        final all = await service.getAllCachedGroups();
        expect(all, hasLength(41));

        final stats = await service.getCacheStats();
        expect(stats['groupCount'], 41);
        expect(stats['totalTags'], 82);
        expect(stats['memoryCacheSize'], 0);
        expect(service.getFilteredTagCount(legacyTitle, 0), isNull);
        expect(service.getFilteredTagCounts([legacyTitle], 0), isEmpty);
        expect(service.getFilteredTags(legacyTitle, 0), isNull);
        expectLazyBoxOpen();

        await service.removeTagGroup(legacyTitle);
        expect(service.hasCached(legacyTitle), isFalse);
        expect(await service.getTagGroup(legacyTitle), isNull);

        await service.clearCache();
        expect((await service.getCacheStats())['groupCount'], 0);
      },
    );

    test(
      'computes recursive filtered counts lazily with cycle protection',
      () async {
        final service = TagGroupCacheService();
        addTearDown(service.close);

        await service.saveTagGroup(
          'tag_group:root',
          makeGroup(
            'tag_group:root',
            children: const ['tag_group:child'],
            tags: const [
              TagGroupEntry(name: 'a', postCount: 1000, hasPostCount: true),
              TagGroupEntry(name: 'b', postCount: 10, hasPostCount: true),
            ],
          ),
        );
        await service.saveTagGroup(
          'tag_group:child',
          makeGroup(
            'tag_group:child',
            children: const ['tag_group:root'],
            tags: const [
              TagGroupEntry(name: 'c', postCount: 500, hasPostCount: true),
              TagGroupEntry(name: 'd', postCount: 5, hasPostCount: true),
            ],
          ),
        );

        final counts = await service.getFilteredTagCountsAsync(
          const ['tag_group:root'],
          100,
          includeChildren: true,
        );
        expect(counts, {'tag_group:root': 2});
      },
    );
  });

  group('PoolCacheService lazy storage', () {
    const boxName = 'pool_full_cache';

    void expectLazyBoxOpen() {
      expect(Hive.isBoxOpen(boxName), isTrue);
      expect(() => Hive.box<dynamic>(boxName), throwsA(isA<HiveError>()));
      expect(Hive.lazyBox<dynamic>(boxName).isOpen, isTrue);
    }

    test(
      'opens lazily, migrates legacy eager Box records, and avoids unbounded map retention',
      () async {
        final legacyEntry = PoolCacheEntry(
          poolId: 42,
          poolName: 'Legacy Pool',
          posts: makePosts(4, startId: 100),
          totalPostCount: 4,
          lastSyncedAt: DateTime.utc(2026, 8, 26),
        );

        // Simulate an older build writing through an eager Hive.openBox.
        final legacyBox = await Hive.openBox<dynamic>(boxName);
        await legacyBox.put('pool_42', jsonEncode(legacyEntry.toJson()));
        // Also seed a v1 format record to verify needsResync compatibility.
        await legacyBox.put(
          'pool_7',
          jsonEncode({
            'poolId': 7,
            'poolName': 'V1 Pool',
            'postCount': 3,
            'lastSyncedAt': DateTime.utc(2026, 8, 26).toIso8601String(),
            'version': 1,
          }),
        );
        await legacyBox.close();

        final service = PoolCacheService();
        addTearDown(service.close);

        await service.init();
        expect(service.isInitialized, isTrue);
        expectLazyBoxOpen();

        expect(service.hasCached(42), isTrue);
        expect(await service.hasCachedAsync(42), isTrue);
        expect(await service.needsResync(42), isFalse);
        expect(await service.needsResync(7), isTrue);

        // Matches RandomPromptGenerator: await getPool(id) then sync getRandomPosts(id, ...).
        final loaded = await service.getPool(42);
        expect(loaded, isNotNull);
        expect(loaded!.poolName, 'Legacy Pool');
        final sampled = service.getRandomPosts(42, 2, Random(1));
        expect(sampled, hasLength(2));
        expect(sampled.map((p) => p.postId).toSet(), hasLength(2));
        expect(service.getRandomPost(42, Random(1)), isNotNull);

        // Saving and reading many pools never retains more than the single active handoff slot.
        for (var id = 100; id < 130; id++) {
          await service.savePoolPosts(id, 'Pool $id', makePosts(3), 3);
        }
        final all = await service.getAllCachedPools();
        expect(all, hasLength(32));

        final statsBeforeRelease = await service.getCacheStats();
        expect(statsBeforeRelease['poolCount'], 32);
        expect(statsBeforeRelease['memoryCacheSize'], lessThanOrEqualTo(1));

        // Memory pressure releases even the single transient handoff slot.
        PoolCacheService.clearActiveTransientEntries();
        final statsAfterRelease = await service.getCacheStats();
        expect(statsAfterRelease['memoryCacheSize'], 0);
        expect(service.getRandomPosts(42, 2, Random(1)), isEmpty);

        // Lazy async reads still work cleanly after releasing transient memory.
        final asyncPosts = await service.getRandomPostsAsync(42, 2, Random(2));
        expect(asyncPosts, hasLength(2));
        expectLazyBoxOpen();

        await service.removePool(42);
        expect(service.hasCached(42), isFalse);
        expect(await service.getPool(42), isNull);

        await service.clearCache();
        expect((await service.getCacheStats())['poolCount'], 0);
      },
    );
  });
}
