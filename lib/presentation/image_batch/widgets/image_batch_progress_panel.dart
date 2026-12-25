import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/localization_extension.dart';
import '../../adaptive/adaptive_presenter.dart';
import '../image_batch_job.dart';
import '../image_batch_labels.dart';
import '../image_batch_notifier.dart';
import 'image_batch_item_tile.dart';
import 'image_batch_progress_card.dart';

/// 当前批量任务的进度与每张图的结果；关掉面板不影响还在进行的任务。
class ImageBatchProgressPanel extends ConsumerStatefulWidget {
  const ImageBatchProgressPanel({super.key, required this.scrollController});

  final ScrollController scrollController;

  /// 没有任务时什么都不做。全部完成的任务看过就收起；还有失败或没处理的图时留着，
  /// 用户去登录、改保存目录之后还能回来继续。
  static Future<void> show(BuildContext context) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final job = container.read(imageBatchProvider);
    if (job == null) return;
    final notifier = container.read(imageBatchProvider.notifier)
      ..isPanelOpen = true;
    try {
      await AdaptivePresenter.showPanel<void>(
        context: context,
        title: job.operation.kind.title(context.l10n),
        dialogWidth: 640,
        initialChildSize: 0.8,
        builder: (_, scrollController) =>
            ImageBatchProgressPanel(scrollController: scrollController),
      );
    } finally {
      notifier.isPanelOpen = false;
      if (container.read(imageBatchProvider)?.isComplete ?? false) {
        notifier.dismiss();
      }
    }
  }

  @override
  ConsumerState<ImageBatchProgressPanel> createState() =>
      _ImageBatchProgressPanelState();
}

class _ImageBatchProgressPanelState
    extends ConsumerState<ImageBatchProgressPanel> {
  // 退场动画期间任务可能已经清掉，继续显示最后的样子
  late ImageBatchJob _job;

  @override
  void initState() {
    super.initState();
    _job = ref.read(imageBatchProvider)!;
  }

  @override
  Widget build(BuildContext context) {
    final job = _job = ref.watch(imageBatchProvider) ?? _job;
    return CustomScrollView(
      controller: widget.scrollController,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          sliver: SliverToBoxAdapter(child: ImageBatchProgressCard(job: job)),
        ),
        SliverSafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          sliver: SliverList.builder(
            itemCount: job.items.length,
            itemBuilder: (context, index) => ImageBatchItemTile(
              operation: job.operation,
              item: job.items[index],
            ),
          ),
        ),
      ],
    );
  }
}
