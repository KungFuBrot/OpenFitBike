import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// The big round and moving parts of the focus screen. Each animation answers a
/// new value and then rests, so that a long tour does not cost more battery
/// than it has to.

/// The colours of the cards that stand out: next turn, running tour, and the
/// headline of a finished one. In the dark they are dark too, so that they do
/// not dazzle at night.
({List<Color> colors, Color ink}) accentOf(ColorScheme scheme) {
  final (from, to, ink) = scheme.brightness == Brightness.dark
      ? (
          scheme.primaryContainer,
          scheme.tertiaryContainer,
          scheme.onPrimaryContainer,
        )
      : (scheme.primary, scheme.tertiary, scheme.onPrimary);
  return (colors: [from, Color.lerp(from, to, 0.75)!], ink: ink);
}

/// A number in an open ring that fills up with it.
class RingGauge extends StatelessWidget {
  const RingGauge({
    super.key,
    required this.part,
    required this.color,
    required this.value,
    required this.unit,
    required this.note,
    required this.symbol,
    this.steps = const [],
    this.mark,
    this.onTap,
    this.size = 112,
  });

  /// How full the ring is, 0 to 1. Null leaves it empty.
  final double? part;
  final Color color;
  final Widget value;
  final String unit;

  /// Below the ring.
  final String note;

  /// In the opening of the ring.
  final Widget symbol;

  /// Colours the empty ring up to each of these parts.
  final List<(double, Color)> steps;

  /// A small notch, for example at the average.
  final double? mark;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final faint = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(size / 4),
      child: SizedBox(
        width: size,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: part?.clamp(0.0, 1.0) ?? 0),
              duration: motion(context, 450),
              curve: Curves.easeOutCubic,
              builder: (_, part, child) => TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: color),
                duration: motion(context, 450),
                builder: (_, color, child) => RepaintBoundary(
                  child: CustomPaint(
                    size: Size.square(size),
                    painter: _GaugePainter(
                      part: part,
                      color: color ?? this.color,
                      ground: scheme.surfaceContainerHighest,
                      surface: scheme.surface,
                      ink: scheme.onSurfaceVariant,
                      steps: steps,
                      mark: mark,
                    ),
                    child: child,
                  ),
                ),
                child: child,
              ),
              child: SizedBox.square(
                dimension: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: size * 0.62,
                      height: size * 0.5,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          children: [
                            DefaultTextStyle(
                              style: theme.textTheme.displaySmall!.copyWith(
                                height: 1.1,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                              child: value,
                            ),
                            Text(unit, style: faint),
                          ],
                        ),
                      ),
                    ),
                    Align(alignment: const Alignment(0, 0.94), child: symbol),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(note, maxLines: 1, style: faint),
            ),
          ],
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.part,
    required this.color,
    required this.ground,
    required this.surface,
    required this.ink,
    required this.steps,
    required this.mark,
  });
  final double part;
  final Color color;
  final Color ground;
  final Color surface;
  final Color ink;
  final List<(double, Color)> steps;
  final double? mark;

  /// The ring is open at the bottom.
  static const _start = 0.75 * pi;
  static const _sweep = 1.5 * pi;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * 0.085;
    final box = (Offset.zero & size).deflate(width / 2 + 3);
    Paint arc(Color color, [double thickness = 1]) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * thickness
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(box, _start, _sweep, false, arc(ground));
    // The steps are only a hint: thin, and with a gap between them.
    var from = 0.0;
    for (final (to, color) in steps) {
      canvas.drawArc(
        box,
        _start + _sweep * from + 0.05,
        _sweep * (to - from) - 0.1,
        false,
        arc(color.withValues(alpha: 0.55), 0.3),
      );
      from = to;
    }
    Offset at(double part) =>
        box.center +
        Offset.fromDirection(_start + _sweep * part, box.width / 2);
    if (part > 0) {
      canvas
        ..drawArc(
          box,
          _start,
          _sweep * part,
          false,
          arc(color.withValues(alpha: 0.18), 1.7),
        )
        ..drawArc(
          box,
          _start,
          _sweep * part,
          false,
          arc(color)
            ..shader = SweepGradient(
              // Its seam lies in the opening at the bottom.
              transform: const GradientRotation(pi / 2),
              colors: [color.withValues(alpha: 0.45), color, color],
              stops: [0, max(0.2, 0.125 + 0.75 * part), 1],
            ).createShader(box),
        )
        ..drawCircle(at(part), width * 0.28, Paint()..color = surface);
    }
    if (mark case final mark? when mark > 0 && mark <= 1) {
      final angle = _start + _sweep * mark;
      final middle = box.width / 2;
      canvas.drawLine(
        box.center + Offset.fromDirection(angle, middle - width * 0.9),
        box.center + Offset.fromDirection(angle, middle - width * 0.6),
        Paint()
          ..color = ink
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.part != part ||
      old.color != color ||
      old.ground != ground ||
      old.mark != mark ||
      old.steps.length != steps.length;
}

/// How much of the route is done. The sport travels along the bar.
class RouteBar extends StatelessWidget {
  const RouteBar({super.key, required this.part, required this.icon});

  /// 0 to 1.
  final double part;
  final IconData icon;

  static const _height = 26.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      value: '${(part * 100).round()} %',
      child: TweenAnimationBuilder<double>(
        // In steps of about a pixel. Smaller ones nobody would see, and each
        // would cost an animation.
        tween: Tween(begin: 0, end: (part.clamp(0.0, 1.0) * 400).round() / 400),
        duration: motion(context, 600),
        curve: Curves.easeInOut,
        builder: (_, part, thumb) => LayoutBuilder(
          builder: (_, box) {
            final travel = box.maxWidth - _height;
            return SizedBox(
              height: _height,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Container(
                    height: 8,
                    width: travel * part + _height / 2,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [scheme.primary, scheme.tertiary],
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Icon(
                      Icons.flag,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Positioned(left: travel * part, child: thumb!),
                ],
              ),
            );
          },
        ),
        child: Container(
          width: _height,
          height: _height,
          decoration: BoxDecoration(
            color: scheme.tertiary,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.surface, width: 2),
          ),
          child: Icon(icon, size: 15, color: scheme.onTertiary),
        ),
      ),
    );
  }
}

/// The sign for the next turn in a ring that closes on the way there. Close to
/// the turn the sign nudges.
class TurnSign extends StatefulWidget {
  const TurnSign({
    super.key,
    required this.icon,
    required this.color,
    this.turn,
    this.nearness = 0,
    this.isUrgent = false,
  });
  final IconData icon;
  final Color color;

  /// Tells two turns with the same sign apart.
  final Object? turn;

  /// 0 far away, 1 at the turn.
  final double nearness;
  final bool isUrgent;

  @override
  State<TurnSign> createState() => _TurnSignState();
}

class _TurnSignState extends State<TurnSign>
    with SingleTickerProviderStateMixin {
  late final _nudge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  static final _scale = TweenSequence([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.16,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 35,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.16,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 65,
    ),
  ]);

  void _update() {
    final moves = widget.isUrgent && !MediaQuery.disableAnimationsOf(context);
    if (moves && !_nudge.isAnimating) {
      _nudge.repeat();
    } else if (!moves && _nudge.isAnimating) {
      _nudge
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(TurnSign old) {
    super.didUpdateWidget(old);
    _update();
  }

  @override
  void dispose() {
    _nudge.dispose();
    super.dispose();
  }

  static const _size = 72.0;

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    return SizedBox.square(
      dimension: _size,
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: widget.nearness.clamp(0.0, 1.0)),
          duration: motion(context, 700),
          builder: (_, nearness, sign) =>
              CustomPaint(painter: _RingPainter(nearness, color), child: sign),
          child: ScaleTransition(
            scale: _scale.animate(_nudge),
            // A new instruction pops in, so that it is noticed.
            child: AnimatedSwitcher(
              duration: motion(context, 350),
              switchInCurve: Curves.easeOutBack,
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: animation,
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Icon(
                widget.icon,
                key: ValueKey((widget.icon, widget.turn)),
                size: 46,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.part, this.color);
  final double part;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(3);
    canvas.drawCircle(
      box.center,
      box.width / 2,
      Paint()..color = color.withValues(alpha: 0.14),
    );
    if (part <= 0) return;
    canvas.drawArc(
      box,
      -pi / 2,
      2 * pi * part,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.part != part || old.color != color;
}

/// Blinks softly once a second while a tour is recorded.
class RecordingDot extends StatelessWidget {
  const RecordingDot({super.key, required this.isOn, this.isPaused = false});

  /// Changes every second.
  final bool isOn;
  final bool isPaused;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (isPaused) {
      return Icon(Icons.pause, size: 14, color: scheme.onSurfaceVariant);
    }
    return AnimatedOpacity(
      opacity: isOn || MediaQuery.disableAnimationsOf(context) ? 1 : 0.25,
      duration: motion(context, 500),
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: scheme.error, shape: BoxShape.circle),
      ),
    );
  }
}

/// Confetti that falls once.
class Confetti extends StatelessWidget {
  const Confetti({super.key});

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? const SizedBox.shrink()
      : IgnorePointer(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 3200),
            builder: (_, time, _) => time == 1
                ? const SizedBox.shrink()
                : CustomPaint(
                    size: Size.infinite,
                    painter: _ConfettiPainter(time),
                  ),
          ),
        );
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.time);
  final double time;

  static const _colors = [
    Color(0xFFF47230),
    Color(0xFF257DE0),
    Color(0xFFF2A600),
    Color(0xFF00A888),
    Color(0xFFC4124F),
    Color(0xFF7A3FD0),
  ];

  static final _pieces = () {
    final random = Random(7);
    return [
      for (var i = 0; i < 90; i++)
        (
          x: random.nextDouble(),
          delay: random.nextDouble() * 0.25,
          fall: 0.75 + random.nextDouble() * 0.6,
          sway: random.nextDouble() * 2 * pi,
          turns: 2 + random.nextDouble() * 5,
          size: 6 + random.nextDouble() * 6,
          color: _colors[i % _colors.length],
        ),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    // Gone before the last pieces would stop in the air.
    final fade = ((1 - time) / 0.25).clamp(0.0, 1.0);
    for (final p in _pieces) {
      final t = (time - p.delay) / (1 - p.delay);
      if (t <= 0) continue;
      final x = p.x * size.width + 18 * sin(p.sway + t * 7);
      final y = -20 + (0.25 * t + 0.75 * t * t) * p.fall * size.height * 1.3;
      final spin = p.sway + t * p.turns * pi;
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(spin)
        // Turns over while it falls.
        ..scale(1, cos(spin * 1.7).abs().clamp(0.15, 1.0))
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.size,
              height: p.size * 0.6,
            ),
            const Radius.circular(1.5),
          ),
          Paint()..color = p.color.withValues(alpha: fade),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.time != time;
}
