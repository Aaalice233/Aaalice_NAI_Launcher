import 'package:flutter/foundation.dart';

import '../../../core/mosaic/mosaic_scene.dart';
import '../../../data/models/mosaic/mosaic_settings.dart';
import '../../../data/models/watermark/watermark_settings.dart';

enum DerivativeEditorTool { mosaic, watermark }

enum WatermarkEditableLayer { text, logo }

/// 只属于某一张图片的编辑；样式由整批图片共用。
@immutable
class DerivativeImageEdits {
  const DerivativeImageEdits({
    this.regions = const [],
    this.invertsMask = false,
    this.skipsWatermark = false,
  });

  final List<MosaicRegion> regions;

  /// 打码区域之外而不是之内；它和区域一起决定遮哪里，所以逐张记，不算共用样式。
  final bool invertsMask;
  final bool skipsWatermark;

  DerivativeImageEdits copyWith({
    List<MosaicRegion>? regions,
    bool? invertsMask,
    bool? skipsWatermark,
  }) => DerivativeImageEdits(
    regions: regions ?? this.regions,
    invertsMask: invertsMask ?? this.invertsMask,
    skipsWatermark: skipsWatermark ?? this.skipsWatermark,
  );
}

/// 编辑器的完整现场；撤销栈保存的就是它。
@immutable
class DerivativeEditorState {
  DerivativeEditorState({
    required MosaicSettings mosaic,
    required this.watermark,
    required this.addsWatermark,
    required this.preservesMetadata,
    required this.images,
    this.imageIndex = 0,
    this.selectedRegionId,
  }) : mosaic = _withMaskOf(images[imageIndex], mosaic);

  /// 整批共用的打码样式，其中的反转遮罩始终取自当前图片。
  final MosaicSettings mosaic;
  final WatermarkSettings watermark;
  final bool addsWatermark;
  final bool preservesMetadata;
  final List<DerivativeImageEdits> images;
  final int imageIndex;
  final String? selectedRegionId;

  bool get isBatch => images.length > 1;

  DerivativeImageEdits get current => images[imageIndex];

  List<MosaicRegion> get regions => current.regions;

  /// 第 [index] 张图实际使用的打码样式。
  MosaicSettings mosaicFor(int index) => _withMaskOf(images[index], mosaic);

  static MosaicSettings _withMaskOf(
    DerivativeImageEdits image,
    MosaicSettings style,
  ) => style.invertMask == image.invertsMask
      ? style
      : style.copyWith(invertMask: image.invertsMask);

  MosaicRegion? get selectedRegion {
    for (final region in regions) {
      if (region.id == selectedRegionId) return region;
    }
    return null;
  }

  bool get showsWatermark => watermarksImage(imageIndex);

  bool redactsImage(int index) => MosaicScene.covers(images[index].regions);

  bool get redactsCurrent => redactsImage(imageIndex);

  bool watermarksImage(int index) =>
      addsWatermark && !images[index].skipsWatermark;

  bool changesImage(int index) => redactsImage(index) || watermarksImage(index);

  DerivativeEditorState copyWith({
    MosaicSettings? mosaic,
    WatermarkSettings? watermark,
    bool? addsWatermark,
    bool? preservesMetadata,
    List<DerivativeImageEdits>? images,
    int? imageIndex,
  }) => DerivativeEditorState(
    mosaic: mosaic ?? this.mosaic,
    watermark: watermark ?? this.watermark,
    addsWatermark: addsWatermark ?? this.addsWatermark,
    preservesMetadata: preservesMetadata ?? this.preservesMetadata,
    images: images ?? this.images,
    imageIndex: imageIndex ?? this.imageIndex,
    selectedRegionId: selectedRegionId,
  );

  DerivativeEditorState selecting(String? regionId) => DerivativeEditorState(
    mosaic: mosaic,
    watermark: watermark,
    addsWatermark: addsWatermark,
    preservesMetadata: preservesMetadata,
    images: images,
    imageIndex: imageIndex,
    selectedRegionId: regionId,
  );

  DerivativeEditorState withCurrent(DerivativeImageEdits edits) =>
      copyWith(images: List.of(images)..[imageIndex] = edits);

  DerivativeEditorState withRegions(List<MosaicRegion> regions) =>
      withCurrent(current.copyWith(regions: regions));
}
