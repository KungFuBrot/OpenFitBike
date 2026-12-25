import 'package:flutter/foundation.dart';

import '../logic/body_signals.dart';
import '../logic/chart_data.dart';
import '../models.dart';
import '../services/health_source.dart';

/// The nights of the last weeks. The tracker recognises sleep and its stages,
/// and Health Connect passes them on after a sync.
class SleepController extends ChangeNotifier {
  SleepController(this._health);
  final HealthSource _health;

  static const _days = 30;
  static const _fresh = Duration(minutes: 30);

  /// Without any night yet, it may just be on its way.
  static const _soon = Duration(minutes: 5);
  DateTime? _read;
  bool _reading = false;

  /// Goes up with [forget], so that a running read brings nothing back.
  int _generation = 0;

  /// Oldest first.
  List<Night> nights = const [];

  Night? get last => nights.lastOrNull;

  /// Reads again when the last read is a while ago, or with [force].
  Future<void> load({bool force = false}) async {
    final now = DateTime.now();
    final read = _read;
    if (_reading) return;
    final fresh = nights.isEmpty ? _soon : _fresh;
    if (!force && read != null && now.difference(read) < fresh) return;
    _reading = true;
    final generation = _generation;
    try {
      final found = nightsIn(
        await _health.read(
          {HealthKind.sleep, for (final stage in SleepStage.values) stage.kind},
          DateTime(now.year, now.month, now.day - _days),
          now,
        ),
      );
      if (generation != _generation) return;
      nights = found;
      _read = now;
      notifyListeners();
    } catch (_) {
      // Shown as "no data". The next look tries again.
    } finally {
      _reading = false;
    }
  }

  /// Without access to Health Connect nothing may be left on the screen.
  void forget() {
    _generation++;
    _read = null;
    if (nights.isEmpty) return;
    nights = const [];
    notifyListeners();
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
