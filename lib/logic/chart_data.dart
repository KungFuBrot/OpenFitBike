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

/// A smooth curve through points with rising x. It never swings past them:
/// between two points it stays between their values (monotone cubic after
/// Fritsch and Carlson), so it shows no peak that was not measured.
class SmoothLine {
  SmoothLine(this.points) : slopes = _slopesOf(points);
  final List<ChartPoint> points;

  /// The steepness of the curve at each point.
  final List<double> slopes;

  /// The value at [x], beyond the ends that of the last point.
  double at(double x) {
    if (x <= points.first.x) return points.first.y;
    if (x >= points.last.x) return points.last.y;
    var low = 0;
    var high = points.length - 1;
    while (high - low > 1) {
      final middle = (low + high) ~/ 2;
      if (points[middle].x <= x) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final (a, b) = (points[low], points[high]);
    final h = b.x - a.x;
    if (h <= 0) return b.y;
    final t = (x - a.x) / h;
    final (t2, t3) = (t * t, t * t * t);
    return (2 * t3 - 3 * t2 + 1) * a.y +
        (t3 - 2 * t2 + t) * h * slopes[low] +
        (3 * t2 - 2 * t3) * b.y +
        (t3 - t2) * h * slopes[high];
  }

  static List<double> _slopesOf(List<ChartPoint> points) {
    final last = points.length - 1;
    if (last < 1) return List.filled(points.length, 0);
    double width(int i) => points[i + 1].x - points[i].x;
    final steps = [
      for (var i = 0; i < last; i++)
        width(i) <= 0 ? 0.0 : (points[i + 1].y - points[i].y) / width(i),
    ];
    return [
      steps.first,
      for (var i = 1; i < last; i++)
        if (steps[i - 1] * steps[i] <= 0)
          0.0
        else
          () {
            final before = 2 * width(i) + width(i - 1);
            final after = width(i) + 2 * width(i - 1);
            return (before + after) /
                (before / steps[i - 1] + after / steps[i]);
          }(),
      steps.last,
    ];
  }
}
