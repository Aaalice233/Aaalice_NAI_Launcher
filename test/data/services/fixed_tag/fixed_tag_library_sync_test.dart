import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/tag_library/tag_library_entry.dart';
import 'package:nai_launcher/data/services/fixed_tag/fixed_tag_library_sync.dart';

void main() {
  group('固定词编辑同步到词库', () {
    test('没改名称、内容和分类时词库条目保持不变', () {
      final source = _source('水彩原文', name: '词库名', categoryId: 'style');
      final previous = _fixed('另一份内容', name: '固定词名');

      final edit = FixedTagLibrarySync.applyFixedTagEdit(
        previous: previous,
        updated: previous.update(weight: 1.2, enabled: false),
        source: source,
      );

      expect(edit.source, source);
    });

    test('只改分类时只写分类，移回根目录也会写入', () {
      final source = _source('watercolor', categoryId: 'style');
      final previous = _fixed('watercolor', categoryId: 'style');

      final edit = FixedTagLibrarySync.applyFixedTagEdit(
        previous: previous,
        updated: previous.copyWith(categoryId: null),
        source: source,
      );

      expect(edit.source, source.copyWith(categoryId: null));
    });

    test('内容写成自己的别名时不顶掉词库原文', () {
      final previous = _fixed('watercolor');

      for (final content in ['<画风>', '<random:画风,光照>', '<画风>, soft']) {
        final edit = FixedTagLibrarySync.applyFixedTagEdit(
          previous: previous,
          updated: previous.update(content: content),
          source: _source('watercolor'),
        );

        expect(edit.source.content, 'watercolor', reason: content);
        expect(edit.fixedTag.content, content);
      }
    });

    test('词库原文本来就含同名片段时照常同步', () {
      final previous = _fixed('<画风>, flat');

      final edit = FixedTagLibrarySync.applyFixedTagEdit(
        previous: previous,
        updated: previous.update(content: '<画风>, flat, soft'),
        source: _source('<画风>, flat'),
      );

      expect(edit.source.content, '<画风>, flat, soft');
    });

    test('改成词库原文里引用的名称时，别名仍不顶掉原文', () {
      const original = '<水彩>, 1girl, blue eyes';
      final previous = _fixed('<画风>');

      for (final content in ['<画风>, soft', '<水彩>']) {
        final edit = FixedTagLibrarySync.applyFixedTagEdit(
          previous: previous,
          updated: previous.update(name: '水彩', content: content),
          source: _source(original),
        );

        expect(edit.source.name, '水彩');
        expect(edit.source.content, original, reason: content);
      }
    });

    test('照抄原文的固定词改成原文里引用的名称时，内容照常同步', () {
      final previous = _fixed('<水彩>, 1girl');

      final edit = FixedTagLibrarySync.applyFixedTagEdit(
        previous: previous,
        updated: previous.update(name: '水彩', content: '<水彩>, 1girl, smile'),
        source: _source('<水彩>, 1girl'),
      );

      expect(edit.source.content, '<水彩>, 1girl, smile');
    });

    test('引用别的条目不影响同步', () {
      final previous = _fixed('watercolor');

      final edit = FixedTagLibrarySync.applyFixedTagEdit(
        previous: previous,
        updated: previous.update(content: '<光照>, watercolor'),
        source: _source('watercolor'),
      );

      expect(edit.source.content, '<光照>, watercolor');
    });

    test('固定词带着负面块时以固定词为准，可以删掉负面块', () {
      final previous = _fixed('1girl, negative(red hair)');

      final edit = FixedTagLibrarySync.applyFixedTagEdit(
        previous: previous,
        updated: previous.update(content: '1girl, smile'),
        source: _source('1girl, negative(red hair)'),
      );

      expect(edit.source.content, '1girl, smile');
    });

    test('改名后内容里指向自己的别名跟着换名，其他别名不动', () {
      final previous = _fixed('{<画风>}, <光照>');

      final edit = FixedTagLibrarySync.applyFixedTagEdit(
        previous: previous,
        updated: previous.update(name: '水彩'),
        source: _source('watercolor'),
      );

      expect(edit.source.name, '水彩');
      expect(edit.source.content, 'watercolor');
      expect(edit.fixedTag.content, '{<水彩>}, <光照>');
    });

    for (final (name, promptType, expected) in [
      ('', FixedTagPromptType.positive, '1girl, soft'),
      ('水彩>柔光', FixedTagPromptType.positive, '1girl, soft'),
      ('', FixedTagPromptType.negative, '1girl, negative(red hair), soft'),
    ]) {
      test('新名称“$name”写不成别名时换成条目原文（${promptType.name}）', () {
        final previous = _fixed('<画风>, soft', promptType: promptType);

        final edit = FixedTagLibrarySync.applyFixedTagEdit(
          previous: previous,
          updated: previous.update(name: name),
          source: _source('1girl, negative(red hair)'),
        );

        expect(edit.fixedTag.content, expected);
        expect(edit.source.content, '1girl, negative(red hair)');
      });
    }
  });

  group('词库条目更新到固定词', () {
    final previous = _source('watercolor');

    test('内容与旧条目一致的固定词取新内容，自己的设置保留', () {
      final fixedTag = _fixed('watercolor', sourceEntryId: null).copyWith(
        weight: 1.2,
        enabled: false,
        position: FixedTagPosition.suffix,
      );

      final synced = FixedTagLibrarySync.applySourceEdit(
        fixedTag: fixedTag,
        previous: previous,
        updated: _source('impasto', name: '厚涂', categoryId: 'style'),
      );

      expect(
        synced,
        fixedTag.copyWith(
          name: '厚涂',
          content: 'impasto',
          categoryId: 'style',
          sourceEntryId: 'source',
        ),
      );
    });

    test('用别名引用条目的固定词保留写法，只跟随改名', () {
      final fixedTag = _fixed('<画风>, soft');

      FixedTagEntry sync(TagLibraryEntry updated, {TagLibraryEntry? before}) =>
          FixedTagLibrarySync.applySourceEdit(
            fixedTag: fixedTag,
            previous: before,
            updated: updated,
          );

      expect(sync(_source('impasto'), before: previous).content, '<画风>, soft');
      expect(sync(_source('impasto')).content, '<画风>, soft');
      expect(
        sync(_source('impasto', name: '厚涂'), before: previous).content,
        '<厚涂>, soft',
      );
      expect(
        sync(_source('impasto', name: ''), before: previous).content,
        'impasto, soft',
      );
    });

    test('固定词撤销改名后仍按自己的名称认出别名', () {
      final synced = FixedTagLibrarySync.applySourceEdit(
        fixedTag: _fixed('<画风>, soft'),
        previous: _source('watercolor', name: '水彩'),
        updated: _source('impasto', name: '水彩'),
      );

      expect(synced.content, '<水彩>, soft');
    });

    test('条目改成固定词里引用的其他名称时，不误当成自己的别名', () {
      final synced = FixedTagLibrarySync.applySourceEdit(
        fixedTag: _fixed('forest, <水彩>'),
        previous: _source('forest, <水彩>, negative(blur)'),
        updated: _source('mountain', name: '水彩'),
      );

      expect(synced.content, 'mountain');
    });

    test('条目原文就是同名片段时按镜像取新内容', () {
      final synced = FixedTagLibrarySync.applySourceEdit(
        fixedTag: _fixed('<画风>'),
        previous: _source('<画风>'),
        updated: _source('watercolor'),
      );

      expect(synced.content, 'watercolor');
    });

    test('内容已不同步且没用别名时以词库为准', () {
      final synced = FixedTagLibrarySync.applySourceEdit(
        fixedTag: _fixed('旧内容'),
        previous: previous,
        updated: _source('impasto'),
      );

      expect(synced.content, 'impasto');
    });
  });

  group('来源条目改名后，同一条目的其他固定词', () {
    final previous = _source('watercolor');
    final updated = _source('watercolor', name: '水彩');

    FixedTagEntry follow(FixedTagEntry fixedTag) =>
        FixedTagLibrarySync.followSourceRename(
          fixedTag: fixedTag,
          previous: previous,
          updated: updated,
        );

    test('只让指向条目的别名跟着换名', () {
      final fixedTag = _fixed('{<画风>}, <光照>');

      expect(follow(fixedTag), fixedTag.copyWith(content: '{<水彩>}, <光照>'));
    });

    test('没用别名引用条目的保持不变', () {
      for (final content in ['watercolor', '自己写的内容', '<画风>a</画风>']) {
        final fixedTag = _fixed(content);

        expect(follow(fixedTag), fixedTag, reason: content);
      }
    });

    test('名称与条目不同的固定词，用自己名称写的别名可能指别的条目，不动', () {
      final fixedTag = _fixed('<厚涂>, soft', name: '厚涂');

      expect(follow(fixedTag), fixedTag);
    });
  });
}

TagLibraryEntry _source(
  String content, {
  String name = '画风',
  String? categoryId,
}) => TagLibraryEntry(
  id: 'source',
  name: name,
  content: content,
  categoryId: categoryId,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

FixedTagEntry _fixed(
  String content, {
  String name = '画风',
  FixedTagPromptType promptType = FixedTagPromptType.positive,
  String? categoryId,
  String? sourceEntryId = 'source',
}) => FixedTagEntry.create(
  name: name,
  content: content,
  promptType: promptType,
  categoryId: categoryId,
  sourceEntryId: sourceEntryId,
);
