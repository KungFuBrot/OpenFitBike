import '../language.dart';
import '../models.dart';

/// Names of the sources the app fills with its own shapes.
abstract final class MapSource {
  static const route = 'own-route';
  static const track = 'own-track';

  /// The newest part of the way, which changes every second.
  static const trackEnd = 'own-track-end';
  static const places = 'own-places';
  static const position = 'own-position';
  static const all = [route, track, trackEnd, places, position];
}

const Map<String, Object?> emptyShapes = {
  'type': 'FeatureCollection',
  'features': <Object?>[],
};

/// Shown while there is neither a stored style nor internet: no streets, but
/// the way and the position are still there.
Map<String, Object?> plainStyle({required bool dark}) => {
  'version': 8,
  'sources': <String, Object?>{},
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': dark ? '#1b1f1e' : '#e8e8e4'},
    },
  ],
};

/// Prepares a style from OpenFreeMap: German names, highlighted ways for the
/// [sport], and the layers for route, way and markers.
Map<String, Object?> prepareStyle(
  Map<String, Object?> base, {
  required bool dark,
  required Sport sport,
  required String routeColor,
  required String trackColor,
}) {
  final layers = [
    for (final layer in base['layers']! as List)
      _withOwnNames(
        dark
            ? _readable((layer as Map).cast<String, Object?>())
            : (layer as Map).cast<String, Object?>(),
      ),
  ];
  // Below the names, but above the streets. In the dark style the names of
  // lakes come before the streets, so they do not count.
  final firstName = layers.indexWhere(
    (l) =>
        l['type'] == 'symbol' &&
        !('${l['id']}'.startsWith('water')) &&
        '${(l['layout'] as Map?)?['text-field']}'.contains('name'),
  );
  final hasStreets = (base['sources']! as Map).containsKey('openmaptiles');
  final below = [
    if (hasStreets) _ways(sport, dark: dark),
    ..._line(MapSource.route, routeColor, parts: true),
    _arrows(MapSource.route),
    ..._line(MapSource.track, trackColor),
    ..._line(MapSource.trackEnd, trackColor),
  ];
  layers.insertAll(firstName < 0 ? layers.length : firstName, below);
  layers.addAll([
    _icons(MapSource.places, turning: false),
    _icons(MapSource.position, turning: true),
  ]);
  return {
    ...base,
    'sources': {
      ...(base['sources']! as Map).cast<String, Object?>(),
      for (final id in MapSource.all)
        id: {'type': 'geojson', 'data': emptyShapes},
    },
    'layers': layers,
  };
}

/// The dark style is nearly black, and outdoors nobody could tell water from
/// parks and streets. These colours lift it.
const _nightColors = {
  'background': '#1d2425',
  'water': '#1b3f55',
  'waterway': '#245069',
  'landcover_wood': '#22392c',
  'landuse_park': '#254030',
  'landuse_residential': '#222a2b',
  'building': '#2b3435',
  'highway_path': '#556365',
  'highway_minor': '#435052',
  'highway_major_casing': '#2a3334',
  'highway_major_inner': '#5d6b6d',
  'highway_major_subtle': '#4d5a5c',
  'highway_motorway_casing': '#2a3334',
  'highway_motorway_inner': '#8a7444',
  'highway_motorway_subtle': '#6f5f3b',
  'railway': '#4a4f55',
  'railway_minor': '#444a50',
  'railway_transit': '#444a50',
  'water_name': '#8fbdd4',
  'highway_name_other': '#b4c0c0',
  'highway_name_motorway': '#d8c79a',
};

Map<String, Object?> _readable(Map<String, Object?> layer) {
  final id = '${layer['id']}';
  final color =
      _nightColors[id] ?? (id.startsWith('place_') ? '#d5dedd' : null);
  final key = switch (layer['type']) {
    'background' => 'background-color',
    'fill' => 'fill-color',
    'line' => 'line-color',
    'symbol' => 'text-color',
    _ => null,
  };
  if (color == null || key == null) return layer;
  return {
    ...layer,
    'paint': {
      ...?(layer['paint'] as Map?)?.cast<String, Object?>(),
      key: color,
      if (key == 'text-color') 'text-halo-color': '#141a1b',
    },
  };
}

/// The styles prefer English names. The app takes those of its own language.
Map<String, Object?> _withOwnNames(Map<String, Object?> layer) {
  final layout = layer['layout'];
  if (layout is! Map || !'${layout['text-field']}'.contains('name_en')) {
    return layer;
  }
  return {
    ...layer,
    'layout': {
      ...layout,
      'text-field': [
        'coalesce',
        ['get', 'name:${language.code}'],
        ['get', 'name:latin'],
        ['get', 'name'],
      ],
    },
  };
}

/// Cycle paths, or footpaths and trails, in a colour of their own.
Map<String, Object?> _ways(Sport sport, {required bool dark}) => {
  'id': 'own-ways',
  'type': 'line',
  'source': 'openmaptiles',
  'source-layer': 'transportation',
  'minzoom': 11,
  'filter': sport == Sport.cycling
      ? [
          'any',
          [
            '==',
            ['get', 'subclass'],
            'cycleway',
          ],
          [
            '==',
            ['get', 'bicycle'],
            'designated',
          ],
        ]
      : [
          'in',
          ['get', 'subclass'],
          [
            'literal',
            ['path', 'footway', 'bridleway', 'steps', 'track', 'pedestrian'],
          ],
        ],
  'layout': {'line-cap': 'round', 'line-join': 'round'},
  'paint': {
    'line-color': switch ((sport, dark)) {
      (Sport.cycling, false) => '#00897b',
      (Sport.cycling, true) => '#4db6ac',
      (Sport.hiking, false) => '#a1632f',
      (Sport.hiking, true) => '#d7a26b',
    },
    'line-opacity': 0.75,
    'line-width': [
      'interpolate',
      ['linear'],
      ['zoom'],
      11,
      0.6,
      14,
      1.6,
      18,
      4,
    ],
    if (sport == Sport.hiking) 'line-dasharray': [2, 1.2],
  },
};

/// With [parts], the coloured pieces of `routeShapes` lie on top of the whole
/// line.
List<Map<String, Object?>> _line(
  String source,
  String color, {
  bool parts = false,
}) => [
  for (final (part, color, width) in [
    ('edge', '#ffffff', 9.0),
    ('line', color, 5.5),
    if (parts) ('part', ['get', 'color'], 5.5),
  ])
    {
      'id': '$source-$part',
      'type': 'line',
      'source': source,
      if (parts)
        'filter': part == 'part'
            ? ['has', 'color']
            : [
                '!',
                ['has', 'color'],
              ],
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {'line-color': color, 'line-width': width},
    },
];

/// Small arrows show which way a route goes, which helps on a round trip.
Map<String, Object?> _arrows(String source) => {
  'id': '$source-arrows',
  'type': 'symbol',
  'source': source,
  'minzoom': 12,
  'filter': [
    '!',
    ['has', 'color'],
  ],
  'layout': {
    'symbol-placement': 'line',
    'symbol-spacing': 90,
    'icon-image': 'arrow',
    'icon-rotation-alignment': 'map',
    'icon-allow-overlap': true,
    'icon-ignore-placement': true,
  },
};

Map<String, Object?> _icons(String source, {required bool turning}) => {
  'id': '$source-icons',
  'type': 'symbol',
  'source': source,
  'layout': {
    'icon-image': ['get', 'icon'],
    'icon-anchor': ['get', 'anchor'],
    'icon-allow-overlap': true,
    'icon-ignore-placement': true,
    if (turning) ...{
      'icon-rotate': ['get', 'heading'],
      'icon-rotation-alignment': 'map',
    },
  },
};

Map<String, Object?> lineShape(
  List<(double, double)> latLon, {
  List<(List<(double, double)>, String)> parts = const [],
  Set<int> breaks = const {},
}) => latLon.length < 2
    ? emptyShapes
    : {
        'type': 'FeatureCollection',
        'features': [
          for (final part in splitAfter(latLon, breaks))
            if (part.length > 1) _lineFeature(part, null),
          for (final (points, color) in parts)
            if (points.length > 1) _lineFeature(points, color),
        ],
      };

Map<String, Object?> _lineFeature(
  List<(double, double)> latLon,
  String? color,
) => {
  'type': 'Feature',
  'properties': {'color': ?color},
  'geometry': {
    'type': 'LineString',
    'coordinates': [
      for (final (lat, lon) in latLon) [lon, lat],
    ],
  },
};

Map<String, Object?> pointShapes(
  Iterable<
    ({double lat, double lon, String icon, String anchor, double heading})
  >
  points,
) => {
  'type': 'FeatureCollection',
  'features': [
    for (final p in points)
      {
        'type': 'Feature',
        'properties': {
          'icon': p.icon,
          'anchor': p.anchor,
          'heading': p.heading,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [p.lon, p.lat],
        },
      },
  ],
};
