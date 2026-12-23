import 'package:flutter/foundation.dart';

import '../logic/body_signals.dart';
import '../logic/chart_data.dart';
import '../models.dart';
import '../services/health_source.dart';

/// The nights of the last weeks. The band recognises sleep and its stages, and
/// Health Connect passes them on after a sync.
class SleepController extends ChangeNotifier {
  SleepController(this._health);
  final HealthSource _health;

  static const _days = 30;
  static const _fresh = Duration(minutes: 30);
  DateTime? _read;
  bool _reading = false;

  /// Oldest first.
  List<Night> nights = const [];

  Night? get last => nights.lastOrNull;

  /// Reads again when the last read is a while ago, or with [force].
  Future<void> load({bool force = false}) async {
    final now = DateTime.now();
    final read = _read;
    if (_reading) return;
    if (!force && read != null && now.difference(read) < _fresh) return;
    _reading = true;
    try {
      nights = nightsIn(
        await _health.read(
          {HealthKind.sleep, for (final stage in SleepStage.values) stage.kind},
          DateTime(now.year, now.month, now.day - _days),
          now,
        ),
      );
      _read = now;
      notifyListeners();
    } catch (_) {
      // Shown as "no data". The next look tries again.
    } finally {
      _reading = false;
    }
  }

  /// Heart rate during [night], over seconds since 1970.
  Future<List<ChartPoint>> heartRate(Night night) async {
    try {
      final samples = await _health.read(
        {HealthKind.heartRate},
        night.start,
        night.end,
      );
      return thinOut([
        for (final s in samples)
          ChartPoint(s.time.millisecondsSinceEpoch / 1000, s.value),
      ]);
    } catch (_) {
      return const [];
    }
  }
}
