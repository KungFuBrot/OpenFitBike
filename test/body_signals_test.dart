import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/logic/body_signals.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/heart_rate_sensor.dart';

final bed = DateTime(2026, 5, 3, 23);

HealthSample part(
  HealthKind kind,
  int from,
  int to, {
  String source = 'band',
}) => HealthSample(
  kind: kind,
  time: bed.add(Duration(minutes: from)),
  end: bed.add(Duration(minutes: to)),
  value: (to - from).toDouble(),
  source: source,
);

void main() {
  group('times between heartbeats', () {
    List<int> beats(List<int> bytes) => parseBeats(Uint8List.fromList(bytes));

    test('are read behind the other fields', () {
      // 1024 is one second.
      expect(beats([0x10, 60, 0x00, 0x04]), [1000]);
      expect(beats([0x10, 60, 0x00, 0x04, 0x00, 0x02]), [1000, 500]);
      // Heart rate in two bytes, and two bytes of energy.
      expect(beats([0x19, 60, 0, 9, 9, 0x00, 0x04]), [1000]);
      expect(beats([0x00, 60]), isEmpty);
      expect(beats([0x10, 60, 0x00]), isEmpty, reason: 'cut off');
      expect(beats([]), isEmpty);
    });

    test('give the variability', () {
      final steady = List.filled(100, 1000);
      expect(rmssd(steady), 0);
      final changing = [for (var i = 0; i < 100; i++) i.isEven ? 1000 : 1040];
      expect(rmssd(changing), closeTo(40, 0.01));
      // A missed beat doubles one interval and must not count.
      expect(rmssd([...changing, 2000, ...changing]), closeTo(40, 0.5));
      expect(rmssd(changing.sublist(0, 20)), isNull);
    });
  });

  group('sleep', () {
    test('adds up the stages of a night', () {
      final night = nightsIn([
        part(HealthKind.sleep, 0, 480),
        part(HealthKind.sleepLight, 0, 200),
        part(HealthKind.sleepDeep, 200, 290),
        part(HealthKind.sleepAwake, 290, 320),
        part(HealthKind.sleepRem, 320, 420),
        part(HealthKind.sleepLight, 420, 480),
      ]).single;
      expect(night.day, DateTime(2026, 5, 4));
      expect(night.asleep, const Duration(minutes: 450));
      expect(night.timeIn(SleepStage.light), const Duration(minutes: 260));
      expect(night.stages.map((s) => s.stage).first, SleepStage.light);
      expect(night.stages.length, 5);
      expect(night.restorative, closeTo(190 / 450, 0.001));
      // 7.5 hours, 42 % deep and REM, 94 % asleep.
      expect(night.score.total, 100);
      expect(night.score.label, 'Sehr gut');
    });

    test('takes the longest sleep of a day and only its own stages', () {
      final result = nightsIn([
        part(HealthKind.sleep, 0, 420),
        part(HealthKind.sleepDeep, 100, 160),
        part(HealthKind.sleep, 5, 400, source: 'phone'),
        part(HealthKind.sleepDeep, 100, 300, source: 'phone'),
        // A nap in the afternoon.
        part(HealthKind.sleep, 900, 930),
        // The next night.
        part(HealthKind.sleep, 1440, 1800),
      ]);
      expect(result.length, 2);
      expect(result.first.inBed, const Duration(minutes: 420));
      expect(result.first.timeIn(SleepStage.deep).inMinutes, 60);
      expect(result.last.day, DateTime(2026, 5, 5));
    });

    test('has an index without stages too', () {
      Night night(int minutes, [int awake = 0]) => nightsIn([
        part(HealthKind.sleep, 0, minutes),
        if (awake > 0) part(HealthKind.sleepAwake, 0, awake),
      ]).single;
      expect(night(450).score.depth, isNull);
      expect(night(450).score.total, 100);
      expect(night(240).score.duration, 0);
      expect(night(345).score.duration, 25);
      // Two hours awake in eight: short and restless.
      expect(night(480, 120).score.calm, lessThan(8));
      expect(night(480, 120).score.total, inInclusiveRange(0, 60));
    });
  });

  test('knows which samples the app measured itself', () {
    expect(isOwnSource(bluetoothSource), isTrue);
    expect(isOwnSource(phoneSource), isTrue);
    expect(isOwnSource('com.google.fit'), isFalse);
    expect(HealthKind.sleepRem.isSleep, isTrue);
    expect(HealthKind.steps.isSleep, isFalse);
  });
}
