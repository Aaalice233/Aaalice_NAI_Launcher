import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/tag_library/tag_library_entry.dart';
import 'package:nai_launcher/presentation/providers/fixed_tags_provider.dart';
import 'package:nai_launcher/presentation/providers/recognizable_fixed_tags_provider.dart';
import 'package:nai_launcher/presentation/providers/tag_library_page_provider.dart';

void main() {
  ProviderContainer containerWith(
    List<FixedTagEntry> fixedTags, {
    TagLibraryPageNotifier Function() library = _SeededLibrary.new,
  }) {
    final container = ProviderContainer(
      overrides: [
        fixedTagsNotifierProvider.overrideWith(() => _FixedTags(fixedTags)),
        tagLibraryPageNotifierProvider.overrideWith(library),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('展开后的内容和旧图里原样写入的别名都能剥离', () {
    final container = containerWith([
      FixedTagEntry.create(name: '画风', content: '<画风>', weight: 1.05),
    ]);

    final fixedTags = container.read(recognizableFixedTagsProvider);

    expect(fixedTags.stripFromPrompt('{watercolor, soft}, 1girl'), '1girl');
    expect(fixedTags.stripFromPrompt('{<画风>}, 1girl'), '1girl');
  });

  test('同一条固定词最多剥离一次，紧挨着的手写别名保留', () {
    final container = containerWith([
      FixedTagEntry.create(name: '画风', content: '<画风>'),
      FixedTagEntry.create(
        name: '画风',
        content: '<画风>',
        promptType: FixedTagPromptType.negative,
        position: FixedTagPosition.suffix,
      ),
    ]);

    final fixedTags = container.read(recognizableFixedTagsProvider);

    expect(
      fixedTags.stripFromPrompt('watercolor, soft, <画风>, 1girl'),
      '<画风>, 1girl',
    );
    expect(
      fixedTags.stripFromNegativePrompt('lowres, <画风>, watercolor, soft'),
      'lowres, <画风>',
    );
  });

  test('停用条目也参与识别，内容没写完时按原文处理', () {
    final unfinished = FixedTagEntry.create(
      name: '草稿',
      content: 'a, /*disabled:b',
    );
    final container = containerWith([
      FixedTagEntry.create(name: '画风', content: '<画风>', enabled: false),
      unfinished,
    ]);

    expect(
      container
          .read(recognizableFixedTagsProvider)
          .entries
          .map((entry) => entry.content),
      ['watercolor, soft', '<画风>', unfinished.content],
    );
  });

  test('词库条目改内容后识别结果跟着更新', () async {
    final container = containerWith([
      FixedTagEntry.create(name: '画风', content: '<画风>'),
    ]);
    final contents = <String>[];
    container.listen(
      recognizableFixedTagsProvider,
      (_, next) => contents.add(next.entries.first.content),
      fireImmediately: true,
    );

    container.read(tagLibraryPageNotifierProvider.notifier).state =
        TagLibraryPageState(entries: [_entry('impasto')]);
    await container.pump();

    expect(contents, ['watercolor, soft', 'impasto']);
  });

  test('没有别名的固定词不读取词库', () {
    final container = containerWith([
      FixedTagEntry.create(name: '标记', content: '<style>flat</style>'),
    ], library: _UnavailableLibrary.new);

    expect(
      container.read(recognizableFixedTagsProvider).entries.single.content,
      '<style>flat</style>',
    );
  });
}

TagLibraryEntry _entry(String content) => TagLibraryEntry(
  id: 'library',
  name: '画风',
  content: content,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _FixedTags extends FixedTagsNotifier {
  _FixedTags(this.fixedTags);

  final List<FixedTagEntry> fixedTags;

  @override
  FixedTagsState build() => FixedTagsState(entries: fixedTags);
}

class _SeededLibrary extends TagLibraryPageNotifier {
  @override
  TagLibraryPageState build() =>
      TagLibraryPageState(entries: [_entry('watercolor, soft')]);
}

class _UnavailableLibrary extends TagLibraryPageNotifier {
  @override
  TagLibraryPageState build() => throw StateError('tag library not available');
}
