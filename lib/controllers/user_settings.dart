import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logic/analysis.dart';
import '../models.dart';

/// Choices of the user. They stay on the phone.
class UserSettings extends ChangeNotifier {
  static const _sportKey = 'sport';
  static const _maxKey = 'maxHeartRate';
  static const _birthYearKey = 'birthYear';

  /// The sport chosen last.
  Sport sport = Sport.cycling;

  /// Measured maximum heart rate, null when only the age is known.
  int? measuredMaxHeartRate;
  int? birthYear;

  /// The maximum heart rate for the zones, null when nothing is known.
  int? get maxHeartRate =>
      measuredMaxHeartRate ??
      switch (birthYear) {
        final year? => estimatedMaxHeartRate(DateTime.now().year - year),
        null => null,
      };

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    sport = Sport.parse(prefs.getString(_sportKey));
    measuredMaxHeartRate = prefs.getInt(_maxKey);
    birthYear = prefs.getInt(_birthYearKey);
    notifyListeners();
  }

  Future<void> chooseSport(Sport value) async {
    sport = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sportKey, value.name);
  }

  Future<void> saveHeartRate({int? measuredMax, int? birthYear}) async {
    measuredMaxHeartRate = measuredMax;
    this.birthYear = birthYear;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    Future<void> save(String key, int? value) =>
        value == null ? prefs.remove(key) : prefs.setInt(key, value);
    await save(_maxKey, measuredMax);
    await save(_birthYearKey, birthYear);
  }
}
