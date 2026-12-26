import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/presentation/agent_chat/services/fixed_tags_toolbox.dart';
import 'package:nai_launcher/presentation/providers/fixed_tags_provider.dart';
import 'package:nai_launcher/presentation/providers/tag_library_page_provider.dart';

import '../../../helpers/memory_local_storage.dart';

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  test('update_fixed_tag 改名时返回实际保存的别名，词库原文不变', () async {
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
      ],
    );
    addTearDown(container.dispose);
    final library = await container
        .read(tagLibraryPageNotifierProvider.notifier)
        .addEntry(name: '画风', content: 'watercolor');
    final fixedTag = await container
        .read(fixedTagsNotifierProvider.notifier)
        .addEntry(name: '画风', content: '<画风>', sourceEntryId: library.id);
    final update = FixedTagsToolbox(
      container.read(_refProvider),
    ).tools().singleWhere((tool) => tool.name == 'update_fixed_tag');

    final result = await update.execute('call', {
      'entry_id': fixedTag.id,
      'name': '水彩',
    });

    final entry = _resultJson(result)['entry'] as Map<String, dynamic>;
    expect(entry['name'], '水彩');
    expect(entry['content'], '<水彩>');
    expect(
      container.read(tagLibraryPageNotifierProvider).entries.single.content,
      'watercolor',
    );
  });
}

Map<String, dynamic> _resultJson(AgentToolResult result) =>
    jsonDecode(result.content.whereType<ToolResultTextContent>().single.text)
        as Map<String, dynamic>;
