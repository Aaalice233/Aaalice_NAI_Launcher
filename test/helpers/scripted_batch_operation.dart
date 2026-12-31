import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/widgets.dart';
import 'package:nai_launcher/core/derivatives/derivative_render.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_operation.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_source.dart';

import 'derivative_editor_fixture.dart';

/// 每张图都挂起，直到用例用 [complete] 或 [fail] 放行。
class ScriptedBatchOperation extends ImageBatchOperation {
  ScriptedBatchOperation(
    int count, {
    this.kind = ImageBatchKind.upscale,
    this.automatic = true,
    this.canInterrupt = true,
    this.anlasCost = 0,
    this.haltsOn,
    super.addsToHistory,
    List<DerivativeSource>? sources,
  }) : super(sources: sources ?? sourcesOf(count));

  static List<DerivativeSource> sourcesOf(int count) {
    final bytes = derivativeSourcePng();
    return [
      for (var index = 0; index < count; index++)
        DerivativeSource.memory(bytes: bytes, fileName: 'image$index.png'),
    ];
  }

  @override
  final ImageBatchKind kind;
  @override
  final bool canInterrupt;
  bool automatic;
  Object? haltsOn;

  /// 每张图的费用。
  final int anlasCost;

  /// 实际交给处理的顺序；只补存时不会再出现。
  final rendered = <int>[];
  final _running = <int, Completer<DerivativeRenderedCopy>>{};

  @override
  bool get continuesAutomatically => automatic;

  @override
  int anlasCostOf(int index) => anlasCost;

  @override
  bool halts(Object error) => error == haltsOn;

  @override
  String describeError(BuildContext context, Object error) => '$error';

  @override
  Future<DerivativeRenderedCopy> render(
    int index,
    Uint8List sourceBytes,
    CancelToken cancelToken,
  ) {
    rendered.add(index);
    final running = _running[index] = Completer<DerivativeRenderedCopy>();
    if (!canInterrupt) return running.future;
    return Future.any([
      running.future,
      cancelToken.whenCancel.then(
        (_) => throw const ImageBatchInterruptedException(),
      ),
    ]);
  }

  void complete(int index) => _running
      .remove(index)!
      .complete(
        DerivativeRenderedCopy(
          bytes: Uint8List.fromList([index]),
          fileName: 'image${index}_upscaled.png',
          kinds: const {},
          processing: '_upscaled',
          width: 200 + index,
          height: 100 + index,
          metadataPreserved: true,
        ),
      );

  void fail(int index, Object error) =>
      _running.remove(index)!.completeError(error);
}
