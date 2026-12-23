import 'dart:math';

import 'package:material_ui/material_ui.dart';

class ChartPoint {
  const ChartPoint(this.x, this.y);

  /// Seconds since the start of the chart.
  final double x;
  final double y;
}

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
  final double height;

  @override
  State<LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<LineChart> {
  double? _touchX;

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
      label:
          '${widget.label}, von ${widget.formatY(low)} '
          'bis ${widget.formatY(high)}',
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
              touchX: _touchX,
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
    required this.touchX,
  });

  final List<ChartPoint> points;
  final Color color;
  final Color surface;
  final Color grid;
  final Color ink;
  final Color faintInk;
  final String Function(double) formatX;
  final String Function(double) formatY;
  final double maxGap;
  final double? touchX;

  static const _left = 40.0;
  static const _right = 8.0;
  static const _top = 8.0;
  static const _bottom = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    final x0 = points.first.x;
    final x1 = max(points.last.x, x0 + 1);
    final low = points.map((p) => p.y).reduce(min);
    final high = points.map((p) => p.y).reduce(max);
    final step = _niceStep(max(high - low, 1) / 3);
    final y0 = (low / step).floor() * step;
    final y1 = max((high / step).ceil() * step, y0 + step);
    final width = size.width - _left - _right;
    final height = size.height - _top - _bottom;
    double px(double x) => _left + (x - x0) / (x1 - x0) * width;
    double py(double y) => _top + (1 - (y - y0) / (y1 - y0)) * height;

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
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (i == 0 || p.x - points[i - 1].x > maxGap) {
        path.moveTo(px(p.x), py(p.y));
      } else {
        path.lineTo(px(p.x), py(p.y));
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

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
    canvas.drawCircle(at, 4, Paint()..color = color);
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
      old.points != points || old.touchX != touchX || old.color != color;
}

/// Averages neighbouring points until at most [limit] are left.
List<ChartPoint> thinOut(List<ChartPoint> points, {int limit = 300}) {
  if (points.length <= limit) return points;
  final size = (points.length / limit).ceil();
  return [
    for (var i = 0; i < points.length; i += size)
      () {
        final part = points.sublist(i, min(i + size, points.length));
        double mean(double Function(ChartPoint) of) =>
            part.map(of).reduce((a, b) => a + b) / part.length;
        return ChartPoint(mean((p) => p.x), mean((p) => p.y));
      }(),
  ];
}
