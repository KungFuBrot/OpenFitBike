import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/health_source.dart';
import 'package:openfitbike/services/heart_rate_sensor.dart';
import 'package:openfitbike/services/location_source.dart';
import 'package:openfitbike/services/step_source.dart';

/// Flutter's own `pageBack` only knows the English button.
Future<void> goBack(WidgetTester tester) =>
    tester.tap(find.byType(BackButton).hitTestable());

final t0 = DateTime(2026, 6, 1, 10);
DateTime at(num seconds) =>
    t0.add(Duration(milliseconds: (seconds * 1000).round()));

HealthSample heart(num seconds, double bpm, {String source = 'fitbit'}) =>
    HealthSample(
      kind: HealthKind.heartRate,
      time: at(seconds),
      value: bpm,
      source: source,
    );

/// A point [metres] north of 52° N, 13° E.
TrackPoint north(
  num seconds,
  double metres, {
  double? elevation,
  double? accuracy = 4,
  double? speed,
}) => TrackPoint(
  time: at(seconds),
  lat: 52 + metres / 111195.08,
  lon: 13,
  elevation: elevation,
  accuracy: accuracy,
  speed: speed,
);

class FakeLocation implements LocationSource {
  final controller = StreamController<TrackPoint>.broadcast();
  String? problem;

  @override
  Stream<TrackPoint> get positions => controller.stream;
  @override
  Future<String?> prepare() async => problem;
  @override
  Future<void> requestNotifications() async {}
  @override
  Future<TrackPoint?> current() async => now;
  Future<TrackPoint?>? now;
  @override
  Future<TrackPoint?> last() async => known;
  TrackPoint? known;
}

class FakeSensor implements HeartRateSensor {
  final controller = StreamController<HealthSample>.broadcast();
  final beatController = StreamController<List<int>>.broadcast();
  @override
  Stream<HealthSample> get samples => controller.stream;
  @override
  Stream<List<int>> get beats => beatController.stream;
  final stateController = StreamController<SensorState>.broadcast();
  @override
  Stream<SensorState> get states => stateController.stream;
  @override
  SensorState state = SensorState.off;
  @override
  String? name;
  @override
  Future<void> restore() async {}
  @override
  void hurry() {}
  @override
  Stream<List<FoundSensor>> search() => const Stream.empty();
  @override
  Future<void> choose(FoundSensor sensor) async {}
  @override
  Future<void> forget() async {}
}

class FakeSteps implements StepSource {
  final controller = StreamController<int>.broadcast();
  bool works = true;
  @override
  Future<bool> prepare() async => works;
  @override
  Stream<int> get steps => controller.stream;
}

class FakeHealth implements HealthSource {
  HealthAccess state = HealthAccess.granted;
  List<HealthSample> samples = [];
  bool fails = false;

  /// Kinds that cannot be read.
  Set<HealthKind> broken = {};
  @override
  Set<HealthKind> known = HealthKind.values.toSet();
  @override
  Set<HealthKind> allowed = HealthKind.values.toSet();
  @override
  Future<HealthAccess> access() async => state;
  @override
  Future<HealthAccess> requestAccess() async => state;
  @override
  Future<void> install() async {}
  @override
  Future<String> appName(String source) async => names[source] ?? source;
  Map<String, String> names = {};
  @override
  Future<List<HealthSample>> read(
    Set<HealthKind> kinds,
    DateTime from,
    DateTime to, {
    int? newest,
  }) async {
    if (fails || kinds.any(broken.contains)) throw StateError('rate limit');
    return [
      for (final s in samples)
        if (kinds.contains(s.kind) &&
            !s.time.isAfter(to) &&
            !(s.end ?? s.time).isBefore(from))
          s,
    ];
  }
}

extension CopyPoint on TrackPoint {
  TrackPoint copyAt(DateTime time) => TrackPoint(
    time: time,
    lat: lat,
    lon: lon,
    elevation: elevation,
    accuracy: accuracy,
    speed: speed,
  );
}

extension CopySample on HealthSample {
  HealthSample copyAt(DateTime time) =>
      HealthSample(kind: kind, time: time, value: value, source: source);
}
