import 'package:flutter/material.dart';

import '../../screens/derivatives/derivative_source.dart';

/// 来源图的小方块缩略图，只解码显示所需的宽度。
class ImageBatchThumbnail extends StatelessWidget {
  const ImageBatchThumbnail({
    super.key,
    required this.source,
    required this.extent,
  });

  final DerivativeSource source;
  final double extent;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Image(
        image: ResizeImage.resizeIfNeeded(
          (extent * MediaQuery.devicePixelRatioOf(context)).ceil(),
          null,
          source.thumbnail,
        ),
        width: extent,
        height: extent,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => SizedBox.square(
          dimension: extent,
          child: const Icon(Icons.broken_image_outlined, size: 20),
        ),
      ),
    ),
  );
}
