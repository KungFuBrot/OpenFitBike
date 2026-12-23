import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import 'motion.dart';

const routeColor = Color(0xFF257DE0);
const trackColor = Color(0xFFF47230);
const startColor = Color(0xFF008A17);
const destinationColor = Color(0xFFC62828);

/// The map with an optional planned route, ridden track and markers.
class RideMap extends StatelessWidget {
  const RideMap({
    super.key,
    this.controller,
    this.route = const [],
    this.track = const [],
    this.start,
    this.destination,
    this.vias = const [],
    this.position,
    this.heading,
    this.fit = const [],
    this.onLongPress,
    this.onReady,
    this.onMoved,
    this.drawLines = false,
  });

  final MapController? controller;
  final List<LatLng> route;
  final List<LatLng> track;
  final LatLng? start;
  final LatLng? destination;

  /// Places in between, shown with their number.
  final List<LatLng> vias;
  final LatLng? position;
  final double? heading;

  /// Points that are visible at first.
  final List<LatLng> fit;
  final void Function(LatLng)? onLongPress;
  final VoidCallback? onReady;

  /// Called when the user moves the map by hand.
  final VoidCallback? onMoved;

  /// Lets a new line grow from its start. Not for the way during a tour, which
  /// changes every second.
  final bool drawLines;

  static const _germany = LatLng(51.2, 10.4);

  Marker _pin(LatLng point, IconData icon, Color color) => Marker(
    point: point,
    width: 40,
    height: 40,
    alignment: Alignment.topCenter,
    rotate: true,
    child: Icon(
      icon,
      color: color,
      size: 40,
      shadows: const [Shadow(color: Colors.white, blurRadius: 6)],
    ),
  );

  /// Turns the light map dark: inverts it and rotates the colours back, so
  /// that water stays blue and parks stay green.
  static const _dark = ColorFilter.matrix(<double>[
    0.574, -1.43, -0.144, 0, 255, //
    -0.426, -0.43, -0.144, 0, 255, //
    -0.426, -1.43, 0.856, 0, 255, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tiles = TileLayer(
      urlTemplate: tileUrl,
      maxNativeZoom: 19,
      // flutter_map keeps the tiles in its own cache, as OpenStreetMap asks.
      tileProvider: NetworkTileProvider(
        headers: kIsWeb ? null : {'User-Agent': userAgent},
      ),
    );
    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: fit.length == 1 ? fit.first : _germany,
        initialZoom: fit.length == 1 ? 15 : 6,
        initialCameraFit: fit.length > 1
            ? CameraFit.coordinates(
                coordinates: fit,
                padding: const EdgeInsets.all(40),
                maxZoom: 17,
              )
            : null,
        maxZoom: 19,
        backgroundColor: dark
            ? const Color(0xFF1B1F1E)
            : const Color(0xFFE0E0E0),
        onLongPress: onLongPress == null ? null : (_, p) => onLongPress!(p),
        onMapReady: onReady,
        onPositionChanged: (_, byHand) {
          if (byHand) onMoved?.call();
        },
      ),
      children: [
        if (dark) ColorFiltered(colorFilter: _dark, child: tiles) else tiles,
        if (route.length > 1) _Line(route, routeColor, animated: drawLines),
        if (track.length > 1) _Line(track, trackColor, animated: drawLines),
        MarkerLayer(
          markers: [
            if (start case final p?) _pin(p, Icons.trip_origin, startColor),
            for (final (i, p) in vias.indexed)
              Marker(
                point: p,
                width: 28,
                height: 28,
                rotate: true,
                child: ViaNumber(i + 1),
              ),
            if (destination case final p?)
              _pin(p, Icons.location_on, destinationColor),
            if (position case final p?)
              Marker(
                point: p,
                width: 36,
                height: 36,
                child: _PositionDot(heading: heading),
              ),
          ],
        ),
        SimpleAttributionLayer(builder: (_) => const Text(mapAttribution)),
      ],
    );
  }
}

/// A line on the map. Keeps its layer while the points stay the same, because
/// flutter_map calculates a new layer from scratch.
class _Line extends StatefulWidget {
  const _Line(this.points, this.color, {required this.animated});
  final List<LatLng> points;
  final Color color;
  final bool animated;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> with SingleTickerProviderStateMixin {
  late final _drawn = AnimationController(vsync: this);
  Widget? _layer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_drawn.duration == null) _draw();
  }

  void _draw() {
    _layer = null;
    _drawn.duration = widget.animated ? motion(context, 900) : Duration.zero;
    _drawn.forward(from: 0);
  }

  @override
  void didUpdateWidget(_Line old) {
    super.didUpdateWidget(old);
    if (!identical(old.points, widget.points)) {
      _draw();
    } else if (old.color != widget.color) {
      _layer = null;
    }
  }

  @override
  void dispose() {
    _drawn.dispose();
    super.dispose();
  }

  PolylineLayer _lineOf(List<LatLng> points) => PolylineLayer(
    polylines: [
      Polyline(
        points: points,
        color: widget.color,
        strokeWidth: 5,
        borderColor: Colors.white,
        borderStrokeWidth: 2,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _drawn,
    builder: (_, _) {
      if (_drawn.isCompleted) return _layer ??= _lineOf(widget.points);
      final count =
          (Curves.easeInOut.transform(_drawn.value) * widget.points.length)
              .ceil();
      return count < 2
          ? const SizedBox.shrink()
          : _lineOf(widget.points.sublist(0, count));
    },
  );
}

/// The number of a place in between, on the map and in the list.
class ViaNumber extends StatelessWidget {
  const ViaNumber(this.number, {super.key});
  final int number;

  @override
  Widget build(BuildContext context) => Container(
    width: 28,
    height: 28,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: const Color(0xFF6A3FA0),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
    ),
    child: Text(
      '$number',
      textScaler: TextScaler.noScaling,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 13,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
}

class _PositionDot extends StatelessWidget {
  const _PositionDot({this.heading});
  final double? heading;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: routeColor,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 3),
      boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)],
    ),
    child: heading == null
        ? null
        : Transform.rotate(
            angle: heading! * 3.14159265 / 180,
            child: const Icon(Icons.navigation, color: Colors.white, size: 20),
          ),
  );
}
