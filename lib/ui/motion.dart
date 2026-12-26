import 'package:material_ui/material_ui.dart';

/// Length of an animation, zero when the phone is set to reduce motion.
Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

/// A number that counts to its value.
class CountUp extends StatelessWidget {
  const CountUp(
    this.value, {
    super.key,
    required this.format,
    this.style,
    this.milliseconds = 700,
  });
  final double value;
  final String Function(double) format;
  final TextStyle? style;
  final int milliseconds;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value),
    duration: motion(context, milliseconds),
    curve: Curves.easeOutCubic,
    builder: (_, v, _) =>
        Text(format(v), style: style, maxLines: 1, softWrap: false),
  );
}

/// Lets its child rise into place once. Later entries of a list follow a
/// little later.
class Entrance extends StatelessWidget {
  const Entrance({super.key, this.index = 0, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = 45 * index.clamp(0, 8);
    final total = delay + 320;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion(context, total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      builder: (_, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(
          offset: Offset(0, 18 * (1 - v)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// A heart that beats at [beatsPerMinute] and sends out a ring with every beat.
/// Rests without a live value, and while its page is hidden.
class BeatingHeart extends StatefulWidget {
  const BeatingHeart({
    super.key,
    required this.beatsPerMinute,
    required this.color,
    this.size = 40,
  });
  final int? beatsPerMinute;
  final Color color;
  final double size;

  @override
  State<BeatingHeart> createState() => _BeatingHeartState();
}

class _BeatingHeartState extends State<BeatingHeart>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(vsync: this)
    ..addStatusListener((status) {
      // Each beat takes the newest heart rate.
      if (status == AnimationStatus.completed) _next();
    });

  /// The two thumps of a heartbeat, then a pause.
  static final _scale = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.18), weight: 12),
    TweenSequenceItem(tween: Tween(begin: 1.18, end: 1.0), weight: 14),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.1), weight: 10),
    TweenSequenceItem(tween: Tween(begin: 1.1, end: 1.0), weight: 16),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 48),
  ]);

  void _next() {
    final bpm = widget.beatsPerMinute;
    if (bpm == null || bpm <= 0 || MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _beat
      ..duration = Duration(milliseconds: 60000 ~/ bpm)
      ..forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_beat.isAnimating) _next();
  }

  @override
  void didUpdateWidget(BeatingHeart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_beat.isAnimating) _next();
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _BeatPainter(_beat, widget.color),
      child: ScaleTransition(
        scale: _scale.animate(_beat),
        child: Icon(Icons.favorite, size: widget.size, color: widget.color),
      ),
    ),
  );
}

class _BeatPainter extends CustomPainter {
  _BeatPainter(this.beat, this.color) : super(repaint: beat);
  final Animation<double> beat;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = beat.value;
    if (t == 0 || t == 1) return;
    canvas.drawCircle(
      size.center(Offset.zero),
      size.width * (0.4 + 0.45 * Curves.easeOut.transform(t)),
      Paint()..color = color.withValues(alpha: 0.28 * (1 - t)),
    );
  }

  @override
  bool shouldRepaint(_BeatPainter old) => old.color != color;
}
