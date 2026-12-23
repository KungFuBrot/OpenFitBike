import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/controllers/user_settings.dart';
import 'package:openfitbike/logic/effort.dart';
import 'package:openfitbike/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const rider = Body(weight: 75, age: 40, sex: Sex.male);

/// A ride at a steady [speed] in metres per second and a steady [grade].
List<TrackPoint> ride(
  double speed, {
  double grade = 0,
  int seconds = 1800,
  double Function(int second)? heightError,
}) => [
  for (var s = 0; s <= seconds; s++)
    north(
      s,
      s * speed,
      elevation: 200 + s * speed * grade + (heightError?.call(s) ?? 0),
      speed: speed,
    ),
];

Tour tour({
  Sport sport = Sport.cycling,
  double km = 20,
  int minutes = 60,
  int? moving,
  double ascent = 0,
  Map<int, int>? heart,
}) => Tour(
  id: 'x',
  name: 'x',
  sport: sport,
  start: at(0),
  end: at(minutes * 60),
  distance: km * 1000,
  moving: Duration(minutes: moving ?? minutes),
  ascent: ascent,
  heartSeconds: heart,
);

void main() {
  group('power', () {
    // By hand for 91 kg at 20 km/h: rolling 34.7 W and air 56.6 W, divided by
    // 0.96.
    const v = 20 / 3.6;
    const flat = 95.1;

    test('on the flat matches the formula', () {
      expect(meanPower(estimatePower(ride(v), rider)), closeTo(flat, 1));
    });

    test('grows with the climb', () {
      // 91 kg x 9.81 x 5 % x 3 m/s are 134 W, rolling 18.7 W, air 8.9 W.
      final watts = meanPower(estimatePower(ride(3, grade: 0.05), rider))!;
      expect(watts, closeTo(168, 4));
    });

    test('is zero while rolling downhill', () {
      final watts = meanPower(estimatePower(ride(v, grade: -0.05), rider))!;
      expect(watts, closeTo(0, 1));
    });

    test('stays usable with noisy GPS heights', () {
      final random = Random(7);
      // Errors that wander slowly by a few metres, as GPS heights do.
      var drift = 0.0;
      double error(int _) {
        drift = drift * 0.985 + (random.nextDouble() - 0.5) * 0.9;
        return drift + (random.nextDouble() - 0.5) * 2;
      }

      final watts = meanPower(
        estimatePower(ride(v, seconds: 3600, heightError: error), rider),
      )!;
      expect(watts, inInclusiveRange(flat * 0.85, flat * 1.25));
    });

    test('leaves out stops and jumps of the height reference', () {
      final track = [
        for (var s = 0; s <= 600; s++) north(s, s * v, elevation: 50),
        for (var s = 601; s <= 900; s++) north(s, 600 * v, elevation: 50),
        for (var s = 901; s <= 1500; s++)
          north(s, (s - 300) * v, elevation: 96),
      ];
      expect(meanPower(estimatePower(track, rider)), closeTo(flat, 12));
    });

    test('depends on the bike', () {
      double watts(BikeKind bike) => meanPower(
        estimatePower(ride(25 / 3.6), Body(weight: 75, bike: bike)),
      )!;
      expect(watts(BikeKind.road), closeTo(105, 2));
      expect(watts(BikeKind.gravel), closeTo(137, 2));
      expect(watts(BikeKind.trekking), closeTo(160, 2));
      expect(watts(BikeKind.mountain), closeTo(193, 2));
    });

    test('needs a weight and a bike without a motor', () {
      expect(estimatePower(ride(v), const Body()), isEmpty);
      const electric = Body(weight: 75, bike: BikeKind.electric);
      expect(estimatePower(ride(v), electric), isEmpty);
      expect(meanPower(const []), isNull);
    });

    test('now is the power of the last half minute', () {
      final track = [
        ...ride(v, seconds: 300),
        for (var s = 301; s <= 400; s++)
          north(s, 300 * v + (s - 300) * 8, elevation: 200, speed: 8),
      ];
      expect(currentPower(ride(v, seconds: 300), rider), closeTo(flat, 2));
      expect(currentPower(track, rider), closeTo(228, 6));
      expect(currentPower(ride(v, seconds: 10), rider), isNull);
      expect(currentPower(const [], rider), isNull);
    });
  });

  group('calories', () {
    test('come from the heart rate when there is one', () {
      // Keytel for a man, 75 kg, 40 years, 140 bpm: 56.2 kJ or 13.4 kcal/min.
      final t = tour(heart: {140: 3600});
      expect(estimateEnergy(t, rider), closeTo(806, 3));
      const woman = Body(weight: 65, age: 40, sex: Sex.female);
      expect(estimateEnergy(t, woman), closeTo(530, 3));
      // A gap in the heart rate is filled in.
      expect(estimateEnergy(tour(heart: {140: 2400}), rider), closeTo(806, 3));
      // A very low heart rate still counts as rest, not below.
      expect(estimateEnergy(tour(heart: {50: 3600}), rider), closeTo(75, 1));
    });

    test('come from speed on the bike otherwise', () {
      // 20.8 km/h is 8 times rest, 75 kcal per hour at rest.
      expect(estimateEnergy(tour(km: 20.8), rider), closeTo(600, 2));
      // Too little heart rate to rely on.
      expect(
        estimateEnergy(tour(km: 20.8, heart: {140: 600}), rider),
        closeTo(600, 2),
      );
      const electric = Body(weight: 75, bike: BikeKind.electric);
      expect(estimateEnergy(tour(), electric), isNull);
    });

    test('come from way and climb on a hike', () {
      final hike = tour(
        sport: Sport.hiking,
        km: 10,
        minutes: 180,
        moving: 150,
        ascent: 300,
      );
      // (1000 + 540 + 525) ml/kg x 75 kg x 5 kcal/l, and half an hour of rest.
      expect(estimateEnergy(hike, rider), closeTo(774 + 37.5, 2));
    });

    test('need a weight', () {
      expect(estimateEnergy(tour(heart: {140: 3600}), const Body()), isNull);
    });
  });

  group('body data', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('are saved and used as they were at the time of the tour', () async {
      final settings = UserSettings();
      await settings.addWeights([
        BodyWeight(DateTime(2026, 3, 1, 8), 82),
        BodyWeight(DateTime(2026, 1, 1, 8), 85),
        // Corrected on the same day.
        BodyWeight(DateTime(2026, 3, 1, 21), 81.5),
      ]);
      await settings.update((s) {
        s.birthYear = 1980;
        s.sex = Sex.female;
        s.bike = BikeKind.road;
        s.bikeWeights = {BikeKind.gravel: 13.5};
        s.height = 175;
      });
      Tour on(DateTime day, [BikeKind? bike]) => Tour(
        id: '$day',
        name: '',
        sport: Sport.cycling,
        start: day,
        bike: bike,
      );

      final loaded = UserSettings();
      await loaded.load();
      expect(loaded.weights.map((w) => w.kilograms), [85, 81.5]);
      expect(loaded.weight, 81.5);
      expect(loaded.bodyFor(on(DateTime(2026, 2))).weight, 85);
      expect(loaded.bodyFor(on(DateTime(2026, 4))).weight, 81.5);
      expect(
        loaded.bodyFor(on(DateTime(2025))).weight,
        85,
        reason: 'first entry',
      );
      expect(loaded.bodyFor(on(DateTime(2026))).age, 46);
      expect(loaded.sex, Sex.female);
      expect(loaded.height, 175);
      // Each tour counts with its own bike, no matter which was used last.
      final gravel = loaded.bodyFor(on(DateTime(2026), BikeKind.gravel));
      expect(gravel.bike, BikeKind.gravel);
      expect(gravel.bikeWeight, 13.5);
      expect(loaded.bodyFor(on(DateTime(2026))).bikeWeight, 9);
      await loaded.removeWeight(loaded.weights.last);
      expect(loaded.weight, 85);
      expect(bodyMassIndex(81, 180), 25);
    });

    test('measured calories go before the estimate', () async {
      final settings = UserSettings();
      await settings.addWeights([BodyWeight(at(0), 75)]);
      final plain = tour(km: 20.8);
      expect(settings.energyOf(plain)!.estimated, isTrue);
      final measured = Tour(
        id: 'x',
        name: 'x',
        sport: Sport.cycling,
        start: at(0),
        end: at(60),
        energy: 321,
      );
      expect(settings.energyOf(measured), (
        kilocalories: 321.0,
        estimated: false,
      ));
    });
  });
}
