import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../logic/body_signals.dart';
import '../logic/health_info.dart';
import '../models.dart';
import '../services.dart';
import 'bar_chart.dart';
import 'chart.dart';
import 'format.dart';
import 'health_value_screen.dart';
import 'motion.dart';
import 'section_card.dart';

Color stageColor(BuildContext context, SleepStage stage) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (stage) {
    SleepStage.awake =>
      dark ? const Color(0xFFE76624) : const Color(0xFFF47230),
    SleepStage.rem => dark ? const Color(0xFF00A888) : const Color(0xFF00B894),
    SleepStage.light =>
      dark ? const Color(0xFF338CED) : const Color(0xFF257DE0),
    SleepStage.deep => dark ? const Color(0xFF9887EF) : const Color(0xFF6A4CE2),
  };
}

String formatSleep(Duration d) =>
    '${d.inHours} h ${(d.inMinutes % 60).toString().padLeft(2, '0')} min';

/// The sleep index as a ring that fills up.
class ScoreRing extends StatelessWidget {
  const ScoreRing(this.score, {super.key, this.size = 72});
  final SleepScore score;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: tr(
        'Schlafindex ${score.total} von 100',
        'Sleep index ${score.total} of 100',
      ),
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: score.total / 100),
        duration: motion(context, 900),
        curve: Curves.easeOutCubic,
        builder: (context, part, _) => SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _RingPainter(
              part,
              stageColor(context, SleepStage.deep),
              scheme.surfaceContainerHighest,
              size / 9,
            ),
            child: Center(
              child: Text(
                '${(part * 100).round()}',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontSize: size / 3.2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.part, this.color, this.ground, this.width);
  final double part;
  final Color color;
  final Color ground;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(width / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawArc(box, 0, 2 * pi, false, paint..color = ground)
      ..save()
      // The ring begins at the top, and so does its shade.
      ..translate(size.width / 2, size.height / 2)
      ..rotate(-pi / 2)
      ..translate(-size.width / 2, -size.height / 2)
      ..drawArc(
        box,
        0,
        2 * pi * part,
        false,
        paint
          ..shader = SweepGradient(
            colors: [color.withValues(alpha: 0.5), color],
            stops: [0, max(0.01, part)],
          ).createShader(box),
      )
      // The round beginning would show the end of the shade.
      ..drawArc(
        Rect.fromCircle(
          center: Offset(box.right, size.height / 2),
          radius: width / 2,
        ),
        pi,
        pi,
        true,
        Paint()
          ..color = part > 0.02
              ? Color.alphaBlend(color.withValues(alpha: 0.5), ground)
              : ground.withValues(alpha: 0),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.part != part || old.color != color || old.ground != ground;
}

/// The nights of the last two weeks: index, sleep stages over the night and
/// heart rate.
class SleepScreen extends StatefulWidget {
  const SleepScreen({super.key});

  @override
  State<SleepScreen> createState() => _SleepScreenState();
}

class _SleepScreenState extends State<SleepScreen> {
  late final _sleep = Services.of(context).sleep;

  /// How many nights back from the last one.
  int _back = 0;
  static const _shown = 14;

  static Duration _mean(List<Night> nights) =>
      nights.fold(Duration.zero, (sum, n) => sum + n.asleep) ~/ nights.length;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Schlaf', 'Sleep'))),
    body: ListenableBuilder(
      listenable: _sleep,
      builder: (context, _) {
        final all = _sleep.nights;
        if (all.isEmpty) {
          return Center(
            child: Text(tr('Noch keine Schlafdaten.', 'No sleep data yet.')),
          );
        }
        final nights = all.sublist(max(0, all.length - _shown));
        final selected = max(0, nights.length - 1 - _back);
        final night = nights[selected];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              tr(
                'Schlafindex der letzten Nächte',
                'Sleep index of the last nights',
              ),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            BarChart(
              height: 150,
              color: stageColor(context, SleepStage.deep),
              selected: selected,
              onSelected: (i) => setState(() => _back = nights.length - 1 - i),
              bars: [
                for (final n in nights)
                  Bar(
                    '${n.day.day}.',
                    n.score.total.toDouble(),
                    '${n.score.total}',
                  ),
              ],
            ),
            const SizedBox(height: 16),
            AnimatedSwitcher(
              duration: motion(context, 250),
              child: _NightView(night, key: ValueKey(night.day)),
            ),
            const SizedBox(height: 16),
            SectionCard(
              title: tr(
                'Schlafdauer der letzten 30 Tage',
                'Sleep duration of the last 30 days',
              ),
              icon: Icons.bedtime,
              color: ChartColors.speed(context),
              children: [
                Text(
                  tr(
                    'Im Schnitt ${formatSleep(_mean(all))}',
                    'On average ${formatSleep(_mean(all))}',
                  ),
                ),
                const SizedBox(height: 8),
                LineChart(
                  label: tr('Schlafdauer', 'Sleep duration'),
                  color: ChartColors.speed(context),
                  isLive: true,
                  maxGap: 4 * 86400,
                  minSpanY: 4,
                  // Recommended for adults.
                  band: (7, 9),
                  points: [
                    for (final n in all)
                      ChartPoint(
                        n.day.millisecondsSinceEpoch / 1000,
                        n.asleep.inMinutes / 60,
                      ),
                  ],
                  formatX: (x) => formatDay(
                    DateTime.fromMillisecondsSinceEpoch((x * 1000).round()),
                  ),
                  formatY: (y) =>
                      formatSleep(Duration(minutes: (y * 60).round())),
                ),
              ],
            ),
            InfoCard(HealthInfo.of(HealthKind.sleep)),
          ],
        );
      },
    ),
  );
}

class _NightView extends StatefulWidget {
  const _NightView(this.night, {super.key});
  final Night night;

  @override
  State<_NightView> createState() => _NightViewState();
}

class _NightViewState extends State<_NightView> {
  late final Future<List<ChartPoint>> _heart = Services.of(context).sleep
      .heartRate(widget.night);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final night = widget.night;
    final score = night.score;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(
            'Nacht zu ${formatDate(night.day)}',
            'Night to ${formatDate(night.day)}',
          ),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            ScoreRing(score, size: 104),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(score.label, style: theme.textTheme.titleLarge),
                  Text(
                    tr(
                      '${formatSleep(night.asleep)} geschlafen',
                      '${formatSleep(night.asleep)} asleep',
                    ),
                  ),
                  Text(
                    tr(
                      '${formatTime(night.start)} bis ${formatTime(night.end)} Uhr',
                      '${formatTime(night.start)} to ${formatTime(night.end)}',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _Part(
          tr('Dauer', 'Duration'),
          score.duration,
          SleepScore.durationPoints,
        ),
        if (score.depth case final depth?)
          _Part(
            tr('Tief- und REM-Schlaf', 'Deep and REM sleep'),
            depth,
            SleepScore.depthPoints,
          ),
        _Part(tr('Ruhe', 'Calm'), score.calm, SleepScore.calmPoints),
        if (night.stages.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            tr('Schlafphasen', 'Sleep stages'),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Hypnogram(night),
          const SizedBox(height: 8),
          for (final stage in SleepStage.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: stageColor(context, stage),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(stage.label)),
                  Text(
                    '${formatSleep(night.timeIn(stage))}  ·  '
                    '${formatPercent('${(100 * night.timeIn(stage).inSeconds / night.inBed.inSeconds).round()}')}',
                  ),
                ],
              ),
            ),
        ],
        FutureBuilder(
          future: _heart,
          builder: (context, heart) {
            final points = heart.data ?? const <ChartPoint>[];
            if (points.length < 2) return const SizedBox.shrink();
            final lowest = points.map((p) => p.y).reduce(min).round();
            return Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      'Puls in der Nacht (niedrigster Wert $lowest bpm)',
                      'Heart rate at night (lowest value $lowest bpm)',
                    ),
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  LineChart(
                    label: tr('Puls in der Nacht', 'Heart rate at night'),
                    points: points,
                    color: ChartColors.heartRate(context),
                    maxGap: 1800,
                    formatX: (x) => formatTime(
                      DateTime.fromMillisecondsSinceEpoch((x * 1000).round()),
                    ),
                    formatY: (y) => '${y.round()} bpm',
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        Text(
          tr(
            'Schlaf und Phasen erkennt dein Tracker. Den Index berechnet diese '
                'App aus Dauer, Tief- und REM-Schlaf und Ruhe. Er kann vom Wert in '
                'anderen Apps abweichen und ist keine Diagnose.',
            'Your tracker recognises sleep and its stages. This app '
                'calculates the index from duration, deep and REM sleep and '
                'calm. It can differ from the value in other apps and is '
                'not a diagnosis.',
          ),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// One part of the index with its points.
class _Part extends StatelessWidget {
  const _Part(this.label, this.points, this.most);
  final String label;
  final int points;
  final int most;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(width: 150, child: Text(label)),
        Expanded(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: points / most),
            duration: motion(context, 700),
            curve: Curves.easeOutCubic,
            builder: (_, part, _) => LinearProgressIndicator(
              value: part,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: stageColor(context, SleepStage.deep),
            ),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text('$points / $most', textAlign: TextAlign.end),
        ),
      ],
    ),
  );
}

/// The sleep stages over the night, one lane for each.
class Hypnogram extends StatefulWidget {
  const Hypnogram(this.night, {super.key});
  final Night night;

  @override
  State<Hypnogram> createState() => _HypnogramState();
}

class _HypnogramState extends State<Hypnogram>
    with SingleTickerProviderStateMixin {
  late final _drawn = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_drawn.duration != null) return;
    _drawn
      ..duration = motion(context, 900)
      ..forward();
  }

  @override
  void dispose() {
    _drawn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: [
        tr('Schlafphasen', 'Sleep stages'),
        for (final s in SleepStage.values)
          '${s.label} ${formatSleep(widget.night.timeIn(s))}',
      ].join(', '),
      child: RepaintBoundary(
        child: CustomPaint(
          size: const Size(double.infinity, 172),
          painter: _HypnogramPainter(
            night: widget.night,
            colors: {
              for (final s in SleepStage.values) s: stageColor(context, s),
            },
            ink: scheme.onSurfaceVariant,
            drawn: _drawn,
          ),
        ),
      ),
    );
  }
}

class _HypnogramPainter extends CustomPainter {
  _HypnogramPainter({
    required this.night,
    required this.colors,
    required this.ink,
    required this.drawn,
  }) : super(repaint: drawn);
  final Night night;
  final Map<SleepStage, Color> colors;
  final Color ink;
  final Animation<double> drawn;

  static const _left = 48.0;
  static const _bottom = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    final lanes = SleepStage.values.length;
    final lane = (size.height - _bottom) / lanes;
    final width = size.width - _left;
    double x(DateTime t) =>
        _left +
        t.difference(night.start).inSeconds / night.inBed.inSeconds * width;
    double middle(SleepStage s) => (s.index + 0.5) * lane;

    for (final s in SleepStage.values) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          _left,
          middle(s) - lane * 0.32,
          size.width,
          middle(s) + lane * 0.32,
          const Radius.circular(8),
        ),
        Paint()..color = colors[s]!.withValues(alpha: 0.10),
      );
      final label = _text(s.label);
      label.paint(canvas, Offset(0, middle(s) - label.height / 2));
    }
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTWH(
          0,
          0,
          _left + width * Curves.easeInOutCubic.transform(drawn.value),
          size.height,
        ),
      );
    StageSpan? before;
    for (final span in night.stages) {
      if (before != null) {
        // Thin links make the way through the night readable.
        canvas.drawLine(
          Offset(x(span.start), middle(before.stage)),
          Offset(x(span.start), middle(span.stage)),
          Paint()
            ..shader =
                LinearGradient(
                  begin: before.stage.index < span.stage.index
                      ? Alignment.topCenter
                      : Alignment.bottomCenter,
                  end: before.stage.index < span.stage.index
                      ? Alignment.bottomCenter
                      : Alignment.topCenter,
                  colors: [colors[before.stage]!, colors[span.stage]!],
                ).createShader(
                  Rect.fromLTRB(
                    0,
                    min(middle(before.stage), middle(span.stage)),
                    1,
                    max(middle(before.stage), middle(span.stage)) + 1,
                  ),
                )
            ..strokeWidth = 1.5,
        );
      }
      final from = x(span.start);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            from,
            middle(span.stage) - lane * 0.32,
            max(from + 2, x(span.end)),
            middle(span.stage) + lane * 0.32,
          ),
          const Radius.circular(8),
        ),
        Paint()..color = colors[span.stage]!,
      );
      before = span;
    }
    canvas.restore();
    final first = _text(formatTime(night.start));
    final last = _text(formatTime(night.end));
    final y = size.height - _bottom + 4;
    first.paint(canvas, Offset(_left, y));
    last.paint(canvas, Offset(size.width - last.width, y));
  }

  TextPainter _text(String text) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: ink, fontSize: 12),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  bool shouldRepaint(_HypnogramPainter old) =>
      old.night != night || old.ink != ink;
}
