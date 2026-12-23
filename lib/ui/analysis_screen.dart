import 'package:material_ui/material_ui.dart';

import '../logic/analysis.dart';
import '../models.dart';
import '../services.dart';
import '../services/health_source.dart';
import 'bar_chart.dart';
import 'settings_screen.dart';
import 'chart.dart';
import 'format.dart';
import 'motion.dart';
import 'sport_picker.dart';
import 'stat_grid.dart';
import 'visible_builder.dart';
import 'zone_bars.dart';

enum _Metric {
  distance('Strecke'),
  time('Zeit'),
  ascent('Anstieg');

  const _Metric(this.label);
  final String label;

  double of(Totals t) => switch (this) {
    distance => t.distance,
    time => t.moving.inSeconds.toDouble(),
    ascent => t.ascent,
  };

  String format(double value) => switch (this) {
    distance => formatDistance(value),
    time => formatRoughDuration(Duration(seconds: value.round())),
    ascent => '${formatNumber(value.roundToDouble())} m',
  };
}

/// Tours per week or month, heart rate zones and trends of the health data.
class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  late final _services = Services.of(context);
  PeriodKind _kind = PeriodKind.week;
  _Metric _metric = _Metric.distance;

  /// Null stands for all sports.
  Sport? _sport;

  /// How many periods back from now.
  int _back = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Auswertung'),
      actions: const [SettingsButton()],
    ),
    body: VisibleBuilder(
      listenable: Listenable.merge([
        _services.library,
        _services.trends,
        _services.settings,
      ]),
      builder: (context) => RefreshIndicator(
        onRefresh: () => _services.trends.load(force: true),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [..._tours(context), ..._trends(context)],
        ),
      ),
    ),
  );

  static Stat _kilometres(String label, double metres) =>
      Stat(label, formatKilometres(metres), amount: (metres, formatKilometres));

  List<Widget> _tours(BuildContext context) {
    final theme = Theme.of(context);
    final all = _services.library.tours;
    final tours = all.where((t) => _sport == null || t.sport == _sport);
    final periods = Period.last(_kind, DateTime.now());
    final totals = [
      for (final p in periods) Totals(tours.where((t) => p.contains(t.start))),
    ];
    final selected = periods.length - 1 - _back;
    final now = totals[selected];
    final heart = now.averageHeartRate;
    final sums = distanceSums(tours, DateTime.now());
    final bikes = distancePerBike(tours);
    // Some calories can be measured and some estimated: then the sum is an
    // estimate too.
    final energies = now.tours.map(_services.settings.energyOf).nonNulls;
    final energy = energies.isEmpty
        ? null
        : (
            kilocalories: energies.fold(0.0, (sum, e) => sum + e.kilocalories),
            estimated: energies.any((e) => e.estimated),
          );
    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            SegmentedButton<PeriodKind>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              segments: [
                for (final k in PeriodKind.values)
                  ButtonSegment(value: k, label: Text(k.label)),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() {
                _kind = s.single;
                _back = 0;
              }),
            ),
            for (final sport in Sport.values) ...[
              const SizedBox(width: 8),
              FilterChip(
                showCheckmark: false,
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                tooltip: 'Nur ${sport.label}',
                label: Icon(
                  sportIcon(sport),
                  size: 20,
                  semanticLabel: sport.label,
                ),
                selected: _sport == sport,
                onSelected: (on) => setState(() => _sport = on ? sport : null),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text('Kilometer', style: theme.textTheme.titleSmall),
      StatGrid([
        _kilometres('Heute', sums.today),
        _kilometres('Diese Woche', sums.week),
        _kilometres('Dieser Monat', sums.month),
        _kilometres('Dieses Jahr', sums.year),
        _kilometres('Insgesamt', sums.all),
      ]),
      // Good to know for chain and tyres, but only with more than one bike.
      if (bikes.length > 1) ...[
        const SizedBox(height: 8),
        Text('Kilometer pro Fahrrad', style: theme.textTheme.titleSmall),
        StatGrid([
          for (final (bike, metres) in bikes) _kilometres(bike.label, metres),
        ]),
      ],
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: Text(
              '${_metric.label} pro ${switch (_kind) {
                PeriodKind.week => 'Woche',
                PeriodKind.month => 'Monat',
                PeriodKind.year => 'Jahr',
              }}',
              style: theme.textTheme.titleSmall,
            ),
          ),
          MenuAnchor(
            menuChildren: [
              for (final m in _Metric.values)
                MenuItemButton(
                  onPressed: () => setState(() => _metric = m),
                  child: Text(m.label),
                ),
            ],
            builder: (context, menu, _) => TextButton.icon(
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_drop_down),
              label: Text(_metric.label),
            ),
          ),
        ],
      ),
      BarChart(
        selected: selected,
        onSelected: (i) => setState(() => _back = periods.length - 1 - i),
        bars: [
          for (final (i, p) in periods.indexed)
            Bar(
              p.shortLabel,
              _metric.of(totals[i]),
              _metric.format(_metric.of(totals[i])),
            ),
        ],
      ),
      const SizedBox(height: 16),
      AnimatedSwitcher(
        duration: motion(context, 250),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topLeft,
          children: [...previous, ?current],
        ),
        child: Column(
          key: ValueKey((periods[selected].start, _kind, _sport)),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(periods[selected].label, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            if (now.tours.isEmpty)
              const Text('Keine Touren in dieser Zeit.')
            else ...[
              StatGrid([
                Stat('Touren', '${now.tours.length}'),
                Stat('Strecke', formatDistance(now.distance)),
                Stat('In Bewegung', formatRoughDuration(now.moving)),
                Stat(
                  'Anstieg',
                  '${formatNumber(now.ascent.roundToDouble())} m',
                ),
                if (energy != null) Stat('Energie', formatEnergy(energy)),
                if (heart != null) Stat('Ø Puls', '${heart.round()} bpm'),
              ]),
              const SizedBox(height: 16),
              ZoneBars(now.heartSeconds),
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _trends(BuildContext context) {
    final theme = Theme.of(context);
    final trends = _services.trends;
    final empty =
        trends.restingHeartRate.isEmpty &&
        trends.hrv.isEmpty &&
        trends.sleep.isEmpty;
    return [
      const SizedBox(height: 24),
      Text('Letzte 90 Tage', style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      if (trends.failed)
        const Text('Health Connect ließ sich gerade nicht lesen.')
      else if (trends.loading && empty)
        const Text('Wird gelesen …')
      else if (trends.access != HealthAccess.granted)
        const Text('Erlaube unter „Live“ den Zugriff auf Health Connect.')
      else if (empty)
        const Text('Health Connect hat noch keine Werte dafür.')
      else ...[
        if (trends.restingHeartRate.length > 1)
          _Trend(
            title: 'Ruhepuls',
            unit: 'bpm',
            values: trends.restingHeartRate,
            color: ChartColors.heartRate(context),
          ),
        if (trends.hrv.length > 1)
          _Trend(
            title: 'Herzfrequenzvariabilität (HRV)',
            unit: 'ms',
            values: trends.hrv,
            color: ChartColors.variability(context),
          ),
        if (trends.sleep.length > 1)
          _Trend(
            title: 'Schlafdauer',
            unit: 'h',
            values: trends.sleep,
            color: ChartColors.speed(context),
            decimals: true,
          ),
        const SizedBox(height: 12),
        Text(
          'Die Werte schwanken von Tag zu Tag. Aussagekräftig ist der '
          'Verlauf über Wochen. Die App stellt keine Diagnosen.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    ];
  }
}

class _Trend extends StatelessWidget {
  const _Trend({
    required this.title,
    required this.unit,
    required this.values,
    required this.color,
    this.decimals = false,
  });
  final String title;
  final String unit;
  final bool decimals;
  final List<DailyValue> values;
  final Color color;

  static const _day = 86400.0;

  String _number(double value) => formatNumber(
    decimals ? (value * 10).round() / 10 : value.roundToDouble(),
  );

  @override
  Widget build(BuildContext context) {
    final weeks = compareWeeks(values, DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          Text(
            weeks == null
                ? 'Zuletzt ${_number(values.last.value)} $unit'
                : 'Letzte 7 Tage im Schnitt ${_number(weeks.recent)} $unit, '
                      'in den 4 Wochen davor ${_number(weeks.before)} $unit',
          ),
          const SizedBox(height: 8),
          LineChart(
            label: title,
            color: color,
            maxGap: 3.5 * _day,
            points: [
              for (final v in values)
                ChartPoint(v.day.millisecondsSinceEpoch / 1000, v.value),
            ],
            formatX: (x) {
              final day = DateTime.fromMillisecondsSinceEpoch(
                (x * 1000).round(),
              );
              return '${day.day}.${day.month}.';
            },
            formatY: (y) => '${_number(y)} $unit',
          ),
        ],
      ),
    );
  }
}
