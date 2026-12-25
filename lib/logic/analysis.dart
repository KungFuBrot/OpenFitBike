import '../language.dart';
import '../models.dart';
import 'stats.dart';

/// Heart rate zones as parts of the maximum heart rate, in steps of ten
/// percent from 50 % up. Index 0 is everything below.
enum HeartZone {
  below('Unter 50 %', 'Below 50%'),
  veryLight('1 Sehr leicht', '1 Very light'),
  light('2 Leicht', '2 Light'),
  moderate('3 Moderat', '3 Moderate'),
  hard('4 Hart', '4 Hard'),
  maximum('5 Maximal', '5 Maximum');

  const HeartZone(this._german, this._english);
  final String _german;
  final String _english;
  String get label => tr(_german, _english);

  /// For the middle of a sentence or next to a heart rate.
  String get title =>
      this == below ? tr('Unter Zone 1', 'Below zone 1') : 'Zone $label';

  static HeartZone of(num bpm, int maxHeartRate) =>
      values[((bpm * 10 / maxHeartRate).floor() - 4).clamp(0, 5)];

  /// The range in beats per minute, for the display.
  String range(int maxHeartRate) {
    int bound(int tenths) => (maxHeartRate * tenths / 10).ceil();
    return switch (this) {
      below => tr('unter ${bound(5)}', 'below ${bound(5)}'),
      maximum => tr('ab ${bound(9)}', 'from ${bound(9)}'),
      _ => '${bound(index + 4)}–${bound(index + 5) - 1}',
    };
  }
}

/// Time in each zone, in the order of [HeartZone.values].
List<Duration> timeInZones(Map<int, int> heartSeconds, int maxHeartRate) {
  final seconds = List.filled(HeartZone.values.length, 0);
  heartSeconds.forEach((bpm, s) {
    seconds[HeartZone.of(bpm, maxHeartRate).index] += s;
  });
  return [for (final s in seconds) Duration(seconds: s)];
}

/// Usual estimate of the maximum heart rate: 208 - 0.7 x age (Tanaka 2001).
int estimatedMaxHeartRate(int age) => (208 - 0.7 * age).round();

enum PeriodKind {
  week('Wochen', 'Weeks', 8),
  month('Monate', 'Months', 12),
  year('Jahre', 'Years', 5);

  const PeriodKind(this._german, this._english, this.shown);
  final String _german;
  final String _english;
  String get label => tr(_german, _english);

  /// Number of periods in the chart.
  final int shown;
}

/// A calendar week, month or year.
class Period {
  const Period(this.kind, this.start, this.end);
  final PeriodKind kind;
  final DateTime start;

  /// First moment after the period.
  final DateTime end;

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);

  String get shortLabel => switch (kind) {
    // The name of the month would not fit under a bar.
    PeriodKind.week => tr(formatDay(start), '${start.day}/${start.month}'),
    PeriodKind.month => monthName(start.month).substring(0, 3),
    PeriodKind.year => '${start.year}',
  };

  String get label {
    if (kind == PeriodKind.year) return '${start.year}';
    if (kind == PeriodKind.month) {
      return '${monthName(start.month)} ${start.year}';
    }
    final last = DateTime(end.year, end.month, end.day - 1);
    final (from, to) = (formatDay(start), formatDay(last));
    return tr('$from bis $to${last.year}', '$from to $to ${last.year}');
  }

  /// The last periods up to the one with [now], oldest first. Weeks start on
  /// Monday.
  static List<Period> last(PeriodKind kind, DateTime now) => [
    for (var back = kind.shown - 1; back >= 0; back--)
      if (kind == PeriodKind.year)
        Period(kind, DateTime(now.year - back), DateTime(now.year - back + 1))
      else if (kind == PeriodKind.month)
        Period(
          kind,
          DateTime(now.year, now.month - back),
          DateTime(now.year, now.month - back + 1),
        )
      else
        () {
          // Calendar days, not 24 hours, because of daylight saving time.
          final monday = now.day - now.weekday + 1 - 7 * back;
          return Period(
            kind,
            DateTime(now.year, now.month, monday),
            DateTime(now.year, now.month, monday + 7),
          );
        }(),
  ];
}

/// Distance in metres today, in this week, month and year, and altogether.
({double today, double week, double month, double year, double all})
distanceSums(Iterable<Tour> tours, DateTime now) {
  double since(DateTime from) => tours
      .where((t) => !t.start.isBefore(from))
      .fold(0, (sum, t) => sum + t.distance);
  return (
    today: since(DateTime(now.year, now.month, now.day)),
    week: since(DateTime(now.year, now.month, now.day - now.weekday + 1)),
    month: since(DateTime(now.year, now.month)),
    year: since(DateTime(now.year)),
    all: tours.fold(0, (sum, t) => sum + t.distance),
  );
}

/// Distance in metres on each kind of bike, most used first.
List<(BikeKind, double)> distancePerBike(Iterable<Tour> tours) {
  final sums = <BikeKind, double>{};
  for (final t in tours) {
    if (t.bike case final bike?) {
      sums.update(bike, (d) => d + t.distance, ifAbsent: () => t.distance);
    }
  }
  return [for (final e in sums.entries) (e.key, e.value)]
    ..sort((a, b) => b.$2.compareTo(a.$2));
}

/// Sums over several tours.
class Totals {
  Totals(Iterable<Tour> tours) : tours = tours.toList() {
    for (final t in this.tours) {
      distance += t.distance;
      moving += t.moving;
      ascent += t.ascent;
      t.heartSeconds?.forEach(
        (bpm, s) => heartSeconds.update(bpm, (v) => v + s, ifAbsent: () => s),
      );
    }
  }

  final List<Tour> tours;
  double distance = 0;
  Duration moving = Duration.zero;
  double ascent = 0;
  final heartSeconds = <int, int>{};

  double? get averageHeartRate {
    var beats = 0;
    var seconds = 0;
    heartSeconds.forEach((bpm, s) {
      beats += bpm * s;
      seconds += s;
    });
    return seconds == 0 ? null : beats / seconds;
  }
}

class DailyValue {
  const DailyValue(this.day, this.value);
  final DateTime day;
  final double value;
}

/// One mean value per day, oldest first. With [nightly], a day begins at six in
/// the evening before.
List<DailyValue> dailyMeans(
  Iterable<HealthSample> samples, {
  bool nightly = false,
}) {
  final byDay = <DateTime, List<double>>{};
  for (final s in samples) {
    final t = s.time;
    final day = DateTime(
      t.year,
      t.month,
      t.day + (nightly && t.hour >= 18 ? 1 : 0),
    );
    byDay.putIfAbsent(day, () => []).add(s.value);
  }
  return [
    for (final e in byDay.entries)
      DailyValue(e.key, e.value.reduce((a, b) => a + b) / e.value.length),
  ]..sort((a, b) => a.day.compareTo(b.day));
}

/// The total of an amount on each day between [from] and [to], oldest first.
/// Days without data are left out.
List<DailyValue> dailyTotals(
  List<HealthSample> samples,
  HealthKind kind,
  DateTime from,
  DateTime to,
) {
  final result = <DailyValue>[];
  for (
    var day = DateTime(from.year, from.month, from.day);
    day.isBefore(to);
    day = DateTime(day.year, day.month, day.day + 1)
  ) {
    final next = DateTime(day.year, day.month, day.day + 1);
    final total = amountWithin(
      samples.where(
        (s) => s.time.isBefore(next) && !(s.end ?? s.time).isBefore(day),
      ),
      kind,
      day,
      next,
    );
    if (total != null) result.add(DailyValue(day, total));
  }
  return result;
}

/// The mean of the last seven days next to the four weeks before. Null when
/// one of the two has fewer than three days with a value.
({double recent, double before})? compareWeeks(
  List<DailyValue> values,
  DateTime now,
) {
  DateTime ago(int days) => DateTime(now.year, now.month, now.day - days);
  double? mean(DateTime from, DateTime to) {
    final part = [
      for (final v in values)
        if (!v.day.isBefore(from) && v.day.isBefore(to)) v.value,
    ];
    return part.length < 3 ? null : part.reduce((a, b) => a + b) / part.length;
  }

  final recent = mean(ago(6), ago(-1));
  final before = mean(ago(34), ago(6));
  return recent == null || before == null
      ? null
      : (recent: recent, before: before);
}
