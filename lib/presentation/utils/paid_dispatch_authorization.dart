import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/model_capabilities.dart';
import '../../core/network/nai_api_endpoint.dart';
import '../../core/network/nai_api_endpoint_service.dart';
import '../../core/services/anlas_calculator.dart';
import '../../core/storage/replication_queue_blob_store.dart';
import '../../core/storage/replication_queue_blob_store_provider.dart';
import '../../core/utils/json_utf8_stream.dart';
import '../../data/models/image/image_params.dart';
import '../../data/models/queue/replication_task.dart';
import '../../data/models/queue/replication_task_generation_snapshot.dart';
import '../../data/models/vibe/vibe_reference.dart';
import '../../data/services/auth_provider.dart';
import '../providers/generation/image_workflow_controller.dart';
import '../providers/image_generation_provider.dart';
import '../providers/queued_generation_request.dart';
import '../providers/subscription_billing.dart';
import '../providers/subscription_provider.dart';

/// 单张 V4+ Vibe 服务端编码固定消耗（2 Anlas）。
const int kVibeEncodingAnlasCost = 2;

/// 可能产生 Anlas 消耗的操作类别。
enum PaidOperationKind {
  generation,
  inpaint,
  vibeEncoding,
  directorTool,
  cloudUpscale,
  queueBatch,
}

/// 付费操作的 Anlas 预估结果。
///
/// 未知或不可计算的预估永远表示为 [UnknownPaidCostEstimate]，绝不允许当作 0 放行。
sealed class PaidCostEstimate {
  const PaidCostEstimate();

  bool get requiresConfirmation;

  int? get authorizedCostCeiling;
}

/// 明确可计算的 Anlas 预估。
///
/// [knownCost] 表示当前已知订阅视图下的预估，[confirmationCost] 表示在订阅或配额
/// 未核实时的最坏扣费上限。两者均严格非负。
final class KnownPaidCostEstimate extends PaidCostEstimate {
  const KnownPaidCostEstimate({
    required this.knownCost,
    int? confirmationCost,
  }) : confirmationCost = confirmationCost ?? knownCost,
       assert(knownCost >= 0),
       assert((confirmationCost ?? knownCost) >= 0);

  const KnownPaidCostEstimate.free() : knownCost = 0, confirmationCost = 0;

  final int knownCost;
  final int confirmationCost;

  bool get isFree => knownCost == 0 && confirmationCost == 0;

  bool get isUnverifiedCeiling => confirmationCost > knownCost;

  @override
  bool get requiresConfirmation => confirmationCost > 0;

  @override
  int get authorizedCostCeiling => confirmationCost;

  /// 将原始整数估算转换为强类型结果；`null` 或负数（含 [AnlasCalculator.invalidCost]）
  /// 一律映射为 [UnknownPaidCostEstimate]，绝不转换为 0。
  static PaidCostEstimate fromRaw({
    required int? knownCost,
    int? confirmationCost,
    String reason = 'estimate_unavailable',
  }) {
    final effectiveKnown = knownCost;
    final effectiveCeiling = confirmationCost ?? knownCost;
    if (effectiveKnown == null ||
        effectiveCeiling == null ||
        effectiveKnown < 0 ||
        effectiveCeiling < 0) {
      return UnknownPaidCostEstimate(reason: reason);
    }
    return KnownPaidCostEstimate(
      knownCost: effectiveKnown,
      confirmationCost: effectiveCeiling,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KnownPaidCostEstimate &&
      other.knownCost == knownCost &&
      other.confirmationCost == confirmationCost;

  @override
  int get hashCode => Object.hash(knownCost, confirmationCost);
}

/// 估算未知、不可用或超限；绝不按 0 放行。
final class UnknownPaidCostEstimate extends PaidCostEstimate {
  const UnknownPaidCostEstimate({this.reason = 'estimate_unavailable'});

  final String reason;

  @override
  bool get requiresConfirmation => true;

  @override
  int? get authorizedCostCeiling => null;

  @override
  bool operator ==(Object other) =>
      other is UnknownPaidCostEstimate && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;
}

/// 绑定单次或批次扣费授权的账号、端点与订阅计费上下文。
@immutable
class PaidDispatchIdentity {
  const PaidDispatchIdentity({
    required this.accountId,
    required this.endpointSignature,
    required this.billing,
  });

  final String? accountId;
  final String endpointSignature;
  final SubscriptionBillingView billing;

  static String endpointSignatureOf(NaiApiEndpointConfig config) =>
      '${config.mainBaseUrl}|${config.imageBaseUrl}';

  /// 第三方或不支持订阅查询的端点不能假定拥有官方 Opus 免费额度。
  static SubscriptionBillingView effectiveBillingOf(
    AuthState auth,
    SubscriptionBillingView raw,
  ) => auth.subscriptionUnsupported ? SubscriptionBillingView.unverified : raw;

  static PaidDispatchIdentity capture(
    ProviderContainer container, {
    SubscriptionBillingView? billing,
  }) {
    final auth = container.read(authNotifierProvider);
    final endpoint = container.read(naiApiEndpointServiceProvider).current;
    final SubscriptionBillingView rawBilling =
        billing ?? container.read(subscriptionNotifierProvider.notifier).billingView;
    return PaidDispatchIdentity(
      accountId: auth.accountId,
      endpointSignature: endpointSignatureOf(endpoint),
      billing: effectiveBillingOf(auth, rawBilling),
    );
  }

  static PaidDispatchIdentity captureFromRef(
    Ref ref, {
    SubscriptionBillingView? billing,
  }) {
    final auth = ref.read(authNotifierProvider);
    final endpoint = ref.read(naiApiEndpointServiceProvider).current;
    final SubscriptionBillingView rawBilling =
        billing ?? ref.read(subscriptionNotifierProvider.notifier).billingView;
    return PaidDispatchIdentity(
      accountId: auth.accountId,
      endpointSignature: endpointSignatureOf(endpoint),
      billing: effectiveBillingOf(auth, rawBilling),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PaidDispatchIdentity &&
      other.accountId == accountId &&
      other.endpointSignature == endpointSignature &&
      other.billing == billing;

  @override
  int get hashCode => Object.hash(accountId, endpointSignature, billing);

  @override
  String toString() =>
      'PaidDispatchIdentity(accountId: $accountId, '
      'endpoint: $endpointSignature, billing: $billing)';
}

/// 单次付费派发的不可变授权凭证。
@immutable
class PaidDispatchAuthorization {
  const PaidDispatchAuthorization({
    required this.identity,
    required this.operation,
    required this.requestFingerprint,
    required this.estimate,
    required this.authorizedCostCeiling,
  });

  final PaidDispatchIdentity identity;
  final PaidOperationKind operation;
  final String requestFingerprint;
  final PaidCostEstimate estimate;
  final int? authorizedCostCeiling;
}

/// 单账号下不可变队列批次的扣费授权与上限账本。
///
/// 账号、端点、订阅计费视图、任务顺序或内容指纹变化，以及收费重试或超出剩余上限时，
/// 必须停止自动派发并重新取得用户确认。
@immutable
class QueueBatchAuthorization {
  const QueueBatchAuthorization({
    required this.identity,
    required this.orderedTaskIds,
    required this.taskFingerprintsById,
    required this.estimatedTotalAnlas,
    required this.authorizedCostCeiling,
    this.spentAnlas = 0,
  });

  final PaidDispatchIdentity identity;
  final List<String> orderedTaskIds;
  final Map<String, String> taskFingerprintsById;
  final int estimatedTotalAnlas;
  final int authorizedCostCeiling;
  final int spentAnlas;

  int get remainingCeiling =>
      (authorizedCostCeiling - spentAnlas).clamp(0, authorizedCostCeiling);

  bool matchesIdentity(PaidDispatchIdentity current) => identity == current;

  QueueBatchAuthorization recordSpend(int cost) => QueueBatchAuthorization(
    identity: identity,
    orderedTaskIds: orderedTaskIds,
    taskFingerprintsById: taskFingerprintsById,
    estimatedTotalAnlas: estimatedTotalAnlas,
    authorizedCostCeiling: authorizedCostCeiling,
    spentAnlas: spentAnlas + (cost > 0 ? cost : 0),
  );

  /// 校验剩余任务是否为原授权批次的有序不可变子序列（前序任务可已完成移除，
  /// 但不允许新增、重排或修改任何剩余任务内容）。
  bool matchesRemainingTasks(
    List<ReplicationTask> remainingTasks,
    Map<String, String> currentFingerprintsById,
  ) {
    if (remainingTasks.isEmpty) return true;
    var previousIndex = -1;
    for (final task in remainingTasks) {
      final expectedFingerprint = taskFingerprintsById[task.id];
      if (expectedFingerprint == null) return false;
      if (currentFingerprintsById[task.id] != expectedFingerprint) {
        return false;
      }
      final orderIndex = orderedTaskIds.indexOf(task.id);
      if (orderIndex <= previousIndex) return false;
      previousIndex = orderIndex;
    }
    return true;
  }

  /// 计算单个队列任务的可计费内容指纹（忽略 status/startedAt/completedAt/retryCount 等运行态字段）。
  static String fingerprintTaskContent(
    ReplicationTask task, {
    required ImageParams pageParams,
    required int pageBatchSize,
    required GenerationFocusedSnapshot pageFocused,
  }) {
    final hasSnapshot = task.generationSnapshot != null;
    final payload = <String, Object?>{
      'id': task.id,
      'prompt': task.prompt,
      'negativePrompt': task.negativePrompt,
      'applyNegativePrompt': task.applyNegativePrompt,
      'seed': task.seed,
      'sampler': task.sampler,
      'steps': task.steps,
      'cfgScale': task.cfgScale,
      'model': task.model,
      'width': task.width,
      'height': task.height,
      'characterPrompts': [
        if (task.characterPrompts != null)
          for (final c in task.characterPrompts!) c.toJson(),
      ],
      'generationSnapshot': task.generationSnapshot,
      if (!hasSnapshot)
        'pageFallback': <String, Object?>{
          'model': pageParams.model,
          'width': pageParams.width,
          'height': pageParams.height,
          'steps': pageParams.steps,
          'nSamples': pageParams.nSamples,
          'batchSize': pageBatchSize,
          'action': pageParams.action.name,
          'smea': pageParams.smea,
          'smeaDyn': pageParams.smeaDyn,
          'strength': pageParams.strength,
          'inpaintStrength': pageParams.inpaintStrength,
          'focusedEnabled': pageFocused.enabled,
          'focusedMinMp': pageFocused.minimumContextMegaPixels,
          'focusedCrop': pageFocused.contextCrop == null
              ? null
              : [
                  pageFocused.contextCrop!.left,
                  pageFocused.contextCrop!.top,
                  pageFocused.contextCrop!.width,
                  pageFocused.contextCrop!.height,
                ],
          'focusedSelection': pageFocused.selectionRect == null
              ? null
              : [
                  pageFocused.selectionRect!.left,
                  pageFocused.selectionRect!.top,
                  pageFocused.selectionRect!.width,
                  pageFocused.selectionRect!.height,
                ],
          'vibeCount': pageParams.vibeReferencesV4.length,
          'unencodedVibes': pageParams.vibeReferencesV4
              .where((v) => v.enabled && v.needsEncodingForModel(pageParams.model))
              .length,
          'preciseRefs': pageParams.preciseReferences.length,
        },
    };
    return JsonUtf8Stream.sha256Digest(payload).toString();
  }

  /// 对整批待执行任务生成统一估算与内容指纹。
  /// 任一任务无法估算或成本非法时返回 [UnknownPaidCostEstimate]，绝不按 0 放行。
  static Future<
    ({
      PaidCostEstimate estimate,
      List<String> orderedTaskIds,
      Map<String, String> fingerprintsById,
    })
  >
  estimateBatch({
    required ProviderContainer container,
    required List<ReplicationTask> tasks,
    required SubscriptionBillingView billing,
    SubscriptionBillingView? worstCaseBilling,
  }) async {
    final base = container.read(generationParamsNotifierProvider);
    final pageBatchSize = container.read(imagesPerRequestProvider).clamp(1, 4);
    final pageFocused = container
        .read(imageWorkflowControllerProvider)
        .focusedSnapshot;
    final blobStore = container.read(replicationQueueBlobStoreProvider);

    final orderedIds = <String>[];
    final fingerprintsById = <String, String>{};
    var knownTotal = 0;
    var ceilingTotal = 0;
    final effectiveWorstCase = worstCaseBilling ?? billing;

    for (final task in tasks) {
      orderedIds.add(task.id);
      fingerprintsById[task.id] = fingerprintTaskContent(
        task,
        pageParams: base,
        pageBatchSize: pageBatchSize,
        pageFocused: pageFocused,
      );

      final snapshot = task.generationSnapshot;
      ImageParams? snapshotParams;
      if (snapshot != null) {
        try {
          snapshotParams = await ReplicationTaskGenerationSnapshot.decode(
            snapshot,
            blobStore,
            verify: QueueBlobVerification.lengthOnly,
          );
        } on QueueBlobReadFailedException {
          return (
            estimate: const UnknownPaidCostEstimate(
              reason: 'queue_images_unavailable',
            ),
            orderedTaskIds: orderedIds,
            fingerprintsById: fingerprintsById,
          );
        } on FormatException {
          return (
            estimate: const UnknownPaidCostEstimate(
              reason: 'invalid_queue_snapshot',
            ),
            orderedTaskIds: orderedIds,
            fingerprintsById: fingerprintsById,
          );
        }
      }

      final focused = snapshot == null
          ? null
          : queuedFocusedOverride(
              ReplicationTaskGenerationSnapshot.decodeFocused(snapshot),
            );
      final batchSize =
          (snapshot == null
                  ? pageBatchSize
                  : (ReplicationTaskGenerationSnapshot.decodeBatchSize(
                          snapshot,
                        ) ??
                        pageBatchSize))
              .clamp(1, 4);

      final ImageParams pricedParams;
      try {
        pricedParams = await resolveFocusedBillingParams(
          resolveQueuedTaskParams(
            task,
            base: base,
            snapshotParams: snapshotParams,
          ),
          focused ?? pageFocused,
        );
      } catch (_) {
        return (
          estimate: const UnknownPaidCostEstimate(
            reason: 'focused_geometry_unavailable',
          ),
          orderedTaskIds: orderedIds,
          fingerprintsById: fingerprintsById,
        );
      }

      final taskKnown = AnlasCalculator.calculate(
        pricedParams,
        batchCount: pricedParams.nSamples,
        batchSize: batchSize,
        isOpus: billing.isOpus,
        opusQuotaExhausted: billing.opusQuotaExhausted,
      );
      final taskCeiling = AnlasCalculator.calculate(
        pricedParams,
        batchCount: pricedParams.nSamples,
        batchSize: batchSize,
        isOpus: effectiveWorstCase.isOpus,
        opusQuotaExhausted: effectiveWorstCase.opusQuotaExhausted,
      );
      if (taskKnown < 0 || taskCeiling < 0) {
        return (
          estimate: const UnknownPaidCostEstimate(reason: 'invalid_task_cost'),
          orderedTaskIds: orderedIds,
          fingerprintsById: fingerprintsById,
        );
      }
      knownTotal += taskKnown;
      ceilingTotal += taskCeiling;
    }

    return (
      estimate: KnownPaidCostEstimate(
        knownCost: knownTotal,
        confirmationCost: ceilingTotal,
      ),
      orderedTaskIds: orderedIds,
      fingerprintsById: fingerprintsById,
    );
  }

  /// 计算单条待提交任务的 Anlas 成本（返回 [UnknownPaidCostEstimate] 当无法计算或非法时）。
  static Future<PaidCostEstimate> estimateSingleSubmission({
    required ImageParams params,
    required int batchSize,
    required GenerationFocusedSnapshot focused,
    required SubscriptionBillingView billing,
    SubscriptionBillingView? worstCaseBilling,
  }) async {
    final effectiveBatchSize = batchSize.clamp(1, 4);
    final effectiveWorstCase = worstCaseBilling ?? billing;
    final ImageParams pricedParams;
    try {
      pricedParams = await resolveFocusedBillingParams(params, focused);
    } catch (_) {
      return const UnknownPaidCostEstimate(
        reason: 'focused_geometry_unavailable',
      );
    }
    final knownCost = AnlasCalculator.calculate(
      pricedParams,
      batchCount: pricedParams.nSamples,
      batchSize: effectiveBatchSize,
      isOpus: billing.isOpus,
      opusQuotaExhausted: billing.opusQuotaExhausted,
    );
    final ceilingCost = AnlasCalculator.calculate(
      pricedParams,
      batchCount: pricedParams.nSamples,
      batchSize: effectiveBatchSize,
      isOpus: effectiveWorstCase.isOpus,
      opusQuotaExhausted: effectiveWorstCase.opusQuotaExhausted,
    );
    return KnownPaidCostEstimate.fromRaw(
      knownCost: knownCost,
      confirmationCost: ceilingCost,
      reason: 'invalid_task_cost',
    );
  }
}

/// 估算 Vibe 编码或库参数重编码操作的 Anlas 消耗。
///
/// 本地模型不支持预编码、或目标编码已命中缓存时返回免费 [KnownPaidCostEstimate.free]；
/// 需要向服务端发起编码请求时按每条 [AnlasCalculator.vibeEncodingCost]（2 Anlas）计费。
PaidCostEstimate estimateVibeEncodingPaidCost({
  required String model,
  required Iterable<VibeReference> vibes,
  required bool Function(
    Uint8List rawImage, {
    required String model,
    required double informationExtracted,
  })
  hasCachedEncoding,
  double? overrideInfoExtracted,
}) {
  if (!ModelCapabilityRegistry.of(model).supportsEncodedVibeTransfer) {
    return const KnownPaidCostEstimate.free();
  }
  var paidCount = 0;
  for (final vibe in vibes) {
    final targetInfoExtracted = overrideInfoExtracted == null
        ? vibe.infoExtracted
        : VibeReference.sanitizeInfoExtracted(overrideInfoExtracted);
    final needsEncode =
        vibe.needsEncodingForModel(model) ||
        (vibe.canReencodeFromRawSource &&
            targetInfoExtracted != vibe.infoExtracted);
    if (!needsEncode) continue;
    final raw = vibe.rawImageData;
    if (raw == null || raw.isEmpty) continue;
    if (hasCachedEncoding(
      raw,
      model: model,
      informationExtracted: targetInfoExtracted,
    )) {
      continue;
    }
    paidCount++;
  }
  return KnownPaidCostEstimate(
    knownCost: paidCount * kVibeEncodingAnlasCost,
  );
}

/// 生成页单个生成请求的稳定指纹（用于把确认绑定到被报价的请求）。
String fingerprintGenerationRequest({
  required ImageParams params,
  required int batchSize,
  required GenerationFocusedSnapshot focused,
}) {
  final payload = <String, Object?>{
    'prompt': params.prompt,
    'negativePrompt': params.negativePrompt,
    'model': params.model,
    'width': params.width,
    'height': params.height,
    'steps': params.steps,
    'scale': params.scale,
    'seed': params.seed,
    'sampler': params.sampler,
    'nSamples': params.nSamples,
    'batchSize': batchSize,
    'action': params.action.name,
    'smea': params.smea,
    'smeaDyn': params.smeaDyn,
    'strength': params.strength,
    'inpaintStrength': params.inpaintStrength,
    'hasSource': params.sourceImage != null,
    'sourceLen': params.sourceImage?.length ?? 0,
    'hasMask': params.maskImage != null,
    'maskLen': params.maskImage?.length ?? 0,
    'vibeCount': params.vibeReferencesV4.length,
    'unencodedVibes': params.vibeReferencesV4
        .where((v) => v.enabled && v.needsEncodingForModel(params.model))
        .length,
    'preciseRefCount': params.preciseReferences.length,
    'focusedEnabled': focused.enabled,
    'focusedMinMp': focused.minimumContextMegaPixels,
    'focusedCrop': focused.contextCrop?.toString(),
    'focusedSelection': focused.selectionRect?.toString(),
  };
  return base64UrlEncode(utf8.encode(jsonEncode(payload)));
}
