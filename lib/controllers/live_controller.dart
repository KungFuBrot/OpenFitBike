import 'dart:async';

import 'package:flutter/foundation.dart';

import '../logic/body_signals.dart';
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
    _beatListener = _sensor.beats.listen((beats) {
      _beats.add((DateTime.now(), beats));
      _liveHrv = null;
    });
  }

  final HealthSource _health;
  final HeartRateSensor _sensor;
  late final StreamSubscription<HealthSample> _sampleListener;
  late final StreamSubscription<SensorState> _stateListener;
  late final StreamSubscription<List<int>> _beatListener;

  /// Times between heartbeats of the last minutes, for the live HRV.
  final _beats = <(DateTime, List<int>)>[];
  ({double? value})? _liveHrv;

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

  /// The fitness tracker behind the values, null while there are none.
  HealthOrigin? tracker;

  /// Time of the last successful read from Health Connect.
  DateTime? lastRead;
  bool readFailed = false;

  static const _history = Duration(hours: 1);
  static const _heartRateEvery = Duration(seconds: 20);
  static const _valuesEvery = Duration(minutes: 5);

  /// Health Connect limits how often an app may read.
  static const _pauseAfterError = Duration(minutes: 2);

  /// A heart rate younger than this counts as live.
  static const live = Duration(seconds: 15);

  /// Without a sensor, a heart rate older than this is worth a word: the apps of
  /// trackers usually sync more often.
  static const _overdue = Duration(hours: 2);

  SensorState get sensorState => _sensor.state;

  /// Whether the tracker passes its heart rate on over Health Connect, but the
  /// last one is old. Nobody wears it, or it has not synced: Health Connect
  /// does not tell which.
  bool get isOverdue =>
      connected &&
      sensorName == null &&
      switch (heartRate) {
        final heart? => DateTime.now().difference(heart.time) >= _overdue,
        null => false,
      };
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

  /// Heart rates of the last [time] from all sources, oldest first. The sensor's
  /// own values are only there for the last hour.
  Future<List<HealthSample>> heartRates(Duration time) async {
    final now = DateTime.now();
    var stored = _storedHistory;
    if (time > _history && connected) {
      try {
        stored = await _health.read(
          {HealthKind.heartRate},
          now.subtract(time),
          now,
        );
      } catch (_) {
        // The last hour is better than nothing.
      }
    }
    return mergeHeartRate([...stored, ..._sensorHistory]);
  }

  /// Heart rate variability of the last five minutes, null when the sensor does
  /// not send the times between heartbeats.
  double? get liveHrv {
    if (_beats.isEmpty) return null;
    final oldest = DateTime.now().subtract(const Duration(minutes: 5));
    _beats.removeWhere((b) => b.$1.isBefore(oldest));
    return (_liveHrv ??= (
      value: rmssd([for (final b in _beats) ...b.$2]),
    )).value;
  }

  /// Whether the app may read Health Connect.
  bool get connected => access == HealthAccess.granted;

  /// Whether Health Connect has any values, apart from sleep.
  bool get hasValues => values.isNotEmpty || _storedHistory.isNotEmpty;

  /// Whether Health Connect could give more than it may so far.
  bool get moreToAllow => _health.allowed.length < _health.known.length;

  /// The newest heart rate of all sources.
  HealthSample? get heartRate {
    final sensor = _sensorHistory.lastOrNull;
    final stored = _storedHistory.lastOrNull ?? values[HealthKind.heartRate];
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
    if (!connected) _forget();
    notifyListeners();
    await _read();
  }

  /// Without access nothing may be left on the screen.
  void _forget() {
    values = const {};
    _storedHistory = const [];
    _chartTime = null;
    tracker = null;
    lastRead = null;
    readFailed = false;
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
    if (!connected || _reading) return;
    if (_pausedUntil?.isAfter(now) ?? false) return;
    _reading = true;
    try {
      final history = await _health.read(
        {HealthKind.heartRate},
        now.subtract(_history),
        now,
      );
      // The access can go away during a read. Then nothing may come back.
      if (!connected) return;
      _storedHistory = history;
      final valuesRead = _valuesRead;
      if (valuesRead == null || now.difference(valuesRead) >= _valuesEvery) {
        final values = await _readValues(now);
        final tracker = await _findTracker(values);
        if (!connected) return;
        this.values = values;
        this.tracker = tracker;
        _valuesRead = now;
      }
      lastRead = now;
      readFailed = false;
    } catch (_) {
      readFailed = connected;
      _pausedUntil = now.add(_pauseAfterError);
    } finally {
      _reading = false;
      _chartTime = null;
      _trim();
      notifyListeners();
    }
  }

  Future<Map<HealthKind, HealthSample>> _readValues(DateTime now) async {
    final result = <HealthKind, HealthSample>{};
    Object? problem;
    // One kind that cannot be read must not take the others along. It keeps its
    // last value.
    Future<List<HealthSample>> read(
      HealthKind kind,
      DateTime from, {
      int? newest,
    }) async {
      try {
        return await _health.read({kind}, from, now, newest: newest);
      } catch (e) {
        problem = e;
        if (values[kind] case final old?) result[kind] = old;
        return const [];
      }
    }

    // Values that change from day to day, and values somebody measures now and
    // then.
    for (final (kinds, days) in [
      (
        {
          HealthKind.restingHeartRate,
          HealthKind.hrv,
          HealthKind.oxygen,
          HealthKind.respiratoryRate,
          HealthKind.skinTemperature,
          // The history only covers the last hour.
          HealthKind.heartRate,
        },
        7,
      ),
      (
        {
          HealthKind.vo2Max,
          HealthKind.bodyTemperature,
          HealthKind.systolic,
          HealthKind.diastolic,
        },
        30,
      ),
    ]) {
      for (final kind in kinds) {
        final from = now.subtract(Duration(days: days));
        final last = (await read(kind, from, newest: 1)).lastOrNull;
        if (last == null) continue;
        result[kind] = last;
        if (!kind.isNightly) continue;
        // A night can have many single measurements. Their mean is what the
        // history shows, too.
        final night = await read(
          kind,
          last.time.subtract(const Duration(hours: 12)),
        );
        if (night.length < 2) continue;
        result[kind] = HealthSample(
          kind: kind,
          time: last.time,
          value: night.fold(0.0, (sum, s) => sum + s.value) / night.length,
          source: last.source,
          device: last.device,
        );
      }
    }
    final midnight = DateTime(now.year, now.month, now.day);
    for (final kind in HealthKind.values.where((k) => k.isAmount)) {
      final amounts = await read(kind, midnight);
      final total = amountWithin(amounts, kind, midnight, now);
      if (total == null) continue;
      final last = amounts.last;
      result[kind] = HealthSample(
        kind: kind,
        time: last.end ?? last.time,
        value: total,
        source: last.source,
        device: last.device,
      );
    }
    if (result.isEmpty && problem != null) throw problem!;
    return result;
  }

  /// What measured last. Values of the body come from a tracker. Steps can also
  /// come from the phone, so they only count when there is nothing else.
  Future<HealthOrigin?> _findTracker(
    Map<HealthKind, HealthSample> values,
  ) async {
    HealthSample? newest(Iterable<HealthSample?> samples) => samples.nonNulls
        .fold(null, (a, b) => a == null || b.time.isAfter(a.time) ? b : a);
    final sample =
        newest([
          for (final kind in HealthKind.values)
            if (kind.isNightly ||
                kind == HealthKind.heartRate ||
                kind == HealthKind.vo2Max)
              values[kind],
        ]) ??
        newest([
          for (final kind in HealthKind.values)
            if (kind.isAmount) values[kind],
        ]);
    return sample == null ? null : _health.originOf(sample);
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
    _beatListener.cancel();
    super.dispose();
  }
}
