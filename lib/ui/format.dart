/// Number and date formats for the screens, in the language of the app.
library;

import '../language.dart';

/// 12.5 as "12,5" or "12.5".
String formatDecimal(double value, int digits) {
  final text = value.toStringAsFixed(digits);
  return tr(text.replaceAll('.', ','), text);
}

String formatDistance(double metres) {
  if (metres.round() < 1000) return '${metres.round()} m';
  return '${formatDecimal(metres / 1000, metres < 100000 ? 1 : 0)} km';
}

/// Always in kilometres, for totals next to each other.
String formatKilometres(double metres) {
  if (metres == 0) return '0 km';
  final km = metres / 1000;
  return km < 100
      ? '${formatDecimal(km, 1)} km'
      : '${formatNumber(km.roundToDouble())} km';
}

/// Rounded, because an exact number that changes every second is hard to read
/// while riding.
String formatTurnDistance(double metres) {
  if (metres < 15) return tr('Jetzt', 'Now');
  if (metres < 100) return '${(metres / 10).round() * 10} m';
  if (metres < 1000) return '${(metres / 50).round() * 50} m';
  return formatDistance(metres);
}

String formatDuration(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final minutes = two(d.inMinutes % 60);
  final seconds = two(d.inSeconds % 60);
  return d.inHours > 0
      ? '${d.inHours}:$minutes:$seconds'
      : '${d.inMinutes % 60}:$seconds';
}

/// Without seconds, for plans and arrival times.
String formatRoughDuration(Duration d) {
  final minutes = (d.inSeconds / 60).round();
  return minutes < 60
      ? '$minutes min'
      : '${minutes ~/ 60} h ${minutes % 60} min';
}

String formatSpeed(double metresPerSecond) =>
    '${formatDecimal(metresPerSecond * 3.6, 1)} km/h';

String formatNumber(double value) {
  if (value < 100 && value != value.roundToDouble()) {
    return formatDecimal(value, 1);
  }
  final digits = value.round().toString();
  // 12345 -> 12.345 or 12,345
  final mark = tr('.', ',');
  return digits.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]}$mark',
  );
}

String formatPercent(String number) => tr('$number %', '$number%');

String formatTime(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String formatDate(DateTime t) {
  final day = switch (language) {
    Language.german => const ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'],
    Language.english => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  }[t.weekday - 1];
  final date = formatDay(t);
  return tr('$day, $date${t.year}', '$day, $date ${t.year}');
}

/// Rounded to five watts, because the estimate is not more exact.
String formatPower(double watts) => '≈ ${(watts / 5).round() * 5} W';

/// Calories, marked when they are only an estimate.
String formatEnergy(({double kilocalories, bool estimated}) e) => e.estimated
    ? '≈ ${formatNumber((e.kilocalories / 10).roundToDouble() * 10)} kcal'
    : '${formatNumber(e.kilocalories.roundToDouble())} kcal';

String formatAge(Duration age) {
  String ago(String time) => tr('vor $time', '$time ago');
  if (age.inSeconds < 60) return ago('${age.inSeconds.clamp(0, 59)} s');
  if (age.inMinutes < 60) return ago('${age.inMinutes} min');
  if (age.inHours < 24) return ago('${age.inHours} h');
  final days = age.inDays;
  return days == 1
      ? tr('vor 1 Tag', '1 day ago')
      : tr('vor $days Tagen', '$days days ago');
}
