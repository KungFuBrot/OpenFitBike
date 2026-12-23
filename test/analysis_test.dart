import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/logic/analysis.dart';
import 'package:openfitbike/logic/stats.dart';
import 'package:openfitbike/models.dart';

import 'helpers.dart';

Tour tour(DateTime start, {double km = 10, Map<int, int>? heart}) => Tour(
  id: '$start',
  name: '',
  sport: Sport.cycling,
  start: start,
  end: start.add(const Duration(hours: 1)),
  distance: km * 1000,
  moving: const Duration(minutes: 50),
  heartSeconds: heart,
);

void main() {
  group('heart rate zones', () {
    test('have their limits at every ten percent', () {
      HeartZone zone(int bpm) => HeartZone.of(bpm, 190);
      expect(zone(94), HeartZone.below);
      expect(zone(95), HeartZone.veryLight);
      expect(zone(113), HeartZone.veryLight);
      expect(zone(114), HeartZone.light);
      expect(zone(133), HeartZone.moderate);
      expect(zone(152), HeartZone.hard);
      expect(zone(171), HeartZone.maximum);
      expect(zone(205), HeartZone.maximum, reason: 'above the maximum');
    });

    test('show ranges that match the zones', () {
      for (final maximum in [167, 180, 183, 190, 201]) {
        for (final zone in HeartZone.values) {
          final numbers = RegExp(r'\d+')
              .allMatches(zone.range(maximum))
              .map((m) => int.parse(m[0]!));
          if (zone == HeartZone.below) {
            expect(HeartZone.of(numbers.single, maximum).index, 1);
          } else {
            for (final bpm in numbers) {
              expect(HeartZone.of(bpm, maximum), zone, reason: '$bpm/$maximum');
            }
          }
        }
      }
    });

    test('add up to the time with a heart rate', () {
      final seconds = secondsPerHeartRate([
        for (var s = 0; s <= 600; s += 5) heart(s, s < 300 ? 100 : 160),
        // A long pause without data counts one minute at most.
        heart(4000, 160),
      ]);
      expect(seconds.values.reduce((a, b) => a + b), 660);
      final zones = timeInZones(seconds, 190);
      expect(zones[HeartZone.veryLight.index].inSeconds, closeTo(295, 1));
      expect(zones[HeartZone.hard.index].inSeconds, closeTo(360, 1));
    });

    test('estimate the maximum from the age', () {
      expect(estimatedMaxHeartRate(40), 180);
      expect(estimatedMaxHeartRate(20), 194);
    });
  });

  group('periods', () {
    test('weeks start on Monday, also over New Year', () {
      final weeks = Period.last(PeriodKind.week, DateTime(2027, 1, 2, 12));
      expect(weeks.length, 8);
      expect(weeks.last.start, DateTime(2026, 12, 28));
      expect(weeks.last.end, DateTime(2027, 1, 4));
      expect(weeks.last.label, '28.12. bis 3.1.2027');
      expect(weeks.last.contains(DateTime(2027, 1, 3, 23, 59)), isTrue);
      expect(weeks.last.contains(DateTime(2027, 1, 4)), isFalse);
      for (var i = 1; i < weeks.length; i++) {
        expect(weeks[i].start, weeks[i - 1].end);
        expect(weeks[i].start.weekday, DateTime.monday);
        expect(weeks[i].start.hour, 0, reason: 'daylight saving time');
      }
    });

    test('months go back a year', () {
      final months = Period.last(PeriodKind.month, DateTime(2026, 3, 31));
      expect(months.first.start, DateTime(2025, 4));
      expect(months.last.label, 'März 2026');
      expect(months.last.shortLabel, 'Mär');
      expect(months[10].end, DateTime(2026, 3));
    });

    test('years go back five', () {
      final years = Period.last(PeriodKind.year, DateTime(2026, 12, 31, 23));
      expect(years.length, 5);
      expect(years.first.start, DateTime(2022));
      expect(years.last.label, '2026');
      expect(years.last.contains(DateTime(2026, 12, 31, 23, 59)), isTrue);
    });

    test('distances add up from today to everything', () {
      // Wednesday.
      final now = DateTime(2026, 4, 1, 20);
      final sums = distanceSums([
        tour(DateTime(2026, 4, 1, 7), km: 1),
        tour(DateTime(2026, 3, 30, 7), km: 2),
        tour(DateTime(2026, 3, 29, 7), km: 4),
        tour(DateTime(2025, 12, 31), km: 8),
      ], now);
      expect(sums, (
        today: 1000.0,
        week: 3000.0,
        month: 1000.0,
        year: 7000.0,
        all: 15000.0,
      ));
    });

    test('add up per bike', () {
      Tour on(BikeKind? bike, double km) => Tour(
        id: '$bike$km',
        name: '',
        sport: bike == null ? Sport.hiking : Sport.cycling,
        start: at(0),
        distance: km,
        bike: bike,
      );
      expect(
        distancePerBike([
          on(BikeKind.road, 5),
          on(BikeKind.gravel, 20),
          on(null, 99),
          on(BikeKind.road, 6),
        ]),
        [(BikeKind.gravel, 20.0), (BikeKind.road, 11.0)],
      );
    });

    test('sum up their tours', () {
      final totals = Totals([
        tour(at(0), km: 10, heart: {100: 60}),
        tour(at(9999), km: 5.5, heart: {100: 60, 130: 60}),
        tour(at(99999)),
      ]);
      expect(totals.distance, 25500);
      expect(totals.moving, const Duration(minutes: 150));
      expect(totals.heartSeconds, {100: 120, 130: 60});
      expect(totals.averageHeartRate, 110);
      expect(Totals([]).averageHeartRate, isNull);
    });
  });

  test('trends compare the last week with the four weeks before', () {
    final now = DateTime(2026, 6, 30, 9);
    HealthSample resting(int daysAgo, double value, [int hour = 4]) =>
        HealthSample(
          kind: HealthKind.restingHeartRate,
          time: DateTime(2026, 6, 30 - daysAgo, hour),
          value: value,
        );
    final values = dailyMeans([
      for (var d = 0; d < 7; d++) ...[resting(d, 54), resting(d, 58, 5)],
      for (var d = 7; d < 35; d++) resting(d, 60),
      for (var d = 35; d < 80; d++) resting(d, 90),
    ]);
    expect(values.length, 80);
    expect(values.last.value, 56);
    expect(compareWeeks(values, now), (recent: 56.0, before: 60.0));
    expect(compareWeeks(values.sublist(78), now), isNull);
  });

  test('a slow climb counts as moving on a hike only', () {
    final climb = [for (var i = 0; i <= 100; i++) north(i * 2, i * 1.0)];
    expect(TrackStats.of(climb).moving, Duration.zero);
    expect(
      TrackStats.of(climb, Sport.hiking).moving,
      const Duration(seconds: 200),
    );
  });
}
