import 'package:flutter/foundation.dart';

import '../logic/analysis.dart';
import '../logic/body_signals.dart';
import '../models.dart';
import '../services/health_source.dart';

/// Resting heart rate and heart rate variability over the last weeks, read
/// from Health Connect.
class TrendsController extends ChangeNotifier {
  TrendsController(this._health);
  final HealthSource _health;

  static const _days = 90;
  static const _fresh = Duration(minutes: 30);
  DateTime? _read;

  bool loading = false;

  /// Null until the first read.
  HealthAccess? access;
  bool failed = false;
  List<DailyValue> restingHeartRate = const [];
  List<DailyValue> hrv = const [];

  /// Hours asleep.
  List<DailyValue> sleep = const [];

  /// Reads again when the last read is a while ago, or with [force].
  Future<void> load({bool force = false}) async {
    final now = DateTime.now();
    final read = _read;
    if (loading) return;
    if (!force && read != null && now.difference(read) < _fresh) return;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      access = await _health.access();
      if (access == HealthAccess.granted) {
        final from = DateTime(now.year, now.month, now.day - _days);
        restingHeartRate = dailyMeans(
          await _health.read({HealthKind.restingHeartRate}, from, now),
        );
        hrv = dailyMeans(await _health.read({HealthKind.hrv}, from, now));
        sleep = [
          for (final night in nightsIn(
            await _health.read(
              {HealthKind.sleep, HealthKind.sleepAwake},
              from,
              now,
            ),
          ))
            DailyValue(night.day, night.asleep.inMinutes / 60),
        ];
        _read = now;
      }
    } catch (_) {
      failed = true;
    } finally {
      loading = false;
      notifyListeners();
    }
  }
}
