import 'package:flutter/foundation.dart';

/// The languages of the app. The code is also what the map, Wikipedia and the
/// search for places are asked for.
enum Language {
  german('de', 'Deutsch'),
  english('en', 'English');

  const Language(this.code, this.label);
  final String code;

  /// Its own name, so that everybody finds it.
  final String label;

  /// German on a German phone, English everywhere else.
  static Language get ofPhone =>
      testPhone ??
      (PlatformDispatcher.instance.locale.languageCode == german.code
          ? german
          : english);

  @visibleForTesting
  static Language? testPhone;
}

/// The language the app speaks now. `UserSettings` sets it.
Language language = Language.ofPhone;

/// A text in the language of the app.
String tr(String german, String english) => switch (language) {
  Language.german => german,
  Language.english => english,
};

String monthName(int month) => switch (language) {
  Language.german => const [
    'Januar',
    'Februar',
    'März',
    'April',
    'Mai',
    'Juni',
    'Juli',
    'August',
    'September',
    'Oktober',
    'November',
    'Dezember',
  ],
  Language.english => const [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ],
}[month - 1];

/// A day without its year: "1.6." or "1 Jun".
String formatDay(DateTime t) => tr(
  '${t.day}.${t.month}.',
  '${t.day} ${monthName(t.month).substring(0, 3)}',
);
