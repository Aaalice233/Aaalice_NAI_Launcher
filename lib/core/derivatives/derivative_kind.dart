import 'package:path/path.dart' as p;

import '../constants/storage_keys.dart';
import '../utils/file_name_sanitizer.dart';

/// 副本上叠加过的处理；声明顺序即绘制先后，也是文件名里后缀的先后。
enum DerivativeKind {
  mosaic(StorageKeys.mosaicDerivativeRegistryV1, '_redacted'),
  watermark(StorageKeys.watermarkDerivativeRegistryV1, '_watermarked');

  const DerivativeKind(this.storageKey, this.fileNameSuffix);

  final String storageKey;
  final String fileNameSuffix;

  bool matchesFileName(String path) =>
      DerivativeFileName.parse(path).kinds.contains(this);
}

/// 副本文件名：来源名加各类后缀；登记被淘汰后，后缀是认出副本的唯一依据。
class DerivativeFileName {
  const DerivativeFileName._(this.base, this.kinds);

  // 落盘时同名副本会再追加序号
  static final _trailingSuffix = RegExp(
    '(${DerivativeKind.values.map((kind) => kind.fileNameSuffix).join('|')})'
    r'(?:[-_]\d+)?$',
    caseSensitive: false,
  );

  /// 去掉扩展名与全部派生后缀后的来源名。
  final String base;
  final Set<DerivativeKind> kinds;

  static DerivativeFileName parse(String path) {
    var base = p.basenameWithoutExtension(path);
    final kinds = <DerivativeKind>{};
    while (true) {
      final match = _trailingSuffix.firstMatch(base);
      if (match == null) return DerivativeFileName._(base, kinds);
      final suffix = match[1]!.toLowerCase();
      kinds.add(
        DerivativeKind.values.firstWhere(
          (kind) => kind.fileNameSuffix == suffix,
        ),
      );
      base = base.substring(0, match.start);
    }
  }

  /// 在副本上继续处理时合并后缀而不重复叠加；超长时只截短来源部分。
  ///
  /// [processing] 是放大、增强这类不属于 [DerivativeKind] 的处理后缀，放在派生后缀之前，
  /// 文件名仍能认出打码与水印。
  static String forOutput(
    String sourceFileName,
    Set<DerivativeKind> kinds, {
    String processing = '',
  }) {
    final source = parse(p.basename(sourceFileName.trim()));
    final suffix = suffixOf({
      ...source.kinds,
      ...kinds,
    }, processing: processing);
    final base = processing.isNotEmpty && source.base.endsWith(processing)
        ? source.base.substring(0, source.base.length - processing.length)
        : source.base;
    final stem = FileNameSanitizer.segment(
      '$base$suffix',
      fallback: 'image',
      protectedSuffix: suffix,
    );
    return '$stem.png';
  }

  static String suffixOf(Set<DerivativeKind> kinds, {String processing = ''}) =>
      [
        processing,
        for (final kind in DerivativeKind.values)
          if (kinds.contains(kind)) kind.fileNameSuffix,
      ].join();
}
