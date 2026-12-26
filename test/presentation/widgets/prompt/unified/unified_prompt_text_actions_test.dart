import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/prompt_assistant/prompt_assistant_models.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/prompt_assistant_service.dart';
import 'package:nai_launcher/presentation/providers/fixed_tags_provider.dart';
import 'package:nai_launcher/presentation/providers/tag_library_page_provider.dart';
import 'package:nai_launcher/presentation/widgets/prompt/unified/unified_prompt_text_actions.dart';

import '../../../../helpers/memory_local_storage.dart';

void main() {
  testWidgets('优化提示词前按展开后的内容剥离用别名引用词库的固定词', (tester) async {
    final service = _RecordingPromptAssistantService();
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
        promptAssistantServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(tagLibraryPageNotifierProvider.notifier)
        .addEntry(name: '画风', content: 'watercolor');
    await container
        .read(fixedTagsNotifierProvider.notifier)
        .addEntry(name: '画风', content: '<画风>');
    final controller = TextEditingController(text: 'watercolor, 1girl');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => runUnifiedPromptAssistantAction(
                context: context,
                ref: ref,
                isMounted: () => context.mounted,
                effectiveController: controller,
                sessionId: 'editor',
                tagMode: false,
                taskType: AssistantTaskType.llm,
                previousSubscription: null,
              ),
              child: const Text('run'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('run'));
    await tester.pumpAndSettle();

    expect(service.inputs, ['1girl']);
  });
}

class _RecordingPromptAssistantService extends Fake
    implements PromptAssistantService {
  final inputs = <String>[];

  @override
  Stream<StreamingChunk> optimizePrompt(
    String input, {
    required String sessionId,
  }) {
    inputs.add(input);
    return const Stream.empty();
  }
}
