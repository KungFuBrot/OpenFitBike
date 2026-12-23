import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../data/tour_store.dart';
import '../logic/route_tracker.dart';
import '../models.dart';

class RoutingException implements Exception {
  const RoutingException(this.message);
  final String message;
}

/// Finds places and routes. Both services use OpenStreetMap data.
class RoutingService {
  RoutingService({
    http.Client? client,
    this.retryPause = const Duration(seconds: 2),
  }) : _client = client ?? http.Client();
  final http.Client _client;
  final Duration retryPause;

  // Browsers do not let pages set this header.
  static const _headers = kIsWeb
      ? <String, String>{}
      : {'User-Agent': userAgent};

  Future<List<Place>> search(String text, {LatLng? near}) async {
    final body = await _get(
      photonUrl.replace(
        queryParameters: {
          'q': text,
          'lang': 'de',
          'limit': '6',
          if (near != null) ...{
            // Rounded: the exact position is not needed to rank places.
            'lat': near.latitude.toStringAsFixed(2),
            'lon': near.longitude.toStringAsFixed(2),
          },
        },
      ),
    );
    return parsePlaces(body);
  }

  /// Calculates a route that passes [vias] in their order.
  ///
  /// By bike: without [preferPaths] it takes the faster way. With it, no single
  /// BRouter profile is best everywhere, so two are asked and the better
  /// answer wins.
  Future<PlannedRoute> route(
    Place start,
    Place destination, {
    required bool preferPaths,
    List<Place> vias = const [],
    Sport sport = Sport.cycling,
  }) async {
    String point(Place p) =>
        '${p.position.longitude.toStringAsFixed(6)},'
        '${p.position.latitude.toStringAsFixed(6)}';
    Future<PlannedRoute> ask(Map<String, String> profile) async => parseRoute(
      await _get(
        brouterUrl.replace(
          queryParameters: {
            'lonlats': [start, ...vias, destination].map(point).join('|'),
            ...profile,
            'alternativeidx': '0',
            'format': 'geojson',
            'timode': '2',
          },
        ),
      ),
      start: start,
      destination: destination,
      preferPaths: preferPaths,
      vias: vias,
      sport: sport,
    );
    if (sport == Sport.hiking) {
      return ask({
        'profile': 'hiking-mountain',
        // Nothing harder than T2, "mountain hiking": no exposed paths that
        // need hands or alpine experience.
        'profile:SAC_scale_limit': '2',
        if (preferPaths) 'profile:path_preference': '20',
      });
    }
    if (!preferPaths) return ask({'profile': 'fastbike'});

    RoutingException? problem;
    final routes = <PlannedRoute>[];
    Future<void> tryProfile(Map<String, String> profile) async {
      try {
        routes.add(await ask(profile));
      } on RoutingException catch (e) {
        problem = e;
      }
    }

    await Future.wait([
      tryProfile({'profile': 'trekking'}),
      tryProfile({'profile': 'trekking', 'profile:consider_traffic': '1'}),
    ]);
    // One of the two answers is enough.
    if (routes.isEmpty) throw problem!;
    return mostBikeFriendly(routes);
  }

  Future<String> _get(Uri url, {bool retry = true}) async {
    final http.Response response;
    try {
      response = await _client
          .get(url, headers: _headers)
          .timeout(networkTimeout);
    } on TimeoutException {
      throw const RoutingException('Der Dienst antwortet nicht.');
    } catch (_) {
      throw const RoutingException('Keine Internetverbindung.');
    }
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode == 200) return body;
    if (body.contains('not mapped')) {
      throw const RoutingException(
        'Ein Punkt der Route liegt nicht an einem Weg. '
        'Bitte etwas verschieben.',
      );
    }
    if (body.contains('no track found') || body.contains('island')) {
      throw const RoutingException(
        'Zwischen diesen Punkten gibt es keinen Weg.',
      );
    }
    // Measured on brouter.de: only very long routes get this answer.
    if (response.statusCode == 403) {
      throw const RoutingException(
        'Der Dienst lehnt die Route ab. Vermutlich ist sie zu lang.',
      );
    }
    // BRouter cancels requests with status 400 when it is busy. The same
    // request usually works right after that.
    if (retry && response.statusCode != 429) {
      await Future<void>.delayed(retryPause);
      return _get(url, retry: false);
    }
    throw const RoutingException(
      'Der Dienst ist gerade überlastet. Bitte später noch einmal versuchen.',
    );
  }
}

List<Place> parsePlaces(String body) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  final places = <Place>[];
  for (final feature in json['features'] as List) {
    final p = feature['properties'] as Map<String, dynamic>;
    final c = feature['geometry']['coordinates'] as List;
    final street = [
      p['street'],
      p['housenumber'],
    ].whereType<String>().join(' ');
    final town = [
      p['postcode'],
      p['city'] ?? p['county'],
    ].whereType<String>().join(' ');
    final name = p['name'] as String? ?? street;
    if (name.isEmpty) continue;
    final detail = {
      if (street.isNotEmpty && street != name) street,
      if (town.isNotEmpty && town != name) town,
      if (p['country'] case final String country) country,
    };
    places.add(
      Place(
        name,
        LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
        detail: detail.join(', '),
      ),
    );
  }
  return places;
}

/// The route with much cycle path, little main road and no long detour. A main
/// road counts double, because it spoils a ride more than a quiet street does.
PlannedRoute mostBikeFriendly(List<PlannedRoute> routes) {
  final shortest = routes.map((r) => r.distance).reduce(min);
  double score(PlannedRoute r) =>
      r.pathShare -
      2 * r.busyShare -
      (shortest == 0 ? 0 : r.distance / shortest - 1);
  return routes.reduce((a, b) => score(b) > score(a) ? b : a);
}

/// BRouter's numbers for turn instructions.
const _turnKinds = {
  2: TurnKind.left,
  3: TurnKind.slightLeft,
  4: TurnKind.sharpLeft,
  5: TurnKind.right,
  6: TurnKind.slightRight,
  7: TurnKind.sharpRight,
  8: TurnKind.keepLeft,
  9: TurnKind.keepRight,
  10: TurnKind.uTurn,
  11: TurnKind.uTurn,
  13: TurnKind.roundabout,
  14: TurnKind.roundabout,
  15: TurnKind.uTurn,
  17: TurnKind.keepLeft,
  18: TurnKind.keepRight,
};

PlannedRoute parseRoute(
  String body, {
  required Place start,
  required Place destination,
  required bool preferPaths,
  List<Place> vias = const [],
  Sport sport = Sport.cycling,
}) {
  final Map<String, dynamic> feature;
  try {
    feature =
        ((jsonDecode(body) as Map<String, dynamic>)['features'] as List).first
            as Map<String, dynamic>;
  } catch (_) {
    throw const RoutingException('Der Routendienst hat keine Route geliefert.');
  }
  final p = feature['properties'] as Map<String, dynamic>;
  final points = [
    for (final c in feature['geometry']['coordinates'] as List)
      LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
  ];
  if (points.length < 2) {
    throw const RoutingException('Start und Ziel liegen zu nah beieinander.');
  }
  double number(String key) => double.tryParse('${p[key]}') ?? 0;
  final up = number('filtered ascend');
  final messages = p['messages'] as List? ?? const [];
  return PlannedRoute(
    id: newId(),
    name: PlannedRoute.nameFor(start, vias, destination),
    sport: sport,
    created: DateTime.now(),
    start: start,
    destination: destination,
    points: points,
    turns: [
      for (final hint in p['voicehints'] as List? ?? const [])
        if (_turnKinds[hint[1]] case final kind?)
          if (hint[0] as int < points.length)
            Turn(hint[0] as int, kind, roundaboutExit: (hint[2] as int).abs()),
    ],
    distance: number('track-length'),
    // BRouter's walking times are optimistic, so the app uses its own.
    duration: sport == Sport.hiking
        ? hikingTime(
            distance: number('track-length'),
            up: up,
            down: up - number('plain-ascend'),
          )
        : Duration(seconds: number('total-time').round()),
    ascent: up,
    pathShare: _share(
      messages,
      sport == Sport.hiking ? isFootpath : isCycleway,
    ),
    busyShare: _share(
      messages,
      sport == Sport.hiking ? isRoadWithoutSidewalk : isBusyRoad,
    ),
    preferPaths: preferPaths,
    vias: locateVias(points, vias),
  );
}

/// Part of the distance on ways that match [test].
double _share(List messages, bool Function(String wayTags) test) {
  if (messages.length < 2) return 0;
  final header = messages.first as List;
  final distance = header.indexOf('Distance');
  final tags = header.indexOf('WayTags');
  if (distance < 0 || tags < 0) return 0;
  var total = 0;
  var matching = 0;
  for (final row in messages.skip(1)) {
    final metres = int.tryParse('${row[distance]}') ?? 0;
    total += metres;
    if (test('${row[tags]}')) matching += metres;
  }
  return total == 0 ? 0 : matching / total;
}

/// Whether OpenStreetMap way tags describe a way meant for bikes: a cycle path
/// or lane, a bicycle street, or a path signposted for cycling.
bool isCycleway(String wayTags) {
  const lanes = {
    'lane',
    'track',
    'opposite_lane',
    'opposite_track',
    'share_busway',
  };
  for (final tag in wayTags.split(' ')) {
    final at = tag.indexOf('=');
    if (at < 0) continue;
    final key = tag.substring(0, at);
    final value = tag.substring(at + 1);
    if (tag == 'highway=cycleway' ||
        tag == 'bicycle_road=yes' ||
        tag == 'cyclestreet=yes' ||
        tag == 'bicycle=designated') {
      return true;
    }
    final isLaneKey =
        key == 'cycleway' ||
        key == 'cycleway:left' ||
        key == 'cycleway:right' ||
        key == 'cycleway:both';
    if (isLaneKey && lanes.contains(value)) return true;
  }
  return false;
}

const _mainRoads = {
  'highway=trunk',
  'highway=trunk_link',
  'highway=primary',
  'highway=primary_link',
  'highway=secondary',
  'highway=secondary_link',
  'highway=tertiary',
  'highway=tertiary_link',
};

/// Whether the way is a main road without a path or lane for bikes.
bool isBusyRoad(String wayTags) =>
    wayTags.split(' ').any(_mainRoads.contains) && !isCycleway(wayTags);

/// Whether the way is a trail or another way away from cars.
bool isFootpath(String wayTags) {
  const paths = {
    'highway=path',
    'highway=track',
    'highway=footway',
    'highway=bridleway',
    'highway=steps',
    'highway=pedestrian',
  };
  return wayTags.split(' ').any(paths.contains);
}

/// Whether the way is a main road where walkers have no way of their own.
bool isRoadWithoutSidewalk(String wayTags) {
  const beside = {
    'sidewalk=both',
    'sidewalk=left',
    'sidewalk=right',
    'sidewalk=yes',
    'foot=use_sidepath',
    'foot=designated',
  };
  final tags = wayTags.split(' ');
  return tags.any(_mainRoads.contains) && !tags.any(beside.contains);
}

/// Walking time after the German standard DIN 33466: 4 km/h on the flat, 300 m
/// up or 500 m down per hour. The smaller of both times counts half. Without
/// breaks. Distances in metres.
Duration hikingTime({
  required double distance,
  required double up,
  required double down,
}) {
  final flat = distance / 4000;
  final climb = max(up, 0) / 300 + max(down, 0) / 500;
  return Duration(
    seconds: ((max(flat, climb) + min(flat, climb) / 2) * 3600).round(),
  );
}
