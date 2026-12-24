import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/controllers/health_history.dart';
import 'package:openfitbike/controllers/live_controller.dart';
import 'package:openfitbike/logic/analysis.dart';
import 'package:openfitbike/logic/health_info.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/ui/health_values.dart';
import 'package:openfitbike/ui/heart_colors.dart';

import 'helpers.dart';

void main() {
  List<DailyValue> days(List<double> values) => [
    for (final (i, v) in values.indexed)
      DailyValue(DateTime(2026, 6, 1 + i), v),
  ];
  final steady = [for (var i = 0; i < 20; i++) 56.0 + i % 3];

  group('what is usual', () {
    test('compares with your own last weeks', () {
      Assessment? resting(double last) =>
          assess(HealthKind.restingHeartRate, days([...steady, last]));
      expect(resting(57)!.standing, Standing.usual);
      expect(resting(66)!.standing, Standing.above);
      expect(resting(48)!.standing, Standing.below);
      // Very steady values still leave room for a small change.
      expect(resting(57)!.high! - resting(57)!.low!, greaterThanOrEqualTo(6));
    });

    test('says nothing with too few days', () {
      expect(assess(HealthKind.hrv, days([40, 42, 41])), isNull);
      expect(assess(HealthKind.hrv, const []), isNull);
      expect(assess(HealthKind.steps, days(steady)), isNull);
    });

    test('uses general ranges where they exist', () {
      Standing of(HealthKind kind, double value, {double? second}) =>
          assess(kind, days([value]), second: second)!.standing;
      expect(of(HealthKind.oxygen, 97), Standing.usual);
      expect(of(HealthKind.oxygen, 92), Standing.usual);
      expect(of(HealthKind.oxygen, 87), Standing.below);
      expect(of(HealthKind.bodyTemperature, 38.2), Standing.above);
      expect(of(HealthKind.systolic, 115, second: 65), Standing.usual);
      expect(of(HealthKind.systolic, 115, second: 75), Standing.above);
      expect(
        assess(HealthKind.systolic, days([145]), second: 80)!.text,
        contains('Bluthochdruck'),
      );
    });

    test('every value on the live page has an explanation', () {
      for (final kind in HealthKind.values) {
        final info = HealthInfo.of(kind);
        expect(info.meaning, isNotEmpty);
        expect(info.usual, isNotEmpty);
        expect(info.source, isNotEmpty);
      }
    });
  });

  group('values per day', () {
    HealthSample sample(HealthKind kind, DateTime time, double value) =>
        HealthSample(
          kind: kind,
          time: time,
          end: kind.isAmount ? time.add(const Duration(minutes: 10)) : null,
          value: value,
          source: 'band',
        );

    test('a night belongs to the day of waking up', () {
      final values = dailyMeans([
        sample(HealthKind.hrv, DateTime(2026, 6, 1, 23), 40),
        sample(HealthKind.hrv, DateTime(2026, 6, 2, 4), 50),
      ], nightly: true);
      expect(values.single.day, DateTime(2026, 6, 2));
      expect(values.single.value, 45);
    });

    test('amounts are added up, each day for itself', () {
      final values = dailyTotals(
        [
          sample(HealthKind.steps, DateTime(2026, 6, 1, 9), 800),
          sample(HealthKind.steps, DateTime(2026, 6, 1, 18), 700),
          sample(HealthKind.steps, DateTime(2026, 6, 3, 8), 300),
        ],
        HealthKind.steps,
        DateTime(2026, 6),
        DateTime(2026, 6, 3, 12),
      );
      expect(values.map((v) => (v.day.day, v.value)), [(1, 1500), (3, 300)]);
    });

    test('are read again only after a while', () async {
      final now = DateTime.now();
      final health = FakeHealth()
        ..samples = [sample(HealthKind.vo2Max, now, 44)];
      final history = HealthHistory(health);
      expect((await history.daily(HealthKind.vo2Max, 31)).single.value, 44);
      health.fails = true;
      expect((await history.daily(HealthKind.vo2Max, 31)).single.value, 44);
      await expectLater(history.daily(HealthKind.hrv, 31), throwsStateError);
    });

    test('the live page shows the mean of a night', () async {
      final wake = DateTime.now().subtract(const Duration(hours: 2));
      final health = FakeHealth()
        ..samples = [
          for (final (hours, value) in [(6, 30.0), (3, 50.0), (0, 40.0)])
            sample(
              HealthKind.hrv,
              wake.subtract(Duration(hours: hours)),
              value,
            ),
        ];
      final live = LiveController(health, FakeSensor());
      await live.refresh();
      expect(live.values[HealthKind.hrv]!.value, 40);
      live.dispose();
    });
  });

  test('writes values the way people read them', () {
    expect(formatHealth(HealthKind.steps, 4321), '4.321');
    expect(
      formatHealth(HealthKind.systolic, 122, diastolic: 78),
      '122/78 mmHg',
    );
    expect(formatHealth(HealthKind.skinTemperature, 0.34), '+0,3 °C');
    expect(formatHealth(HealthKind.respiratoryRate, 14.24), '14,2 /min');
    expect(formatHealth(HealthKind.hrv, 42.7), '43 ms');
  });

  test('the heart rate gets redder as it rises', () {
    final colors = [
      for (final bpm in [60.0, 100.0, 130.0, 155.0, 180.0])
        heartColor(bpm, 185),
    ];
    expect(colors.toSet().length, colors.length);
    expect(colors.first.b, greaterThan(colors.first.r));
    expect(colors.last.r, greaterThan(colors.last.b));
    // Beyond both ends it stays the same.
    expect(heartColor(30, 185), heartColor(50, 185));
    expect(heartColor(230, 185), heartColor(200, 185));
    // Without a known maximum there are colours too.
    expect(heartColor(60, null), colors.first);
    expect(zoneColor(HeartZone.maximum), heartColor(95, 100));
  });
}
