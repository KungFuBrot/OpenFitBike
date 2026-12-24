import 'dart:math';

import 'package:latlong2/latlong.dart';

const _earthRadius = 6371008.8;
const _degree = pi / 180;

/// Distance in metres. latlong2's own calculator rounds to whole metres, which
/// adds up over thousands of GPS points.
double distanceBetween(LatLng a, LatLng b) {
  final dLat = (b.latitude - a.latitude) * _degree;
  final dLon = (b.longitude - a.longitude) * _degree;
  final h =
      pow(sin(dLat / 2), 2) +
      cos(a.latitude * _degree) *
          cos(b.latitude * _degree) *
          pow(sin(dLon / 2), 2);
  return 2 * _earthRadius * asin(min(1, sqrt(h)));
}

/// Direction from [a] to [b] in degrees, 0 is north.
double bearingBetween(LatLng a, LatLng b) {
  final dLon = (b.longitude - a.longitude) * _degree;
  final latA = a.latitude * _degree;
  final latB = b.latitude * _degree;
  final y = sin(dLon) * cos(latB);
  final x = cos(latA) * sin(latB) - sin(latA) * cos(latB) * cos(dLon);
  return (atan2(y, x) / _degree + 360) % 360;
}

/// The direction in which a way starts. Its very first metres often lead across
/// a junction or a yard and say little.
double startBearing(List<LatLng> way) {
  if (way.length < 2) return 0;
  final ahead = way.firstWhere(
    (p) => distanceBetween(way.first, p) >= 20,
    orElse: () => way.last,
  );
  return bearingBetween(way.first, ahead);
}

/// Whether [now] is a movement away from [shown], and not just GPS that is
/// still finding its place. In its first seconds it jumps by dozens of metres.
bool isMovement(LatLng? shown, LatLng now, double? accuracy) =>
    shown == null ||
    (accuracy ?? 0) <= 20 ||
    distanceBetween(shown, now) > accuracy!;

/// Nearest point to [p] on the segment from [a] to [b]: its distance from [p]
/// and how far along the segment it lies (0 to 1).
({double distance, double fraction}) projectOnSegment(
  LatLng p,
  LatLng a,
  LatLng b,
) {
  // A flat projection around p is accurate enough for route segments.
  final scaleX = _earthRadius * _degree * cos(p.latitude * _degree);
  const scaleY = _earthRadius * _degree;
  final ax = (a.longitude - p.longitude) * scaleX;
  final ay = (a.latitude - p.latitude) * scaleY;
  final dx = (b.longitude - a.longitude) * scaleX;
  final dy = (b.latitude - a.latitude) * scaleY;
  final length2 = dx * dx + dy * dy;
  final t = length2 == 0
      ? 0.0
      : (-(ax * dx + ay * dy) / length2).clamp(0.0, 1.0);
  final x = ax + t * dx;
  final y = ay + t * dy;
  return (distance: sqrt(x * x + y * y), fraction: t);
}

/// A rough shape of the way for a small picture, at most [limit] points.
List<LatLng> outline(List<LatLng> points, {int limit = 60}) {
  var tolerance = 5.0;
  var result = simplify(points, tolerance);
  while (result.length > limit) {
    tolerance *= 2;
    result = simplify(result, tolerance);
  }
  return result;
}

/// Leaves out points that lie at most [tolerance] metres beside the line
/// between their neighbours (Douglas-Peucker).
List<LatLng> simplify(List<LatLng> points, double tolerance) {
  if (points.length < 3) return points;
  final keep = List.filled(points.length, false);
  keep[0] = keep[points.length - 1] = true;
  final open = [(0, points.length - 1)];
  while (open.isNotEmpty) {
    final (from, to) = open.removeLast();
    var farthest = 0.0;
    var index = -1;
    for (var i = from + 1; i < to; i++) {
      final d = projectOnSegment(points[i], points[from], points[to]).distance;
      if (d > farthest) {
        farthest = d;
        index = i;
      }
    }
    if (farthest <= tolerance) continue;
    keep[index] = true;
    open
      ..add((from, index))
      ..add((index, to));
  }
  return [
    for (var i = 0; i < points.length; i++)
      if (keep[i]) points[i],
  ];
}
