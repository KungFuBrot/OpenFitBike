import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:openfitbike/logic/geo.dart';
import 'package:openfitbike/logic/stats.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/heart_rate_sensor.dart';

import 'helpers.dart';

void main() {
  group('TrackStats', () {
    test('measures a steady ride', () {
      final s = TrackStats.of([
        for (var i = 0; i <= 200; i++) north(i, i * 5.0),
      ]);
      expect(s.distance, closeTo(1000, 5));
      expect(s.moving, const Duration(seconds: 200));
    });

    test('ignores GPS wander while standing still', () {
      final s = TrackStats.of([
        for (var i = 0; i <= 300; i++) north(i, i.isEven ? 0 : 1.5, speed: 0),
      ]);
      expect(s.distance, 0);
      expect(s.moving, Duration.zero);
    });

    test('ignores bad fixes and impossible jumps', () {
      final s = TrackStats.of([
        north(0, 0),
        north(1, 5),
        north(2, 400, accuracy: 120),
        north(3, 9000),
        north(4, 20),
      ]);
      expect(s.distance, closeTo(20, 0.5));
    });

    test('adds up climbs but not noise', () {
      final flat = TrackStats.of([
        for (var i = 0; i < 300; i++)
          north(i, i * 5.0, elevation: 100 + (i.isEven ? 1.5 : -1.5)),
      ]);
      expect(flat.ascent, 0);
      final hill = TrackStats.of([
        for (var i = 0; i < 300; i++)
          north(i, i * 5.0, elevation: 100 + (i < 200 ? i * 0.5 : 100)),
      ]);
      expect(hill.ascent, closeTo(100, 6));
    });

    test('the highest speed has to last', () {
      final s = TrackStats.of([
        for (var i = 0; i < 60; i++)
          north(i, i * 5.0, speed: i == 20 ? 19 : (i > 40 && i < 46 ? 9 : 5)),
      ]);
      expect(s.maxSpeed, 9);
      // The phone reports a little less than the way says.
      final steady = TrackStats.of([
        for (var i = 0; i < 100; i++) north(i, i * 5.0, speed: 4.8),
      ]);
      expect(steady.maxSpeed, steady.averageSpeed);
      // Files of other apps have no speed, only positions with some error.
      final file = TrackStats.of([
        for (var i = 0; i < 120; i++) north(i, i * 5.0 + (i.isEven ? 3 : 0)),
      ]);
      expect(file.maxSpeed, inInclusiveRange(4.3, 5.8));
    });

    test('knows descent and the highest point', () {
      final s = TrackStats.of([
        for (var i = 0; i < 400; i++)
          north(
            i,
            i * 5.0,
            elevation: 100 + (i < 200 ? i * 0.5 : 100 - (i - 200) * 0.25),
          ),
      ]);
      expect(s.ascent, closeTo(100, 6));
      expect(s.descent, closeTo(50, 6));
      expect(s.highest, closeTo(200, 3));
      expect(s.lowest, closeTo(100, 1));
    });

    test('a change of the height reference is no climb', () {
      final s = TrackStats.of([
        for (var i = 0; i < 100; i++)
          north(i, i * 5.0, elevation: i < 50 ? 40 : 86),
      ]);
      expect(s.ascent, 0);
    });
  });

  group('simplified ways', () {
    final wave = [
      for (var i = 0; i < 5000; i++)
        LatLng(52 + i * 1e-5, 13 + 0.001 * sin(i / 90)),
    ];

    test('stay within the tolerance and keep both ends', () {
      final line = simplify(wave, 2);
      expect(line.length, lessThan(wave.length ~/ 10));
      expect(line.first, wave.first);
      expect(line.last, wave.last);
      for (final p in wave) {
        final off = [
          for (var i = 1; i < line.length; i++)
            projectOnSegment(p, line[i - 1], line[i]).distance,
        ].reduce(min);
        expect(off, lessThan(2.1));
      }
    });

    test('are small for a picture', () {
      expect(outline(wave).length, inInclusiveRange(10, 60));
      expect(outline(const []), isEmpty);
      expect(outline([wave.first, wave.first, wave.first]).length, 2);
    });
  });

  group('heart rate', () {
    test('the Bluetooth sensor wins and other sources fill its gaps', () {
      final merged = mergeHeartRate([
        heart(0, 100, source: bluetoothSource),
        heart(5, 101, source: bluetoothSource),
        heart(8, 90),
        heart(60, 120),
        heart(200, 110, source: bluetoothSource),
        heart(195, 91),
      ]);
      expect(merged.map((s) => s.value), [100, 101, 120, 110]);
    });

    test('average weighs by time, not by number of samples', () {
      final average = averageOverTime([
        for (var i = 0; i <= 60; i++) heart(i, 150),
        heart(61, 100),
        heart(121, 100),
      ]);
      expect(average, closeTo(125, 1));
    });

    test('parses Bluetooth packets', () {
      int? parse(List<int> bytes) => parseHeartRate(Uint8List.fromList(bytes));
      expect(parse([0x00, 72]), 72);
      expect(parse([0x01, 0x90, 0x00]), 144);
      expect(parse([0x16, 88, 0x20, 0x03]), 88);
      expect(parse([0x04, 88]), isNull, reason: 'no skin contact');
      expect(parse([0x00, 0]), isNull);
      expect(parse([0x01, 90]), isNull);
      expect(parse([]), isNull);
    });
  });

  test('amounts count in proportion and only from the best source', () {
    HealthSample steps(num from, num to, double n, String source) =>
        HealthSample(
          kind: HealthKind.steps,
          time: at(from),
          end: at(to),
          value: n,
          source: source,
        );
    final samples = [
      steps(-60, 60, 100, 'fitbit'),
      steps(60, 120, 80, 'fitbit'),
      steps(0, 120, 90, 'phone'),
    ];
    expect(amountWithin(samples, HealthKind.steps, at(0), at(120)), 130);
    expect(
      amountWithin(samples, HealthKind.activeEnergy, at(0), at(120)),
      isNull,
    );
  });

  test('a later read completes the data but never loses any', () {
    final stored = [
      heart(1, 100, source: bluetoothSource),
      heart(2, 90),
      heart(3, 91),
    ];
    expect(refreshSamples(stored, []).length, 3);
    expect(refreshSamples(stored, [heart(2, 90)]).length, 3);
    final more = refreshSamples(stored, [
      heart(2, 90),
      heart(3, 91),
      heart(4, 92),
    ]);
    expect(more.map((s) => s.value), [100, 90, 91, 92]);
  });
}
