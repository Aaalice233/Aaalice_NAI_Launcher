import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../../../core/utils/app_logger.dart';
import '../../../../../core/utils/magnetic_lasso/edge_cost_map.dart';
import '../../core/editor_pixel_reader.dart';
import '../../core/editor_state.dart';

typedef MagneticLassoEdgeBuilder =
    FutureOr<EdgeCostMap> Function(Uint8List rgba, int width, int height);
typedef _Source = ({EditorState state, int version, Rect frame});

/// 当前画面的边缘图：同一画面只算一次，放弃路径后结果仍留给下一条路径
class MagneticLassoEdges {
  MagneticLassoEdges(this._build);

  final MagneticLassoEdgeBuilder _build;

  final _preparing = ValueNotifier(false);
  ValueListenable<bool> get preparing => _preparing;

  _Source? _source;
  EdgeCostMap? _map;
  Future<EdgeCostMap?>? _pending;
  bool _disposed = false;

  /// 画面没变过时直接可用的结果
  EdgeCostMap? peek(EditorState state, Rect frame) =>
      _source == _sourceOf(state, frame) ? _map : null;

  /// 失败时返回 null，下次调用会重新计算
  Future<EdgeCostMap?> load(EditorState state, Rect frame) async {
    final source = _sourceOf(state, frame);
    if (_source != source) {
      _source = source;
      _map = null;
      _pending = null;
    }
    return _map ?? await (_pending ??= _prepare(source));
  }

  Future<EdgeCostMap?> _prepare(_Source source) async {
    _preparing.value = true;
    EdgeCostMap? map;
    try {
      final pixels = await readEditorPixels(
        source.state,
        source.frame,
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (_disposed) return null;
      map = await _build(pixels.bytes, pixels.width, pixels.height);
    } catch (error) {
      AppLogger.w(
        'Failed to prepare magnetic lasso edges: $error',
        'ImageEditor',
      );
    }
    if (!_disposed && _source == source) {
      _map = map;
      _pending = null;
      _preparing.value = false;
    }
    return map;
  }

  _Source _sourceOf(EditorState state, Rect frame) =>
      (state: state, version: state.layerManager.snapshotVersion, frame: frame);

  void dispose() {
    _disposed = true;
    _source = null;
    _map = null;
    _pending = null;
    _preparing.dispose();
  }
}
