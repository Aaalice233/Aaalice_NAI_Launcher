import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/alias_parser.dart';
import 'alias_resolver_service.dart';
import 'fixed_tags_provider.dart';
import 'tag_library_page_provider.dart';

/// 从图片或文本里识别、剥离固定词时使用的固定词列表
final recognizableFixedTagsProvider = Provider.autoDispose<FixedTagsState>((
  ref,
) {
  final fixedTags = ref.watch(fixedTagsNotifierProvider);
  final usesAlias = fixedTags.entries.any(
    (entry) => AliasParser.parseExpandable(entry.content).isNotEmpty,
  );
  if (usesAlias) {
    ref.watch(tagLibraryPageNotifierProvider.select((state) => state.entries));
  }
  return fixedTags.withRecognizableContent(
    ref.read(aliasResolverServiceProvider.notifier).expandFixedTagOrOriginal,
  );
});
