import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../language.dart';
import '../logic/geo.dart';
import '../logic/given_tour.dart';
import '../logic/route_tracker.dart';
import '../models.dart';
import '../services/location_source.dart';
import '../services/routing.dart';

/// Guides along a planned route.
class NavigationController extends ChangeNotifier {
  NavigationController(this._location, this._routing);

  final LocationSource _location;
  final RoutingService _routing;

  static const _rerouteEvery = Duration(seconds: 30);

  RouteTracker? _tracker;
  StreamSubscription<TrackPoint>? _positions;
  DateTime? _lastReroute;
  Turn? _announced;

  PlannedRoute? get route => _tracker?.route;
  RouteProgress? progress;
  TrackPoint? position;
  bool arrived = false;
  bool rerouting = false;

  /// The place in between that was reached last.
  Place? reached;

  /// Problem while calculating a new route, in words for the user.
  String? message;

  bool get active => _tracker != null;

  /// Returns null when guidance runs, otherwise what is wrong.
  Future<String?> start(PlannedRoute route) async {
    final problem = await _location.prepare();
    if (problem != null) return problem;
    await _positions?.cancel();
    _follow(route);
    arrived = false;
    message = null;
    reached = null;
    position = null;
    _lastReroute = null;
    _positions = _location.positions.listen(_onPosition);
    notifyListeners();
    return null;
  }

  void _follow(PlannedRoute route) {
    _tracker = RouteTracker(route);
    progress = null;
    _announced = null;
  }

  void _onPosition(TrackPoint p) {
    final tracker = _tracker;
    if (tracker == null) return;
    position = p;
    if (arrived) {
      notifyListeners();
      return;
    }
    final ahead = tracker.viasAhead;
    final now = tracker.update(p.position, accuracy: p.accuracy ?? 0);
    progress = now;
    if (tracker.viasAhead.length < ahead.length) {
      reached = ahead[ahead.length - tracker.viasAhead.length - 1].place;
      HapticFeedback.heavyImpact();
    }
    if (now.arrived) {
      arrived = true;
      HapticFeedback.heavyImpact();
    } else if (now.isOff) {
      unawaited(_reroute(p));
    } else {
      message = null;
      _announce(now);
    }
    notifyListeners();
  }

  void _announce(RouteProgress now) {
    final turn = now.turn;
    if (turn == null || identical(turn, _announced)) return;
    if (now.distanceToTurn! > route!.sport.announceAt) return;
    _announced = turn;
    HapticFeedback.heavyImpact();
  }

  Future<void> _reroute(TrackPoint from) async {
    final last = _lastReroute;
    if (last != null && DateTime.now().difference(last) < _rerouteEvery) return;
    if (route!.given) return _backToTour(from);
    await _calculate(from, _tracker!.viasAhead);
  }

  /// Guides to a tour from elsewhere and then along the rest of it. Its line
  /// stays as it is.
  Future<void> _backToTour(TrackPoint from, {bool skipStart = false}) async {
    final tracker = _tracker!;
    final tour = tracker.route;
    // The place in between is where the tour goes on.
    final next = tracker.viasAhead.firstOrNull;
    final end = tour.points.length - 1;
    var index =
        next?.pointIndex ??
        (tracker.touched ? tracker.pointAhead(from.position) : 0);
    var rest = [sliceRoute(tour, index, end)];
    if (skipStart) {
      final ahead = tour.points.sublist(index);
      final nearest = index + _nearestIndex(ahead, from.position);
      rest = [
        if (nearest < end) sliceRoute(tour, nearest, end),
        // A loop stays complete, whatever its first place is.
        if (nearest > index && closesLoop(ahead))
          sliceRoute(tour, index, nearest),
      ];
      index = nearest;
    }
    await _replace(from, (start) async {
      final way = await _routing.route(
        start,
        Place('Tour', tour.points[index]),
        preferPaths: true,
        sport: tour.sport,
      );
      return joinRoutes(
        [way, ...rest],
        id: tour.id,
        name: tour.name,
        destination: rest.isEmpty ? tour.destination : rest.last.destination,
        vias: [
          if (rest.isNotEmpty)
            Via(
              Place(
                next?.place.name ??
                    (tracker.touched
                        ? tr('Weiter auf der Tour', 'Continue on the tour')
                        : tr('Beginn der Tour', 'Start of the tour')),
                tour.points[index],
              ),
              way.points.length - 1,
            ),
        ],
      );
    });
  }

  static int _nearestIndex(List<LatLng> points, LatLng position) {
    var best = 0;
    var smallest = double.infinity;
    for (final (i, p) in points.indexed) {
      final distance = distanceBetween(p, position);
      if (distance < smallest) (smallest, best) = (distance, i);
    }
    return best;
  }

  /// Leaves out the next place in between and rides on to the one after it.
  /// Returns null when that worked, otherwise what is wrong.
  Future<String?> skipVia() async {
    final from = position;
    final ahead = _tracker?.viasAhead ?? const [];
    if (from == null || ahead.isEmpty) return null;
    if (route!.given) {
      await _backToTour(from, skipStart: true);
    } else {
      await _calculate(from, ahead.sublist(1));
    }
    return message;
  }

  /// Calculates a new route from here through [vias] to the destination.
  Future<void> _calculate(TrackPoint from, List<Via> vias) async {
    final old = route!;
    await _replace(
      from,
      (start) => _routing.route(
        start,
        old.destination,
        preferPaths: old.preferPaths,
        vias: [for (final v in vias) v.place],
        sport: old.sport,
        bike: old.bike,
      ),
    );
  }

  Future<void> _replace(
    TrackPoint from,
    Future<PlannedRoute> Function(Place start) calculate,
  ) async {
    final old = route;
    if (rerouting || old == null) return;
    rerouting = true;
    message = null;
    _lastReroute = DateTime.now();
    notifyListeners();
    try {
      final fresh = await calculate(
        Place(tr('Aktuelle Position', 'Current position'), from.position),
      );
      // Navigation may have ended or changed in the meantime.
      if (!identical(route, old)) return;
      _follow(fresh);
      message = null;
    } on RoutingException catch (e) {
      message = tr(
        'Keine neue Route: ${e.message}',
        'No new route: ${e.message}',
      );
    } finally {
      rerouting = false;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    _tracker = null;
    progress = null;
    await _positions?.cancel();
    _positions = null;
    notifyListeners();
  }
}
