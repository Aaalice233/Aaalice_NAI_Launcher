import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/utils/byte_content.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../../data/models/gallery/nai_image_metadata.dart';
import '../../../data/models/fixed_tag/fixed_tag_usage_snapshot.dart';
import '../../../data/models/image/image_stream_chunk.dart';
import '../../../data/models/image/image_postprocess_phase.dart';

enum GeneratedImageKind { completed, failedStreamSnapshot }

/// A session-only source image used to compare transformed results.
///
/// Sources are captured for img2img, inpaint, NovelAI upscale, and local
/// upscale. Pure text-to-image has no comparison source. One request shares a
/// single instance across its results; restored history cannot compare because
/// these bytes are intentionally not persisted.
class ImageComparisonSource {
  const ImageComparisonSource._({
    required this.bytes,
    required this.width,
    required this.height,
    required int contentFingerprint,
  }) : _contentFingerprint = contentFingerprint;

  final Uint8List bytes;
  final int width;
  final int height;
  final int _contentFingerprint;

  static ImageComparisonSource? fromBytes(
    Uint8List bytes, {
    Iterable<ImageComparisonSource> reuseCandidates =
        const <ImageComparisonSource>[],
  }) {
    if (bytes.isEmpty) return null;
    final size = NaiResolutionAdapter.readImageSize(bytes);
    if (size == null || size.$1 <= 0 || size.$2 <= 0) return null;

    final contentFingerprint = ByteContent.fingerprint(bytes);
    for (final candidate in reuseCandidates) {
      if (candidate._contentFingerprint == contentFingerprint &&
          ByteContent.equals(candidate.bytes, bytes)) {
        return candidate;
      }
    }

    return ImageComparisonSource._(
      bytes: Uint8List.fromList(bytes).asUnmodifiableView(),
      width: size.$1,
      height: size.$2,
      contentFingerprint: contentFingerprint,
    );
  }

  /// Accepts an exact ratio, Enhance's grid rounding or per-edge scaler drift.
  bool isCompatibleWithDimensions(int targetWidth, int targetHeight) {
    if (targetWidth <= 0 || targetHeight <= 0) return false;
    if (width * targetHeight == height * targetWidth) return true;

    // Enhance rounds each target edge independently to the nearest 64 pixels.
    const grid = ApiConstants.dimensionGrid;
    if (targetWidth % grid == 0 && targetHeight % grid == 0) {
      const halfGrid = grid ~/ 2;
      if ((targetWidth - halfGrid) * height <=
              (targetHeight + halfGrid) * width &&
          (targetHeight - halfGrid) * width <=
              (targetWidth + halfGrid) * height) {
        return true;
      }
    }

    final sourceRatio = width / height;
    return (targetWidth / targetHeight - sourceRatio).abs() <=
        sourceRatio * _maxRoundingAspectDrift;
  }

  // Edge rounding drifts the ratio by far less than any recomposition.
  static const double _maxRoundingAspectDrift = 0.04;
}

/// 生成的图像（带唯一ID）
class GeneratedImage {
  final String id;
  final Uint8List bytes;
  final DateTime createdAt;
  final int width;
  final int height;
  final GeneratedImageKind kind;
  final NaiImageMetadata? metadata;
  final FixedTagUsageSnapshot? fixedTagUsageSnapshot;
  final String? postprocessError;

  /// Source captured for a supported current-session transformation.
  ///
  /// [canCompareWithSource] also rejects results with incompatible geometry.
  final ImageComparisonSource? comparisonSource;

  /// 保存时跳过启动器的 PNG 元数据补写，保持接收到的文件字节不变。
  final bool preserveOriginalBytesOnSave;

  /// 按命名规则保存时追加在文件名末尾，区分同一次操作返回的多张结果。
  final String fileNameSuffix;

  /// 已保存的文件路径（如果有）
  /// 当图像被保存到磁盘后，此字段会被填充
  final String? filePath;

  GeneratedImage({
    required this.id,
    required this.bytes,
    required this.width,
    required this.height,
    DateTime? createdAt,
    this.kind = GeneratedImageKind.completed,
    this.metadata,
    this.fixedTagUsageSnapshot,
    this.postprocessError,
    this.comparisonSource,
    this.preserveOriginalBytesOnSave = false,
    this.fileNameSuffix = '',
    this.filePath,
  }) : createdAt = createdAt ?? DateTime.now();

  /// 创建新的生成图像；未指定 [id] 时自动生成。
  factory GeneratedImage.create(
    Uint8List bytes, {
    required int width,
    required int height,
    String? id,
    DateTime? createdAt,
    GeneratedImageKind kind = GeneratedImageKind.completed,
    NaiImageMetadata? metadata,
    FixedTagUsageSnapshot? fixedTagUsageSnapshot,
    String? postprocessError,
    ImageComparisonSource? comparisonSource,
    bool preserveOriginalBytesOnSave = false,
    String fileNameSuffix = '',
  }) {
    final encodedSize = NaiResolutionAdapter.readImageSize(bytes);
    return GeneratedImage(
      id: id ?? const Uuid().v4(),
      bytes: bytes,
      createdAt: createdAt,
      width: encodedSize?.$1 ?? width,
      height: encodedSize?.$2 ?? height,
      kind: kind,
      metadata: metadata,
      fixedTagUsageSnapshot: fixedTagUsageSnapshot,
      postprocessError: postprocessError,
      comparisonSource: comparisonSource,
      preserveOriginalBytesOnSave: preserveOriginalBytesOnSave,
      fileNameSuffix: fileNameSuffix,
    );
  }

  /// 创建已保存到文件的图像副本
  GeneratedImage copyWithFilePath(String path) {
    return GeneratedImage(
      id: id,
      bytes: bytes,
      width: width,
      height: height,
      createdAt: createdAt,
      kind: kind,
      metadata: metadata,
      fixedTagUsageSnapshot: fixedTagUsageSnapshot,
      comparisonSource: comparisonSource,
      preserveOriginalBytesOnSave: preserveOriginalBytesOnSave,
      fileNameSuffix: fileNameSuffix,
      filePath: path,
      postprocessError: postprocessError,
    );
  }

  /// 获取宽高比
  double get aspectRatio => width / height;

  bool get isFailedStreamSnapshot =>
      kind == GeneratedImageKind.failedStreamSnapshot;

  bool get canSave => kind == GeneratedImageKind.completed;

  bool get canFavorite => kind == GeneratedImageKind.completed;

  bool get canUseAsGenerationInput => kind == GeneratedImageKind.completed;

  bool get canBulkSelect => kind == GeneratedImageKind.completed;

  bool get canDrag => kind == GeneratedImageKind.completed;

  bool get canCompareWithSource =>
      kind == GeneratedImageKind.completed &&
      comparisonSource?.isCompatibleWithDimensions(width, height) == true;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeneratedImage &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}

/// 生成状态
enum GenerationStatus { idle, generating, completed, error, cancelled }

/// 单个流式预览槽位。
class StreamPreviewSlot {
  const StreamPreviewSlot({
    required this.imageNumber,
    required this.totalImages,
    required this.progress,
    this.previewBytes,
    this.focusedPreviewPlacement,
    this.postprocessPhase,
  });

  final int imageNumber;
  final int totalImages;
  final double progress;
  final Uint8List? previewBytes;
  final FocusedStreamPreviewPlacement? focusedPreviewPlacement;
  final ImagePostprocessPhase? postprocessPhase;

  StreamPreviewSlot copyWith({
    int? imageNumber,
    int? totalImages,
    double? progress,
    Uint8List? previewBytes,
    FocusedStreamPreviewPlacement? focusedPreviewPlacement,
    bool clearFocusedPreviewPlacement = false,
    ImagePostprocessPhase? postprocessPhase,
  }) {
    return StreamPreviewSlot(
      imageNumber: imageNumber ?? this.imageNumber,
      totalImages: totalImages ?? this.totalImages,
      progress: progress ?? this.progress,
      postprocessPhase: postprocessPhase ?? this.postprocessPhase,
      previewBytes: previewBytes ?? this.previewBytes,
      focusedPreviewPlacement: clearFocusedPreviewPlacement
          ? null
          : (focusedPreviewPlacement ?? this.focusedPreviewPlacement),
    );
  }
}

/// 图像生成状态
class ImageGenerationState {
  final GenerationStatus status;
  final List<GeneratedImage> currentImages;
  final List<GeneratedImage> history;
  final String? errorMessage;
  final double progress;
  final int currentImage; // 当前第几张 (1-based)
  final int totalImages; // 总共几张

  /// 流式预览图像（渐进式生成过程中的最新预览）
  final Uint8List? streamPreview;

  /// Focused inpaint 当前流式预览在原始图上的覆盖位置。
  final FocusedStreamPreviewPlacement? focusedPreviewPlacement;

  /// 当前请求中的流式预览槽位（用于一次请求多张时稳定历史位置）。
  final List<StreamPreviewSlot> streamPreviewSlots;

  /// 已完成图像在自己首帧到达前继续显示的最后一帧预览，按图像 id 索引。
  final Map<String, StreamPreviewFrame> completionPreviews;

  /// 当前批次的分辨率（点击生成时捕获）
  final int? batchWidth;
  final int? batchHeight;

  /// 中央区域显示的图像（独立于历史记录，清除历史时保留）
  final List<GeneratedImage> displayImages;

  /// 中央区域显示图像的分辨率
  final int? displayWidth;
  final int? displayHeight;

  /// 一次生成调用是否仍在进行：从点击到整条调用结算（含读盘、编码、跑批与收尾）。
  final bool isSubmitting;
  final bool preparationCancelled;

  const ImageGenerationState({
    this.status = GenerationStatus.idle,
    this.currentImages = const [],
    this.history = const [],
    this.errorMessage,
    this.progress = 0.0,
    this.currentImage = 0,
    this.totalImages = 0,
    this.streamPreview,
    this.focusedPreviewPlacement,
    this.streamPreviewSlots = const [],
    this.completionPreviews = const {},
    this.batchWidth,
    this.batchHeight,
    this.displayImages = const [],
    this.displayWidth,
    this.displayHeight,
    this.isSubmitting = false,
    this.preparationCancelled = false,
  });

  ImageGenerationState copyWith({
    GenerationStatus? status,
    List<GeneratedImage>? currentImages,
    List<GeneratedImage>? history,
    String? errorMessage,
    double? progress,
    int? currentImage,
    int? totalImages,
    Uint8List? streamPreview,
    FocusedStreamPreviewPlacement? focusedPreviewPlacement,
    List<StreamPreviewSlot>? streamPreviewSlots,
    Map<String, StreamPreviewFrame>? completionPreviews,
    bool clearStreamPreview = false,
    bool clearFocusedPreviewPlacement = false,
    int? batchWidth,
    int? batchHeight,
    List<GeneratedImage>? displayImages,
    int? displayWidth,
    int? displayHeight,
    bool? isSubmitting,
    bool preparationCancelled = false,
  }) {
    return ImageGenerationState(
      status: status ?? this.status,
      currentImages: currentImages ?? this.currentImages,
      history: history ?? this.history,
      errorMessage: errorMessage,
      progress: progress ?? this.progress,
      currentImage: currentImage ?? this.currentImage,
      totalImages: totalImages ?? this.totalImages,
      streamPreview: clearStreamPreview
          ? null
          : (streamPreview ?? this.streamPreview),
      focusedPreviewPlacement:
          clearStreamPreview || clearFocusedPreviewPlacement
          ? null
          : (focusedPreviewPlacement ?? this.focusedPreviewPlacement),
      streamPreviewSlots: clearStreamPreview
          ? (streamPreviewSlots ?? const [])
          : (streamPreviewSlots ?? this.streamPreviewSlots),
      completionPreviews: completionPreviews ?? this.completionPreviews,
      batchWidth: batchWidth ?? this.batchWidth,
      batchHeight: batchHeight ?? this.batchHeight,
      displayImages: displayImages ?? this.displayImages,
      displayWidth: displayWidth ?? this.displayWidth,
      displayHeight: displayHeight ?? this.displayHeight,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      preparationCancelled: preparationCancelled,
    );
  }

  bool get isGenerating => status == GenerationStatus.generating;

  /// 已提交但还没开跑：读盘、Vibe 编码、随机词都发生在这一段。
  bool get isPreparing => isSubmitting && !isGenerating;

  /// 忙区间，用于挡住重复提交、队列启动与 Krita 插队。
  bool get isBusy => isSubmitting || isGenerating;

  bool get hasImages => displayImages.isNotEmpty;

  /// 是否有流式预览图像
  bool get hasStreamPreview =>
      (streamPreview != null && streamPreview!.isNotEmpty) ||
      streamPreviewSlots.any((slot) => slot.previewBytes?.isNotEmpty == true);
}

/// The image lists a panel shell needs, projected out of the full state.
///
/// Record equality compares the three lists by identity, so subscribers stay
/// quiet while streaming previews rewrite the rest of the state.
typedef GenerationPanelImages = ({
  List<GeneratedImage> currentImages,
  List<GeneratedImage> history,
  List<GeneratedImage> displayImages,
});

extension GenerationPanelImagesProjection on GenerationPanelImages {
  /// Images in the same order as the history panel: current batch first, then
  /// newest-to-oldest history, with duplicate ids removed.
  List<GeneratedImage> get mergedPanelImages {
    final seen = <String>{};
    return [
      for (final image in [...currentImages, ...history])
        if (seen.add(image.id)) image,
    ];
  }

  List<GeneratedImage> get selectableMergedImages =>
      mergedPanelImages.where((image) => image.canBulkSelect).toList();

  /// Everything a shared selection can point at. Clearing history keeps
  /// [displayImages], which stay selectable in the central preview.
  List<GeneratedImage> get bulkSelectableImages {
    final seen = <String>{};
    return [
      for (final image in [...currentImages, ...history, ...displayImages])
        if (image.canBulkSelect && seen.add(image.id)) image,
    ];
  }

  /// Resolves all state-backed drag/preview sources. [displayImages] must be
  /// checked separately because clearing history intentionally preserves it.
  GeneratedImage? findImageById(String? id) {
    if (id == null || id.isEmpty) return null;
    final seen = <String>{};
    for (final image in [...currentImages, ...history, ...displayImages]) {
      if (!seen.add(image.id)) continue;
      if (image.id == id) return image;
    }
    return null;
  }

  List<GeneratedImage> detailSequenceFor(GeneratedImage target) {
    final merged = mergedPanelImages;
    if (merged.any((image) => image.id == target.id)) return merged;

    final display = <GeneratedImage>[];
    final seen = <String>{};
    for (final image in displayImages) {
      if (seen.add(image.id)) display.add(image);
    }
    if (display.any((image) => image.id == target.id)) return display;
    return [target];
  }
}

extension ImageGenerationStateImages on ImageGenerationState {
  GenerationPanelImages get panelImages => (
    currentImages: currentImages,
    history: history,
    displayImages: displayImages,
  );

  List<GeneratedImage> get mergedPanelImages => panelImages.mergedPanelImages;

  List<GeneratedImage> get selectableMergedImages =>
      panelImages.selectableMergedImages;

  GeneratedImage? findImageById(String? id) => panelImages.findImageById(id);

  List<GeneratedImage> detailSequenceFor(GeneratedImage target) =>
      panelImages.detailSequenceFor(target);
}
