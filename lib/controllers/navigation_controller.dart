import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

  /// The phone vibrates this many metres before a turn.
  static const _announceAt = 60.0;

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
    if (now.distanceToTurn! > _announceAt) return;
    _announced = turn;
    HapticFeedback.heavyImpact();
  }

  Future<void> _reroute(TrackPoint from) async {
    final last = _lastReroute;
    if (last != null && DateTime.now().difference(last) < _rerouteEvery) return;
    await _calculate(from, _tracker!.viasAhead);
  }

  /// Leaves out the next place in between and rides on to the one after it.
  /// Returns null when that worked, otherwise what is wrong.
  Future<String?> skipVia() async {
    final from = position;
    final ahead = _tracker?.viasAhead ?? const [];
    if (from == null || ahead.isEmpty) return null;
    await _calculate(from, ahead.sublist(1));
    return message;
  }

  /// Calculates a new route from here through [vias] to the destination.
  Future<void> _calculate(TrackPoint from, List<Via> vias) async {
    final old = route;
    if (rerouting || old == null) return;
    rerouting = true;
    message = null;
    _lastReroute = DateTime.now();
    notifyListeners();
    try {
      final fresh = await _routing.route(
        Place('Aktuelle Position', from.position),
        old.destination,
        preferCycleways: old.preferCycleways,
        vias: [for (final v in vias) v.place],
        sport: old.sport,
      );
      // Navigation may have ended or changed in the meantime.
      if (!identical(route, old)) return;
      _follow(fresh);
      message = null;
    } on RoutingException catch (e) {
      message = 'Keine neue Route: ${e.message}';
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
