import 'dart:async';
import 'dart:math';

import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../data/memory_store.dart';
import '../data/tour_store.dart';
import '../logic/geo.dart';
import '../logic/stats.dart';
import '../models.dart';
import '../services/health_source.dart';
import '../services/heart_rate_sensor.dart';
import '../services/location_source.dart';

/// Simulated sensors for trying the app in a browser or without a band.
/// Nothing in here is real health data.

/// A loop through the Tiergarten in Berlin.
const demoLoop = [
  LatLng(52.51630, 13.37770),
  LatLng(52.51545, 13.37200),
  LatLng(52.51450, 13.36300),
  LatLng(52.51452, 13.35010),
  LatLng(52.51220, 13.34450),
  LatLng(52.50960, 13.34900),
  LatLng(52.50930, 13.35900),
  LatLng(52.51020, 13.36900),
  LatLng(52.51200, 13.37640),
  LatLng(52.51630, 13.37770),
];

double _demoHeartRate(DateTime t) {
  final s = t.millisecondsSinceEpoch / 1000;
  return (128 + 14 * sin(s / 97) + 6 * sin(s / 23) + 2 * sin(s / 5))
      .roundToDouble();
}

class DemoSensor implements HeartRateSensor {
  final _states = StreamController<SensorState>.broadcast();
  final _samples = StreamController<HealthSample>.broadcast();
  Timer? _timer;

  @override
  SensorState state = SensorState.off;
  @override
  String? name;
  @override
  Stream<SensorState> get states => _states.stream;
  @override
  Stream<HealthSample> get samples => _samples.stream;

  void _set(SensorState s) => _states.add(state = s);

  @override
  Future<void> restore() async {}

  @override
  Stream<List<FoundSensor>> search() async* {
    yield const [];
    await Future<void>.delayed(const Duration(milliseconds: 800));
    yield const [FoundSensor('demo', 'Fitbit Air (Demo)')];
  }

  @override
  Future<void> choose(FoundSensor sensor) async {
    name = sensor.name;
    _set(SensorState.connecting);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    _set(SensorState.connected);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      _samples.add(
        HealthSample(
          kind: HealthKind.heartRate,
          time: now,
          value: _demoHeartRate(now),
          source: bluetoothSource,
        ),
      );
    });
  }

  @override
  Future<void> forget() async {
    _timer?.cancel();
    name = null;
    _set(SensorState.off);
  }
}

/// Behaves like a band that last synced a few minutes ago.
class DemoHealth implements HealthSource {
  bool _granted = false;
  static const _source = 'Google Health (Demo)';
  static const _syncDelay = Duration(minutes: 7);

  @override
  Future<HealthAccess> access() async =>
      _granted ? HealthAccess.granted : HealthAccess.notGranted;

  @override
  Future<HealthAccess> requestAccess() async {
    _granted = true;
    return HealthAccess.granted;
  }

  @override
  Future<void> install() async {}

  @override
  Future<List<HealthSample>> read(
    Set<HealthKind> kinds,
    DateTime from,
    DateTime to, {
    int? newest,
  }) async {
    if (!_granted) return const [];
    final synced = DateTime.now().subtract(_syncDelay);
    final end = to.isBefore(synced) ? to : synced;
    final result = <HealthSample>[];
    void add(HealthKind kind, double value, Duration ago) {
      if (!kinds.contains(kind)) return;
      result.add(
        HealthSample(
          kind: kind,
          time: end.subtract(ago),
          value: value,
          source: _source,
        ),
      );
    }

    if (kinds.contains(HealthKind.heartRate)) {
      for (
        var t = from;
        t.isBefore(end);
        t = t.add(const Duration(seconds: 5))
      ) {
        result.add(
          HealthSample(
            kind: HealthKind.heartRate,
            time: t,
            value: _demoHeartRate(t) - 50,
            source: _source,
          ),
        );
      }
    }
    add(HealthKind.restingHeartRate, 58, const Duration(hours: 5));
    add(HealthKind.hrv, 41, const Duration(hours: 6));
    add(HealthKind.oxygen, 97, const Duration(hours: 6));
    add(HealthKind.respiratoryRate, 14.2, const Duration(hours: 6));
    for (final (kind, perMinute) in [
      (HealthKind.steps, 9.0),
      (HealthKind.activeEnergy, 0.6),
    ]) {
      if (kinds.contains(kind) && end.isAfter(from)) {
        result.add(
          HealthSample(
            kind: kind,
            time: from,
            end: end,
            value: perMinute * end.difference(from).inSeconds / 60,
            source: _source,
          ),
        );
      }
    }
    return result..sort((a, b) => a.time.compareTo(b.time));
  }
}

/// Rides along [path] at a steady pace, over and over.
class DemoLocation implements LocationSource {
  List<LatLng> _path = demoLoop;
  double _travelled = 0;
  static const _speed = 6.0;

  set path(List<LatLng> value) {
    if (identical(value, _path)) return;
    _path = value;
    _travelled = 0;
  }

  @override
  Future<String?> prepare() async => null;
  @override
  Future<void> requestNotifications() async {}
  @override
  Future<TrackPoint?> current() async => _point(_travelled);

  @override
  late final Stream<TrackPoint> positions = _positions();

  Stream<TrackPoint> _positions() {
    Timer? timer;
    late final StreamController<TrackPoint> out;
    out = StreamController<TrackPoint>.broadcast(
      onListen: () => timer = Timer.periodic(const Duration(seconds: 1), (_) {
        _travelled += _speed * demoSpeed;
        out.add(_point(_travelled));
      }),
      onCancel: () => timer?.cancel(),
    );
    return out.stream;
  }

  TrackPoint _point(double travelled, {DateTime? time}) =>
      demoPointOn(_path, travelled, time ?? DateTime.now(), _speed * demoSpeed);
}

TrackPoint demoPointOn(
  List<LatLng> path,
  double travelled,
  DateTime time,
  double speed,
) {
  var rest = travelled;
  for (var i = 0; i < path.length - 1; i++) {
    final length = distanceBetween(path[i], path[i + 1]);
    if (rest <= length && length > 0) {
      final t = rest / length;
      return TrackPoint(
        time: time,
        lat: path[i].latitude + (path[i + 1].latitude - path[i].latitude) * t,
        lon:
            path[i].longitude + (path[i + 1].longitude - path[i].longitude) * t,
        elevation: 36 + 12 * sin(travelled / 700),
        speed: speed,
        accuracy: 4,
        heading: bearingBetween(path[i], path[i + 1]),
      );
    }
    rest -= length;
  }
  return TrackPoint(
    time: time,
    lat: path.last.latitude,
    lon: path.last.longitude,
    elevation: 36,
    speed: 0,
    accuracy: 4,
  );
}

/// A store with two simulated tours.
Future<TourStore> demoStore() async {
  final store = MemoryStore();
  final now = DateTime.now();
  for (final (daysAgo, minutes) in [(1, 14), (4, 9)]) {
    final start = DateTime(
      now.year,
      now.month,
      now.day,
      17,
      12,
    ).subtract(Duration(days: daysAgo));
    final track = [
      for (var s = 0; s < minutes * 60; s += 2)
        demoPointOn(
          demoLoop,
          (s * 5.6) % 5200,
          start.add(Duration(seconds: s)),
          5.6 + 1.4 * sin(s / 40),
        ),
    ];
    final health = [
      for (var s = 0; s < minutes * 60; s += 5)
        HealthSample(
          kind: HealthKind.heartRate,
          time: start.add(Duration(seconds: s)),
          value: _demoHeartRate(start.add(Duration(seconds: s))),
          source: bluetoothSource,
        ),
      HealthSample(
        kind: HealthKind.activeEnergy,
        time: start,
        end: start.add(Duration(minutes: minutes)),
        value: minutes * 8.5,
        source: 'Google Health (Demo)',
      ),
    ];
    final tour = Tour(
      id: newId(),
      name: 'Radtour (simuliert)',
      sport: Sport.cycling,
      start: start,
      end: start.add(Duration(minutes: minutes)),
    );
    await store.insert(TourData(summarize(tour, track, health), track, health));
  }
  return store;
}
