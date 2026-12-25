import 'dart:math';

import '../language.dart';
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
    HealthKind.heartRate => HealthInfo(
      meaning: tr(
        'So oft schlägt dein Herz pro Minute. Beim Sport steigt der Puls, '
            'in Ruhe und im Schlaf sinkt er.',
        'How often your heart beats per minute. It rises during sport '
            'and falls at rest and in your sleep.',
      ),
      usual: tr(
        'In Ruhe sind bei Erwachsenen 60 bis 100 bpm üblich, bei gut '
            'Trainierten auch weniger. Beim Sport zählt der Anteil an deinem '
            'Maximalpuls: bis 70 % ist es locker, ab 80 % hart.',
        '60 to 100 bpm at rest is usual for adults, and less for those '
            'who are well trained. During sport the share of your maximum '
            'heart rate counts: up to 70% is easy, from 80% on it is hard.',
      ),
      influences: tr(
        'Bewegung, Aufregung, Hitze, Koffein und Fieber erhöhen ihn.',
        'Movement, excitement, heat, caffeine and fever raise it.',
      ),
      source: 'MedlinePlus',
    ),
    HealthKind.restingHeartRate => HealthInfo(
      meaning: tr(
        'Dein Puls in völliger Ruhe. Er zeigt, wie ausgeruht und wie gut '
            'trainiert Herz und Kreislauf sind.',
        'Your heart rate at complete rest. It shows how rested and how '
            'well trained your heart and circulation are.',
      ),
      usual: tr(
        '60 bis 100 bpm sind bei Erwachsenen üblich, bei gut Trainierten '
            'auch weniger. Aussagekräftiger ist dein eigener Verlauf: Einige '
            'Tage deutlich höher heißt oft Stress, wenig Schlaf oder ein Infekt.',
        '60 to 100 bpm is usual for adults, and less for those who are '
            'well trained. Your own history tells you more: clearly higher '
            'for several days often means stress, little sleep or an '
            'infection.',
      ),
      influences: tr(
        'Stress, Alkohol, Koffein und Fieber erhöhen ihn, regelmäßiges '
            'Training senkt ihn.',
        'Stress, alcohol, caffeine and fever raise it, regular training '
            'lowers it.',
      ),
      source: 'MedlinePlus, Google Health',
    ),
    HealthKind.hrv => HealthInfo(
      meaning: tr(
        'Die Abstände zwischen deinen Herzschlägen sind nie ganz gleich. '
            'Dieser Wert zeigt, wie stark sie im Schlaf schwanken. Mehr '
            'Schwankung spricht meist für gute Erholung.',
        'The time between your heartbeats is never quite the same. This '
            'value shows how much it varies while you sleep. More variation '
            'usually means good recovery.',
      ),
      usual: tr(
        'Einen festen Normalwert gibt es nicht, denn er ist von Mensch zu '
            'Mensch sehr verschieden. Vergleiche ihn nur mit deinen eigenen '
            'Werten.',
        'There is no fixed normal value, because it differs a lot from '
            'person to person. Only compare it with your own values.',
      ),
      influences: tr(
        'Alter, Schlaf, Stress, Alkohol, Koffein, Training und Hormone.',
        'Age, sleep, stress, alcohol, caffeine, training and hormones.',
      ),
      source: 'Google Health',
    ),
    HealthKind.oxygen => HealthInfo(
      meaning: tr(
        'Wie viel Sauerstoff dein Blut trägt.',
        'How much oxygen your blood carries.',
      ),
      usual: tr(
        'Wach sind 95 bis 100 % üblich. Im Schlaf ist es etwas weniger, '
            'meist über 90 %.',
        '95 to 100% is usual while awake. During sleep it is a little '
            'less, mostly above 90%.',
      ),
      influences: tr(
        'Große Höhe senkt ihn. Ein lockerer Tracker oder kalte Haut machen '
            'die Messung ungenau.',
        'High altitude lowers it. A loose tracker or cold skin makes '
            'the measurement inexact.',
      ),
      source: 'Google Health, Healthline',
    ),
    HealthKind.respiratoryRate => HealthInfo(
      meaning: tr(
        'So oft atmest du im Schlaf pro Minute.',
        'How often you breathe per minute while you sleep.',
      ),
      usual: tr(
        '12 bis 20 Atemzüge sind üblich. Von Nacht zu Nacht ändert sich der '
            'Wert kaum.',
        '12 to 20 breaths are usual. The value hardly changes from '
            'night to night.',
      ),
      influences: tr(
        'Höhe, Alkohol, Medikamente und manche Krankheiten.',
        'Altitude, alcohol, medication and some illnesses.',
      ),
      source: 'Google Health',
    ),
    HealthKind.skinTemperature => HealthInfo(
      meaning: tr(
        'Wie weit deine Hauttemperatur im Schlaf von deinem eigenen Mittel '
            'abweicht. Es ist keine Körpertemperatur.',
        'How far your skin temperature during sleep is from your own '
            'average. It is not your body temperature.',
      ),
      usual: tr(
        'Nahe 0 ist üblich, kleine Schwankungen sind normal. Der Tracker '
            'braucht erst einige Nächte, bis er dein Mittel kennt.',
        'Close to 0 is usual, and small changes are normal. The tracker '
            'needs a few nights before it knows your average.',
      ),
      influences: tr(
        'Raumtemperatur, Bettdecke, Zyklus und beginnendes Fieber.',
        'Room temperature, blanket, menstrual cycle and the beginning '
            'of a fever.',
      ),
      source: 'Google Health',
    ),
    HealthKind.bodyTemperature => HealthInfo(
      meaning: tr(
        'Die Temperatur im Körper, gemessen mit einem Thermometer.',
        'The temperature inside your body, measured with a thermometer.',
      ),
      usual: tr(
        '36,5 bis 37,3 °C sind bei Erwachsenen in Ruhe üblich.',
        '36.5 to 37.3 °C is usual for adults at rest.',
      ),
      influences: tr(
        'Tageszeit, Bewegung, Zyklus und Infekte.',
        'Time of day, movement, menstrual cycle and infections.',
      ),
      source: 'MedlinePlus',
    ),
    HealthKind.steps => HealthInfo(
      meaning: tr(
        'Wie viel du dich im Alltag zu Fuß bewegst.',
        'How much you move on foot in everyday life.',
      ),
      usual: tr(
        'Ein festes Soll gibt es nicht. In einer großen Auswertung von 2025 '
            'hatten Menschen mit 7.000 Schritten am Tag ein etwa halb so hohes '
            'Sterberisiko wie Menschen mit 2.000. Jeder Schritt mehr zählt.',
        'There is no fixed target. In a large review from 2025, people '
            'with 7,000 steps a day had about half the risk of dying of '
            'those with 2,000. Every extra step counts.',
      ),
      influences: tr(
        'Radfahren zählt hier kaum mit.',
        'Cycling hardly counts here.',
      ),
      source: 'Lancet Public Health 2025',
    ),
    HealthKind.activeEnergy => HealthInfo(
      meaning: tr(
        'Kalorien, die du durch Bewegung zusätzlich verbrauchst.',
        'Calories you burn on top through movement.',
      ),
      usual: tr(
        'Einen Richtwert gibt es nicht. Tracker schätzen den Verbrauch nur '
            'grob, gut ist der Vergleich mit deinen anderen Tagen.',
        'There is no reference value. Trackers only estimate roughly '
            'what you burn, so compare it with your other days.',
      ),
      source: tr('Eigene Einschätzung', 'Our own assessment'),
    ),
    HealthKind.totalEnergy => HealthInfo(
      meaning: tr(
        'Alle Kalorien des Tages: was dein Körper in Ruhe braucht, und die '
            'Bewegung dazu.',
        'All calories of the day: what your body needs at rest, plus movement.',
      ),
      usual: tr(
        'Einen Richtwert gibt es nicht. Der Verbrauch hängt von Größe, '
            'Gewicht, Alter und Bewegung ab, und Tracker schätzen ihn nur grob.',
        'There is no reference value. What you burn depends on height, '
            'weight, age and movement, and trackers only estimate it '
            'roughly.',
      ),
      source: tr('Eigene Einschätzung', 'Our own assessment'),
    ),
    HealthKind.vo2Max => HealthInfo(
      meaning: tr(
        'Wie viel Sauerstoff dein Körper bei voller Anstrengung aufnimmt, in '
            'Millilitern pro Minute und Kilogramm. Es ist das übliche Maß für '
            'Ausdauer. Tracker schätzen es nur.',
        'How much oxygen your body takes up at full effort, in '
            'millilitres per minute and kilogram. It is the usual measure '
            'of endurance. Trackers only estimate it.',
      ),
      usual: tr(
        'Höher ist besser, und mit dem Alter sinkt der Wert. Auf dem Fahrrad '
            'gemessen liegt die Mitte bei Männern bei 42 (20 bis 29 Jahre) und '
            '20 (70 bis 79 Jahre), bei Frauen bei 31 und 15.',
        'Higher is better, and the value falls with age. Measured on a '
            'bike, the middle is 42 (20 to 29 years) and 20 (70 to 79 '
            'years) for men, and 31 and 15 for women.',
      ),
      influences: tr(
        'Ausdauertraining, Alter und Gewicht.',
        'Endurance training, age and weight.',
      ),
      source: tr('FRIEND-Register', 'FRIEND registry'),
    ),
    HealthKind.systolic || HealthKind.diastolic => HealthInfo(
      meaning: tr(
        'Der Druck in den Arterien, wenn das Herz pumpt (oberer Wert) und '
            'wenn es sich füllt (unterer Wert).',
        'The pressure in the arteries when the heart pumps (upper '
            'value) and when it fills (lower value).',
      ),
      usual: tr(
        'Unter 120/70 gilt als nicht erhöht, bis 139/89 als erhöht und ab '
            '140/90 als Bluthochdruck. Eine einzelne Messung sagt wenig, '
            'entscheidend sind mehrere an verschiedenen Tagen.',
        'Below 120/70 counts as not elevated, up to 139/89 as elevated, '
            'and from 140/90 on as high blood pressure. A single '
            'measurement says little, what matters is several on different '
            'days.',
      ),
      influences: tr(
        'Stress, Salz, Alkohol, Gewicht und Bewegung.',
        'Stress, salt, alcohol, weight and movement.',
      ),
      source: tr(
        'Europäische Leitlinie (ESC) 2024',
        'European guideline (ESC) 2024',
      ),
    ),
    _ => HealthInfo(
      meaning: tr('So lange hast du geschlafen.', 'How long you slept.'),
      usual: tr(
        '7 bis 9 Stunden werden Erwachsenen empfohlen, ab 65 Jahren 7 bis 8. '
            'Eine Stunde mehr oder weniger kann für dich richtig sein.',
        '7 to 9 hours are recommended for adults, 7 to 8 from the age '
            'of 65. An hour more or less can be right for you.',
      ),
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
          ? Assessment(
              Standing.usual,
              tr('Im üblichen Bereich', 'In the usual range'),
            )
          : value >= 90
          ? Assessment(
              Standing.usual,
              tr('Üblich für die Nacht', 'Usual for the night'),
            )
          : Assessment(
              Standing.below,
              tr('Unter dem üblichen Bereich', 'Below the usual range'),
            );
    case HealthKind.bodyTemperature:
      final standing = value > 37.3
          ? Standing.above
          : value < 36.5
          ? Standing.below
          : Standing.usual;
      return Assessment(
        standing,
        switch (standing) {
          Standing.usual => tr('Im üblichen Bereich', 'In the usual range'),
          Standing.above => tr(
            'Über dem üblichen Bereich',
            'Above the usual range',
          ),
          Standing.below => tr(
            'Unter dem üblichen Bereich',
            'Below the usual range',
          ),
        },
        low: 36.5,
        high: 37.3,
      );
    case HealthKind.systolic:
      final low = second ?? 0;
      if (value >= 140 || low >= 90) {
        return Assessment(
          Standing.above,
          tr(
            'Im Bereich von Bluthochdruck. Miss an anderen Tagen nach.',
            'In the range of high blood pressure. Measure again on other days.',
          ),
        );
      }
      return value >= 120 || low >= 70
          ? Assessment(Standing.above, tr('Erhöht', 'Elevated'))
          : Assessment(Standing.usual, tr('Nicht erhöht', 'Not elevated'));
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
      ? (
          Standing.above,
          tr('Höher als bei dir üblich', 'Higher than usual for you'),
        )
      : value < low
      ? (
          Standing.below,
          tr('Niedriger als bei dir üblich', 'Lower than usual for you'),
        )
      : (
          Standing.usual,
          tr('In deinem üblichen Bereich', 'In your usual range'),
        );
  return Assessment(standing, text, low: low, high: high);
}
