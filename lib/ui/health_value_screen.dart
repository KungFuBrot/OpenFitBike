import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../logic/analysis.dart';
import '../logic/health_info.dart';
import '../logic/stats.dart';
import '../models.dart';
import '../services.dart';
import 'bar_chart.dart';
import 'chart.dart';
import 'format.dart';
import 'health_values.dart';
import 'heart_colors.dart';
import 'section_card.dart';
import 'stat_grid.dart';
import 'zone_bars.dart';

Future<void> openHealthValue(BuildContext context, HealthKind kind) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => kind == HealthKind.heartRate
            ? const HeartRateScreen()
            : HealthValueScreen(kind),
      ),
    );

/// The history of one health value, what it says and what is usual.
class HealthValueScreen extends StatefulWidget {
  const HealthValueScreen(this.kind, {super.key});
  final HealthKind kind;

  @override
  State<HealthValueScreen> createState() => _HealthValueScreenState();
}

class _HealthValueScreenState extends State<HealthValueScreen> {
  late final _history = Services.of(context).history;
  int _days = 30;
  List<DailyValue>? _values;

  /// The lower blood pressure.
  List<DailyValue> _second = const [];
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final days = _days;
    // The usual range needs the 30 days before, even for a short chart.
    final wanted = max(days, 31);
    try {
      final values = await _history.daily(widget.kind, wanted);
      final second = widget.kind == HealthKind.systolic
          ? await _history.daily(HealthKind.diastolic, wanted)
          : const <DailyValue>[];
      if (!mounted || days != _days) return;
      setState(() {
        _values = values;
        _second = second;
        _failed = false;
      });
    } catch (_) {
      if (mounted && days == _days) setState(() => _failed = true);
    }
  }

  void _show(int days) {
    setState(() => _days = days);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final values = _values;
    return Scaffold(
      appBar: AppBar(title: Text(healthLabel(kind))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_failed)
            Text(
              tr(
                'Health Connect ließ sich gerade nicht lesen.',
                'Health Connect could not be read right now.',
              ),
            )
          else if (values == null)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (values.isEmpty)
            Text(
              tr(
                'In dieser Zeit gibt es keine Werte.',
                'There are no values in this period.',
              ),
            )
          else
            ..._content(context, values),
          const SizedBox(height: 16),
          InfoCard(HealthInfo.of(kind)),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, List<DailyValue> all) {
    final kind = widget.kind;
    final theme = Theme.of(context);
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day - _days + 1);
    final shown = [
      for (final v in all)
        if (!v.day.isBefore(from)) v,
    ];
    final last = all.last;
    final isToday = last.day == DateTime(now.year, now.month, now.day);
    final assessment = assess(kind, all, second: _second.lastOrNull?.value);
    // Today is not over yet and would pull the mean of an amount down.
    final whole = kind.isAmount && isToday && shown.length > 1
        ? shown.sublist(0, shown.length - 1)
        : shown;
    final numbers = whole.map((v) => v.value);
    String text(double value) => formatHealth(kind, value);
    final weeks = compareWeeks(all, now);
    return [
      _Newest(
        kind,
        formatHealth(kind, last.value, diastolic: _second.lastOrNull?.value),
        isToday
            ? (kind.isAmount
                  ? tr('Heute bisher', 'Today so far')
                  : tr('Heute', 'Today'))
            : formatDate(last.day),
      ),
      if (assessment != null) ...[
        const SizedBox(height: 12),
        _Verdict(kind, assessment),
      ],
      const SizedBox(height: 16),
      SegmentedButton<int>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(value: 7, label: Text(tr('7 Tage', '7 days'))),
          ButtonSegment(value: 30, label: Text(tr('30 Tage', '30 days'))),
          ButtonSegment(value: 90, label: Text(tr('90 Tage', '90 days'))),
        ],
        selected: {_days},
        onSelectionChanged: (d) => _show(d.single),
      ),
      const SizedBox(height: 16),
      if (shown.isEmpty)
        Text(
          tr(
            'In dieser Zeit gibt es keine Werte.',
            'There are no values in this period.',
          ),
        )
      else ...[
        if (kind.isAmount && _days == 7)
          _WeekBars(kind, shown)
        else if (shown.length > 1)
          LineChart(
            label: healthLabel(kind),
            color: healthColor(context, kind),
            isLive: true,
            height: 200,
            maxGap: 4 * 86400,
            minSpanY: _leastSpan(kind),
            band: switch (assessment) {
              Assessment(:final low?, :final high?) => (low, high),
              _ => null,
            },
            points: [
              for (final v in shown)
                ChartPoint(v.day.millisecondsSinceEpoch / 1000, v.value),
            ],
            formatX: (x) => formatDay(
              DateTime.fromMillisecondsSinceEpoch((x * 1000).round()),
            ),
            formatY: text,
          ),
        if (assessment?.low != null && _days != 7) ...[
          const SizedBox(height: 4),
          Text(
            tr(
              'Der farbige Streifen ist der übliche Bereich.',
              'The coloured band is the usual range.',
            ),
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
        StatGrid([
          Stat(
            kind.isAmount
                ? tr('Ø am Tag', 'Daily average')
                : tr('Durchschnitt', 'Average'),
            text(numbers.reduce((a, b) => a + b) / whole.length),
            icon: Icons.drag_handle,
            color: healthColor(context, kind),
          ),
          Stat(
            tr('Niedrigster', 'Lowest'),
            text(numbers.reduce(min)),
            icon: Icons.south,
            color: healthColor(context, kind),
          ),
          Stat(
            tr('Höchster', 'Highest'),
            text(numbers.reduce(max)),
            icon: Icons.north,
            color: healthColor(context, kind),
          ),
        ]),
        if (weeks != null && !kind.isAmount) ...[
          const SizedBox(height: 4),
          Text(
            tr(
              'Letzte 7 Tage im Schnitt ${text(weeks.recent)}, '
                  'in den 4 Wochen davor ${text(weeks.before)}',
              'Average of the last 7 days ${text(weeks.recent)}, of the 4 '
                  'weeks before ${text(weeks.before)}',
            ),
          ),
        ],
      ],
    ];
  }

  static double _leastSpan(HealthKind kind) => switch (kind) {
    HealthKind.restingHeartRate || HealthKind.hrv => 10,
    HealthKind.respiratoryRate || HealthKind.oxygen => 4,
    HealthKind.skinTemperature || HealthKind.bodyTemperature => 2,
    _ => 1,
  };
}

/// Steps or calories of the last seven days.
class _WeekBars extends StatefulWidget {
  const _WeekBars(this.kind, this.values);
  final HealthKind kind;
  final List<DailyValue> values;

  @override
  State<_WeekBars> createState() => _WeekBarsState();
}

class _WeekBarsState extends State<_WeekBars> {
  int? _selected;

  @override
  Widget build(BuildContext context) => BarChart(
    height: 200,
    color: healthColor(context, widget.kind),
    selected: min(
      _selected ?? widget.values.length - 1,
      widget.values.length - 1,
    ),
    onSelected: (i) => setState(() => _selected = i),
    bars: [
      for (final v in widget.values)
        Bar(
          formatDate(v.day).substring(0, 2),
          v.value,
          formatHealthNumber(widget.kind, v.value),
        ),
    ],
  );
}

/// The newest value, large and in its colour.
class _Newest extends StatelessWidget {
  const _Newest(this.kind, this.value, this.day);
  final HealthKind kind;
  final String value;
  final String day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = healthColor(context, kind);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              color.withValues(alpha: 0.24),
              theme.colorScheme.surfaceContainerLow,
            ),
            theme.colorScheme.surfaceContainerLow,
          ],
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        spacing: 16,
        children: [
          IconBadge(healthIcon(kind), color: color, size: 52),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(day),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the newest value lies.
class _Verdict extends StatelessWidget {
  const _Verdict(this.kind, this.assessment);
  final HealthKind kind;
  final Assessment assessment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final range = switch (assessment) {
      Assessment(:final low?, :final high?) => tr(
        ' (${formatHealthNumber(kind, low)} bis '
            '${formatHealth(kind, high)})',
        ' (${formatHealthNumber(kind, low)} to ${formatHealth(kind, high)})',
      ),
      _ => '',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(switch (assessment.standing) {
            Standing.usual => Icons.check_circle_outline,
            Standing.above => Icons.arrow_upward,
            Standing.below => Icons.arrow_downward,
          }, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(child: Text('${assessment.text}$range')),
        ],
      ),
    );
  }
}

/// What a value says and which one is fine.
class InfoCard extends StatelessWidget {
  const InfoCard(this.info, {super.key});
  final HealthInfo info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (title, text) in [
              (
                tr('Was sagt der Wert?', 'What does it tell you?'),
                info.meaning,
              ),
              (tr('Was ist üblich?', 'What is usual?'), info.usual),
              if (info.influences case final influences?)
                (tr('Was beeinflusst ihn?', 'What influences it?'), influences),
            ]) ...[
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(text),
              const SizedBox(height: 12),
            ],
            Text(
              tr(
                'Quelle: ${info.source}. Die Werte vom Tracker sind Schätzungen '
                    'und keine Diagnose. Frag bei Beschwerden eine Ärztin oder einen '
                    'Arzt.',
                'Source: ${info.source}. The values of the tracker are '
                    'estimates and not a diagnosis. If you feel unwell, ask a doctor.',
              ),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// The heart rate of the last hours, coloured by its height.
class HeartRateScreen extends StatefulWidget {
  const HeartRateScreen({super.key});

  @override
  State<HeartRateScreen> createState() => _HeartRateScreenState();
}

class _HeartRateScreenState extends State<HeartRateScreen> {
  late final _live = Services.of(context).live;
  int _hours = 6;
  List<HealthSample>? _samples;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final hours = _hours;
    final samples = await _live.heartRates(Duration(hours: hours));
    if (mounted && hours == _hours) setState(() => _samples = samples);
  }

  @override
  Widget build(BuildContext context) {
    final maximum = Services.of(context).settings.maxHeartRate;
    final samples = _samples;
    final values = samples?.map((s) => s.value) ?? const <double>[];
    String bpm(double v) => '${v.round()} bpm';
    return Scaffold(
      appBar: AppBar(title: Text(tr('Puls', 'Heart rate'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 1, label: Text('1 h')),
                ButtonSegment(value: 6, label: Text('6 h')),
                ButtonSegment(value: 24, label: Text('24 h')),
              ],
              selected: {_hours},
              onSelectionChanged: (h) {
                setState(() => _hours = h.single);
                _load();
              },
            ),
            const SizedBox(height: 16),
            if (samples == null)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (samples.length < 2)
              Text(
                tr(
                  'In dieser Zeit gibt es keine Werte.',
                  'There are no values in this period.',
                ),
              )
            else ...[
              LineChart(
                label: tr('Puls', 'Heart rate'),
                color: ChartColors.heartRate(context),
                colorAt: (y) => heartColor(y, maximum),
                height: 210,
                isLive: true,
                maxGap: 900,
                minSpanX: 300,
                minSpanY: 20,
                points: thinOut([
                  for (final s in samples)
                    ChartPoint(s.time.millisecondsSinceEpoch / 1000, s.value),
                ]),
                formatX: (x) => formatTime(
                  DateTime.fromMillisecondsSinceEpoch((x * 1000).round()),
                ),
                formatY: bpm,
              ),
              const SizedBox(height: 8),
              StatGrid([
                Stat(
                  tr('Durchschnitt', 'Average'),
                  bpm(averageOverTime(samples) ?? values.first),
                  icon: Icons.drag_handle,
                  color: ChartColors.heartRate(context),
                ),
                Stat(
                  tr('Niedrigster', 'Lowest'),
                  bpm(values.reduce(min)),
                  icon: Icons.south,
                  color: ChartColors.heartRate(context),
                ),
                Stat(
                  tr('Höchster', 'Highest'),
                  bpm(values.reduce(max)),
                  icon: Icons.north,
                  color: ChartColors.heartRate(context),
                ),
              ]),
              const SizedBox(height: 16),
              ZoneBars(secondsPerHeartRate(samples)),
            ],
            const SizedBox(height: 16),
            InfoCard(HealthInfo.of(HealthKind.heartRate)),
          ],
        ),
      ),
    );
  }
}
