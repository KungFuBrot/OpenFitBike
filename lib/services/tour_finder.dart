import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../language.dart';
import '../logic/given_tour.dart';
import '../logic/stitch.dart';
import '../models.dart';
import 'routing.dart';

/// A signposted way from OpenStreetMap, before its line is loaded.
class SignedWay {
  const SignedWay({
    required this.id,
    required this.name,
    required this.sport,
    required this.length,
    required this.facts,
    this.detail = '',
    this.isLoop = false,
    this.isLongDistance = false,
    this.isMountainBike = false,
  });

  /// The number of the relation.
  final int id;
  final String name;
  final Sport sport;

  /// Metres of all its parts, so with side trips it is more than the way.
  final double length;
  final WayFacts facts;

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
    final parts = parseParts(members);
    final job = (parts, way.name, way.sport);
    // The longest ways would hold up the display for a moment.
    final tour = parts.length > 400 ? await compute(_join, job) : _join(job);
    if (tour == null) {
      throw RoutingException(
        tr(
          'Das ist ein Wegenetz und keine einzelne Tour.',
          'This is a network of routes and not a single tour.',
        ),
      );
    }
    return tour.withFacts(way.facts);
  }

  // Browsers do not let pages set this header.
  static const _headers = kIsWeb
      ? <String, String>{}
      : {'User-Agent': userAgent};

  /// Pauses before each attempt. A busy server asks to try again, with a
  /// longer pause each time. In between the second server gets its chance.
  static final _attempts = [
    (0, overpassUrls.first),
    (1, overpassUrls.first),
    (1, overpassUrls.last),
    (2, overpassUrls.first),
    (2, overpassUrls.last),
    (4, overpassUrls.first),
  ];

  /// A server refuses at once, or it lets the request wait for up to a minute.
  /// Then the next attempt starts next to it, and the first answer wins.
  static const _patience = Duration(seconds: 8);

  Future<List> _ask(String query) async {
    if (_answers[query] case final known?) return known;
    final answer = Completer<List>();
    final answered = answer.future.then<void>((_) {});
    final running = <Future<void>>[];
    var offline = 0;

    Future<void> attempt(Uri url) async {
      try {
        final elements = await _post(url, query);
        if (elements != null && !answer.isCompleted) answer.complete(elements);
      } on TimeoutException {
        return;
      } on FormatException {
        return;
      } on Exception {
        offline++;
      }
    }

    for (final (pauses, url) in _attempts) {
      if (pauses > 0) {
        await answered.timeout(retryPause * pauses, onTimeout: () {});
      }
      if (answer.isCompleted) break;
      final next = attempt(url);
      running.add(next);
      await Future.any<void>([next, answered])
          .timeout(_patience, onTimeout: () {});
      // Not worth more attempts when there is no internet.
      if (answer.isCompleted || offline == 2) break;
    }
    await Future.any([answer.future, Future.wait(running)]);
    if (answer.isCompleted) {
      if (_answers.length >= 20) _answers.remove(_answers.keys.first);
      return _answers[query] = await answer.future;
    }
    throw RoutingException(
      offline == 2
          ? tr('Keine Internetverbindung.', 'No internet connection.')
          : tr(
              'Der Dienst für Touren ist gerade überlastet. '
                  'Bitte versuche es gleich noch einmal.',
              'The service for tours is overloaded right now. Please try '
                  'again in a moment.',
            ),
    );
  }

  /// Null when the server has no time.
  Future<List?> _post(Uri url, String query) async {
    final response = await _client
        .post(
          url,
          headers: _headers,
          // Requests with small limits are served earlier.
          body: {'data': '[out:json][timeout:15][maxsize:67108864];$query'},
        )
        .timeout(const Duration(seconds: 65));
    if (response.statusCode != 200) return null;
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    // Too much work is reported here, with status 200 and half a result.
    return json['remark'] == null ? json['elements'] as List : null;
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
            ? tr('Weg $ref', 'Route $ref')
            : ends.isEmpty
            ? null
            : ends);
    // A net of ways is no tour.
    if (name == null || name.toLowerCase().contains(_net)) continue;
    final facts = WayFacts.fromTags(id, tags);
    result.add(
      SignedWay(
        id: id,
        name: name,
        sport: sport,
        length: length,
        facts: facts,
        detail: ends.isEmpty
            // Often a short list of the places on the way.
            ? (facts.text.length <= 80 ? facts.text : '')
            : name.contains(from) && name.contains(to)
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

GivenTour? _join((List<WayPart>, String, Sport) job) =>
    stitch(job.$1, name: job.$2, sport: job.$3);

/// The parts of the main way, without side trips and variants. `forward` and
/// `backward` are parts for one direction only, seen from how they are drawn.
List<WayPart> parseParts(List members) => [
  for (final m in members.cast<Map<String, dynamic>>())
    if (m['type'] == 'way' &&
        const {
          '',
          'main',
          'route',
          'forward',
          'backward',
        }.contains(m['role'] ?? ''))
      _part(m['geometry'] as List? ?? const [], m['role'] as String? ?? ''),
];

WayPart _part(List geometry, String role) {
  final points = [
    for (final p in geometry)
      if (p != null)
        LatLng((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()),
  ];
  return (
    points: role == 'backward' ? points.reversed.toList() : points,
    oneWay: role == 'forward' || role == 'backward',
  );
}
