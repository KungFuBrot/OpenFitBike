import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../models.dart';
import 'chart.dart';
import 'format.dart';
import 'health_value_screen.dart';

/// The name of a value for the user. Upper and lower blood pressure are one.
String healthLabel(HealthKind kind) => kind == HealthKind.systolic
    ? tr('Blutdruck', 'Blood pressure')
    : kind.label;

IconData healthIcon(HealthKind kind) => switch (kind) {
  HealthKind.heartRate => Icons.favorite,
  HealthKind.restingHeartRate => Icons.bedtime,
  HealthKind.hrv => Icons.show_chart,
  HealthKind.oxygen => Icons.water_drop,
  HealthKind.respiratoryRate => Icons.air,
  HealthKind.steps => Icons.directions_walk,
  HealthKind.activeEnergy ||
  HealthKind.totalEnergy => Icons.local_fire_department,
  HealthKind.skinTemperature || HealthKind.bodyTemperature => Icons.thermostat,
  HealthKind.vo2Max => Icons.speed,
  HealthKind.systolic || HealthKind.diastolic => Icons.compress,
  _ => Icons.hotel,
};

Color healthColor(BuildContext context, HealthKind kind) => switch (kind) {
  HealthKind.heartRate ||
  HealthKind.restingHeartRate ||
  HealthKind.systolic => ChartColors.heartRate(context),
  HealthKind.hrv => ChartColors.variability(context),
  HealthKind.activeEnergy ||
  HealthKind.totalEnergy ||
  HealthKind.skinTemperature ||
  HealthKind.bodyTemperature => ChartColors.power(context),
  HealthKind.steps || HealthKind.vo2Max => ChartColors.elevation(context),
  _ => ChartColors.speed(context),
};

/// The bare number of a value.
String formatHealthNumber(HealthKind kind, double value) {
  final whole =
      kind.isAmount ||
      kind == HealthKind.restingHeartRate ||
      kind == HealthKind.heartRate ||
      kind == HealthKind.hrv ||
      kind == HealthKind.systolic ||
      kind == HealthKind.diastolic;
  final text = formatNumber(
    whole ? value.roundToDouble() : (value * 10).round() / 10,
  );
  // The difference to the usual temperature.
  return kind == HealthKind.skinTemperature && value >= 0 ? '+$text' : text;
}

/// A value with its unit, for blood pressure with the lower value too.
String formatHealth(HealthKind kind, double value, {double? diastolic}) {
  final number = formatHealthNumber(kind, value);
  return switch (kind) {
    HealthKind.oxygen => formatPercent(number),
    HealthKind.systolic => '$number/${diastolic?.round() ?? '–'} ${kind.unit}',
    _ => '$number ${kind.unit}'.trim(),
  };
}

/// One value on the live page. A tap opens its history.
class HealthTile extends StatelessWidget {
  const HealthTile(this.kind, this.text, {super.key, this.note});
  final HealthKind kind;
  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openHealthValue(context, kind),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    healthIcon(kind),
                    size: 18,
                    color: healthColor(context, kind),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      healthLabel(kind),
                      style: faint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: theme.colorScheme.outline,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(text, style: theme.textTheme.titleLarge),
              ),
              if (note case final note?) Text(note, style: faint),
            ],
          ),
        ),
      ),
    );
  }
}

/// A titled group of tiles, two in a row.
class HealthTiles extends StatelessWidget {
  const HealthTiles(this.title, this.tiles, {super.key});
  final String title;
  final List<HealthTile> tiles;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(title, style: Theme.of(context).textTheme.titleSmall),
      ),
      for (var i = 0; i < tiles.length; i += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Expanded(child: tiles[i]),
                Expanded(
                  child: i + 1 < tiles.length
                      ? tiles[i + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
