import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../screens/derivatives/derivative_source.dart';
import '../../screens/settings/widgets/settings_card.dart';
import 'image_batch_thumbnail.dart';

/// 开始前让用户确认选中了哪些图、结果会存到哪里。
class ImageBatchSourcesCard extends StatelessWidget {
  const ImageBatchSourcesCard({
    super.key,
    required this.sources,
    required this.outputHint,
  });

  static const double _thumbnailExtent = 64;

  final List<DerivativeSource> sources;
  final String outputHint;

  @override
  Widget build(BuildContext context) => SettingsCard(
    title: context.l10n.localGallery_imageCount(sources.length),
    description: outputHint,
    icon: Icons.photo_library_outlined,
    child: SizedBox(
      height: _thumbnailExtent,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemCount: sources.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) => Tooltip(
          message: sources[index].fileName,
          child: ImageBatchThumbnail(
            source: sources[index],
            extent: _thumbnailExtent,
          ),
        ),
      ),
    ),
  );
}
