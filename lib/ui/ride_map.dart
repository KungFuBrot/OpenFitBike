import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';

const routeColor = Color(0xFF257DE0);
const trackColor = Color(0xFFF47230);

/// The map with an optional planned route, ridden track and markers.
class RideMap extends StatelessWidget {
  const RideMap({
    super.key,
    this.controller,
    this.route = const [],
    this.track = const [],
    this.start,
    this.destination,
    this.position,
    this.heading,
    this.fit = const [],
    this.onLongPress,
    this.onReady,
    this.onMoved,
  });

  final MapController? controller;
  final List<LatLng> route;
  final List<LatLng> track;
  final LatLng? start;
  final LatLng? destination;
  final LatLng? position;
  final double? heading;

  /// Points that are visible at first.
  final List<LatLng> fit;
  final void Function(LatLng)? onLongPress;
  final VoidCallback? onReady;

  /// Called when the user moves the map by hand.
  final VoidCallback? onMoved;

  static const _germany = LatLng(51.2, 10.4);

  Polyline _line(List<LatLng> points, Color color) => Polyline(
    points: points,
    color: color,
    strokeWidth: 5,
    borderColor: Colors.white,
    borderStrokeWidth: 2,
  );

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

  @override
  Widget build(BuildContext context) => FlutterMap(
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
      onLongPress: onLongPress == null ? null : (_, p) => onLongPress!(p),
      onMapReady: onReady,
      onPositionChanged: (_, byHand) {
        if (byHand) onMoved?.call();
      },
    ),
    children: [
      TileLayer(
        urlTemplate: tileUrl,
        maxNativeZoom: 19,
        // flutter_map keeps the tiles in its own cache, as OpenStreetMap asks.
        tileProvider: NetworkTileProvider(
          headers: kIsWeb ? null : {'User-Agent': userAgent},
        ),
      ),
      if (route.length > 1)
        PolylineLayer(polylines: [_line(route, routeColor)]),
      if (track.length > 1)
        PolylineLayer(polylines: [_line(track, trackColor)]),
      MarkerLayer(
        markers: [
          if (start case final p?)
            _pin(p, Icons.trip_origin, const Color(0xFF008A17)),
          if (destination case final p?)
            _pin(p, Icons.location_on, const Color(0xFFC62828)),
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
