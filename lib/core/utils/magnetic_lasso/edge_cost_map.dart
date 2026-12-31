import 'dart:math' as math;
import 'dart:typed_data';

import '../isolate_pool.dart';

/// Per-pixel edge features calculated from a non-premultiplied RGBA image.
class EdgeCostMap {
  const EdgeCostMap._(
    this.width,
    this.height,
    this.strength,
    this.zeroCrossing,
  );

  final int width;
  final int height;

  /// Normalized edge strength in 0..1, indexed by `y * width + x`.
  final Float32List strength;

  /// Laplacian zero-crossing flag (0 or 1), indexed by `y * width + x`.
  final Uint8List zeroCrossing;

  static EdgeCostMap build(Uint8List rgba, int width, int height) {
    if (width <= 0 || height <= 0) {
      throw ArgumentError('Image dimensions must be positive.');
    }
    final pixelCount = rgba.lengthInBytes ~/ 4;
    if (rgba.lengthInBytes % 4 != 0 ||
        pixelCount % width != 0 ||
        pixelCount ~/ width != height) {
      throw ArgumentError('RGBA buffer must match the image dimensions.');
    }

    return EdgeCostMap._(
      width,
      height,
      _sobelStrength(rgba, width, height),
      _zeroCrossings(rgba, width, height),
    );
  }

  /// Calculates the same features as [build] on a background isolate.
  static Future<EdgeCostMap> buildAsync(Uint8List rgba, int width, int height) {
    return ComputeGate.singleTask().runIsolate(
      () => build(rgba, width, height),
    );
  }
}

/// Rows of an intermediate plane, computed on demand and kept only while the
/// row below still needs them. Rows outside the image clamp to its border.
class _RollingRows {
  _RollingRows(int length, this._height, this._fill)
    : _rows = List.generate(_kept, (_) => Int32List(length));

  static const _kept = 3;

  final int _height;
  final void Function(int y, Int32List row) _fill;
  final List<Int32List> _rows;
  final _loaded = List.filled(_kept, -1);

  Int32List operator [](int y) {
    final index = y.clamp(0, _height - 1);
    final slot = index % _kept;
    if (_loaded[slot] != index) {
      _fill(index, _rows[slot]);
      _loaded[slot] = index;
    }
    return _rows[slot];
  }
}

Float32List _sobelStrength(Uint8List rgba, int width, int height) {
  // Keep the numerator of channel * alpha / 255: the common divisor cancels in
  // the normalization.
  final rgb = _RollingRows(width * 3, height, (y, row) {
    var source = y * width * 4;
    for (var i = 0; i < row.length; i += 3, source += 4) {
      final alpha = rgba[source + 3];
      row[i] = rgba[source] * alpha;
      row[i + 1] = rgba[source + 1] * alpha;
      row[i + 2] = rgba[source + 2] * alpha;
    }
  });

  final strength = Float32List(width * height);
  for (var y = 0; y < height; y++) {
    final top = rgb[y - 1];
    final middle = rgb[y];
    final bottom = rgb[y + 1];
    final offset = y * width;
    for (var x = 0; x < width; x++) {
      final left = math.max(x - 1, 0) * 3;
      final center = x * 3;
      final right = math.min(x + 1, width - 1) * 3;
      var maxSquared = 0;
      for (var channel = 0; channel < 3; channel++) {
        final tl = top[left + channel];
        final tr = top[right + channel];
        final bl = bottom[left + channel];
        final br = bottom[right + channel];
        final gx =
            tr -
            tl +
            2 * (middle[right + channel] - middle[left + channel]) +
            br -
            bl;
        final gy =
            bl -
            tl +
            2 * (bottom[center + channel] - top[center + channel]) +
            br -
            tr;
        maxSquared = math.max(maxSquared, gx * gx + gy * gy);
      }
      strength[offset + x] = maxSquared.toDouble();
    }
  }
  _normalizeSquaredGradients(strength);
  return strength;
}

void _normalizeSquaredGradients(Float32List squared) {
  final p99 = _percentile99OfNonZero(squared);
  if (p99 == 0) return;
  for (var i = 0; i < squared.length; i++) {
    final gradient = squared[i];
    squared[i] = gradient >= p99 ? 1.0 : math.sqrt(gradient / p99);
  }
}

/// Flat pixels are left out: on a mostly empty picture they would drag the
/// percentile down to zero and erase every edge.
double _percentile99OfNonZero(Float32List values) {
  // Nonnegative floats sort like their bit patterns, so successive histograms
  // of 11 bits each find the exact nearest-rank value without sorting.
  final bits = Uint32List.sublistView(values);
  var flat = 0;
  for (var i = 0; i < bits.length; i++) {
    if (bits[i] == 0) flat++;
  }
  final edges = bits.length - flat;
  if (edges == 0) return 0;

  const binBits = 11;
  const binCount = 1 << binBits;
  final histogram = Uint32List(binCount);
  var rank = flat + (edges * 99 + 99) ~/ 100;
  var selected = 0;
  for (var shift = 2 * binBits; shift >= 0; shift -= binBits) {
    final first = selected >> shift;
    histogram.fillRange(0, binCount, 0);
    for (var i = 0; i < bits.length; i++) {
      final bin = (bits[i] >> shift) - first;
      if (bin >= 0 && bin < binCount) histogram[bin]++;
    }
    var bin = 0;
    while (rank > histogram[bin]) {
      rank -= histogram[bin];
      bin++;
    }
    selected = (first + bin) << shift;
  }
  return Float32List.sublistView(Uint32List(1)..[0] = selected)[0];
}

Uint8List _zeroCrossings(Uint8List rgba, int width, int height) {
  // Omit the common luminance (1000), alpha (255) and Gaussian (16)
  // denominators to preserve exact zeroes and equal magnitudes.
  final luminance = _RollingRows(width, height, (y, row) {
    var source = y * width * 4;
    for (var x = 0; x < width; x++, source += 4) {
      row[x] =
          (299 * rgba[source] +
              587 * rgba[source + 1] +
              114 * rgba[source + 2]) *
          rgba[source + 3];
    }
  });
  final blurred = _RollingRows(width, height, (y, row) {
    final top = luminance[y - 1];
    final middle = luminance[y];
    final bottom = luminance[y + 1];
    for (var x = 0; x < width; x++) {
      final left = math.max(x - 1, 0);
      final right = math.min(x + 1, width - 1);
      row[x] =
          top[left] +
          2 * top[x] +
          top[right] +
          2 * (middle[left] + 2 * middle[x] + middle[right]) +
          bottom[left] +
          2 * bottom[x] +
          bottom[right];
    }
  });
  final laplacian = _RollingRows(width, height, (y, row) {
    final top = blurred[y - 1];
    final middle = blurred[y];
    final bottom = blurred[y + 1];
    for (var x = 0; x < width; x++) {
      // Adjacent Gaussian sums share at least half their kernel weights; four
      // differences therefore fit in 32 signed bits (32 * 65025000).
      row[x] =
          top[x] +
          bottom[x] +
          middle[math.max(x - 1, 0)] +
          middle[math.min(x + 1, width - 1)] -
          4 * middle[x];
    }
  });

  final flags = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    final current = laplacian[y];
    final below = laplacian[y + 1];
    final offset = y * width;
    for (var x = 0; x < width; x++) {
      // Visit each four-connected pair once.
      final p = offset + x;
      if (x + 1 < width) {
        _markCrossing(flags, p, current[x], p + 1, current[x + 1]);
      }
      if (y + 1 < height) {
        _markCrossing(flags, p, current[x], p + width, below[x]);
      }
    }
  }
  return flags;
}

void _markCrossing(Uint8List flags, int p, int a, int q, int b) {
  if (!(a < 0 && b > 0 || a > 0 && b < 0)) return;
  final magnitudeA = a.abs();
  final magnitudeB = b.abs();
  if (magnitudeA <= magnitudeB) flags[p] = 1;
  if (magnitudeB <= magnitudeA) flags[q] = 1;
}
