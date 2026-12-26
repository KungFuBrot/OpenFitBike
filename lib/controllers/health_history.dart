import '../logic/analysis.dart';
import '../models.dart';
import '../services/health_source.dart';

/// One value per day of a kind of health data, read from Health Connect when a
/// page asks for it.
class HealthHistory {
  HealthHistory(this._health);
  final HealthSource _health;

  static const _fresh = Duration(minutes: 5);
  final _known = <(HealthKind, int), (DateTime, List<DailyValue>)>{};

  /// The last [days] days, oldest first. Amounts are totals, everything else is
  /// the mean of the day or night.
  Future<List<DailyValue>> daily(HealthKind kind, int days) async {
    final now = DateTime.now();
    if (_known[(kind, days)] case (final read, final values)?
        when now.difference(read) < _fresh) {
      return values;
    }
    final from = DateTime(now.year, now.month, now.day - days + 1);
    final samples = await _health.read({kind}, from, now);
    final values = kind.isAmount
        ? dailyTotals(samples, kind, from, now)
        : dailyMeans(samples, nightly: kind.isNightly);
    _known[(kind, days)] = (now, values);
    return values;
  }

  Future<void> _last = Future.value();

  /// The last one or two weeks for a small picture. One kind after the other,
  /// so that a page full of them does not hold up anything else.
  Future<List<DailyValue>> trend(HealthKind kind) {
    final values = _last.then((_) => daily(kind, kind.isAmount ? 7 : 14));
    _last = values.then((_) {}, onError: (_) {});
    return values;
  }
}
