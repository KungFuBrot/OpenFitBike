import 'dart:math';

import '../models.dart';
import 'analysis.dart';

/// What a health value means, in words for the user. The usual ranges are for
/// healthy adults at rest. Sources are listed in docs/development.md.
class HealthInfo {
  const HealthInfo({
    required this.meaning,
    required this.usual,
    this.influences,
    required this.source,
  });

  final String meaning;
  final String usual;
  final String? influences;
  final String source;

  static HealthInfo of(HealthKind kind) => switch (kind) {
    HealthKind.heartRate => const HealthInfo(
      meaning:
          'So oft schlägt dein Herz pro Minute. Beim Sport steigt der Puls, '
          'in Ruhe und im Schlaf sinkt er.',
      usual:
          'In Ruhe sind bei Erwachsenen 60 bis 100 bpm üblich, bei gut '
          'Trainierten auch weniger. Beim Sport zählt der Anteil an deinem '
          'Maximalpuls: bis 70 % ist es locker, ab 80 % hart.',
      influences: 'Bewegung, Aufregung, Hitze, Koffein und Fieber erhöhen ihn.',
      source: 'MedlinePlus',
    ),
    HealthKind.restingHeartRate => const HealthInfo(
      meaning:
          'Dein Puls in völliger Ruhe. Er zeigt, wie ausgeruht und wie gut '
          'trainiert Herz und Kreislauf sind.',
      usual:
          '60 bis 100 bpm sind bei Erwachsenen üblich, bei gut Trainierten '
          'auch weniger. Aussagekräftiger ist dein eigener Verlauf: Einige '
          'Tage deutlich höher heißt oft Stress, wenig Schlaf oder ein Infekt.',
      influences:
          'Stress, Alkohol, Koffein und Fieber erhöhen ihn, regelmäßiges '
          'Training senkt ihn.',
      source: 'MedlinePlus, Google Health',
    ),
    HealthKind.hrv => const HealthInfo(
      meaning:
          'Die Abstände zwischen deinen Herzschlägen sind nie ganz gleich. '
          'Dieser Wert zeigt, wie stark sie im Schlaf schwanken. Mehr '
          'Schwankung spricht meist für gute Erholung.',
      usual:
          'Einen festen Normalwert gibt es nicht, denn er ist von Mensch zu '
          'Mensch sehr verschieden. Vergleiche ihn nur mit deinen eigenen '
          'Werten.',
      influences:
          'Alter, Schlaf, Stress, Alkohol, Koffein, Training und Hormone.',
      source: 'Google Health',
    ),
    HealthKind.oxygen => const HealthInfo(
      meaning: 'Wie viel Sauerstoff dein Blut trägt.',
      usual:
          'Wach sind 95 bis 100 % üblich. Im Schlaf ist es etwas weniger, '
          'meist über 90 %.',
      influences:
          'Große Höhe senkt ihn. Ein lockeres Armband oder kalte Haut machen '
          'die Messung ungenau.',
      source: 'Google Health, Healthline',
    ),
    HealthKind.respiratoryRate => const HealthInfo(
      meaning: 'So oft atmest du im Schlaf pro Minute.',
      usual:
          '12 bis 20 Atemzüge sind üblich. Von Nacht zu Nacht ändert sich der '
          'Wert kaum.',
      influences: 'Höhe, Alkohol, Medikamente und manche Krankheiten.',
      source: 'Google Health',
    ),
    HealthKind.skinTemperature => const HealthInfo(
      meaning:
          'Wie weit deine Hauttemperatur im Schlaf von deinem eigenen Mittel '
          'abweicht. Es ist keine Körpertemperatur.',
      usual:
          'Nahe 0 ist üblich, kleine Schwankungen sind normal. Das Armband '
          'braucht drei Nächte, bis es dein Mittel kennt.',
      influences: 'Raumtemperatur, Bettdecke, Zyklus und beginnendes Fieber.',
      source: 'Google Health',
    ),
    HealthKind.bodyTemperature => const HealthInfo(
      meaning: 'Die Temperatur im Körper, gemessen mit einem Thermometer.',
      usual: '36,5 bis 37,3 °C sind bei Erwachsenen in Ruhe üblich.',
      influences: 'Tageszeit, Bewegung, Zyklus und Infekte.',
      source: 'MedlinePlus',
    ),
    HealthKind.steps => const HealthInfo(
      meaning: 'Wie viel du dich im Alltag zu Fuß bewegst.',
      usual:
          'Ein festes Soll gibt es nicht. In einer großen Auswertung von 2025 '
          'hatten Menschen mit 7.000 Schritten am Tag ein etwa halb so hohes '
          'Sterberisiko wie Menschen mit 2.000. Jeder Schritt mehr zählt.',
      influences: 'Radfahren zählt hier kaum mit.',
      source: 'Lancet Public Health 2025',
    ),
    HealthKind.activeEnergy => const HealthInfo(
      meaning: 'Kalorien, die du durch Bewegung zusätzlich verbrauchst.',
      usual:
          'Einen Richtwert gibt es nicht. Armbänder schätzen den Verbrauch nur '
          'grob, gut ist der Vergleich mit deinen anderen Tagen.',
      source: 'Eigene Einschätzung',
    ),
    HealthKind.totalEnergy => const HealthInfo(
      meaning:
          'Alle Kalorien des Tages: was dein Körper in Ruhe braucht, und die '
          'Bewegung dazu.',
      usual:
          'Einen Richtwert gibt es nicht. Der Verbrauch hängt von Größe, '
          'Gewicht, Alter und Bewegung ab, und Armbänder schätzen ihn nur grob.',
      source: 'Eigene Einschätzung',
    ),
    HealthKind.vo2Max => const HealthInfo(
      meaning:
          'Wie viel Sauerstoff dein Körper bei voller Anstrengung aufnimmt, in '
          'Millilitern pro Minute und Kilogramm. Es ist das übliche Maß für '
          'Ausdauer. Das Armband schätzt es nur.',
      usual:
          'Höher ist besser, und mit dem Alter sinkt der Wert. Auf dem Fahrrad '
          'gemessen liegt die Mitte bei Männern bei 42 (20 bis 29 Jahre) und '
          '20 (70 bis 79 Jahre), bei Frauen bei 31 und 15.',
      influences: 'Ausdauertraining, Alter und Gewicht.',
      source: 'FRIEND-Register',
    ),
    HealthKind.systolic || HealthKind.diastolic => const HealthInfo(
      meaning:
          'Der Druck in den Arterien, wenn das Herz pumpt (oberer Wert) und '
          'wenn es sich füllt (unterer Wert).',
      usual:
          'Unter 120/70 gilt als nicht erhöht, bis 139/89 als erhöht und ab '
          '140/90 als Bluthochdruck. Eine einzelne Messung sagt wenig, '
          'entscheidend sind mehrere an verschiedenen Tagen.',
      influences: 'Stress, Salz, Alkohol, Gewicht und Bewegung.',
      source: 'Europäische Leitlinie (ESC) 2024',
    ),
    _ => const HealthInfo(
      meaning: 'So lange hast du geschlafen.',
      usual:
          '7 bis 9 Stunden werden Erwachsenen empfohlen, ab 65 Jahren 7 bis 8. '
          'Eine Stunde mehr oder weniger kann für dich richtig sein.',
      source: 'National Sleep Foundation',
    ),
  };
}

/// Where a value lies compared with what is usual.
enum Standing { usual, above, below }

class Assessment {
  const Assessment(this.standing, this.text, {this.low, this.high});
  final Standing standing;
  final String text;

  /// The usual range, for the chart.
  final double? low;
  final double? high;
}

/// Half the width a personal range has at least, so that very steady values do
/// not make every tiny change look special.
double? _leastWidth(HealthKind kind, double mean) => switch (kind) {
  HealthKind.restingHeartRate => 3,
  HealthKind.hrv => mean * 0.15,
  HealthKind.respiratoryRate => 1,
  HealthKind.skinTemperature => 0.5,
  _ => null,
};

/// Compares the newest of [days] with the 30 days before, or with the general
/// range where one makes sense. Null when neither is possible. [second] is the
/// lower blood pressure.
Assessment? assess(HealthKind kind, List<DailyValue> days, {double? second}) {
  final value = days.lastOrNull?.value;
  if (value == null) return null;
  switch (kind) {
    case HealthKind.oxygen:
      return value >= 95
          ? const Assessment(Standing.usual, 'Im üblichen Bereich')
          : value >= 90
          ? const Assessment(Standing.usual, 'Üblich für die Nacht')
          : const Assessment(Standing.below, 'Unter dem üblichen Bereich');
    case HealthKind.bodyTemperature:
      final standing = value > 37.3
          ? Standing.above
          : value < 36.5
          ? Standing.below
          : Standing.usual;
      return Assessment(
        standing,
        switch (standing) {
          Standing.usual => 'Im üblichen Bereich',
          Standing.above => 'Über dem üblichen Bereich',
          Standing.below => 'Unter dem üblichen Bereich',
        },
        low: 36.5,
        high: 37.3,
      );
    case HealthKind.systolic:
      final low = second ?? 0;
      if (value >= 140 || low >= 90) {
        return const Assessment(
          Standing.above,
          'Im Bereich von Bluthochdruck. Miss an anderen Tagen nach.',
        );
      }
      return value >= 120 || low >= 70
          ? const Assessment(Standing.above, 'Erhöht')
          : const Assessment(Standing.usual, 'Nicht erhöht');
    default:
  }
  final last = days.last.day;
  final from = DateTime(last.year, last.month, last.day - 30);
  final before = [
    for (final d in days)
      if (d.day.isBefore(last) && !d.day.isBefore(from)) d.value,
  ];
  if (before.length < 7) return null;
  final mean = before.reduce((a, b) => a + b) / before.length;
  final least = _leastWidth(kind, mean);
  if (least == null) return null;
  final deviation = sqrt(
    before.fold(0.0, (sum, v) => sum + pow(v - mean, 2)) / before.length,
  );
  final half = max(least, 1.5 * deviation);
  final (low, high) = (mean - half, mean + half);
  final (standing, text) = value > high
      ? (Standing.above, 'Höher als bei dir üblich')
      : value < low
      ? (Standing.below, 'Niedriger als bei dir üblich')
      : (Standing.usual, 'In deinem üblichen Bereich');
  return Assessment(standing, text, low: low, high: high);
}
