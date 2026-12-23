import 'dart:async';

import 'package:flutter/foundation.dart';

import '../logic/chart_data.dart';
import '../logic/stats.dart';
import '../models.dart';
import '../services/health_source.dart';
import '../services/heart_rate_sensor.dart';

/// Current health values for the live screen: the heart rate from the
/// Bluetooth sensor and everything else from Health Connect.
class LiveController extends ChangeNotifier {
  LiveController(this._health, this._sensor) {
    _sampleListener = _sensor.samples.listen((s) {
      _sensorHistory.add(s);
      _trim();
      notifyListeners();
    });
    _stateListener = _sensor.states.listen((_) => notifyListeners());
  }

  final HealthSource _health;
  final HeartRateSensor _sensor;
  late final StreamSubscription<HealthSample> _sampleListener;
  late final StreamSubscription<SensorState> _stateListener;

  final _sensorHistory = <HealthSample>[];
  List<HealthSample> _storedHistory = const [];
  Timer? _timer;
  bool _reading = false;
  DateTime? _valuesRead;
  DateTime? _pausedUntil;

  /// Null until Health Connect was asked for the first time.
  HealthAccess? access;

  /// Newest measurements and today's amounts.
  Map<HealthKind, HealthSample> values = const {};

  /// Time of the last successful read from Health Connect.
  DateTime? lastRead;
  bool readFailed = false;

  static const _history = Duration(hours: 1);
  static const _heartRateEvery = Duration(seconds: 20);
  static const _valuesEvery = Duration(minutes: 3);

  /// Health Connect limits how often an app may read.
  static const _pauseAfterError = Duration(minutes: 2);

  /// A heart rate younger than this counts as live.
  static const live = Duration(seconds: 15);

  SensorState get sensorState => _sensor.state;
  String? get sensorName => _sensor.name;

  List<ChartPoint> _chart = const [];
  DateTime? _chartTime;

  /// Heart rate of the last hour from all sources, over seconds since 1970.
  /// Calculated anew every few seconds, because the sensor sends every second
  /// and nobody sees the difference.
  List<ChartPoint> get heartChart {
    final now = DateTime.now();
    final last = _chartTime;
    if (last == null ||
        _chart.length < 60 ||
        now.difference(last) >= const Duration(seconds: 5)) {
      _chartTime = now;
      _chart = thinOut([
        for (final s in mergeHeartRate([..._storedHistory, ..._sensorHistory]))
          ChartPoint(s.time.millisecondsSinceEpoch / 1000, s.value),
      ]);
    }
    return _chart;
  }

  /// The newest heart rate of all sources.
  HealthSample? get heartRate {
    final sensor = _sensorHistory.lastOrNull;
    final stored = _storedHistory.lastOrNull;
    if (sensor == null) return stored;
    if (stored == null) return sensor;
    return stored.time.isAfter(sensor.time) ? stored : sensor;
  }

  /// Starts regular reads. Call [pause] when the app goes to the background.
  void resume() {
    if (_timer != null) return;
    _timer = Timer.periodic(_heartRateEvery, (_) => _read());
    unawaited(refresh());
  }

  void pause() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh() async {
    _valuesRead = null;
    _pausedUntil = null;
    try {
      access = await _health.access();
    } catch (_) {
      access = HealthAccess.unavailable;
    }
    notifyListeners();
    await _read();
  }

  Future<void> requestAccess() async {
    try {
      access = await _health.requestAccess();
    } catch (_) {
      readFailed = true;
    }
    notifyListeners();
    _valuesRead = null;
    await _read();
  }

  Future<void> install() => _health.install();

  Future<void> _read() async {
    final now = DateTime.now();
    if (access != HealthAccess.granted || _reading) return;
    if (_pausedUntil?.isAfter(now) ?? false) return;
    _reading = true;
    try {
      _storedHistory = await _health.read(
        {HealthKind.heartRate},
        now.subtract(_history),
        now,
      );
      final valuesRead = _valuesRead;
      if (valuesRead == null || now.difference(valuesRead) >= _valuesEvery) {
        await _readValues(now);
        _valuesRead = now;
      }
      lastRead = now;
      readFailed = false;
    } catch (_) {
      readFailed = true;
      _pausedUntil = now.add(_pauseAfterError);
    } finally {
      _reading = false;
      _chartTime = null;
      _trim();
      notifyListeners();
    }
  }

  Future<void> _readValues(DateTime now) async {
    final result = <HealthKind, HealthSample>{};
    final newest = await _health.read(
      {
        HealthKind.restingHeartRate,
        HealthKind.hrv,
        HealthKind.oxygen,
        HealthKind.respiratoryRate,
      },
      now.subtract(const Duration(days: 2)),
      now,
      newest: 1,
    );
    for (final s in newest) {
      result[s.kind] = s;
    }
    final midnight = DateTime(now.year, now.month, now.day);
    final amounts = await _health.read(
      {HealthKind.steps, HealthKind.activeEnergy, HealthKind.totalEnergy},
      midnight,
      now,
    );
    for (final kind in HealthKind.values.where((k) => k.isAmount)) {
      final total = amountWithin(amounts, kind, midnight, now);
      if (total == null) continue;
      final last = amounts.lastWhere((s) => s.kind == kind);
      result[kind] = HealthSample(
        kind: kind,
        time: last.end ?? last.time,
        value: total,
        source: last.source,
      );
    }
    values = result;
  }

  void _trim() {
    final oldest = DateTime.now().subtract(_history);
    final old = _sensorHistory.indexWhere((s) => !s.time.isBefore(oldest));
    if (old != 0) {
      _sensorHistory.removeRange(0, old < 0 ? _sensorHistory.length : old);
    }
  }

  @override
  void dispose() {
    pause();
    _sampleListener.cancel();
    _stateListener.cancel();
    super.dispose();
  }
}
