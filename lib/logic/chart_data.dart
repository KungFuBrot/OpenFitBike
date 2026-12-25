import 'dart:math';

class ChartPoint {
  const ChartPoint(this.x, this.y);

  /// Seconds since the start of the chart, or metres.
  final double x;
  final double y;
}

/// The value at [x] on the line through [points].
double valueAt(List<ChartPoint> points, double x) {
  final next = points.indexWhere((p) => p.x >= x);
  if (next < 0) return points.last.y;
  final b = points[next];
  if (next == 0 || b.x == x) return b.y;
  final a = points[next - 1];
  return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x);
}

/// Averages neighbouring points until at most [limit] are left.
List<ChartPoint> thinOut(List<ChartPoint> points, {int limit = 300}) {
  if (points.length <= limit) return points;
  final size = (points.length / limit).ceil();
  final result = <ChartPoint>[];
  for (var from = 0; from < points.length; from += size) {
    final to = min(from + size, points.length);
    var x = 0.0;
    var y = 0.0;
    for (var i = from; i < to; i++) {
      x += points[i].x;
      y += points[i].y;
    }
    result.add(ChartPoint(x / (to - from), y / (to - from)));
  }
  return result;
}
