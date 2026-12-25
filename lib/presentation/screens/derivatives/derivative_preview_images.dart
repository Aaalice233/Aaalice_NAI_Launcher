import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../../core/mosaic/mosaic_scene.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/watermark/watermark_analysis_raster.dart';
import '../../../core/watermark/watermark_source_analysis.dart';
import '../../../data/models/mosaic/mosaic_settings.dart';
import 'derivative_editor_state.dart';
import 'mosaic_region_geometry.dart';

typedef DerivativePreviewDecoder =
    Future<ui.Image> Function(Uint8List bytes, {bool requireStatic});

typedef _AnalyzedLayers = ({
  MosaicSettings? mosaic,
  List<MosaicRegion>? regions,
});

/// 当前图片的预览素材：缩小的原图、打码处理图，以及水印自动调整要用的画面分析。
class DerivativePreviewImages extends ChangeNotifier {
  DerivativePreviewImages({required DerivativePreviewDecoder decode})
    : _decode = decode;

  static const _logTag = 'DerivativePreview';

  // 拖动区域时逐帧重新分析没有意义，停下来再算
  static const _analysisDelay = Duration(milliseconds: 150);

  final DerivativePreviewDecoder _decode;
  late DerivativeEditorState _state;
  bool _disposed = false;

  int _loadEpoch = 0;
  Uint8List? _bytes;
  ui.Image? _source;
  bool _loading = true;
  Object? _loadError;

  ui.Image? _processed;
  bool _processing = false;
  bool _processedStale = false;
  Object? _processingError;

  WatermarkAnalysisImage? _analysisImage;
  WatermarkSourceAnalysis? _analysis;
  _AnalyzedLayers? _analyzedLayers;
  int _analysisEpoch = 0;
  bool _analysisFailed = false;
  Timer? _analysisTimer;

  Uint8List? get bytes => _bytes;
  ui.Image? get source => _source;
  bool get isLoading => _loading;
  Object? get loadError => _loadError;

  ui.Image? get processed => _processed;
  bool get isProcessing => _processing;
  Object? get processingError => _processingError;

  WatermarkSourceAnalysis? get analysis => _analysis;
  bool get analysisFailed => _analysisFailed;

  bool get isReady =>
      _source != null && _loadError == null && _processingError == null;

  Future<void> load(
    Future<Uint8List> Function() readBytes,
    DerivativeEditorState state,
  ) async {
    final epoch = ++_loadEpoch;
    _state = state;
    _release();
    _loading = true;
    _loadError = null;
    notifyListeners();
    try {
      final bytes = await readBytes();
      if (epoch != _loadEpoch) return;
      final source = await _decode(bytes, requireStatic: true);
      if (epoch != _loadEpoch) {
        source.dispose();
        return;
      }
      _bytes = bytes;
      _source = source;
      _loading = false;
      notifyListeners();
      unawaited(_refreshProcessed());
      _syncAnalysis();
    } on Object catch (error, stackTrace) {
      if (epoch != _loadEpoch) return;
      AppLogger.e('Failed to load source image', error, stackTrace, _logTag);
      _loadError = error;
      _loading = false;
      notifyListeners();
    }
  }

  /// 编辑现场变化后调用；只重算受影响的素材。
  void sync(DerivativeEditorState state) {
    final previous = _state;
    _state = state;
    if (_source == null) return;
    if (mosaicProcessedStyleChanged(previous.mosaic, state.mosaic)) {
      unawaited(_refreshProcessed());
    }
    _syncAnalysis();
  }

  Future<void> retryProcessing() => _refreshProcessed();

  /// 同一时刻只算一份；期间样式又变了，算完再补一份最新的。
  Future<void> _refreshProcessed() async {
    _processedStale = true;
    if (_processing) return;
    final epoch = _loadEpoch;
    _processing = true;
    _processingError = null;
    notifyListeners();
    try {
      while (_processedStale && epoch == _loadEpoch) {
        _processedStale = false;
        final next = await MosaicScene.buildProcessedImage(
          _source!,
          _state.mosaic,
        );
        if (epoch != _loadEpoch) {
          next?.dispose();
          return;
        }
        _processed?.dispose();
        _processed = next;
        // 旧图已释放，必须同一轮就让画布换上新图
        notifyListeners();
      }
    } on Object catch (error, stackTrace) {
      if (epoch != _loadEpoch) return;
      AppLogger.e(
        'Failed to build redaction preview',
        error,
        stackTrace,
        _logTag,
      );
      _processingError = error;
    } finally {
      if (epoch == _loadEpoch) {
        _processing = false;
        notifyListeners();
      }
    }
  }

  void _syncAnalysis() {
    if (!_state.showsWatermark || !_state.watermark.usesSourceAnalysis) {
      if (_analysisTimer?.isActive ?? false) {
        _analysisTimer?.cancel();
        _analyzedLayers = null;
      }
      return;
    }
    final redacts = _state.redactsImage(_state.imageIndex);
    final layers = (
      mosaic: redacts ? _state.mosaic : null,
      regions: redacts ? _state.regions : null,
    );
    if (_analyzedLayers == layers) return;
    final isFirst = _analyzedLayers == null;
    _analyzedLayers = layers;
    _analysisTimer?.cancel();
    if (isFirst) {
      unawaited(_analyze(layers));
    } else {
      _analysisTimer = Timer(_analysisDelay, () => _analyze(layers));
    }
  }

  Future<void> _analyze(_AnalyzedLayers layers) async {
    final loadEpoch = _loadEpoch;
    final epoch = ++_analysisEpoch;
    try {
      final image = await _resolveAnalysisImage(loadEpoch);
      if (image == null) return;
      final (:mosaic, :regions) = layers;
      final raster = await image.rasterize(
        compose: mosaic == null || regions == null
            ? null
            : (image) => MosaicScene.flatten(image, mosaic, regions),
      );
      if (loadEpoch != _loadEpoch || epoch != _analysisEpoch) return;
      _analysis = WatermarkSourceAnalysis.fromRaster(raster);
      _analysisFailed = false;
      notifyListeners();
    } on Object catch (error, stackTrace) {
      if (loadEpoch != _loadEpoch || epoch != _analysisEpoch) return;
      AppLogger.e(
        'Failed to analyze watermark source image',
        error,
        stackTrace,
        _logTag,
      );
      _analysisFailed = true;
      notifyListeners();
    }
  }

  Future<WatermarkAnalysisImage?> _resolveAnalysisImage(int loadEpoch) async {
    final cached = _analysisImage;
    if (cached != null) return cached;
    final decoded = await WatermarkAnalysisImage.decode(_bytes!);
    if (loadEpoch != _loadEpoch) {
      decoded.dispose();
      return null;
    }
    // 两次分析可能同时在解码，后到的一份用不上
    final existing = _analysisImage;
    if (existing != null) {
      decoded.dispose();
      return existing;
    }
    return _analysisImage = decoded;
  }

  void _release() {
    _analysisTimer?.cancel();
    _analysisEpoch++;
    _source?.dispose();
    _processed?.dispose();
    _analysisImage?.dispose();
    _bytes = null;
    _source = null;
    _processed = null;
    _processing = false;
    _processedStale = false;
    _processingError = null;
    _analysisImage = null;
    _analysis = null;
    _analyzedLayers = null;
    _analysisFailed = false;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _loadEpoch++;
    _release();
    super.dispose();
  }
}
