import 'package:material_ui/material_ui.dart';

import '../logic/analysis.dart';

/// Used while the maximum heart rate is unknown.
const _usualMaximum = 185;

/// From calm blue to red, over parts of the maximum heart rate. Number and zone
/// always stand next to it, so nobody has to tell the colours apart.
const _stops = [
  (0.40, Color(0xFF338CED)),
  (0.55, Color(0xFF00A888)),
  (0.72, Color(0xFFD9A514)),
  (0.84, Color(0xFFE8622A)),
  (0.95, Color(0xFFC4124F)),
];

Color heartColor(double bpm, int? maximum) {
  final part = bpm / (maximum ?? _usualMaximum);
  if (part <= _stops.first.$1) return _stops.first.$2;
  for (var i = 1; i < _stops.length; i++) {
    final (end, color) = _stops[i];
    if (part > end) continue;
    final (start, before) = _stops[i - 1];
    return Color.lerp(before, color, (part - start) / (end - start))!;
  }
  return _stops.last.$2;
}

/// The colour in the middle of a zone.
Color zoneColor(HeartZone zone) => heartColor(45.0 + 10 * zone.index, 100);
