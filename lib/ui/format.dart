/// German number and date formats for the screens.
library;

String _comma(double value, int digits) =>
    value.toStringAsFixed(digits).replaceAll('.', ',');

String formatDistance(double metres) {
  if (metres.round() < 1000) return '${metres.round()} m';
  return '${_comma(metres / 1000, metres < 100000 ? 1 : 0)} km';
}

/// Always in kilometres, for totals next to each other.
String formatKilometres(double metres) {
  if (metres == 0) return '0 km';
  final km = metres / 1000;
  return km < 100
      ? '${_comma(km, 1)} km'
      : '${formatNumber(km.roundToDouble())} km';
}

/// Rounded, because an exact number that changes every second is hard to read
/// while riding.
String formatTurnDistance(double metres) {
  if (metres < 15) return 'Jetzt';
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
    '${_comma(metresPerSecond * 3.6, 1)} km/h';

String formatNumber(double value) {
  if (value < 100 && value != value.roundToDouble()) return _comma(value, 1);
  final digits = value.round().toString();
  // 12345 -> 12.345
  return digits.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]}.',
  );
}

String formatTime(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String formatDate(DateTime t) {
  const days = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  return '${days[t.weekday - 1]}, ${t.day}.${t.month}.${t.year}';
}

/// Without the year, for the axis of a chart.
String formatDay(DateTime t) => '${t.day}.${t.month}.';

/// Rounded to five watts, because the estimate is not more exact.
String formatPower(double watts) => '≈ ${(watts / 5).round() * 5} W';

/// Calories, marked when they are only an estimate.
String formatEnergy(({double kilocalories, bool estimated}) e) => e.estimated
    ? '≈ ${formatNumber((e.kilocalories / 10).roundToDouble() * 10)} kcal'
    : '${formatNumber(e.kilocalories.roundToDouble())} kcal';

String formatAge(Duration age) {
  if (age.inSeconds < 60) {
    return 'vor ${age.inSeconds < 0 ? 0 : age.inSeconds} s';
  }
  if (age.inMinutes < 60) return 'vor ${age.inMinutes} min';
  if (age.inHours < 24) return 'vor ${age.inHours} h';
  return age.inDays == 1 ? 'vor 1 Tag' : 'vor ${age.inDays} Tagen';
}
