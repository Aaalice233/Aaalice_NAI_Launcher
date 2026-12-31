import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../core/watermark/watermark_scene.dart';
import '../../../data/models/mosaic/mosaic_settings.dart';
import '../../../data/models/watermark/watermark_settings.dart';
import 'derivative_editor_state.dart';
import 'mosaic_region_geometry.dart';

/// 一次修改怎样进撤销栈。
enum DerivativeEditStep {
  discrete,

  /// 整段拖动算一步，起点由 [DerivativeEditorSession.beginDrag] 记下。
  drag,

  /// 连续输入文字，到换做别的操作为止算一步。
  typing,
}

/// 编辑器的唯一状态来源：当前现场、撤销重做，以及全部编辑操作。
class DerivativeEditorSession extends ChangeNotifier {
  DerivativeEditorSession(
    DerivativeEditorState initial, {
    DerivativeEditorTool tool = DerivativeEditorTool.mosaic,
  }) : _state = initial,
       _initial = initial,
       _tool = tool;

  static const _maxUndo = 60;

  DerivativeEditorState _state;
  DerivativeEditorState _initial;
  DerivativeEditorTool _tool;
  WatermarkEditableLayer _layer = WatermarkEditableLayer.text;
  final _undo = <DerivativeEditorState>[];
  final _redo = <DerivativeEditorState>[];
  DerivativeEditorState? _dragOrigin;
  bool _typing = false;
  int _regionSequence = 0;

  DerivativeEditorState get state => _state;
  DerivativeEditorTool get tool => _tool;
  WatermarkEditableLayer get layer => _layer;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  void selectTool(DerivativeEditorTool value) {
    if (_tool == value) return;
    _tool = value;
    _typing = false;
    notifyListeners();
  }

  void selectLayer(WatermarkEditableLayer value) {
    if (_layer == value) return;
    _layer = value;
    _typing = false;
    notifyListeners();
  }

  void showImage(int index) {
    if (index == _state.imageIndex ||
        index < 0 ||
        index >= _state.images.length) {
      return;
    }
    _typing = false;
    _dragOrigin = null;
    _state = _state.copyWith(imageIndex: index).selecting(null);
    notifyListeners();
  }

  void selectRegion(String? id) {
    if (_state.selectedRegionId == id) return;
    _state = _state.selecting(id);
    notifyListeners();
  }

  void beginDrag() => _dragOrigin = _state;

  void undo() => _travel(from: _undo, to: _redo);

  void redo() => _travel(from: _redo, to: _undo);

  /// 撤销与重做都回到那一步所在的图片，改动不会发生在看不见的地方。
  void _travel({
    required List<DerivativeEditorState> from,
    required List<DerivativeEditorState> to,
  }) {
    if (from.isEmpty) return;
    final target = from.removeLast();
    to.add(_state.copyWith(imageIndex: target.imageIndex));
    _typing = false;
    _dragOrigin = null;
    _state = target;
    notifyListeners();
  }

  /// 回到打开时的样子；仍可撤销。
  void reset() => _commit(
    _initial.copyWith(imageIndex: _state.imageIndex),
    DerivativeEditStep.discrete,
  );

  /// 当前样式已存为默认，之后的重置以它为准。
  void markDefaultsSaved(Set<DerivativeEditorTool> tools) {
    final savesMosaic = tools.contains(DerivativeEditorTool.mosaic);
    _initial = _initial.copyWith(
      mosaic: savesMosaic ? _state.mosaic : null,
      watermark: tools.contains(DerivativeEditorTool.watermark)
          ? _state.watermark
          : null,
      preservesMetadata: _state.preservesMetadata,
      images: savesMosaic
          ? [
              for (final image in _initial.images)
                image.copyWith(invertsMask: _state.mosaic.invertMask),
            ]
          : null,
    );
  }

  void _commit(DerivativeEditorState next, DerivativeEditStep step) {
    switch (step) {
      case DerivativeEditStep.discrete:
        _pushUndo(_state);
      case DerivativeEditStep.drag:
        final origin = _dragOrigin;
        if (origin != null) _pushUndo(origin);
      case DerivativeEditStep.typing:
        if (!_typing) _pushUndo(_state);
    }
    _typing = step == DerivativeEditStep.typing;
    _dragOrigin = null;
    _state = next;
    notifyListeners();
  }

  void _pushUndo(DerivativeEditorState value) {
    _undo.add(value);
    if (_undo.length > _maxUndo) _undo.removeAt(0);
    _redo.clear();
  }

  void editMosaic(
    MosaicSettings Function(MosaicSettings settings) change, {
    DerivativeEditStep step = DerivativeEditStep.discrete,
  }) => _commit(_state.copyWith(mosaic: change(_state.mosaic)), step);

  void editWatermark(
    WatermarkSettings Function(WatermarkSettings settings) change, {
    DerivativeEditStep step = DerivativeEditStep.discrete,
  }) => _commit(_state.copyWith(watermark: change(_state.watermark)), step);

  /// 反转决定遮住哪里，和区域一样只属于当前图片；要整批一致时用 [applyRegionsToAllImages]。
  void setInvertsMask(bool value) => _commit(
    _state.withCurrent(_state.current.copyWith(invertsMask: value)),
    DerivativeEditStep.discrete,
  );

  void setAddsWatermark(bool value) => _commit(
    _state.copyWith(addsWatermark: value),
    DerivativeEditStep.discrete,
  );

  void setSkipsWatermark(bool value) => _commit(
    _state.withCurrent(_state.current.copyWith(skipsWatermark: value)),
    DerivativeEditStep.discrete,
  );

  void setPreservesMetadata(bool value) => _commit(
    _state.copyWith(preservesMetadata: value),
    DerivativeEditStep.discrete,
  );

  WatermarkLayout layoutFor(WatermarkLayoutKind kind) {
    final settings = _state.watermark;
    if (!settings.rememberLayoutsByOrientation) return settings.universalLayout;
    return switch (kind) {
      WatermarkLayoutKind.portrait => settings.portraitLayout,
      WatermarkLayoutKind.square => settings.squareLayout,
      WatermarkLayoutKind.landscape => settings.landscapeLayout,
      WatermarkLayoutKind.universal => settings.universalLayout,
    };
  }

  /// 面板里正在编辑的图层位置。
  WatermarkPlacement placementFor(WatermarkLayoutKind kind) =>
      _placement(layoutFor(kind), _layer == WatermarkEditableLayer.text);

  void editPlacement(
    WatermarkLayoutKind kind,
    WatermarkPlacement Function(WatermarkPlacement placement) change, {
    DerivativeEditStep step = DerivativeEditStep.discrete,
  }) => _replacePlacement(
    kind,
    change,
    text: _layer == WatermarkEditableLayer.text,
    step: step,
  );

  /// 画布上可移动的位置；组合排列时整组以文字的位置为准。
  Offset watermarkOffset(WatermarkLayoutKind kind) {
    final placement = _placement(layoutFor(kind), _movesTextPlacement);
    return Offset(placement.offsetXRatio, placement.offsetYRatio);
  }

  /// [snaps] 让拖动靠近锚点时归位；方向键微调不能吸附，否则一步也走不出去。
  void moveWatermark(
    WatermarkLayoutKind kind,
    Offset offset, {
    required bool snaps,
  }) {
    double settle(double value) =>
        snaps && value.abs() < 0.012 ? 0 : value.clamp(-0.5, 0.5);
    _replacePlacement(
      kind,
      (placement) => placement.copyWith(
        offsetXRatio: settle(offset.dx),
        offsetYRatio: settle(offset.dy),
      ),
      text: _movesTextPlacement,
      step: DerivativeEditStep.drag,
    );
  }

  bool get _movesTextPlacement =>
      _layer == WatermarkEditableLayer.text ||
      _state.watermark.composition.arrangement !=
          WatermarkLayerArrangement.independent;

  static WatermarkPlacement _placement(WatermarkLayout layout, bool text) =>
      text ? layout.textPlacement : layout.logoPlacement;

  void _replacePlacement(
    WatermarkLayoutKind kind,
    WatermarkPlacement Function(WatermarkPlacement placement) change, {
    required bool text,
    required DerivativeEditStep step,
  }) {
    final layout = layoutFor(kind);
    final placement = change(_placement(layout, text));
    editWatermark(
      (settings) => WatermarkScene.updateLayout(
        settings,
        kind,
        text
            ? layout.copyWith(textPlacement: placement)
            : layout.copyWith(logoPlacement: placement),
      ),
      step: step,
    );
  }

  String _nextRegionId() =>
      'redaction_${DateTime.now().microsecondsSinceEpoch}_${_regionSequence++}';

  void _addRegion(MosaicRegion region, {bool? invertsMask}) => _commit(
    _state
        .withCurrent(
          _state.current.copyWith(
            regions: [..._state.regions, region],
            invertsMask: invertsMask,
          ),
        )
        .selecting(region.id),
    DerivativeEditStep.discrete,
  );

  /// 画布上刚画完的形状，坐标为图片上的 0–1 比例。
  void addDrawnRegion(Rect bounds, {List<MosaicPoint> points = const []}) {
    final mosaic = _state.mosaic;
    _addRegion(
      MosaicRegion(
        id: _nextRegionId(),
        left: bounds.left,
        top: bounds.top,
        width: bounds.width,
        height: bounds.height,
        shape: mosaic.defaultShape,
        points: points,
        brushSizeRatio: mosaic.brushSizeRatio,
      ).normalized(),
    );
  }

  void addCenteredRegion() {
    final mosaic = _state.mosaic;
    _addRegion(
      mosaic.defaultShape == MosaicShape.brush
          ? createCenteredBrushMosaicRegion(
              id: _nextRegionId(),
              brushSizeRatio: mosaic.brushSizeRatio,
            )
          : createCenteredMosaicRegion(id: _nextRegionId(), settings: mosaic),
    );
  }

  void addFullImageRegion() => _addRegion(
    createFullImageMosaicRegion(
      id: _nextRegionId(),
      brushSizeRatio: _state.mosaic.brushSizeRatio,
    ),
    // 反转蒙版下整图区域等于什么都不打
    invertsMask: false,
  );

  void updateRegion(
    MosaicRegion region, {
    DerivativeEditStep step = DerivativeEditStep.discrete,
  }) {
    final index = _state.regions.indexWhere((item) => item.id == region.id);
    if (index < 0) return;
    _commit(
      _state.withRegions(
        List.of(_state.regions)..[index] = region.normalized(),
      ),
      step,
    );
  }

  void deleteSelectedRegion() {
    final selected = _state.selectedRegion;
    if (selected == null) return;
    final index = _state.regions.indexOf(selected);
    final next = List.of(_state.regions)..removeAt(index);
    _commit(
      _state
          .withRegions(next)
          .selecting(
            next.isEmpty ? null : next[math.min(index, next.length - 1)].id,
          ),
      DerivativeEditStep.discrete,
    );
  }

  void duplicateSelectedRegion() {
    final selected = _state.selectedRegion;
    if (selected == null) return;
    _addRegion(duplicateMosaicRegion(selected: selected, id: _nextRegionId()));
  }

  void clearRegions() {
    if (_state.regions.isEmpty) return;
    _commit(
      _state.withRegions(const []).selecting(null),
      DerivativeEditStep.discrete,
    );
  }

  void changeSelectedShape(MosaicShape shape) {
    final selected = _state.selectedRegion;
    if (selected == null || selected.locked || selected.shape == shape) return;
    updateRegion(
      changeMosaicRegionShape(
        selected: selected,
        shape: shape,
        defaultBrushSizeRatio: _state.mosaic.brushSizeRatio,
      ),
    );
  }

  /// 画笔粗细同时作用于新笔画和选中的画笔区域。
  void changeBrushSize(double value) {
    final selected = _state.selectedRegion;
    final next = _state.copyWith(
      mosaic: _state.mosaic.copyWith(brushSizeRatio: value),
    );
    _commit(
      selected == null || selected.shape != MosaicShape.brush || selected.locked
          ? next
          : _withResizedBrush(next, selected, value),
      DerivativeEditStep.drag,
    );
  }

  void resizeSelectedBrush(double value) {
    final selected = _state.selectedRegion;
    if (selected == null || selected.shape != MosaicShape.brush) return;
    _commit(
      _withResizedBrush(_state, selected, value),
      DerivativeEditStep.drag,
    );
  }

  static DerivativeEditorState _withResizedBrush(
    DerivativeEditorState state,
    MosaicRegion selected,
    double value,
  ) => state.withRegions([
    for (final region in state.regions)
      region.id == selected.id
          ? resizeMosaicBrushRegion(
              selected: region,
              brushSizeRatio: value,
            ).normalized()
          : region,
  ]);

  void nudgeSelectedRegion(Offset delta) {
    final selected = _state.selectedRegion;
    if (selected == null || selected.locked) return;
    final moved = moveMosaicRegion(selected: selected, delta: delta);
    if (moved != null) updateRegion(moved, step: DerivativeEditStep.drag);
  }

  /// 用当前图片的区域覆盖其他图片的区域，遮里还是遮外也一并带过去。
  void applyRegionsToAllImages() {
    final DerivativeImageEdits(:regions, :invertsMask) = _state.current;
    _commit(
      _state.copyWith(
        images: [
          for (final image in _state.images)
            image.copyWith(regions: regions, invertsMask: invertsMask),
        ],
      ),
      DerivativeEditStep.discrete,
    );
  }
}
