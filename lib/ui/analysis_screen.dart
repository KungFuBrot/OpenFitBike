import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../logic/analysis.dart';
import '../models.dart';
import '../services.dart';
import 'bar_chart.dart';
import 'chart.dart';
import 'format.dart';
import 'motion.dart';
import 'section_card.dart';
import 'settings_screen.dart';
import 'sport_picker.dart';
import 'stat_grid.dart';
import 'visible_builder.dart';
import 'zone_bars.dart';

enum _Metric {
  distance('Strecke', 'Distance', Icons.bar_chart),
  time('Zeit in Bewegung', 'Time moving', Icons.timer_outlined),
  ascent('Anstieg', 'Ascent', Icons.landscape);

  const _Metric(this._german, this._english, this.icon);
  final String _german;
  final String _english;
  final IconData icon;
  String get label => tr(_german, _english);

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

/// Kilometres, and tours per week, month or year with heart rate zones. The
/// history of health values is on their own pages.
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
      title: Text(tr('Auswertung', 'Analysis')),
      actions: const [SettingsButton()],
    ),
    body: VisibleBuilder(
      listenable: Listenable.merge([_services.library, _services.settings]),
      builder: (context) => ListView(
        padding: const EdgeInsets.all(16),
        children: _tours(context),
      ),
    ),
  );

  static Stat _kilometres(String label, double metres, IconData icon) => Stat(
    label,
    formatKilometres(metres),
    amount: (metres, formatKilometres),
    icon: icon,
  );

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
      Wrap(
        spacing: 8,
        children: [
          for (final (sport, label) in [
            (null, tr('Alle', 'All')),
            for (final s in Sport.values) (s, s.label),
          ])
            ChoiceChip(
              showCheckmark: false,
              avatar: sport == null ? null : Icon(sportIcon(sport), size: 18),
              label: Text(label),
              selected: _sport == sport,
              onSelected: (_) => setState(() => _sport = sport),
            ),
        ],
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: tr('Kilometer', 'Kilometres'),
        icon: Icons.route,
        children: [
          StatGrid([
            _kilometres(tr('Heute', 'Today'), sums.today, Icons.today),
            _kilometres(
              tr('Diese Woche', 'This week'),
              sums.week,
              Icons.calendar_view_week,
            ),
            _kilometres(
              tr('Dieser Monat', 'This month'),
              sums.month,
              Icons.calendar_month,
            ),
            _kilometres(
              tr('Dieses Jahr', 'This year'),
              sums.year,
              Icons.event_repeat,
            ),
            _kilometres(
              tr('Insgesamt', 'Altogether'),
              sums.all,
              Icons.all_inclusive,
            ),
          ]),
        ],
      ),
      SectionCard(
        title: _metric.label,
        icon: _metric.icon,
        action: MenuAnchor(
          menuChildren: [
            for (final m in _Metric.values)
              MenuItemButton(
                onPressed: () => setState(() => _metric = m),
                child: Text(m.label),
              ),
          ],
          builder: (context, menu, _) => IconButton(
            tooltip: tr(
              'Strecke, Zeit oder Anstieg zeigen',
              'Show distance, time or ascent',
            ),
            visualDensity: VisualDensity.compact,
            onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            icon: const Icon(Icons.arrow_drop_down),
          ),
        ),
        children: [
          SegmentedButton<PeriodKind>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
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
          const SizedBox(height: 12),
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
                Text(
                  periods[selected].label,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                if (now.tours.isEmpty)
                  Text(
                    tr(
                      'Keine Touren in dieser Zeit.',
                      'No tours in this period.',
                    ),
                  )
                else ...[
                  StatGrid([
                    Stat(
                      tr('Touren', 'Tours'),
                      '${now.tours.length}',
                      icon: Icons.flag,
                    ),
                    Stat(
                      tr('Strecke', 'Distance'),
                      formatDistance(now.distance),
                      icon: Icons.route,
                    ),
                    Stat(
                      tr('In Bewegung', 'Moving'),
                      formatRoughDuration(now.moving),
                      icon: Icons.timer_outlined,
                    ),
                    Stat(
                      tr('Anstieg', 'Ascent'),
                      '${formatNumber(now.ascent.roundToDouble())} m',
                      icon: Icons.landscape,
                      color: ChartColors.elevation(context),
                    ),
                    if (energy != null)
                      Stat(
                        tr('Energie', 'Energy'),
                        formatEnergy(energy),
                        icon: Icons.local_fire_department,
                        color: ChartColors.power(context),
                      ),
                    if (heart != null)
                      Stat(
                        tr('Ø Puls', 'Avg. heart rate'),
                        '${heart.round()} bpm',
                        icon: Icons.favorite,
                        color: ChartColors.heartRate(context),
                      ),
                  ]),
                  const SizedBox(height: 16),
                  ZoneBars(now.heartSeconds),
                ],
              ],
            ),
          ),
        ],
      ),
      // Good to know for chain and tyres, but only with more than one bike.
      if (bikes.length > 1)
        SectionCard(
          title: tr('Kilometer pro Fahrrad', 'Kilometres per bike'),
          icon: Icons.pedal_bike,
          children: [
            StatGrid([
              for (final (bike, metres) in bikes)
                _kilometres(bike.label, metres, Icons.pedal_bike),
            ]),
          ],
        ),
    ];
  }
}
