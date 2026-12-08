import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/network/web_access/web_access_models.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_resource_resolver.dart';
import 'package:nai_launcher/presentation/agent_chat/services/agent_user_question_controller.dart';
import 'package:nai_launcher/presentation/agent_chat/services/application_context_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/defined_agent_tool.dart';
import 'package:nai_launcher/presentation/agent_chat/services/fixed_tags_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/gallery_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_image_favorite_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_resource_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_source_image_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_workspace_path_resolver.dart';
import 'package:nai_launcher/presentation/agent_chat/services/image_presentation_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/manual_inpaint_tool_definitions.dart';
import 'package:nai_launcher/presentation/agent_chat/services/prompt_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/queue_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/reference_library_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/tag_library_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/tag_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/toolbox_json.dart';
import 'package:nai_launcher/presentation/agent_chat/services/user_question_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/web_access_toolbox.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';

final _refProvider = Provider<Ref>((ref) => ref);

// Recorded from the unmodified baseline across 86 Agent Chat tools before
// extracting thin declarative arg/schema/envelope helpers.
const _expectedToolDigests = <String, String>{
  'get_application_context': 'dfd13e47a26b9f5267d1637d1883b0fabfeb31d884cfc330d212c7d1bfc08b5f',
  'navigate_application': '37497d4eee41d84148270f963607a0ac25193d30a177ccecab13b5c5b321d734',
  'list_fixed_tags': '8f480d8e29cdeb22eba8337b9ffa574d35d8c6efc7a710f10c6602380476a490',
  'create_fixed_tag': '1cca811833aa05522764758a48cd4670daed5103385f7e9ed56527e18474ba0d',
  'add_fixed_tag_from_library': '3b34099a52e1a0803091d48da606d57db92405a909f21ecbfe10d1f98d7c3b62',
  'update_fixed_tag': '6a4a6e39fa2cfd5e6d0a92deb51971f052057fd71e93a7b195b8f45656e3e0b3',
  'toggle_fixed_tag_enabled': '6611e777b153b06b02aef42a066d1d77fd5a347291bc6bce9ff90d3ec8994e47',
  'delete_fixed_tag': '06ed228f1bd5030527b069fe17625692d6b59ea90d4b79bb8861ef2455fb9ba2',
  'reorder_fixed_tag': '69bbe0edb5fcf7d88a46169c864d6b0d40e614eab0b7a6adfc908b696ea15069',
  'list_tag_library_entries': '0b4a52a0f921c26c8f1915eec1454b05314f667e034c3e6b319d008aa0398a25',
  'get_tag_library_entry': '0bf4a14519a45c528deee84aec62cd7f0dc5035127e1d740529be2888283d2c4',
  'create_tag_library_entry': '036e7f939f673cd8118ae814e26caa6ee48d3a827ae0578add6d81411e402dd2',
  'update_tag_library_entry': '723f27ae4c165cd44e9f54710700376f62bcd26287ab070ae59b9e5160de0a47',
  'toggle_tag_library_favorite': 'd66f628559aa5e8ad9345e992f5f5282e57bedb0dc16ba58dcc5929171b35aba',
  'delete_tag_library_entry': 'c0ab079f70f9eb32d3387e92532c3e211e9cf2d3e915b04597b507091ac308e2',
  'list_tag_library_categories': 'e98021364eddf11f8c09bcb1db2a58ac0be71f8ee1fcf06998b268feb26b18cb',
  'create_tag_library_category': '488dab6285b3b91a222178d2fa5b0b1cd5f3cab30dfeec09a9546528fc24aec5',
  'update_tag_library_category': 'b438022e8da391c3bb9f359bd1c75425606afeb37f72194594088a9ae7ce989d',
  'delete_tag_library_category': '472c04972dff38871c3598809d702da13d14e44bbf72dd2894e6220dc7e1e4a4',
  'list_online_gallery_sources': '706101201ca9bc892b1c7e7092e1931c75f185f6cd9ceea29aa1501eb9af4c4d',
  'browse_online_gallery': '9c7de3dc8cc6ee943ac92550ad45ae3647139cc89657bb4999fc0319837be0e8',
  'search_online_gallery': '9c34731118927898a78b29421488cc36be97e1b93e584d65af426fbe58fcc8df',
  'get_online_gallery_detail': '56f176eb2ce8525d2dc7ad8cfc77ba005366b1885a7f68b5326445673542230a',
  'toggle_online_gallery_favorite': '8899ae01c218636a6895556c96f5ae6013fe1318ba5fcd303abc16c54130b535',
  'search_local_gallery': 'afa34e0de2b2872013765c3603bb8ff0ef5aba071e28d12fe25d8dce4d15b1dd',
  'get_local_gallery_detail': 'fc29e52f11fc2ffa8bfb0a4330283b83dd94de51811b4648b46b9bdfdff49fed',
  'toggle_local_gallery_favorite': '6a32639630b4fe182cc4c2a6f05034b09aad04824d19a12064c125767dc6aa4d',
  'list_vibe_library': 'c8d588830dca7c8d74dad4e9e39814bb8cb84aed9b6bd8a2ad8d270beca7b461',
  'get_vibe_library_entry': '1c0f486de4dbfbff060007433aa32735323678a5c00a75bca25e6a88c662eadc',
  'create_vibe_library_entry': '5dfe6d35534d68e9f90c80364510b2b3c60580ec0120c3abe7d4ecf73331527b',
  'update_vibe_library_entry': '3ff4d676affcbf8630cd5524de8e8f094d7d60ef177b1b8c7e95f018f7405395',
  'apply_vibe_library_entry': 'ab25eab7276395f760c8d035d432c772058939a25bb84abcf64b43329ea58c2e',
  'remove_active_vibe': '193d90c923cfd2565646da2a1a493bb71916abfee7016bd838fc0ccdf2aa2d8a',
  'delete_vibe_library_entry': 'fa516ba1a0ed822927e51659fa0121fd31584839172788229c84f37e508a3ab5',
  'list_precise_reference_library': 'f9fbd3c8c9197d9c7b3ee6c643a3004ad0de9e64b4279429fad4e915f4fff2c2',
  'get_precise_reference_entry': '56245a34db3cd6cacc05c59beba5337bc8fbbf2b60a85ddd469ead94874e0065',
  'create_precise_reference_entry': 'c6c33b9563c38f849ca129dfe0034ad9c60731cf93549f30985e744cc47d2de9',
  'update_precise_reference_entry': 'fe68c9c32d0a28af8c7692889befa50acf83ff61da028edd1097aaa34f19778d',
  'apply_precise_reference_entry': '5821c459fd71ccbd0ff9099c39a79569f7f4ab9dd15f6dec7a9e48fd61453a0d',
  'remove_active_precise_reference': '731e19d909032bf5de43ff44cbdc557b79cb2a988e2621fd39dbbe51013d3f0b',
  'delete_precise_reference_entry': '815ffe02ca5a303983f30d7627464892e0fddd51a55abec8fc23208bccdfae63',
  'get_active_generation_references': 'a9a854d731938bd525c99855a33257d2565bc272971ef2f9d6eb3184b8b1e75e',
  'inspect_generation_queue': '51c6119a1ee88dd894a8fe3173a16c4db7cbe2b9a1e409a0d12dc9baec98c120',
  'inspect_generation_queue_task': '5e406a7247bae61160cd473b971417db386517cc6e48c7383a842bde48b94570',
  'reorder_generation_queue_task': 'edc55e04d3d16a236a512457bd9f621dc14777d20bdfad5f9604b33f76388ed5',
  'delete_generation_queue_task': '046cce26b26ff81737398be1a2ae98e55c7335410f758cf61ca6853efdbb6c73',
  'prepare_generation_queue_execution': 'c33005e099f2b0ee9bacc8f0f1528e8f0808361fff7de2e76d60f5998e31041d',
  'start_generation_queue': 'e9140cbec1b78af7c77c31bc6d1f02e4a66bcf2b7ab66dcab7abae2c4c50250a',
  'pause_generation_queue': 'c3639d68809163409b764b277779dccb0abf229de75b63aaac31ecd61009b15e',
  'resume_generation_queue': 'd9d55e449b4c3cf2b891b862afbce050e3b60154e11a7d12b6bf07abbcce266b',
  'stop_generation_queue': '4cba8cf868b83fcead1ebc1d5cec41bc4875b7c3bf65544ff8c01bb8fd5e40f4',
  'retry_failed_generation_queue_task': '9a38a543dfd0841d4db89b871918004b3225a31aa47e49440f5de73a7ef5fb65',
  'retry_all_failed_generation_queue_tasks': '929ae676f436f846fe820437a1c9c54824887b414a472cf9271f760b716c6fdf',
  'clear_failed_generation_queue_tasks': 'e7431e184a314d0fc6a93f6aab2c3e77bb590b2340bd027f473f521976e89db5',
  'clear_completed_generation_queue_tasks': '109614c2ff3f3a277e215a8f7dd52f42fcea35918ff1e2d81eff392869b70f23',
  'search_tags': 'c99b8d89de33d684be1783622de9d78676d2bf3289b6758c801e2f4c9d9119f8',
  'get_prompt_state': '4a3e0111129f1be37233c5593dd975f15d82d8cb7315d195fbc4a1dc04ffaa31',
  'set_positive_prompt': 'c20aa0b62ee3b62134e855e89c1d8ce4de8cc3713f35d176f3cfa1aa10b69e9d',
  'set_negative_prompt': '90800b136d37dcc7e014dde5f2a42613a19efee1d3bf91f76484b9ad6b6bbe32',
  'update_character': 'cb909c20f884f8d4b9fcb354dea47dfdc3fd0331582025b204409f06324ce496',
  'add_character': '6d96a034141b992831fb0ff6a694816c73b3b18555d6e3dccd4f07b8d755bf5a',
  'set_character_layout_mode': '47873e160050c71a7d9001de286b5c785ff1525a7d3e4299fe090ea89859fa6f',
  'reorder_characters': '0e1c9e84ce79274a699651a4333d0c95e53ffa3eb9e5ac594dbe65c25a1d3093',
  'remove_character': '9bf2d4a115dad8607f46ada5fd4eb81d20f0ea0701a1d7685f9d63419ed132fc',
  'clear_characters': '1755df2afc9cf51084856ee8f6e582dca4b11b2e73ef7425803a072f0df6a990',
  'get_skill_diagnostics': '490e8d90f82b0e3bc4e465c00c6eafc6d879a460b316265e0564aad00513c18f',
  'ask_user_question': '0b369c92aa02d04358e6f7af619251120aaf1ffac51e0bd153b13f46889164be',
  'web_search': '3b0790554f21af36973631f50bb595a95d6805d3d6437c1074fa140d66029cde',
  'web_read': 'd446c29a6900b12edbe45dff56ffeb8448f1ea65aa8e1b88116488e4d5064b13',
  'get_generation_source_image': '05daa25a82fec4d4428055b17b741435955cd1249e6dbee5f118a89b48612a7b',
  'set_generation_source_image': '2ab7a11b6be9df17ec9223a7cd80bd7e26558c9f8f51d0f13c3c57ba12f16349',
  'clear_generation_source_image': 'c6c3d584b824f9db9f6d400da30e021e05547fa2f616ba31bc3fbcde7183b995',
  'update_generation_source_settings': '66263301edb1b2c0ef3a94ef2a6930a3abd046d77d7c13207478d36ddabcca51',
  'select_generated_image': '3c94f8360f17ff7e89042e86df86acaa9942a4b62a569e4714946b42bd15fd6f',
  'set_generated_image_favorite': '137ff50bdadc6e449c7d7295c76d726a1543a48ba902427ca351d4321c952a48',
  'inspect_images': 'd78cda829c7fd7355d50dd635ca83af03653fcb0b1f40b82bdcd0e4a54ef266f',
  'display_images': 'eee1966b2c83f9de9e258fafd329083890e5539d1789834006f842baf2e93868',
  'load_inpaint_draft_into_panel': 'ed1f7ff18056a042459d98f60c4ab6f06164339ecd2a8ac47429ac728c1337ec',
  'create_inpaint_mask': '27918d37343da8b4a00ddf44b413a96e02b3d5812f39319f07284e22ecb02a21',
  'expand_inpaint_canvas': 'f516c556aaf8eb1214ab148f4e15743d37fe42c077d26250a6389c545c8e1892',
  'create_manual_inpaint_draft': '48c6f2cfaed8bc6f5b4c206f6272f7123342b81f1d2a6cd6e680ec510e20e7a9',
  'list_manual_inpaint_drafts': '06d854aee26f822317310f82ee707d374484fd83c82985099938c8f4051cf616',
  'get_manual_inpaint_draft': '8f1fff7864613cb219ffba342068a762b4a1b1aa27dded0aa5d7bc51f1b04803',
  'cancel_manual_inpaint_draft': '2bd90edb01419859005261a3d865d17a3c63a8f435f175590a1afd43dcf71302',
  'reedit_manual_inpaint_draft': '37371b9fe8aae609d34e6ce10afabae50486037313406d6f4b64ffd93ed13510',
  'submit_manual_inpaint_draft': '8e37ff078bf12c273cda0a0cbcf0ad128ccc8f7c122211d912fa187074edf756',
};

void main() {
  test('all consolidated Agent Chat toolboxes preserve exact tool schemas', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ref = container.read(_refProvider);
    final resolver = AgentResourceResolver(ref);

    Future<AgentToolResult> noopHandler(Map<String, dynamic> _) async =>
        agentToolJsonResult(const {'ok': true});

    final tools = <AgentTool>[
      ...ApplicationContextToolbox(ref).tools(),
      ...FixedTagsToolbox(ref).tools(),
      ...TagLibraryToolbox(ref).tools(),
      ...GalleryToolbox(ref).tools(),
      ...ReferenceLibraryToolbox(ref, resolver).tools(),
      ...QueueToolbox(ref, QueueControlRuntime()).tools(),
      ...TagToolbox(ref).tools(),
      ...PromptToolbox(ref).tools(),
      ...UserQuestionToolbox(
        AgentUserQuestionController(onChanged: (_) {}),
      ).tools(),
      ...WebAccessToolbox(
        config: const WebAccessConfig(enabled: true),
        loadGateway: () => throw UnimplementedError(),
      ).tools(),
      ...GenerationSourceImageToolbox(
        ref,
        resolver: resolver,
        pathResolver: GenerationWorkspacePathResolver(
          workspaceDir: '.',
          allowOutsideWorkspace: false,
        ),
      ).tools(),
      ...GenerationResourceToolbox.withService(
        GenerationResourceService(
          readState: () => const ImageGenerationState(),
          select: (_) {},
          navigateToGeneration: () {},
        ),
      ).tools(),
      ...GenerationImageFavoriteToolbox.forTesting(
        resolveImage: (_) => null,
        readFavorite: (_) async => null,
        writeFavorite: (_, __) async => false,
      ).tools(),
      ...ImagePresentationToolbox(resolver).tools(),
      ...buildManualInpaintToolDefinitions(
        create: noopHandler,
        list: noopHandler,
        get: noopHandler,
        cancel: noopHandler,
        reEdit: noopHandler,
        submit: noopHandler,
        createMask: noopHandler,
        expandCanvas: noopHandler,
        loadIntoPanel: noopHandler,
      ),
    ];

    final actual = <String, String>{};
    for (final tool in tools) {
      final canonical = _canonicalize(<String, Object?>{
        'name': tool.name,
        'label': tool.label,
        'description': tool.description,
        'executionMode': tool.executionMode?.name,
        'parameters': tool.parameters,
      });
      actual[tool.name] = sha256
          .convert(utf8.encode(jsonEncode(canonical)))
          .toString();
    }

    expect(actual.keys.toSet(), equals(_expectedToolDigests.keys.toSet()));
    final diffs = <String>[];
    for (final entry in _expectedToolDigests.entries) {
      if (actual[entry.key] != entry.value) {
        diffs.add('${entry.key}: expected ${entry.value}, got ${actual[entry.key]}');
      }
    }
    expect(diffs, isEmpty, reason: 'Tool schema diffs:\n${diffs.join('\n')}');
  });

  test('thin declarative toolbox_json helpers preserve exact contracts', () async {
    expect(
      toolboxSingleKeyObject('entry_id'),
      {
        'type': 'object',
        'properties': {
          'entry_id': {'type': 'string'},
        },
        'required': ['entry_id'],
        'additionalProperties': false,
      },
    );
    expect(toolboxInt(minimum: 1, maximum: 50), {
      'type': 'integer',
      'minimum': 1,
      'maximum': 50,
    });
    expect(toolboxEnum(const ['a', 'b']), {
      'type': 'string',
      'enum': ['a', 'b'],
    });
    expect(toolboxStringArray(maxItems: 10), {
      'type': 'array',
      'items': {'type': 'string'},
      'maxItems': 10,
    });
    expect(toolboxTrimmedString({'q': '  hi  '}, 'q'), 'hi');
    expect(toolboxTrimmedString({}, 'q'), '');
    expect(
      toolboxClampedInt({'limit': 500}, 'limit', fallback: 50, min: 1, max: 100),
      100,
    );
    expect(
      toolboxClampedInt({}, 'limit', fallback: 50, min: 1, max: 100),
      50,
    );
    expect(toolboxDouble({'s': 2}, 's'), 2.0);
    expect(toolboxDouble({}, 's'), isNull);
    expect(
      toolboxNullableUpdate(
        {'clear_category': true, 'category_id': 'x'},
        'category_id',
        current: 'old',
        clearKey: 'clear_category',
      ),
      isNull,
    );
    expect(
      toolboxNullableUpdate(
        {'category_id': 'new'},
        'category_id',
        current: 'old',
        clearKey: 'clear_category',
      ),
      'new',
    );
    expect(
      toolboxNullableUpdate(
        {},
        'category_id',
        current: 'old',
        clearKey: 'clear_category',
      ),
      'old',
    );

    final ok = agentToolOk({'id': 'x'});
    expect(ok.isError, isFalse);
    expect(ok.details, {'ok': true, 'id': 'x'});
    expect(
      jsonDecode((ok.content.single as ToolResultTextContent).text),
      {'ok': true, 'id': 'x'},
    );

    var removedIndex = -1;
    final indexTool = toolboxIndexTool(
      name: 'remove_item',
      label: 'Remove Item',
      description: 'Remove by index',
      max: () => 2,
      action: (i) => removedIndex = i,
    );
    final outOfRange = await indexTool.execute('1', {'index': 2});
    expect(outOfRange.isError, isTrue);
    expect((outOfRange.details as Map)['code'], 'invalid_index');
    final valid = await indexTool.execute('2', {'index': 1});
    expect(valid.isError, isFalse);
    expect(removedIndex, 1);
    expect(valid.details, {'ok': true, 'index': 1});
  });
}

Object? _canonicalize(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return <String, Object?>{
      for (final key in keys) key: _canonicalize(value[key]),
    };
  }
  if (value is List) {
    return value.map(_canonicalize).toList(growable: false);
  }
  return value;
}
