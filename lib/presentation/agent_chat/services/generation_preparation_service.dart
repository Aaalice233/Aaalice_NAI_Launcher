import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/agent/agent_types.dart';
import '../../../core/agent/harness/harness_types.dart';
import '../../../core/agent/resources/agent_chat_resource_reference.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/constants/model_capabilities.dart';
import '../../../core/services/anlas_calculator.dart';
import '../../../core/services/character_conversion_service.dart';
import '../../../core/utils/inpaint_mask_utils.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/fixed_tag/fixed_tag_prompt_type.dart';
import '../../../data/models/image/image_params.dart';
import '../../providers/alias_resolver_service.dart';
import '../../providers/character_prompt_provider.dart';
import '../../providers/fixed_tags_provider.dart';
import '../../providers/generation/image_workflow_controller.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/precise_ref_library_provider.dart';
import '../../providers/replication_queue_provider.dart';
import '../../providers/vibe_library_provider.dart';
import 'agent_resource_resolver.dart';
import 'defined_agent_tool.dart';
import 'generated_image_export_writer.dart';
import 'generation_anlas_estimator.dart';
import 'generation_character_orchestration.dart';
import 'generation_enhance_resolver.dart';
import 'generation_preparation_runtime.dart';
import 'generation_save_path_validator.dart';
import 'generation_workspace_path_resolver.dart';

typedef _ResolvedSavePath = ({String? path, GenerationSavePathSource? source});

typedef _RequestGeometry = ({
  int width,
  int height,
  GenerationEnhanceSelection? enhance,
});

class GenerationPreparationService {
  GenerationPreparationService(
    this._ref, {
    required GenerationPreparationRuntime runtime,
    required AgentResourceResolver resourceResolver,
    required GenerationWorkspacePathResolver pathResolver,
    required GeneratedImageExportWriter exportWriter,
    required int maxGenerateCount,
    required GenerationAnlasEstimator anlasEstimator,
    required Future<AgentToolResult> Function(
      String,
      Map<String, dynamic>,
      AbortSignal?,
      AgentToolUpdateCallback?,
    )
    executeGeneration,
    required Future<AgentToolResult> Function(
      Map<String, dynamic>, {
      required GenerationPreparation prepared,
    })
    executeQueue,
    bool referencesGalleryOriginal = false,
  }) : _runtime = runtime,
       _resourceResolver = resourceResolver,
       _pathResolver = pathResolver,
       _savePathValidator = GenerationSavePathValidator(
         pathResolver: pathResolver,
         exportWriter: exportWriter,
       ),
       _maxGenerateCount = maxGenerateCount,
       _anlasEstimator = anlasEstimator,
       _executeGeneration = executeGeneration,
       _executeQueue = executeQueue,
       _referencesGalleryOriginal = referencesGalleryOriginal;
  final Ref _ref;
  final GenerationPreparationRuntime _runtime;
  final AgentResourceResolver _resourceResolver;
  final GenerationWorkspacePathResolver _pathResolver;
  final GenerationSavePathValidator _savePathValidator;
  final int _maxGenerateCount;
  final GenerationAnlasEstimator _anlasEstimator;
  final Future<AgentToolResult> Function(
    String,
    Map<String, dynamic>,
    AbortSignal?,
    AgentToolUpdateCallback?,
  )
  _executeGeneration;
  final Future<AgentToolResult> Function(
    Map<String, dynamic>, {
    required GenerationPreparation prepared,
  })
  _executeQueue;

  /// 调用方不传 save_path 时是否把 saved_path 指向图库原图；内置聊天不需要。
  final bool _referencesGalleryOriginal;

  Future<AgentToolResult> generateLegacy(
    String toolCallId,
    Map<String, dynamic> args, [
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ]) {
    final id = args['preparation_id'] as String?;
    if (id == null) {
      return prepareForKind(GenerationPreparationKind.generate, args);
    }
    if (_runtime.get(id)?.kind != GenerationPreparationKind.generate) {
      return Future.value(
        agentToolError(
          'preparation_kind_mismatch',
          'This preparation was not created by generate_image.',
        ),
      );
    }
    return submitPreparation(
      toolCallId,
      {'preparation_id': id, 'confirmed': args['confirmed']},
      signal,
      onUpdate,
    );
  }

  Future<AgentToolResult> prepare(Map<String, dynamic> args) async {
    final operation = args['operation'] as String?;
    final kind = switch (operation) {
      'generate' => GenerationPreparationKind.generate,
      'queue' => GenerationPreparationKind.queue,
      _ => null,
    };
    if (kind == null) {
      return agentToolError(
        'invalid_operation',
        'Parameter "operation" must be "generate" or "queue".',
      );
    }
    return prepareForKind(kind, args);
  }

  Future<AgentToolResult> prepareForKind(
    GenerationPreparationKind kind,
    Map<String, dynamic> args, {
    ImageParams? baseOverride,
    ImageParams? characterSnapshotOverride,
    EnhanceWorkflowSettings? enhanceDefaultsOverride,
  }) async {
    final prompt = (args['prompt'] as String?)?.trim() ?? '';
    if (prompt.isEmpty) {
      return agentToolError(
        'invalid_prompt',
        'Parameter "prompt" is required.',
      );
    }
    final maximum = kind == GenerationPreparationKind.generate
        ? _maxGenerateCount
        : kMaxQueueCapacity;
    final countValue = args['count'];
    if (countValue != null && countValue is! int) {
      return agentToolError(
        'invalid_count',
        'Parameter "count" must be an integer.',
      );
    }
    final count = countValue as int? ?? 1;
    if (count < 1 || count > maximum) {
      return agentToolError(
        'invalid_count',
        'Parameter "count" must be between 1 and $maximum.',
      );
    }
    if (_disallowedCount(kind, count) case final rejection?) return rejection;

    final ImageParams base =
        baseOverride ?? _ref.read(generationParamsNotifierProvider);

    final promptParts = <String>[prompt];
    final negativePromptParts = <String>[
      (args['negative_prompt'] as String?)?.trim() ?? base.negativePrompt,
    ];
    final promptRefError = await _appendTextReferences(
      args['prompt_refs'],
      promptParts,
      promptType: FixedTagPromptType.positive,
    );
    if (promptRefError != null) return promptRefError;
    final negativeRefError = await _appendTextReferences(
      args['negative_prompt_refs'],
      negativePromptParts,
      promptType: FixedTagPromptType.negative,
    );
    if (negativeRefError != null) return negativeRefError;

    Uint8List? sourceBytes;
    Uint8List? maskBytes;
    var action = kind == GenerationPreparationKind.generate
        ? ImageGenerationAction.generate
        : base.action;
    final sourcePath = (args['source_image'] as String?)?.trim() ?? '';
    if (args['source_ref'] != null) {
      try {
        final source = await _resourceResolver.resolve(
          _resourceResolver.decode(args['source_ref']),
        );
        sourceBytes = source?.bytes;
        if (sourceBytes == null) {
          return agentToolError(
            'resource_unavailable',
            'Source image resource is unavailable.',
          );
        }
        action = ImageGenerationAction.img2img;
        if (args['mask_ref'] != null) {
          final mask = await _resourceResolver.resolve(
            _resourceResolver.decode(args['mask_ref']),
          );
          maskBytes = mask?.bytes;
          if (maskBytes == null) {
            return agentToolError(
              'resource_unavailable',
              'Mask image resource is unavailable.',
            );
          }
          action = ImageGenerationAction.infill;
        }
      } on FormatException catch (error) {
        return agentToolError('invalid_resource_ref', '$error');
      }
    } else if (sourcePath.isNotEmpty) {
      if (kind == GenerationPreparationKind.queue) {
        return agentToolError(
          'unsupported_queue_source',
          'queue preparations do not support source_image.',
        );
      }
      try {
        final resolved = await _pathResolver.resolveLocalImagePath(sourcePath);
        final file = File(resolved);
        if (!file.existsSync()) {
          return agentToolError('source_not_found', 'Source image not found.');
        }
        sourceBytes = await file.readAsBytes();
        action = ImageGenerationAction.img2img;
        final maskPath = (args['mask_image'] as String?)?.trim() ?? '';
        if (maskPath.isNotEmpty) {
          final resolvedMask = await _pathResolver.resolveLocalImagePath(
            maskPath,
          );
          final maskFile = File(resolvedMask);
          if (!maskFile.existsSync()) {
            return agentToolError('mask_not_found', 'Mask image not found.');
          }
          maskBytes = await maskFile.readAsBytes();
          action = ImageGenerationAction.infill;
        }
      } on Object {
        return agentToolError(
          'image_path_not_permitted',
          'Image path is not permitted.',
        );
      }
    }

    // 外部蒙版的低灰度选区会被官网 alpha>155 采样丢掉，与聚焦裁切等处的 ≥32 判定不一致。
    if (maskBytes != null) {
      maskBytes = await InpaintMaskUtils.normalizeMaskBytesAsync(maskBytes);
    }

    final enhanceDefaults = args['enhance'] == null
        ? null
        : enhanceDefaultsOverride ??
              _ref.read(imageWorkflowControllerProvider).enhance;
    final geometryResult = await _resolveRequestGeometry(
      args,
      base: base,
      sourceBytes: sourceBytes,
      maskBytes: maskBytes,
      enhanceDefaults: enhanceDefaults,
    );
    if (geometryResult.errorOrNull case final rejection?) return rejection;
    final geometry = geometryResult.valueOrNull!;
    final enhance = geometry.enhance;
    final resolutionIssue = NaiResolutionAdapter.validateGenerationResolution(
      geometry.width,
      geometry.height,
    );
    if (resolutionIssue != null) {
      return agentToolError(
        'invalid_resolution',
        'Invalid generation resolution ${geometry.width}x${geometry.height}. '
            'Width and height must be multiples of 64 and total pixels must '
            'not exceed ${NaiResolutionAdapter.officialMaxPixels}.',
      );
    }

    double ratio(String key, double fallback) {
      final value = (args[key] as num?)?.toDouble();
      return value == null ? fallback : value.clamp(0.0, 0.99);
    }

    final vibeReferences = [...base.vibeReferencesV4];
    for (final value in args['vibe_refs'] as List? ?? const []) {
      try {
        final resolved = await _resourceResolver.resolve(
          _resourceResolver.decode(value),
        );
        final id = resolved?.vibeEntryId;
        final entry = id == null
            ? null
            : (await _ref
                      .read(vibeLibraryNotifierProvider.notifier)
                      .resolveEntriesByIds([id]))
                  .firstOrNull;
        if (entry == null) {
          return agentToolError(
            'resource_unavailable',
            'A Vibe library resource is unavailable.',
          );
        }
        vibeReferences.add(entry.toVibeReference());
      } on FormatException catch (error) {
        return agentToolError('invalid_resource_ref', '$error');
      }
    }
    final preciseReferences = [...base.preciseReferences];
    for (final value in args['precise_reference_refs'] as List? ?? const []) {
      try {
        final resolved = await _resourceResolver.resolve(
          _resourceResolver.decode(value),
        );
        final id = resolved?.preciseReferenceEntryId;
        final entry = id == null
            ? null
            : _ref
                  .read(preciseRefLibraryNotifierProvider)
                  .entries
                  .where((candidate) => candidate.id == id)
                  .firstOrNull;
        if (resolved?.bytes == null || entry == null) {
          return agentToolError(
            'resource_unavailable',
            'A precise-reference resource is unavailable.',
          );
        }
        preciseReferences.add(
          PreciseReference(
            image: resolved!.bytes!,
            type: entry.type,
            preferSameOutfit: entry.preferSameOutfit,
            strength: entry.strength,
            fidelity: entry.fidelity,
          ),
        );
      } on FormatException catch (error) {
        return agentToolError('invalid_resource_ref', '$error');
      }
    }
    final hasExplicitCharacters = args.containsKey('characters');
    if (!hasExplicitCharacters) {
      // MCP 客户端会把 schema 默认值实例化进 arguments，key 是否存在不代表调用方
      // 意图，只能按值判断：继承的编辑器状态无坐标可用，custom 会被静默丢弃。
      try {
        final requested = GenerationCharacterOrchestrator.parseLayoutMode(
          args['character_layout_mode'],
        );
        if (requested == GenerationCharacterLayoutMode.custom) {
          return agentToolError(
            'character_layout_without_characters',
            'character_layout_mode custom requires an explicit characters '
                'snapshot; omit it to inherit the current character editor '
                'layout.',
          );
        }
      } on GenerationCharacterValidationException catch (error) {
        return agentToolError(error.code, error.message);
      }
    }

    late final List<CharacterPrompt> characters;
    late final bool useCoords;
    if (hasExplicitCharacters) {
      try {
        final snapshot = GenerationCharacterOrchestrator.normalizeExplicit(
          rawCharacters: args['characters'],
          rawLayoutMode: args['character_layout_mode'],
          model: base.model,
        );
        characters = snapshot.characters;
        useCoords = snapshot.useCoords;
      } on GenerationCharacterValidationException catch (error) {
        return agentToolError(error.code, error.message);
      }
    } else {
      final override = characterSnapshotOverride;
      if (override != null) {
        characters = override.characters;
        useCoords = override.useCoords;
      } else {
        final config = _ref.read(characterPromptNotifierProvider);
        final conversion = CharacterConversionService(
          aliasResolver: _ref
              .read(aliasResolverServiceProvider.notifier)
              .resolveAliases,
        ).convert(config);
        characters = conversion.characters;
        useCoords = conversion.useCoords;
      }
      final limit = ModelCapabilityRegistry.of(base.model).maxCharacters;
      if (characters.isNotEmpty && limit == 0) {
        return agentToolError(
          'model_character_unsupported',
          'Model ${base.model} does not support character prompts.',
        );
      }
      if (characters.length > limit) {
        return agentToolError(
          'model_character_limit',
          'Model ${base.model} supports at most $limit characters; '
              '${characters.length} enabled characters are configured.',
        );
      }
    }

    final params = base.copyWith(
      prompt: promptParts.where((value) => value.isNotEmpty).join(', '),
      negativePrompt: negativePromptParts
          .where((value) => value.isNotEmpty)
          .join(', '),
      width: geometry.width,
      height: geometry.height,
      seed: (args['seed'] as num?)?.toInt() ?? -1,
      nSamples: kind == GenerationPreparationKind.generate ? count : 1,
      action: action,
      sourceImage: sourceBytes,
      maskImage: maskBytes,
      strength: enhance?.plan.strength ?? ratio('strength', base.strength),
      noise: enhance?.plan.noise ?? ratio('noise', base.noise),
      inpaintStrength: ratio('inpaint_strength', base.inpaintStrength),
      // 基底取自生成页，页面停在增强面板时两个一次性标记会跟着漏进普通请求。
      upscaledEnhance: enhance?.plan.maxScale ?? false,
      isEnhanceRequest: enhance != null,
      vibeReferencesV4: vibeReferences,
      preciseReferences: preciseReferences,
      characters: characters,
      useCoords: useCoords,
    );
    final batchSize = _anlasEstimator.currentBatchSize;
    final billing = await _anlasEstimator.freshBilling();
    final estimate = _anlasEstimator.estimate(
      params,
      requestCount: kind.requestCount(count),
      batchSize: batchSize,
      billing: billing,
    );
    if (estimate == AnlasCalculator.invalidCost) {
      return agentToolError(
        'invalid_cost',
        'Unable to estimate Anlas for these parameters.',
      );
    }
    final savePathResult = await _resolveSavePath(kind, args, count, batchSize);
    if (savePathResult.errorOrNull case final rejection?) return rejection;

    final canonicalArgs = Map<String, dynamic>.from(args)
      ..remove('operation')
      ..remove('preparation_id')
      ..remove('confirmed');
    final preparation = _runtime.add(
      GenerationPreparation(
        kind: kind,
        baseParams: base,
        params: params,
        batchSize: batchSize,
        count: count,
        autoStart: args['auto_start'] as bool? ?? true,
        estimatedAnlas: estimate,
        billing: billing,
        arguments: canonicalArgs,
        savePath: savePathResult.valueOrNull?.path,
        savePathSource: savePathResult.valueOrNull?.source,
        enhance: enhance,
        enhanceDefaults: enhanceDefaults,
      ),
    );
    return agentToolJsonResult(preparation.toJson());
  }

  /// 生成多张要连续发多个请求；用户没开自动连续生成时直接拒绝，不悄悄少出。
  AgentToolResult? _disallowedCount(GenerationPreparationKind kind, int count) {
    if (kind != GenerationPreparationKind.generate ||
        count == 1 ||
        _ref.read(generationAutoContinueAllowedProvider)) {
      return null;
    }
    return agentToolError(
      'auto_continue_disabled',
      'Automatic continuous generation is off in the launcher, so one '
          'submission produces one request. Use count 1. Only the user can '
          'turn it on in Settings > Generation; do not submit repeatedly to '
          'reach the requested count.',
    );
  }

  Future<HarnessResult<_RequestGeometry, AgentToolResult>>
  _resolveRequestGeometry(
    Map<String, dynamic> args, {
    required ImageParams base,
    required Uint8List? sourceBytes,
    required Uint8List? maskBytes,
    required EnhanceWorkflowSettings? enhanceDefaults,
  }) async {
    final requestedWidth = (args['width'] as num?)?.toInt();
    final requestedHeight = (args['height'] as num?)?.toInt();
    final rawEnhance = args['enhance'];
    if (rawEnhance != null) {
      if (sourceBytes == null) {
        return err(
          agentToolError(
            'enhance_requires_source',
            'enhance needs source_ref or source_image.',
          ),
        );
      }
      if (maskBytes != null) {
        return err(
          agentToolError(
            'enhance_with_mask',
            'enhance cannot be combined with a mask; use inpainting instead.',
          ),
        );
      }
      if (requestedWidth != null || requestedHeight != null) {
        return err(
          agentToolError(
            'enhance_size_conflict',
            'enhance derives width and height from the source and '
                'enhance.scale; omit width and height.',
          ),
        );
      }
      double? callerRatio(String key) =>
          (args[key] as num?)?.toDouble().clamp(0.0, 0.99);
      final resolved = await GenerationEnhanceResolver.resolve(
        rawEnhance: rawEnhance,
        base: base,
        source: sourceBytes,
        pageDefaults: enhanceDefaults!,
        callerStrength: callerRatio('strength'),
        callerNoise: callerRatio('noise'),
      );
      if (resolved.errorOrNull case final rejection?) return err(rejection);
      final enhance = resolved.valueOrNull!;
      return ok((
        width: enhance.plan.width,
        height: enhance.plan.height,
        enhance: enhance,
      ));
    }
    if (sourceBytes != null &&
        requestedWidth == null &&
        requestedHeight == null) {
      // 发送前的重采样不保持宽高比，沿用生成页尺寸会把底图拉伸变形。
      final imported = await NaiResolutionAdapter.describeImageForImportAsync(
        sourceBytes,
        isStableDiffusionFamily: ImageModels.usesStableDiffusionImportBounds(
          base.model,
        ),
      );
      if (imported != null) {
        return ok((
          width: imported.width,
          height: imported.height,
          enhance: null,
        ));
      }
    }
    return ok((
      width: requestedWidth ?? base.width,
      height: requestedHeight ?? base.height,
      enhance: null,
    ));
  }

  Future<HarnessResult<_ResolvedSavePath, AgentToolResult>> _resolveSavePath(
    GenerationPreparationKind kind,
    Map<String, dynamic> args,
    int count,
    int batchSize,
  ) async {
    final requested = args['save_path'];
    if (kind == GenerationPreparationKind.queue &&
        requested is String &&
        requested.trim().isNotEmpty) {
      return err(
        agentToolError(
          'unsupported_queue_save_path',
          'queue preparations do not support save_path.',
        ),
      );
    }
    final validated = await _savePathValidator.validate(
      requested,
      total: count * batchSize,
    );
    if (validated.errorOrNull case final rejection?) return err(rejection);
    final path = validated.valueOrNull;
    return ok(
      path == null
          ? _resolveDefaultSavePath(kind)
          : (path: path, source: GenerationSavePathSource.caller),
    );
  }

  /// 调用方没给 save_path 时不写任何副本，最多把 saved_path 指向图库原图。
  _ResolvedSavePath _resolveDefaultSavePath(GenerationPreparationKind kind) {
    final references =
        kind == GenerationPreparationKind.generate &&
        _referencesGalleryOriginal;
    return (
      path: null,
      source: references ? GenerationSavePathSource.galleryOriginal : null,
    );
  }

  Future<AgentToolResult?> _appendTextReferences(
    dynamic rawReferences,
    List<String> target, {
    required FixedTagPromptType promptType,
  }) async {
    final appendedResources =
        <
          ({
            AgentChatResourceKind kind,
            String source,
            String id,
            String? media,
          })
        >{};
    for (final value in rawReferences as List? ?? const []) {
      try {
        final resolved = await _resourceResolver.resolve(
          _resourceResolver.decode(value),
        );
        final text = resolved?.text?.trim();
        if (resolved == null || text == null || text.isEmpty) {
          return agentToolError(
            'resource_unavailable',
            'A prompt resource is unavailable or has no text.',
          );
        }
        final reference = resolved.reference;
        final identity = (
          kind: reference.kind,
          source: reference.source,
          id: reference.resourceId,
          media: reference.mediaId,
        );
        if (!appendedResources.add(identity)) continue;

        if (reference.kind == AgentChatResourceKind.fixedTag &&
            _isEnabledFixedTag(reference.resourceId, promptType)) {
          continue;
        }
        target.add(text);
      } on FormatException catch (error) {
        return agentToolError('invalid_resource_ref', '$error');
      }
    }
    return null;
  }

  bool _isEnabledFixedTag(String id, FixedTagPromptType promptType) => _ref
      .read(fixedTagsNotifierProvider)
      .entries
      .any(
        (entry) =>
            entry.id == id && entry.enabled && entry.promptType == promptType,
      );

  Future<AgentToolResult> inspectPreparation(Map<String, dynamic> args) async {
    final preparation = _runtime.get(args['preparation_id'] as String? ?? '');
    return preparation == null
        ? agentToolError(
            'preparation_not_found',
            'Generation preparation not found.',
          )
        : agentToolJsonResult(preparation.toJson());
  }

  Future<AgentToolResult> updatePreparation(Map<String, dynamic> args) async {
    final id = args['preparation_id'] as String? ?? '';
    final current = _runtime.get(id);
    if (current == null ||
        current.status != GenerationPreparationStatus.prepared) {
      return agentToolError(
        'preparation_not_active',
        'Generation preparation is not active.',
      );
    }
    final merged = Map<String, dynamic>.from(current.arguments);
    for (final entry in args.entries) {
      if (entry.key != 'preparation_id') merged[entry.key] = entry.value;
    }
    final result = await prepareForKind(
      current.kind,
      merged,
      baseOverride: current.baseParams,
      characterSnapshotOverride: current.params,
      enhanceDefaultsOverride: current.enhanceDefaults,
    );
    if (!result.isError) _runtime.cancel(id);
    return result;
  }

  Future<AgentToolResult> cancelPreparation(Map<String, dynamic> args) async {
    final id = args['preparation_id'] as String? ?? '';
    if (!_runtime.cancel(id)) {
      return agentToolError(
        'preparation_not_active',
        'Generation preparation is not active.',
      );
    }
    return agentToolJsonResult({
      'ok': true,
      'preparation_id': id,
      'status': 'cancelled',
    });
  }

  Future<AgentToolResult> submitPreparation(
    String toolCallId,
    Map<String, dynamic> args, [
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ]) async {
    final preparation = _runtime.get(args['preparation_id'] as String? ?? '');
    if (preparation == null ||
        preparation.status != GenerationPreparationStatus.prepared) {
      return agentToolError(
        'preparation_not_active',
        'Generation preparation is not active.',
      );
    }
    if (preparation.estimatedAnlas != 0 && args['confirmed'] != true) {
      return agentToolError(
        'confirmation_required',
        'A paid preparation requires confirmed=true and tool permission approval.',
      );
    }
    if (_disallowedCount(preparation.kind, preparation.count)
        case final rejection?) {
      return rejection;
    }
    preparation.status = GenerationPreparationStatus.submitted;
    if (preparation.kind == GenerationPreparationKind.queue) {
      return _executeQueue(preparation.arguments, prepared: preparation);
    }
    final executionArgs = Map<String, dynamic>.from(preparation.arguments)
      ..['_prepared_generation'] = preparation;
    return _executeGeneration(toolCallId, executionArgs, signal, onUpdate);
  }

  Future<AgentToolResult> queueLegacy(
    String toolCallId,
    Map<String, dynamic> args, [
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ]) {
    final id = args['preparation_id'] as String?;
    if (id == null) {
      return prepareForKind(GenerationPreparationKind.queue, args);
    }
    if (_runtime.get(id)?.kind != GenerationPreparationKind.queue) {
      return Future.value(
        agentToolError(
          'preparation_kind_mismatch',
          'This preparation was not created by queue_image_task.',
        ),
      );
    }
    return submitPreparation(
      toolCallId,
      {'preparation_id': id, 'confirmed': args['confirmed']},
      signal,
      onUpdate,
    );
  }

  // -------------------------------------------------------------------------
  // generate_image
  // -------------------------------------------------------------------------
}
