import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/widgets.dart';

import '../../core/derivatives/derivative_render.dart';
import '../screens/derivatives/derivative_source.dart';

enum ImageBatchKind { upscale, enhance, watermarkMosaic }

/// 批量任务对每张图做的处理；保存、计数与停止由任务本身负责。
abstract class ImageBatchOperation {
  ImageBatchOperation({required this.sources, this.addsToHistory = false})
    : assert(sources.isNotEmpty);

  final List<DerivativeSource> sources;

  /// 结果除存进图库外，是否也加入生成历史。
  final bool addsToHistory;

  ImageBatchKind get kind;

  /// 处理完一张后能否自动接着下一张；否则等用户再点一次。
  bool get continuesAutomatically => true;

  /// 正在处理的这张能否中途放弃；已发出的付费请求只能等它返回。
  bool get canInterrupt => true;

  /// 处理这张图要花的 Anlas。
  int anlasCostOf(int index) => 0;

  /// 因 [cancelToken] 放弃时抛出 [ImageBatchInterruptedException]。
  Future<DerivativeRenderedCopy> render(
    int index,
    Uint8List sourceBytes,
    CancelToken cancelToken,
  );

  /// 出现这个错误后，剩下的图不该再继续。
  bool halts(Object error) => false;

  String describeError(BuildContext context, Object error);
}

/// 用户要求停止，这张图还没有处理完，留待继续。
class ImageBatchInterruptedException implements Exception {
  const ImageBatchInterruptedException();
}

/// 来源文件读不出来，只影响这一张。
class ImageBatchSourceException implements Exception {
  const ImageBatchSourceException(this.cause);

  final Object cause;

  @override
  String toString() => 'ImageBatchSourceException: $cause';
}

/// 已经处理好但没能写进图库；[cause] 为空表示没有设置保存目录。
class ImageBatchSaveException implements Exception {
  const ImageBatchSaveException([this.cause]);

  final Object? cause;

  @override
  String toString() => 'ImageBatchSaveException: ${cause ?? 'no directory'}';
}
