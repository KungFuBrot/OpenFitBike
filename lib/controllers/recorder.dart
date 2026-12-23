import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../data/tour_store.dart';
import '../logic/geo.dart';
import '../logic/stats.dart';
import '../logic/tour_view.dart';
import '../models.dart';
import '../services/heart_rate_sensor.dart';
import '../services/location_source.dart';
import '../services/step_source.dart';
import 'tour_library.dart';

/// Records a tour between start and stop: GPS track and live heart rate.
/// Everything is saved every few seconds, so a crash costs very little.
class Recorder extends ChangeNotifier {
  Recorder(
    this._store,
    this._library,
    this._location,
    this._sensor, [
    this._stepSource = const NoSteps(),
  ]);

  final TourStore _store;
  final TourLibrary _library;
  final LocationSource _location;
  final HeartRateSensor _sensor;
  final StepSource _stepSource;

  static const _saveEvery = Duration(seconds: 5);

  Tour? _tour;
  bool _busy = false;
  TrackStats stats = TrackStats();
  final track = <TrackPoint>[];
  TrackPoint? lastPoint;

  /// The way so far for the map: the simplified older part, which rarely
  /// changes, and the newest part. So hours of riding do not slow the map
  /// down.
  List<LatLng> line = const [];
  List<LatLng> lineEnd = const [];

  /// Milliseconds at each heart rate, for the calories during the tour.
  final _heartMillis = <int, int>{};
  HealthSample? _lastHeart;
  StreamSubscription<TrackPoint>? _positions;
  StreamSubscription<HealthSample>? _heartRate;
  Timer? _saveTimer;
  StreamSubscription<int>? _stepListener;

  /// Steps of the running hike, null when they cannot be counted.
  int? steps;
  int? _lastCount;
  final _stepTimes = <(DateTime, int)>[];

  /// Steps that are not saved yet, and since when.
  int _unsavedSteps = 0;
  DateTime? _unsavedSince;
  var _unsavedTrack = <TrackPoint>[];
  var _unsavedHealth = <HealthSample>[];
  Future<void> _saving = Future.value();

  Tour? get tour => _tour;
  bool get active => _tour != null;
  bool get busy => _busy;

  /// Starts a tour. Returns null when it runs, otherwise what is wrong.
  Future<String?> start({
    Sport sport = Sport.cycling,
    BikeKind? bike,
    String? name,
  }) async {
    if (active || _busy) return null;
    _busy = true;
    notifyListeners();
    try {
      final problem = await _location.prepare();
      if (problem != null) return problem;
      await _location.requestNotifications();
      final tour = Tour(
        id: newId(),
        name: name ?? sport.tourLabel,
        sport: sport,
        start: DateTime.now(),
        bike: sport == Sport.cycling ? bike : null,
      );
      await _store.saveTour(tour);
      stats = TrackStats(sport);
      track.clear();
      line = const [];
      lineEnd = const [];
      _heartMillis.clear();
      _lastHeart = null;
      lastPoint = null;
      _tour = tour;
      _positions = _location.positions.listen(_onPosition);
      _heartRate = _sensor.samples.listen(_onHeartRate);
      steps = null;
      _lastCount = null;
      _stepTimes.clear();
      _unsavedSteps = 0;
      _unsavedSince = tour.start;
      if (sport == Sport.hiking && await _stepSource.prepare()) {
        steps = 0;
        _stepListener = _stepSource.steps.listen(_onSteps);
      }
      _saveTimer = Timer.periodic(_saveEvery, (_) => _save());
      return null;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// The phone counts since its last start, so only the growth matters.
  void _onSteps(int count) {
    final last = _lastCount;
    _lastCount = count;
    if (last == null || count <= last) return;
    steps = (steps ?? 0) + count - last;
    _unsavedSteps += count - last;
    _stepTimes.add((DateTime.now(), steps!));
  }

  /// Steps per minute over the last half minute.
  int? get cadence {
    final now = DateTime.now();
    _stepTimes.removeWhere((s) => now.difference(s.$1).inSeconds > 30);
    if (steps == null) return null;
    if (_stepTimes.length < 2) return 0;
    final (from, before) = _stepTimes.first;
    final (to, after) = _stepTimes.last;
    final seconds = to.difference(from).inMilliseconds / 1000;
    return seconds < 5 ? null : ((after - before) * 60 / seconds).round();
  }

  void _onHeartRate(HealthSample s) {
    _unsavedHealth.add(s);
    final last = _lastHeart;
    _lastHeart = s;
    if (last == null) return;
    final millis = s.time.difference(last.time).inMilliseconds;
    // Longer without a value: the sensor was away.
    if (millis <= 0 || millis > 60000) return;
    _heartMillis.update(
      s.value.round(),
      (sum) => sum + millis,
      ifAbsent: () => millis,
    );
  }

  /// The running tour as if it ended now.
  Tour? get snapshot {
    final tour = _tour;
    if (tour == null) return null;
    return Tour(
      id: tour.id,
      name: tour.name,
      sport: tour.sport,
      start: tour.start,
      end: DateTime.now(),
      distance: stats.distance,
      moving: stats.moving,
      ascent: stats.ascent,
      maxSpeed: stats.maxSpeed,
      bike: tour.bike,
      heartSeconds: {
        for (final e in _heartMillis.entries) e.key: (e.value / 1000).round(),
      },
    );
  }

  void _onPosition(TrackPoint p) {
    final start = _tour?.start;
    // The first fix can be an old one from before the start.
    if (start == null || p.time.isBefore(start)) return;
    lastPoint = p;
    track.add(p);
    _unsavedTrack.add(p);
    stats.add(p);
    if ((p.accuracy ?? 0) <= TrackStats.maxAccuracy) _addToLine(p.position);
    notifyListeners();
  }

  void _addToLine(LatLng position) {
    final last = lineEnd.lastOrNull;
    if (last != null && distanceBetween(last, position) < 3) return;
    lineEnd = [...lineEnd, position];
    if (lineEnd.length <= 200) return;
    // Both parts share a point, so that there is no gap between them.
    line = [...line, ...simplify(lineEnd, 2)];
    lineEnd = [position];
  }

  Future<void> _save() => _saving = _saving.then((_) async {
    final id = _tour?.id;
    if (_unsavedSteps > 0) {
      final now = DateTime.now();
      _unsavedHealth.add(
        HealthSample(
          kind: HealthKind.steps,
          time: _unsavedSince!,
          end: now,
          value: _unsavedSteps.toDouble(),
          source: phoneSource,
        ),
      );
      _unsavedSteps = 0;
      _unsavedSince = now;
    }
    if (id == null || (_unsavedTrack.isEmpty && _unsavedHealth.isEmpty)) return;
    final points = _unsavedTrack;
    final samples = _unsavedHealth;
    _unsavedTrack = [];
    _unsavedHealth = [];
    try {
      await _store.append(id, track: points, health: samples);
    } catch (_) {
      // Keep them for the next try.
      _unsavedTrack = [...points, ..._unsavedTrack];
      _unsavedHealth = [...samples, ..._unsavedHealth];
    }
  });

  Future<void> _endSensors() async {
    _saveTimer?.cancel();
    await _positions?.cancel();
    await _heartRate?.cancel();
    await _stepListener?.cancel();
    _stepListener = null;
    _positions = null;
    _heartRate = null;
  }

  /// Ends the tour, saves it and adds what Health Connect already has.
  Future<Tour?> stop() async {
    final tour = _tour;
    if (tour == null || _busy) return null;
    _busy = true;
    notifyListeners();
    try {
      await _endSensors();
      await _save();
      final data = await _store.load(tour.id);
      final finished = await summarizeAside(
        tour.copyWith(end: DateTime.now()),
        data?.track ?? const [],
        data?.health ?? const [],
      );
      await _store.saveTour(finished);
      _tour = null;
      await _library.reload();
      return (await _library.refreshHealth(tour.id))?.tour ?? finished;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> discard() async {
    final tour = _tour;
    if (tour == null || _busy) return;
    _busy = true;
    try {
      await _endSensors();
      await _saving;
      _tour = null;
      _unsavedTrack = [];
      _unsavedHealth = [];
      await _store.deleteTour(tour.id);
      await _library.reload();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
