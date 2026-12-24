import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../logic/given_tour.dart';
import '../models.dart';
import 'routing.dart';

/// A signposted way from OpenStreetMap, before its line is loaded.
class SignedWay {
  const SignedWay({
    required this.id,
    required this.name,
    required this.sport,
    required this.length,
    this.detail = '',
    this.isLoop = false,
    this.isLongDistance = false,
    this.isMountainBike = false,
  });
  final int id;
  final String name;
  final Sport sport;

  /// Metres of all its parts, so with side trips it is more than the way.
  final double length;

  /// Where it goes, when the name does not tell.
  final String detail;
  final bool isLoop;
  final bool isLongDistance;
  final bool isMountainBike;
}

/// Finds signposted ways for cycling and hiking with Overpass, the query
/// service of OpenStreetMap.
class TourFinder {
  TourFinder({
    http.Client? client,
    this.retryPause = const Duration(seconds: 1),
  }) : _client = client ?? http.Client();
  final http.Client _client;
  final Duration retryPause;

  /// Answers of this run of the app. A second look needs no second request.
  final _answers = <String, List>{};

  /// Ways that come closer than [radius] metres to [position], short ones
  /// first.
  Future<List<SignedWay>> near(
    LatLng position,
    Sport sport, {
    required int radius,
  }) async {
    final kinds = switch (sport) {
      Sport.cycling => 'bicycle|mtb',
      Sport.hiking => 'hiking|foot',
    };
    // Rounded: the exact position is not needed to find ways around it.
    final lat = position.latitude.toStringAsFixed(2);
    final lon = position.longitude.toStringAsFixed(2);
    final elements = await _ask(
      'relation[type=route][route~"^($kinds)\$"](around:$radius,$lat,$lon)'
      '->.all;'
      'foreach.all->.r('
      'way(r.r)->.w;.r out tags;make length metres=w.sum(length());out;'
      ');',
    );
    return parseWays(elements, sport);
  }

  /// Loads the line of a way. Throws a [RoutingException] when there is none.
  Future<GivenTour> load(SignedWay way) async {
    final elements = await _ask('relation(${way.id});out geom;');
    final members = elements.isEmpty
        ? const []
        : (elements.first as Map)['members'] as List? ?? const [];
    final tour = stitch(parseLines(members), name: way.name, sport: way.sport);
    if (tour == null) {
      throw const RoutingException(
        'Das ist ein Wegenetz und keine einzelne Tour.',
      );
    }
    return tour;
  }

  // Browsers do not let pages set this header.
  static const _headers = kIsWeb
      ? <String, String>{}
      : {'User-Agent': userAgent};

  /// Pauses before each attempt and seconds to wait for its answer. A busy
  /// server asks to try again, with a longer pause each time. Some requests
  /// wait in its queue for up to 50 seconds while the next one is answered at
  /// once, so the first ones get little time. In between the second server gets
  /// its chance.
  static final _attempts = [
    (0, 8, overpassUrls.first),
    (1, 8, overpassUrls.first),
    (1, 10, overpassUrls.last),
    (2, 10, overpassUrls.first),
    (2, 10, overpassUrls.last),
    (4, 55, overpassUrls.first),
  ];

  Future<List> _ask(String query) async {
    if (_answers[query] case final known?) return known;
    var offline = 0;
    for (final (pauses, seconds, url) in _attempts) {
      if (pauses > 0) await Future<void>.delayed(retryPause * pauses);
      try {
        final response = await _client
            .post(
              url,
              headers: _headers,
              // Requests with small limits are served earlier.
              body: {'data': '[out:json][timeout:15][maxsize:67108864];$query'},
            )
            .timeout(Duration(seconds: seconds));
        offline = 0;
        if (response.statusCode != 200) continue;
        final json =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        // Too much work is reported here, with status 200 and half a result.
        if (json['remark'] != null) continue;
        final elements = json['elements'] as List;
        if (_answers.length >= 20) _answers.remove(_answers.keys.first);
        return _answers[query] = elements;
      } on TimeoutException {
        offline = 0;
      } on FormatException {
        offline = 0;
      } on Exception {
        // Not worth more attempts when there is no internet.
        if (++offline == 2) break;
      }
    }
    throw RoutingException(
      offline == 2
          ? 'Keine Internetverbindung.'
          : 'Der Dienst für Touren ist gerade überlastet. '
                'Bitte versuche es gleich noch einmal.',
    );
  }
}

final _net = RegExp('(wege|rad|verkehrs)netz');

/// Reads pairs of a way and its length.
List<SignedWay> parseWays(List elements, Sport sport) {
  final result = <SignedWay>[];
  // Shorter ones are links between other ways.
  final shortest = sport == Sport.cycling ? 3000 : 1000;
  Map<String, dynamic>? way;
  for (final element in elements.cast<Map<String, dynamic>>()) {
    if (element['type'] == 'relation') {
      way = element;
      continue;
    }
    final tags = way?['tags'] as Map<String, dynamic>? ?? const {};
    final length = double.tryParse('${(element['tags'] as Map)['metres']}');
    final id = way?['id'] as int?;
    way = null;
    if (id == null || length == null || length < shortest) continue;
    if (tags['state'] == 'proposed' ||
        '${tags['network:type']}'.contains('node_network')) {
      continue;
    }
    final String? ref = tags['ref'];
    final from = tags['from'] as String? ?? '';
    final to = tags['to'] as String? ?? '';
    final ends = [from, to].where((e) => e.isNotEmpty).toSet().join(' – ');
    final name =
        tags['name'] as String? ??
        (ref != null
            ? 'Weg $ref'
            : ends.isEmpty
            ? null
            : ends);
    // A net of ways is no tour.
    if (name == null || name.toLowerCase().contains(_net)) continue;
    result.add(
      SignedWay(
        id: id,
        name: name,
        sport: sport,
        length: length,
        detail: ends.isEmpty || name.contains(from) && name.contains(to)
            ? ''
            : ends,
        isLoop: tags['roundtrip'] == 'yes',
        isLongDistance: const {
          'icn',
          'ncn',
          'iwn',
          'nwn',
        }.contains(tags['network']),
        isMountainBike: tags['route'] == 'mtb',
      ),
    );
  }
  return result..sort((a, b) => a.length.compareTo(b.length));
}

/// The lines of the main way, without side trips, variants and the way back
/// where that is another one.
List<List<LatLng>> parseLines(List members) => [
  for (final m in members.cast<Map<String, dynamic>>())
    if (m['type'] == 'way' &&
        const {'', 'main', 'forward', 'route'}.contains(m['role'] ?? ''))
      [
        for (final p in m['geometry'] as List? ?? const [])
          if (p != null)
            LatLng((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()),
      ],
];
