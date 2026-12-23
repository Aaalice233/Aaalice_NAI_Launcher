import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/permissions/permissions.dart';
import 'package:nai_launcher/core/agent/resources/agent_chat_resource_reference.dart';
import 'package:nai_launcher/core/agent/harness/env/dart_io_execution_env.dart';
import 'package:nai_launcher/core/agent/validate_tool_arguments.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_resource_resolver.dart';
import 'package:nai_launcher/presentation/agent_chat/services/application_context_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/cloud_sync_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/fixed_tags_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/gallery_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_image_favorite_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_image_workflow_service.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_image_workflow_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_resource_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/image_resource_action_service.dart';
import 'package:nai_launcher/presentation/agent_chat/services/image_resource_action_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/image_presentation_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/queue_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/reference_library_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/tag_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/user_question_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_user_question_controller.dart';
import 'package:nai_launcher/presentation/agent_chat/services/tag_library_toolbox.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  test('precise reference library schemas include outfit', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ref = container.read(_refProvider);
    final tools = ReferenceLibraryToolbox(
      ref,
      AgentResourceResolver(ref),
    ).tools();
    for (final name in [
      'list_precise_reference_library',
      'create_precise_reference_entry',
      'update_precise_reference_entry',
    ]) {
      final tool = tools.singleWhere((tool) => tool.name == name);
      expect(tool.parameters['properties']['type']['enum'], [
        'character',
        'style',
        'characterAndStyle',
        'costume',
      ]);
    }
  });
  test('vibe category_id keeps an explicit null through validation', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ref = container.read(_refProvider);
    final update = ReferenceLibraryToolbox(
      ref,
      AgentResourceResolver(ref),
    ).tools().singleWhere((tool) => tool.name == 'update_vibe_library_entry');

    // category_id 声明为可空，显式 null 表示清空分类；strength 不可空，null 视为省略。
    final args = validateToolArguments(
      update,
      const ToolCallContent(
        id: 'clear-category',
        name: 'update_vibe_library_entry',
        arguments: {
          'entry_id': 'entry',
          'category_id': null,
          'strength': null,
        },
      ),
    );

    expect(args, {'entry_id': 'entry', 'category_id': null});
  });

  test('business toolbox exposes complete unique strict tool contracts', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ref = container.read(_refProvider);
    final tools = <AgentTool>[
      ...UserQuestionToolbox(
        AgentUserQuestionController(onChanged: (_) {}),
      ).tools(),
      ...ApplicationContextToolbox(ref).tools(),
      ...TagLibraryToolbox(ref).tools(),
      ...FixedTagsToolbox(ref).tools(),
      ...GalleryToolbox(ref).tools(),
      ...ReferenceLibraryToolbox(ref, AgentResourceResolver(ref)).tools(),
      ...ImagePresentationToolbox(AgentResourceResolver(ref)).tools(),
      ...QueueToolbox(ref, QueueControlRuntime()).tools(),
      ...TagToolbox(ref).tools(),
      ...GenerationResourceToolbox.withService(
        GenerationResourceService(
          readState: () => const ImageGenerationState(),
          select: (_) {},
          navigateToGeneration: () {},
        ),
      ).tools(),
      ...GenerationImageWorkflowToolbox(
        GenerationImageWorkflowService(
          loadResource: (_) async => GenerationWorkflowResourceSnapshot(
            status: GenerationWorkflowResourceStatus.ready,
            bytes: Uint8List(0),
          ),
          launcher: _WorkflowLauncher(),
        ),
      ).tools(),
      ...GenerationImageFavoriteToolbox.forTesting(
        resolveImage: (_) => null,
        readFavorite: (_) async => null,
        writeFavorite: (_, __) async => false,
      ).tools(),
      ...ImageResourceActionToolbox(
        ImageResourceActionService(
          resolve: (_) async => null,
          env: DartIoExecutionEnv(),
          clipboardWriter: (_) async {},
        ),
      ).tools(),
      ...CloudSyncToolbox(ref).tools(),
    ];
    final names = tools.map((tool) => tool.name).toList();

    expect(names.toSet(), hasLength(names.length));
    expect(
      names,
      containsAll(const [
        'get_application_context',
        'navigate_application',
        'list_fixed_tags',
        'create_fixed_tag',
        'list_tag_library_entries',
        'create_tag_library_entry',
        'search_local_gallery',
        'search_online_gallery',
        'inspect_images',
        'display_images',
        'list_vibe_library',
        'create_vibe_library_entry',
        'apply_vibe_library_entry',
        'list_precise_reference_library',
        'create_precise_reference_entry',
        'apply_precise_reference_entry',
        'get_active_generation_references',
        'inspect_generation_queue',
        'prepare_generation_queue_execution',
        'start_generation_queue',
        'pause_generation_queue',
        'resume_generation_queue',
        'stop_generation_queue',
        'search_tags',
        'select_generated_image',
        'open_generation_image_workflow',
        'set_generated_image_favorite',
        'save_generated_image',
        'copy_generated_image_to_clipboard',
        'send_generated_image_to_krita',
        'cloud_sync_push',
      ]),
    );
    for (final oldPreviewTool in const [
      'preview_local_gallery_image',
      'preview_online_gallery_media',
      'preview_generated_image',
      'preview_vibe_library_entry',
      'preview_precise_reference_entry',
      'preview_tag_library_entry',
    ]) {
      expect(names, isNot(contains(oldPreviewTool)));
    }
    for (final tool in tools) {
      expect(tool.parameters['type'], 'object', reason: tool.name);
      expect(
        tool.parameters['additionalProperties'],
        isFalse,
        reason: tool.name,
      );
      expect(
        () => describeAgentToolPermission(tool.name),
        returnsNormally,
        reason: tool.name,
      );
    }
  });
}

final class _WorkflowLauncher
    implements GenerationImageWorkflowLauncherAdapter {
  @override
  Future<Map<String, dynamic>> open(
    GenerationImageWorkflowMode mode,
    AgentChatResourceReference reference,
    Uint8List imageBytes, {
    required bool Function() isCurrent,
  }) async => const {};
}
