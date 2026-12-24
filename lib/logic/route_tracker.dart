import 'package:latlong2/latlong.dart';

import '../models.dart';
import 'geo.dart';
import 'given_tour.dart';

class RouteProgress {
  const RouteProgress({
    required this.along,
    required this.remaining,
    required this.remainingTime,
    required this.offDistance,
    required this.isOff,
    required this.arrived,
    required this.position,
    this.turn,
    this.distanceToTurn,
    this.via,
    this.distanceToVia,
  });

  /// Metres travelled along the route.
  final double along;
  final double remaining;
  final Duration remainingTime;

  /// Distance from the route in metres.
  final double offDistance;
  final bool isOff;
  final bool arrived;

  /// Current position, moved onto the route.
  final LatLng position;
  final Turn? turn;
  final double? distanceToTurn;

  /// The next place in between, null when all are behind.
  final Via? via;
  final double? distanceToVia;
}

/// Follows a position along a route.
class RouteTracker {
  RouteTracker(this.route) : _cumulative = _measure(route.points);

  final PlannedRoute route;
  final List<double> _cumulative;
  int _segment = 0;
  double _along = 0;
  int _offCount = 0;
  int _viasReached = 0;

  /// Whether the user has been on the route.
  bool touched = false;
  late final bool _isLoop = route.given && closesLoop(route.points);

  static const _offRoute = 40.0;
  static const _offFixes = 3;
  static const _arrival = 25.0;
  static const _viaReached = 25.0;
  static const _lookBack = 60.0;
  static const _lookAhead = 400.0;

  double get length => _cumulative.last;

  /// Places in between that are still ahead.
  List<Via> get viasAhead => route.vias.sublist(_viasReached);

  static List<double> _measure(List<LatLng> points) {
    final result = [0.0];
    for (var i = 1; i < points.length; i++) {
      result.add(result.last + distanceBetween(points[i - 1], points[i]));
    }
    return result;
  }

  RouteProgress update(LatLng position, {double accuracy = 0}) {
    // Search near the last position first. Where a route crosses itself or
    // comes back on the same road, this keeps the right part of it.
    final tolerance = accuracy * 1.5 > _offRoute ? accuracy * 1.5 : _offRoute;
    var best = _nearest(
      position,
      _along - _lookBack,
      _along + _lookAhead,
      last: _along,
    );
    // A tour from elsewhere is there to be followed from its beginning. Near
    // a loop, its last metres would count as the end of the tour.
    if (best.distance > tolerance && (touched || !_isLoop)) {
      final to = route.given && viasAhead.isNotEmpty
          ? _cumulative[viasAhead.first.pointIndex]
          : length;
      final anywhere = _nearest(position, 0, to);
      if (anywhere.distance <= tolerance) best = anywhere;
    }
    final off = best.distance > tolerance;
    _offCount = off ? _offCount + 1 : 0;
    if (!off) {
      touched = true;
      _segment = best.segment;
      _along = best.along;
    }

    // Counts up only, so that GPS wander cannot bring a place back.
    while (viasAhead.isNotEmpty &&
        _cumulative[viasAhead.first.pointIndex] - _along <= _viaReached) {
      _viasReached++;
    }
    final via = viasAhead.firstOrNull;

    final remaining = length - _along;
    Turn? turn;
    double? distanceToTurn;
    for (final t in route.turns) {
      final at = _cumulative[t.pointIndex] - _along;
      // A turn stays visible until the rider is through it.
      if (at >= -8) {
        turn = t;
        distanceToTurn = at < 0 ? 0 : at;
        break;
      }
    }
    if (turn == null) {
      turn = Turn(route.points.length - 1, TurnKind.arrive);
      distanceToTurn = remaining;
    }
    return RouteProgress(
      along: _along,
      remaining: remaining,
      remainingTime: length == 0
          ? Duration.zero
          : route.duration * (remaining / length),
      offDistance: best.distance,
      isOff: _offCount >= _offFixes,
      arrived: !off && remaining <= _arrival,
      position: _at(_segment, _along),
      turn: turn,
      distanceToTurn: distanceToTurn,
      via: via,
      distanceToVia: via == null ? null : _cumulative[via.pointIndex] - _along,
    );
  }

  /// The point where the user comes back to the route after leaving it: the
  /// nearest one ahead, but not far ahead.
  int pointAhead(LatLng position) {
    final direct = _nearest(position, _along, length).distance;
    final to = _along + 3000 + 2 * direct;
    var best = route.points.length - 1;
    var smallest = double.infinity;
    for (var i = 0; i < route.points.length; i++) {
      if (_cumulative[i] < _along) continue;
      if (_cumulative[i] > to) break;
      final distance = distanceBetween(position, route.points[i]);
      if (distance < smallest) {
        smallest = distance;
        best = i;
      }
    }
    return best;
  }

  LatLng _at(int segment, double along) {
    final a = route.points[segment];
    final b = route.points[segment + 1];
    final length = _cumulative[segment + 1] - _cumulative[segment];
    final t = length == 0 ? 0.0 : (along - _cumulative[segment]) / length;
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * t,
      a.longitude + (b.longitude - a.longitude) * t,
    );
  }

  /// Nearest point on the route between [from] and [to]. Where the way out and
  /// the way back share a road, both are equally near. So with [last], points
  /// behind it cost extra, and points far ahead cost a little.
  ({double distance, int segment, double along}) _nearest(
    LatLng p,
    double from,
    double to, {
    double? last,
  }) {
    var bestCost = double.infinity;
    var best = (distance: double.infinity, segment: _segment, along: _along);
    for (var i = 0; i < route.points.length - 1; i++) {
      if (_cumulative[i + 1] < from) continue;
      if (_cumulative[i] > to) break;
      final hit = projectOnSegment(p, route.points[i], route.points[i + 1]);
      final along =
          _cumulative[i] + (_cumulative[i + 1] - _cumulative[i]) * hit.fraction;
      final ahead = last == null ? 0.0 : along - last;
      final cost = hit.distance + (ahead < 0 ? -ahead * 0.3 : ahead * 0.02);
      if (cost < bestCost) {
        bestCost = cost;
        best = (distance: hit.distance, segment: i, along: along);
      }
    }
    return best;
  }
}

/// Finds where a route passes [places], in their order. The route goes along
/// the nearest way, which can be a little off the place itself.
List<Via> locateVias(List<LatLng> points, List<Place> places) {
  final result = <Via>[];
  var from = 0;
  for (final place in places) {
    final distances = [
      for (var i = from; i < points.length; i++)
        distanceBetween(points[i], place.position),
    ];
    final nearest = distances.reduce((a, b) => a < b ? a : b);
    // A route can come by twice. The first time counts.
    from += distances.indexWhere((d) => d <= nearest + 5);
    result.add(Via(place, from));
  }
  return result;
}

/// Where a new place fits between [stops] with the smallest detour. The first
/// and the last stop stay where they are. Returns the index to insert at.
int bestPosition(List<LatLng> stops, LatLng place) {
  var best = stops.length - 1;
  var smallest = double.infinity;
  for (var i = 1; i < stops.length; i++) {
    final detour =
        distanceBetween(stops[i - 1], place) +
        distanceBetween(place, stops[i]) -
        distanceBetween(stops[i - 1], stops[i]);
    // Equal detours, as in a new round trip, keep the order of input.
    if (detour <= smallest + 1) {
      smallest = detour < smallest ? detour : smallest;
      best = i;
    }
  }
  return best;
}
