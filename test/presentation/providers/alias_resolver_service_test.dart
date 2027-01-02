import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/autocomplete/completion_models.dart';
import 'package:nai_launcher/core/autocomplete/prompt_token_parser.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/tag_library/tag_library_entry.dart';
import 'package:nai_launcher/presentation/providers/alias_resolver_service.dart';
import 'package:nai_launcher/presentation/providers/autocomplete_services_provider.dart';
import 'package:nai_launcher/presentation/providers/tag_library_page_provider.dart';

void main() {
  test(
    'partial aliases rank both spellings and insert the original name',
    () async {
      final container = ProviderContainer(
        overrides: [
          tagLibraryPageNotifierProvider.overrideWith(_SeededTagLibrary.new),
        ],
      );
      addTearDown(container.dispose);
      const text = '<long_hair';
      final query = PromptTokenParser.parse(
        text: text,
        cursorPosition: text.length,
        limit: 15,
        locale: 'en',
      );
      final candidates = await container
          .read(tagLibraryCompletionSourceProvider)
          .search(query);

      expect(candidates.map((candidate) => candidate.canonicalTag), [
        'Long Hair',
        'Long Hair Extras',
        'Preset Long Hair',
        'By content',
        'By tag',
      ]);
      expect(candidates.map((candidate) => candidate.matchKind), [
        CompletionMatchKind.aliasExact,
        CompletionMatchKind.aliasPrefix,
        CompletionMatchKind.fullText,
        CompletionMatchKind.fullText,
        CompletionMatchKind.fullText,
      ]);

      final applied = PromptTokenParser.apply(
        text: text,
        query: query,
        canonicalTag: candidates.first.canonicalTag,
        autoInsertComma: false,
        replaceUnderscores: true,
      );
      final resolver = container.read(aliasResolverServiceProvider.notifier);
      expect(applied.text, '<Long Hair>');
      expect(resolver.resolveAliases(applied.text), 'exact content');
      expect(resolver.findEntryByName('long_hair'), isNull);
    },
  );

  test('paired prompt markup is not expanded as an alias', () {
    final container = ProviderContainer(
      overrides: [
        tagLibraryPageNotifierProvider.overrideWith(_SeededTagLibrary.new),
      ],
    );
    addTearDown(container.dispose);
    final resolver = container.read(aliasResolverServiceProvider.notifier);

    expect(
      resolver.resolveAliases('<portrait>\nclose up\n</portrait>, <portrait>'),
      '<portrait>\nclose up\n</portrait>, upper body',
    );
    expect(
      resolver.resolveAliases('<portrait>, <portrait>close up</portrait>'),
      'upper body, <portrait>close up</portrait>',
    );
  });

  test('重名条目按词库顺序取第一条，词库改动后按新内容查找', () {
    final container = ProviderContainer(
      overrides: [
        tagLibraryPageNotifierProvider.overrideWith(_SeededTagLibrary.new),
      ],
    );
    addTearDown(container.dispose);
    final resolver = container.read(aliasResolverServiceProvider.notifier);
    expect(resolver.findEntryByName('TWIN')?.id, 'twin-1');

    final library = container.read(tagLibraryPageNotifierProvider.notifier);
    library.state = library.state.copyWith(
      entries: library.state.entries
          .where((entry) => entry.id != 'twin-1')
          .toList(),
    );

    expect(resolver.findEntryByName('twin')?.id, 'twin-2');
  });

  group('expandFixedTag', () {
    late AliasResolverService resolver;

    setUp(() {
      final container = ProviderContainer(
        overrides: [
          tagLibraryPageNotifierProvider.overrideWith(_SeededTagLibrary.new),
        ],
      );
      addTearDown(container.dispose);
      resolver = container.read(aliasResolverServiceProvider.notifier);
    });

    FixedTagEntry fixed(
      String content, {
      String name = 'fixed',
      String? sourceEntryId,
      FixedTagPromptType promptType = FixedTagPromptType.positive,
    }) => FixedTagEntry.create(
      name: name,
      content: content,
      sourceEntryId: sourceEntryId,
      promptType: promptType,
    );

    test('词库有重名条目时按关联的条目取内容', () {
      expect(
        resolver.expandFixedTag(fixed('<twin>', sourceEntryId: 'twin-2')),
        'second twin',
      );
      expect(resolver.expandFixedTag(fixed('<twin>')), 'first twin');
    });

    test('关联条目已改名时，与固定词同名的别名仍指向关联条目', () {
      expect(
        resolver.expandFixedTag(
          fixed('<旧名称>, soft', name: '旧名称', sourceEntryId: 'twin-2'),
        ),
        'second twin, soft',
      );
    });

    test('别名恰好与固定词同名、但词库另有这个条目时取那个条目', () {
      expect(
        resolver.expandFixedTag(
          fixed('<portrait>', name: 'portrait', sourceEntryId: 'twin-2'),
        ),
        'upper body',
      );
    });

    test('正向只取条目的正面部分，负向取完整内容，自己写的负面块保留', () {
      expect(
        resolver.expandFixedTag(fixed('<alice>, negative(own literal)')),
        '1girl, negative(own literal)',
      );
      expect(
        resolver.expandFixedTag(
          fixed('<alice>', promptType: FixedTagPromptType.negative),
        ),
        '1girl, negative(red hair)',
      );
    });

    test('条目名称首尾带空格时仍能找到', () {
      expect(resolver.expandFixedTag(fixed('<spaced>')), 'spaced content');
      expect(
        resolver.expandFixedTag(fixed('< spaced >', sourceEntryId: 'spaced')),
        'spaced content',
      );
    });

    test('展开后没有内容时连同一个分隔逗号去掉', () {
      for (final (content, expected) in [
        ('<negative only>, 1girl', '1girl'),
        ('1girl, <negative only>', '1girl'),
        ('1girl, <negative only>, smile', '1girl, smile'),
        ('<negative only>', ''),
        ('{<negative only>}, 1girl', '{}, 1girl'),
      ]) {
        expect(resolver.expandFixedTag(fixed(content)), expected);
      }
    });

    test('停用片段里的别名不展开，找不到的别名原样保留', () {
      expect(
        resolver.expandFixedTag(
          fixed('<portrait>, /*disabled:<alice>*/, <missing>'),
        ),
        'upper body, <missing>',
      );
    });

    test('内容没写完时拼接照常报错，识别按原文处理', () {
      final unfinished = fixed('<portrait>, /*disabled:soft');

      expect(
        () => resolver.expandFixedTag(unfinished),
        throwsA(isA<FormatException>()),
      );
      expect(resolver.expandFixedTagOrOriginal(unfinished), unfinished.content);
      expect(
        resolver.expandFixedTagOrOriginal(fixed('<portrait>')),
        'upper body',
      );
    });
  });
}

class _SeededTagLibrary extends TagLibraryPageNotifier {
  @override
  TagLibraryPageState build() {
    final created = DateTime.utc(2026);
    TagLibraryEntry entry(
      String name,
      String content, {
      String? id,
      List<String> tags = const [],
    }) => TagLibraryEntry(
      id: id ?? name,
      name: name,
      content: content,
      tags: tags,
      createdAt: created,
      updatedAt: created,
    );
    return TagLibraryPageState(
      entries: [
        entry('By tag', 'portrait', tags: ['long hair']),
        entry('By content', 'long hair'),
        entry('Preset Long Hair', 'contains content'),
        entry('Long Hair Extras', 'prefix content'),
        entry('Long Hair', 'exact content'),
        entry('Short Hair', 'other content'),
        entry('portrait', 'upper body'),
        entry('alice', '1girl, negative(red hair)'),
        entry(' spaced ', 'spaced content', id: 'spaced'),
        entry('negative only', 'negative(bad hands)'),
        entry('twin', 'first twin', id: 'twin-1'),
        entry('twin', 'second twin', id: 'twin-2'),
      ],
    );
  }
}
