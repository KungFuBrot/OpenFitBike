import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logic/analysis.dart';
import '../logic/effort.dart';
import '../models.dart';

/// Whether the app is light or dark.
enum Appearance {
  system('Wie Handy'),
  light('Hell'),
  dark('Dunkel');

  const Appearance(this.label);
  final String label;
}

/// Choices and body data of the user. They stay on the phone.
class UserSettings extends ChangeNotifier {
  Appearance appearance = Appearance.system;

  /// The sport chosen last.
  Sport sport = Sport.cycling;

  int? birthYear;
  Sex sex = Sex.unknown;

  /// Centimetres.
  int? height;

  /// Measured maximum heart rate, null when only the age is known.
  int? measuredMaxHeartRate;

  BikeKind bike = BikeKind.trekking;

  /// Kilograms, null for the usual weight of [bike].
  double? bikeWeight;

  /// All entries, oldest first.
  List<BodyWeight> weights = const [];

  double? get weight => weights.lastOrNull?.kilograms;

  /// The maximum heart rate for the zones, null when nothing is known.
  int? get maxHeartRate =>
      measuredMaxHeartRate ??
      switch (birthYear) {
        final year? => estimatedMaxHeartRate(DateTime.now().year - year),
        null => null,
      };

  /// The body data at [time]. A tour before the first weight entry uses that
  /// first entry.
  Body bodyAt(DateTime time) {
    final entry =
        weights.where((w) => !w.time.isAfter(time)).lastOrNull ??
        weights.firstOrNull;
    return Body(
      weight: entry?.kilograms,
      age: birthYear == null ? null : time.year - birthYear!,
      sex: sex,
      bike: bike,
      bikeWeight: bikeWeight,
    );
  }

  /// Calories of a tour: measured, or estimated from the body data.
  ({double kilocalories, bool estimated})? energyOf(Tour tour) {
    if (tour.energy case final e?) return (kilocalories: e, estimated: false);
    final e = estimateEnergy(tour, bodyAt(tour.start));
    return e == null ? null : (kilocalories: e, estimated: true);
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    appearance =
        Appearance.values.asNameMap()[prefs.getString('appearance')] ??
        Appearance.system;
    sport = Sport.parse(prefs.getString('sport'));
    birthYear = prefs.getInt('birthYear');
    sex = Sex.values.asNameMap()[prefs.getString('sex')] ?? Sex.unknown;
    height = prefs.getInt('height');
    measuredMaxHeartRate = prefs.getInt('maxHeartRate');
    bike =
        BikeKind.values.asNameMap()[prefs.getString('bike')] ??
        BikeKind.trekking;
    bikeWeight = prefs.getDouble('bikeWeight');
    weights = [
      for (final w in jsonDecode(prefs.getString('weights') ?? '[]') as List)
        BodyWeight(
          DateTime.fromMillisecondsSinceEpoch(w[0] as int),
          (w[1] as num).toDouble(),
        ),
    ];
    notifyListeners();
  }

  /// Changes values with [change] and saves everything.
  Future<void> update(void Function(UserSettings) change) async {
    change(this);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    Future<void> number(String key, num? value) => switch (value) {
      null => prefs.remove(key),
      final int v => prefs.setInt(key, v),
      final double v => prefs.setDouble(key, v),
    };
    await prefs.setString('appearance', appearance.name);
    await prefs.setString('sport', sport.name);
    await number('birthYear', birthYear);
    await prefs.setString('sex', sex.name);
    await number('height', height);
    await number('maxHeartRate', measuredMaxHeartRate);
    await prefs.setString('bike', bike.name);
    await number('bikeWeight', bikeWeight);
    await prefs.setString(
      'weights',
      jsonEncode([
        for (final w in weights) [w.time.millisecondsSinceEpoch, w.kilograms],
      ]),
    );
  }

  Future<void> chooseSport(Sport value) => update((s) => s.sport = value);

  /// Adds entries to the weight log. There is one per day, and a later entry
  /// replaces an earlier one.
  Future<void> addWeights(Iterable<BodyWeight> entries) => update((s) {
    final byDay = <DateTime, BodyWeight>{};
    final all = [...s.weights, ...entries]
      ..sort((a, b) => a.time.compareTo(b.time));
    for (final w in all) {
      byDay[DateTime(w.time.year, w.time.month, w.time.day)] = w;
    }
    s.weights = byDay.values.toList();
  });

  Future<void> removeWeight(BodyWeight entry) =>
      update((s) => s.weights = s.weights.where((w) => w != entry).toList());
}
