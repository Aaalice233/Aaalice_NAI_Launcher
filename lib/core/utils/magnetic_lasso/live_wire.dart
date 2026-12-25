import 'dart:math';
import 'dart:typed_data';

import 'edge_cost_map.dart';

/// Finds minimum-cost paths from an anchor pixel through an [EdgeCostMap].
class LiveWire {
  LiveWire(this.map, {required int contrast})
    : contrast = contrast.clamp(1, 100);

  final EdgeCostMap map;

  /// Strengths at or below `contrast / 100` are treated as zero.
  final int contrast;

  _SearchWindow? _window;

  bool get hasSeed => _window != null;

  /// Restarts the search from a new anchor. Paths can reach [radius] pixels
  /// from it on each axis, clipped to the image. The seed must be in the image
  /// and [radius] must be nonnegative.
  void setSeed(int x, int y, {required int radius}) {
    RangeError.checkValueInInterval(x, 0, map.width - 1, 'x');
    RangeError.checkValueInInterval(y, 0, map.height - 1, 'y');
    if (radius < 0) throw RangeError.range(radius, 0, null, 'radius');

    final left = x - min<int>(radius, x);
    final top = y - min<int>(radius, y);
    final right = x + min<int>(radius, map.width - 1 - x);
    final bottom = y + min<int>(radius, map.height - 1 - y);
    final width = right - left + 1;
    _window = _SearchWindow(
      this,
      left: left,
      top: top,
      width: width,
      height: bottom - top + 1,
      seed: (y - top) * width + x - left,
    );
  }

  bool containsInWindow(int x, int y) => _window?.contains(x, y) ?? false;

  /// Returns the path from seed to target, including both endpoints, or null
  /// if the target is outside the current window or there is no seed.
  List<Point<int>>? pathTo(int x, int y) {
    final window = _window;
    if (window == null || !window.contains(x, y)) return null;
    return window.pathTo(x, y);
  }

  /// Finds the strongest effective edge within a circle of radius [width].
  /// Ties prefer the closest pixel, then the first in row-major order.
  Point<int> snap(int x, int y, {required int width}) {
    if (width <= 0 || contrast == 100) return Point(x, y);

    final left = max(0, x - width);
    final right = x + min<int>(width, map.width - 1 - x);
    final top = max(0, y - width);
    final bottom = y + min<int>(width, map.height - 1 - y);
    final radiusSquared = width.toDouble() * width;
    var bestX = x;
    var bestY = y;
    var bestStrength = 0.0;
    var bestDistance = 0;
    for (var py = top; py <= bottom; py++) {
      final row = py * map.width;
      final dy = py - y;
      for (var px = left; px <= right; px++) {
        final dx = px - x;
        final distance = dx * dx + dy * dy;
        if (distance > radiusSquared) continue;
        final strength = _effectiveStrength(row + px);
        if (strength > bestStrength ||
            strength == bestStrength && distance < bestDistance) {
          bestX = px;
          bestY = py;
          bestStrength = strength;
          bestDistance = distance;
        }
      }
    }
    return Point(bestX, bestY);
  }

  double _effectiveStrength(int index) {
    final threshold = contrast / 100;
    final strength = map.strength[index];
    return strength <= threshold
        ? 0.0
        : (strength - threshold) / (1 - threshold);
  }

  /// Cost in 10..100 of stepping onto a pixel from a side neighbor.
  int _stepCost(int index) {
    final zeroPenalty = map.zeroCrossing[index] == 1 ? 0 : 1;
    return ((0.65 * (1 - _effectiveStrength(index)) +
                0.25 * zeroPenalty +
                0.10) *
            100)
        .round();
  }
}

final _diagonalCosts = Uint8List.fromList([
  for (var cost = 0; cost <= 100; cost++) (cost * 1.4142).round(),
]);

/// A shortest-path tree that grows only as far as the queried targets need.
/// Dijkstra settles pixels in order of distance, so pausing between queries
/// leads to exactly the same tree as running to the end.
class _SearchWindow {
  _SearchWindow(
    this._wire, {
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.seed,
  }) : _predecessors = Int32List(width * height),
       _distances = Int32List(width * height),
       _costs = Uint8List(width * height) {
    _distances[seed] = _distance;
    _buckets[_distance].add(seed);
  }

  // Greater than round(100 * 1.4142), the greatest possible step cost.
  static const _bucketCount = 142;

  final LiveWire _wire;
  final int left;
  final int top;
  final int width;
  final int height;
  final int seed;

  final Int32List _predecessors;

  /// Distance + 1, so zero denotes a pixel that has not been reached.
  final Int32List _distances;

  /// Straight step costs, zero until first needed.
  final Uint8List _costs;

  final _buckets = List.generate(_bucketCount, (_) => <int>[]);
  int _distance = 1;

  bool contains(int x, int y) =>
      x >= left && x < left + width && y >= top && y < top + height;

  List<Point<int>> pathTo(int x, int y) {
    var pixel = (y - top) * width + x - left;
    while (!_isSettled(pixel)) {
      _advance();
    }

    final path = <Point<int>>[];
    while (true) {
      path.add(Point(left + pixel % width, top + pixel ~/ width));
      if (pixel == seed) break;
      pixel = _predecessors[pixel];
    }
    return path.reversed.toList();
  }

  // Every step costs something, so nothing still queued can improve a pixel
  // that is no farther than the current distance.
  bool _isSettled(int pixel) {
    final distance = _distances[pixel];
    return distance != 0 && distance <= _distance;
  }

  void _advance() {
    final bucket = _buckets[_distance % _bucketCount];
    if (bucket.isEmpty) {
      _distance++;
      return;
    }
    final pixel = bucket.removeLast();
    // A cheaper path may have inserted this pixel again in an earlier bucket.
    if (_distances[pixel] == _distance) _relaxNeighbors(pixel);
  }

  void _relaxNeighbors(int pixel) {
    final y = pixel ~/ width;
    final x = pixel - y * width;
    final minDx = x == 0 ? 0 : -1;
    final maxDx = x + 1 == width ? 0 : 1;
    final minDy = y == 0 ? 0 : -1;
    final maxDy = y + 1 == height ? 0 : 1;
    // Fixed neighbor order, LIFO order within a bucket, and strict improvement
    // ensure that equal-cost paths always resolve to the same predecessor.
    for (var dy = minDy; dy <= maxDy; dy++) {
      for (var dx = minDx; dx <= maxDx; dx++) {
        final next = pixel + dy * width + dx;
        if (_isSettled(next)) continue;
        var cost = _costs[next];
        if (cost == 0) {
          cost = _wire._stepCost(
            (top + y + dy) * _wire.map.width + left + x + dx,
          );
          _costs[next] = cost;
        }
        final step = dx == 0 || dy == 0 ? cost : _diagonalCosts[cost];
        final candidate = _distance + step;
        final previous = _distances[next];
        if (previous != 0 && candidate >= previous) continue;

        _distances[next] = candidate;
        _predecessors[next] = pixel;
        _buckets[candidate % _bucketCount].add(next);
      }
    }
  }
}
