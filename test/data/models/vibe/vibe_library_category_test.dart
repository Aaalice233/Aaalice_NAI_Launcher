import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_category.dart';

void main() {
  final now = DateTime(2026, 1, 1);

  VibeLibraryCategory cat(String id, String name, {String? parentId}) =>
      VibeLibraryCategory(
        id: id,
        name: name,
        parentId: parentId,
        createdAt: now,
      );

  group('VibeLibraryCategoryListExtension path & graph operations', () {
    test('buildPathLabelMap matches getPathString across deep trees, unnamed nodes, missing ancestors, and cycles', () {
      final categories = <VibeLibraryCategory>[
        cat('root', '风格'),
        cat('anime', '动漫', parentId: 'root'),
        cat('unnamed', '', parentId: 'anime'),
        cat('leaf', '赛博', parentId: 'unnamed'),
        cat('orphan', '孤儿', parentId: 'missing-parent'),
        cat('orphan-child', '孤儿子节点', parentId: 'orphan'),
        cat('cyc-a', '环A', parentId: 'cyc-b'),
        cat('cyc-b', '环B', parentId: 'cyc-a'),
        cat('cyc-child', '环下级', parentId: 'cyc-a'),
      ];

      final labelMap = categories.buildPathLabelMap();
      final customMap = categories.buildPathLabelMap(separator: ' > ');

      expect(labelMap['root'], '风格');
      expect(labelMap['anime'], '风格 / 动漫');
      expect(labelMap['unnamed'], '风格 / 动漫 / 未命名分类');
      expect(labelMap['leaf'], '风格 / 动漫 / 未命名分类 / 赛博');
      expect(labelMap['orphan'], '');
      expect(labelMap['orphan-child'], '');
      expect(labelMap['cyc-a'], '');
      expect(labelMap['cyc-b'], '');
      expect(labelMap['cyc-child'], '');
      expect(customMap['leaf'], '风格 > 动漫 > 未命名分类 > 赛博');

      for (final category in categories) {
        expect(
          labelMap[category.id],
          categories.getPathString(category.id),
          reason: 'mismatch for ${category.id}',
        );
        expect(
          customMap[category.id],
          categories.getPathString(category.id, separator: ' > '),
          reason: 'custom separator mismatch for ${category.id}',
        );
      }

      expect(
        categories.getPath('leaf').map((c) => c.id).toList(),
        ['root', 'anime', 'unnamed', 'leaf'],
      );
      expect(() => categories.getPath('orphan'), throwsArgumentError);
      expect(() => categories.getPath('cyc-a'), throwsStateError);
    });

    test('handles deep chains in linear time without stack issues or wrong ordering', () {
      final categories = <VibeLibraryCategory>[
        for (var i = 0; i < 200; i++)
          cat('c$i', 'Level$i', parentId: i == 0 ? null : 'c${i - 1}'),
      ];

      final map = categories.buildPathLabelMap(separator: '/');
      expect(map.length, 200);
      expect(map['c0'], 'Level0');
      expect(map['c199'], List.generate(200, (i) => 'Level$i').join('/'));
      expect(categories.getDescendantIds('c0').length, 199);
      expect(categories.wouldCreateCycle('c10', 'c199'), isTrue);
      expect(categories.wouldCreateCycle('c199', 'c10'), isFalse);
    });

    test('empty list returns empty map', () {
      expect(const <VibeLibraryCategory>[].buildPathLabelMap(), isEmpty);
    });
  });
}
