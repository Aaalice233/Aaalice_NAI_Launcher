/// 等待时长的随机浮动：只加长，不缩短。
abstract final class WaitJitter {
  static const _maxExtraRatio = 0.2;

  /// [jitter] 取 0 到 1，对应不加长到加长最多。
  static Duration lengthen(Duration wait, double jitter) =>
      wait + wait * (_maxExtraRatio * jitter);

  static Duration longest(Duration wait) => lengthen(wait, 1);
}
