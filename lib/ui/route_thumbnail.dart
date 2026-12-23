import 'dart:math';

import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import 'ride_map.dart';

/// The shape of a tour as a small picture.
class RouteThumbnail extends StatelessWidget {
  const RouteThumbnail(this.points, {super.key, required this.fallback});
  final List<LatLng> points;

  /// Shown for a tour without a way.
  final IconData fallback;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
        ),
        child: points.length < 2
            ? Icon(fallback, color: scheme.onSurfaceVariant)
            : CustomPaint(painter: _ShapePainter(points)),
      ),
    );
  }
}

class _ShapePainter extends CustomPainter {
  _ShapePainter(this.points);
  final List<LatLng> points;

  @override
  void paint(Canvas canvas, Size size) {
    // Degrees of longitude get narrower towards the poles.
    final narrow = cos(points.first.latitude * pi / 180);
    final xs = [for (final p in points) p.longitude * narrow];
    final ys = [for (final p in points) -p.latitude];
    final left = xs.reduce(min);
    final top = ys.reduce(min);
    final width = xs.reduce(max) - left;
    final height = ys.reduce(max) - top;
    const margin = 11.0;
    final room = size.shortestSide - 2 * margin;
    final scale = room / max(max(width, height), 1e-6);
    Offset at(int i) => Offset(
      (xs[i] - left) * scale + (size.width - width * scale) / 2,
      (ys[i] - top) * scale + (size.height - height * scale) / 2,
    );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas
      ..drawPath(
        path,
        Paint()
          ..color = trackColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawCircle(at(0), 3.5, Paint()..color = startColor)
      ..drawCircle(
        at(points.length - 1),
        3.5,
        Paint()..color = destinationColor,
      );
  }

  @override
  bool shouldRepaint(_ShapePainter old) => !identical(old.points, points);
}
