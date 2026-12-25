import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../logic/chart_data.dart';
import 'motion.dart';

export '../logic/chart_data.dart';

/// Colours per measure, for light and dark surfaces.
abstract final class ChartColors {
  static Color heartRate(BuildContext c) =>
      _pick(c, const Color(0xFFEC4647), const Color(0xFFEB6263));
  static Color speed(BuildContext c) =>
      _pick(c, const Color(0xFF257DE0), const Color(0xFF338CED));
  static Color elevation(BuildContext c) =>
      _pick(c, const Color(0xFF008A17), const Color(0xFF0AAC23));

  static Color variability(BuildContext c) =>
      _pick(c, const Color(0xFF6A4CE2), const Color(0xFF9887EF));

  static Color power(BuildContext c) =>
      _pick(c, const Color(0xFFF47230), const Color(0xFFE76624));
  static Color weight(BuildContext c) =>
      _pick(c, const Color(0xFF257DE0), const Color(0xFF338CED));

  static Color _pick(BuildContext c, Color light, Color dark) =>
      Theme.of(c).brightness == Brightness.dark ? dark : light;
}

/// One measure over time. Touch and drag to read single values.
class LineChart extends StatefulWidget {
  const LineChart({
    super.key,
    required this.points,
    required this.color,
    required this.formatX,
    required this.formatY,
    required this.label,
    this.maxGap = 90,
    this.minSpanX = 1,
    this.minSpanY = 1,
    this.colorAt,
    this.band,
    this.marker,
    this.height = 140,
  });

  final List<ChartPoint> points;
  final Color color;
  final String Function(double x) formatX;
  final String Function(double y) formatY;

  /// Describes the chart for screen readers.
  final String label;

  /// Longer pauses between points, in seconds, leave a gap in the line.
  final double maxGap;

  /// The axes cover at least this much. Without it, a chart that has just
  /// started stretches a few points over its whole size, and every new one makes
  /// it jump.
  final double minSpanX;
  final double minSpanY;

  /// Colours the line by the height of its values instead of in [color].
  final Color Function(double y)? colorAt;

  /// The usual range, shown as a stripe behind the line.
  final (double, double)? band;

  /// Marks a place on the line. What lies ahead of it is paler.
  final double? marker;
  final double height;

  @override
  State<LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<LineChart>
    with SingleTickerProviderStateMixin {
  double? _touchX;

  /// Draws the line from left to right when the chart appears.
  late final _drawn = AnimationController(vsync: this);
  late final _reveal = CurvedAnimation(
    parent: _drawn,
    curve: Curves.easeInOutCubic,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_drawn.duration != null) return;
    _drawn
      ..duration = motion(context, 800)
      ..forward();
  }

  @override
  void dispose() {
    _reveal.dispose();
    _drawn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    if (points.length < 2) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final low = points.map((p) => p.y).reduce(min);
    final high = points.map((p) => p.y).reduce(max);
    void touch(Offset position) => setState(() => _touchX = position.dx);
    void release() => setState(() => _touchX = null);
    return Semantics(
      label: tr(
        '${widget.label}, von ${widget.formatY(low)} '
            'bis ${widget.formatY(high)}',
        '${widget.label}, from ${widget.formatY(low)} to '
            '${widget.formatY(high)}',
      ),
      child: GestureDetector(
        onTapDown: (d) => touch(d.localPosition),
        onTapUp: (_) => release(),
        onTapCancel: release,
        onHorizontalDragStart: (d) => touch(d.localPosition),
        onHorizontalDragUpdate: (d) => touch(d.localPosition),
        onHorizontalDragEnd: (_) => release(),
        child: MouseRegion(
          onHover: (e) => touch(e.localPosition),
          onExit: (_) => release(),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(double.infinity, widget.height),
              painter: _LinePainter(
                points: points,
                color: widget.color,
                surface: scheme.surface,
                grid: scheme.outlineVariant,
                ink: scheme.onSurface,
                faintInk: scheme.onSurfaceVariant,
                formatX: widget.formatX,
                formatY: widget.formatY,
                maxGap: widget.maxGap,
                minSpanX: widget.minSpanX,
                minSpanY: widget.minSpanY,
                colorAt: widget.colorAt,
                band: widget.band,
                marker: widget.marker,
                touchX: _touchX,
                reveal: _reveal,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.points,
    required this.color,
    required this.surface,
    required this.grid,
    required this.ink,
    required this.faintInk,
    required this.formatX,
    required this.formatY,
    required this.maxGap,
    required this.minSpanX,
    required this.minSpanY,
    required this.colorAt,
    required this.band,
    required this.marker,
    required this.touchX,
    required this.reveal,
  }) : super(repaint: reveal);

  final List<ChartPoint> points;
  final Color color;
  final Color surface;
  final Color grid;
  final Color ink;
  final Color faintInk;
  final String Function(double) formatX;
  final String Function(double) formatY;
  final double maxGap;
  final double minSpanX;
  final double minSpanY;
  final Color Function(double y)? colorAt;
  final (double, double)? band;
  final double? marker;
  final double? touchX;
  final Animation<double> reveal;

  static const _left = 40.0;
  static const _right = 8.0;
  static const _top = 8.0;
  static const _bottom = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    final x1 = points.last.x;
    final x0 = min(points.first.x, x1 - minSpanX);
    var low = points.map((p) => p.y).reduce(min);
    var high = points.map((p) => p.y).reduce(max);
    if (band case (final from, final to)?) {
      low = min(low, from);
      high = max(high, to);
    }
    final missing = minSpanY - (high - low);
    if (missing > 0) {
      low -= missing / 2;
      high += missing / 2;
    }
    final step = _niceStep((high - low) / 3);
    final y0 = (low / step).floor() * step;
    final y1 = max((high / step).ceil() * step, y0 + step);
    final width = size.width - _left - _right;
    final height = size.height - _top - _bottom;
    double px(double x) => _left + (x - x0) / (x1 - x0) * width;
    double py(double y) => _top + (1 - (y - y0) / (y1 - y0)) * height;

    if (band case (final from, final to)?) {
      canvas.drawRect(
        Rect.fromLTRB(_left, py(to), size.width - _right, py(from)),
        Paint()..color = color.withValues(alpha: 0.14),
      );
    }
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var y = y0; y <= y1 + step / 2; y += step) {
      canvas.drawLine(
        Offset(_left, py(y)),
        Offset(size.width - _right, py(y)),
        gridPaint,
      );
      final text = _text(y.round().toString(), faintInk);
      text.paint(
        canvas,
        Offset(_left - text.width - 6, py(y) - text.height / 2),
      );
    }
    final first = _text(formatX(x0), faintInk);
    final last = _text(formatX(x1), faintInk);
    final labelY = size.height - _bottom + 4;
    first.paint(canvas, Offset(_left, labelY));
    last.paint(canvas, Offset(size.width - _right - last.width, labelY));

    final path = Path();
    final area = Path();
    final floor = _top + height;
    var stretch = 0;
    void closeArea(int last) {
      if (last <= stretch) return;
      area
        ..lineTo(px(points[last].x), floor)
        ..lineTo(px(points[stretch].x), floor)
        ..close();
    }

    for (var i = 0; i < points.length; i++) {
      final at = Offset(px(points[i].x), py(points[i].y));
      if (i == 0 || points[i].x - points[i - 1].x > maxGap) {
        if (i > 0) closeArea(i - 1);
        stretch = i;
        path.moveTo(at.dx, at.dy);
        area.moveTo(at.dx, at.dy);
      } else {
        path.lineTo(at.dx, at.dy);
        area.lineTo(at.dx, at.dy);
      }
    }
    closeArea(points.length - 1);
    final plot = Rect.fromLTWH(0, _top, size.width, height);
    // From the top of the chart to its bottom.
    final shades = [
      for (var i = 0; i <= 12; i++)
        colorAt?.call(y1 - (y1 - y0) * i / 12) ?? color,
    ];
    void draw(double from, double to, double strength) => canvas
      ..save()
      ..clipRect(Rect.fromLTRB(from, 0, to, size.height))
      ..drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              for (final (i, c) in shades.indexed)
                c.withValues(
                  alpha: strength * (0.24 - 0.22 * i / (shades.length - 1)),
                ),
            ],
          ).createShader(plot),
      )
      ..drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [for (final c in shades) c.withValues(alpha: strength)],
          ).createShader(plot)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();

    final drawn = _left + (width + _right) * reveal.value;
    if (marker?.clamp(x0, x1).toDouble() case final x?) {
      final at = Offset(px(x), py(valueAt(points, x)));
      draw(0, min(at.dx, drawn), 1);
      if (at.dx < drawn) draw(at.dx, drawn, 0.45);
      canvas
        ..drawLine(
          Offset(at.dx, _top),
          Offset(at.dx, floor),
          Paint()
            ..color = ink
            ..strokeWidth = 1.5,
        )
        ..drawCircle(at, 8, Paint()..color = surface)
        ..drawCircle(at, 6, Paint()..color = ink);
    } else {
      draw(0, drawn, 1);
    }

    final touched = touchX;
    if (touched == null) return;
    final x = x0 + (touched - _left) / width * (x1 - x0);
    final hit = points.reduce(
      (a, b) => (a.x - x).abs() <= (b.x - x).abs() ? a : b,
    );
    final at = Offset(px(hit.x), py(hit.y));
    canvas.drawLine(
      Offset(at.dx, _top),
      Offset(at.dx, size.height - _bottom),
      Paint()
        ..color = faintInk
        ..strokeWidth = 1,
    );
    canvas.drawCircle(at, 6, Paint()..color = surface);
    canvas.drawCircle(at, 4, Paint()..color = colorAt?.call(hit.y) ?? color);
    final tip = _text('${formatY(hit.y)}  ·  ${formatX(hit.x)}', surface);
    final tipWidth = tip.width + 16;
    final tipLeft = (at.dx - tipWidth / 2)
        .clamp(0.0, max(0.0, size.width - tipWidth))
        .toDouble();
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(tipLeft, 0, tipWidth, tip.height + 8),
        const Radius.circular(4),
      ),
      Paint()..color = ink,
    );
    tip.paint(canvas, Offset(tipLeft + 8, 4));
  }

  static double _niceStep(double raw) {
    final magnitude = pow(10, (log(raw) / ln10).floor()).toDouble();
    for (final f in [1, 2, 5, 10]) {
      if (raw <= f * magnitude) return max(1, f * magnitude);
    }
    return 10 * magnitude;
  }

  static TextPainter _text(String text, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(color: color, fontSize: 12),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.points != points ||
      old.touchX != touchX ||
      old.color != color ||
      old.ink != ink ||
      old.marker != marker ||
      old.band != band;
}
