import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/localization_extension.dart';
import '../../widgets/navigation/nav_rail_items.dart';
import '../image_batch_job.dart';
import '../image_batch_notifier.dart';
import 'image_batch_progress_panel.dart';

/// 有批量任务时才出现的导航项；角标是还没处理完的张数，停下后只留一个点。
class ImageBatchNavRailItem extends ConsumerWidget {
  const ImageBatchNavRailItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(imageBatchProvider);
    if (job == null) return const SizedBox.shrink();
    return NavRailIcon(
      icon: Icons.burst_mode_outlined,
      label: context.l10n.imageBatch_title,
      isSelected: false,
      badgeLabel: imageBatchBadgeCount(job)?.toString(),
      showBadge: !job.isActive,
      onTap: () => ImageBatchProgressPanel.show(context),
    );
  }
}

/// 任务进行中还剩多少张；已停下时没有数字。
int? imageBatchBadgeCount(ImageBatchJob job) =>
    job.isActive ? job.unfinishedCount : null;
