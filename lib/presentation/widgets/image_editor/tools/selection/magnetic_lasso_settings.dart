import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// 磁性套索的吸附参数，长度以图像像素计
@immutable
class MagneticLassoSettings {
  const MagneticLassoSettings({
    this.width = 10,
    this.contrast = 10,
    this.frequency = 57,
  });

  /// 在指针周围多大半径内寻找边缘
  final int width;

  /// 强度不超过这个百分比的边缘忽略不计
  final int contrast;

  /// 自动落锚的疏密，0 最疏，100 最密
  final int frequency;

  /// 预览段达到这个长度时自动落锚
  int get anchorInterval => (160 + (16 - 160) * frequency / 100).round();

  /// 每个锚点向四周寻路的范围
  int get searchRadius =>
      math.max(2 * anchorInterval, 4 * width).clamp(96, 256);

  MagneticLassoSettings copyWith({int? width, int? contrast, int? frequency}) =>
      MagneticLassoSettings(
        width: width ?? this.width,
        contrast: contrast ?? this.contrast,
        frequency: frequency ?? this.frequency,
      );
}
