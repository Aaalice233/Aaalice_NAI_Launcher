import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/anlas_calculator.dart';
import '../../../data/models/image/image_params.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/subscription_billing.dart';
import '../../providers/subscription_provider.dart';

class GenerationAnlasEstimator {
  GenerationAnlasEstimator(this._ref);

  final Ref _ref;

  int get currentBatchSize => _ref.read(imagesPerRequestProvider);

  /// 智能体与 MCP 的生成放行和审批使用本次核实结果。
  Future<SubscriptionBillingView> freshBilling() =>
      _ref.read(subscriptionNotifierProvider.notifier).freshBillingView();

  /// [billing] 必须来自 [freshBilling]，不能拿未经刷新的订阅视图判定免费；
  /// 张数按当前设置实际会发出的请求数计。
  int estimate(
    ImageParams params, {
    required int requestCount,
    int? batchSize,
    required SubscriptionBillingView billing,
  }) => estimateWithBilling(
    params.copyWith(
      nSamples: allowedRequestCount(
        params.nSamples,
        autoContinueAllowed: _ref.read(generationAutoContinueAllowedProvider),
      ),
    ),
    requestCount: requestCount,
    batchSize: batchSize ?? currentBatchSize,
    billing: billing,
  );

  Future<int> estimateFresh(
    ImageParams params, {
    required int requestCount,
    int? batchSize,
  }) async {
    final billing = await freshBilling();
    return estimate(
      params,
      requestCount: requestCount,
      batchSize: batchSize,
      billing: billing,
    );
  }

  static int estimateWithBilling(
    ImageParams params, {
    required int requestCount,
    required int batchSize,
    required SubscriptionBillingView billing,
  }) => AnlasCalculator.calculate(
    params,
    batchCount: params.nSamples * requestCount,
    batchSize: batchSize,
    isOpus: billing.isOpus,
    opusQuotaExhausted: billing.opusQuotaExhausted,
  );
}
