import 'dart:async';
import 'dart:typed_data';

import 'derivative_kind.dart';

class DerivativeRenderException implements Exception {
  const DerivativeRenderException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

class DerivativeRenderCancelledException implements Exception {
  const DerivativeRenderCancelledException();

  @override
  String toString() => 'DerivativeRenderCancelledException';
}

/// 渲染流程在检查点调用 [throwIfCancelled]；等待渲染的一方用 [race] 在取消时立即脱身。
class DerivativeRenderCancellationToken {
  final _cancelled = Completer<void>();

  bool get isCancelled => _cancelled.isCompleted;

  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  void throwIfCancelled() {
    if (isCancelled) throw const DerivativeRenderCancelledException();
  }

  /// 取消时立即以 [DerivativeRenderCancelledException] 结束；被放弃的 [work] 照常跑完，结果与错误都被丢弃。
  Future<T> race<T>(Future<T> work) {
    if (isCancelled) {
      work.ignore();
      return Future<T>.error(const DerivativeRenderCancelledException());
    }
    return Future.any<T>([
      work,
      whenCancelled.then<T>(
        (_) => throw const DerivativeRenderCancelledException(),
      ),
    ]);
  }
}

/// 写入图库前的最终副本。
class DerivativeRenderedCopy {
  const DerivativeRenderedCopy({
    required this.bytes,
    required this.fileName,
    required this.kinds,
    required this.width,
    required this.height,
    required this.metadataPreserved,
    this.processing = '',
  });

  final Uint8List bytes;
  final String fileName;

  /// 副本上的全部处理，含来源副本此前已带的。
  final Set<DerivativeKind> kinds;
  final int width;
  final int height;
  final bool metadataPreserved;

  /// 放大、增强这类处理的文件名后缀；水印与打码由 [kinds] 表示。
  final String processing;

  /// 文件名截短时必须保留的结尾。
  String get fileNameSuffix =>
      DerivativeFileName.suffixOf(kinds, processing: processing);
}
