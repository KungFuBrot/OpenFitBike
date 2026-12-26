import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../models.dart';
import '../services.dart';
import 'chart.dart';
import 'format.dart';
import 'health_value_screen.dart';
import 'section_card.dart';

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
    final color = healthColor(context, kind);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openHealthValue(context, kind),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 12,
                children: [
                  IconBadge(healthIcon(kind), color: color),
                  Expanded(
                    child: SizedBox(
                      height: 32,
                      // Calories come in by the minute, which is too much to
                      // read for a small picture.
                      child: kind.isAmount && kind != HealthKind.steps
                          ? null
                          : _Trend(kind, text, color),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                healthLabel(kind),
                style: faint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  text,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (note case final note?) Text(note, style: faint),
            ],
          ),
        ),
      ),
    );
  }
}

/// How a value went over the last days. Stays empty until that is known.
class _Trend extends StatefulWidget {
  const _Trend(this.kind, this.newest, this.color);
  final HealthKind kind;

  /// Another newest value asks for a new picture.
  final String newest;
  final Color color;

  @override
  State<_Trend> createState() => _TrendState();
}

class _TrendState extends State<_Trend> {
  List<ChartPoint> _points = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(_Trend old) {
    super.didUpdateWidget(old);
    if (old.newest != widget.newest || old.kind != widget.kind) _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    try {
      final values = await Services.of(context).history.trend(widget.kind);
      if (!mounted) return;
      setState(
        () => _points = [
          for (final v in values)
            ChartPoint(v.day.millisecondsSinceEpoch / 1000, v.value),
        ],
      );
    } catch (_) {
      // The value itself is there, and its page says what is wrong.
    }
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Sparkline(
      // A new line draws itself again.
      key: ValueKey(_points.length),
      _points,
      color: widget.color,
      isAmount: widget.kind.isAmount,
    ),
  );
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
