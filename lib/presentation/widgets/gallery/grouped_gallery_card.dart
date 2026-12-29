import 'package:flutter/material.dart';

import '../../../core/cache/gallery_aspect_ratio_cache.dart';
import '../../../core/cache/local_gallery_thumbnail_provider.dart';
import '../../../data/models/gallery/local_image_record.dart';
import 'grouped_record_details.dart';

/// 分组视图的单张卡片：宽高比和完整记录在卡片内解析，读到结果只重建这张卡。
class GroupedGalleryCard extends StatefulWidget {
  const GroupedGalleryCard({
    super.key,
    required this.record,
    required this.aspectRatios,
    required this.details,
    required this.builder,
  });

  final LocalImageRecord record;
  final GalleryAspectRatioCache aspectRatios;
  final GroupedRecordDetails details;
  final Widget Function(
    BuildContext context,
    LocalImageRecord record,
    double aspectRatio,
  )
  builder;

  @override
  State<GroupedGalleryCard> createState() => _GroupedGalleryCardState();
}

class _GroupedGalleryCardState extends State<GroupedGalleryCard> {
  late LocalGallerySourceIdentity _source;
  double _aspectRatio = GalleryAspectRatioCache.fallback;
  LocalImageRecord? _details;

  @override
  void initState() {
    super.initState();
    _syncAspectRatio();
    _loadDetails();
  }

  @override
  void dispose() {
    widget.details.cancel(widget.record);
    super.dispose();
  }

  @override
  void didUpdateWidget(GroupedGalleryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final recordChanged = !identical(oldWidget.record, widget.record);
    if (recordChanged ||
        !identical(oldWidget.aspectRatios, widget.aspectRatios)) {
      final previousSource = _source;
      _syncAspectRatio();
      // 图片换了内容，读过的完整记录不再对应
      if (_source != previousSource) _details = null;
    }
    if (recordChanged || !identical(oldWidget.details, widget.details)) {
      oldWidget.details.cancel(oldWidget.record);
      _loadDetails();
    }
  }

  void _loadDetails() {
    final summary = widget.record;
    widget.details.resolve(summary).then((details) {
      if (!mounted || details == null || !identical(widget.record, summary)) {
        return;
      }
      setState(() => _details = details);
    });
  }

  void _syncAspectRatio() {
    final record = widget.record;
    final source = GalleryAspectRatioCache.sourceOf(record);
    _source = source;
    final known = widget.aspectRatios.peek(record);
    if (known != null) {
      _aspectRatio = known;
      return;
    }
    _aspectRatio = GalleryAspectRatioCache.fallback;
    widget.aspectRatios.resolve(record).then((value) {
      if (!mounted || _source != source || value == _aspectRatio) return;
      setState(() => _aspectRatio = value);
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    GroupedRecordDetails.merge(widget.record, _details),
    _aspectRatio,
  );
}
