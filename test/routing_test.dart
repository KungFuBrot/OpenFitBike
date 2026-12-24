import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:openfitbike/controllers/navigation_controller.dart';
import 'package:openfitbike/logic/given_tour.dart';
import 'package:openfitbike/logic/route_tracker.dart';
import 'package:openfitbike/logic/ways.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/routing.dart';

import 'helpers.dart';

const start = Place('Start', LatLng(52.5163, 13.3777));
const destination = Place('Ziel', LatLng(52.54, 13.44));

PlannedRoute straight(
  List<LatLng> points, [
  List<Turn> turns = const [],
  List<Via> vias = const [],
]) => PlannedRoute(
  id: 'r',
  name: 'r',
  sport: Sport.cycling,
  created: t0,
  start: start,
  destination: destination,
  points: points,
  turns: turns,
  distance: 0,
  duration: const Duration(minutes: 10),
  ascent: 0,
  pathShare: 0,
  busyShare: 0,
  preferPaths: true,
  vias: vias,
);

LatLng metres(double north, [double east = 0]) =>
    LatLng(52 + north / 111195.08, 13 + east / (111195.08 * 0.6156614753));

void main() {
  // For the vibration before a turn.
  TestWidgetsFlutterBinding.ensureInitialized();
  final fixture = File('test/fixtures/brouter_route.json').readAsStringSync();

  group('BRouter', () {
    test('reads a real answer', () {
      final route = parseRoute(
        fixture,
        start: start,
        destination: destination,
        preferPaths: true,
      );
      expect(route.points.length, 298);
      expect(route.distance, 6152);
      expect(route.duration, const Duration(seconds: 1096));
      expect(route.pathShare, inInclusiveRange(0.3, 0.95));
      expect(route.turns, isNotEmpty);
      expect(route.turns.first.kind, TurnKind.left);
      final copy = PlannedRoute.fromJson(route.toJson());
      expect(copy.points, route.points);
      expect(copy.turns.length, route.turns.length);
      expect(copy.destination.name, 'Ziel');
      expect(route.name, 'Start – Ziel');
    });

    test('passes places in between', () async {
      late Uri request;
      final service = RoutingService(
        client: MockClient((r) async {
          request = r.url;
          return http.Response(fixture, 200);
        }),
      );
      final plain = parseRoute(
        fixture,
        start: start,
        destination: destination,
        preferPaths: false,
      );
      final vias = [
        Place('A', plain.points[60]),
        Place('B', plain.points[200]),
      ];
      final route = await service.route(
        start,
        destination,
        preferPaths: false,
        vias: vias,
      );
      expect(request.queryParameters['lonlats']!.split('|').length, 4);
      expect(route.name, 'Start – Ziel über A, B');
      expect(route.vias.map((v) => v.place.name), ['A', 'B']);
      expect(route.vias[0].pointIndex, inInclusiveRange(55, 60));
      expect(route.vias[1].pointIndex, inInclusiveRange(195, 200));
      final json = route.toJson();
      expect(PlannedRoute.fromJson(json).vias[1].place.name, 'B');
      // Routes saved by version 1.0.
      expect(PlannedRoute.fromJson(json..remove('vias')).vias, isEmpty);

      final round = await service.route(
        start,
        start,
        preferPaths: false,
        vias: [vias.first],
      );
      expect(round.isRoundTrip, isTrue);
      expect(round.name, 'Rundtour ab Start über A');
      expect(round.tourName, 'Rundtour über A');
    });

    http.Response takesProfile(String id) =>
        http.Response('{"profileid": "$id"}', 200);

    test('cycle paths and ground follow the app\'s own rules', () async {
      final requests = <http.Request>[];
      final service = RoutingService(
        client: MockClient((r) async {
          requests.add(r);
          return r.method == 'POST'
              ? takesProfile('custom_1')
              : http.Response(fixture, 200);
        }),
        loadProfile: () async => 'rules',
      );
      Future<PlannedRoute> plan(BikeKind bike, {bool preferPaths = true}) =>
          service.route(
            start,
            destination,
            preferPaths: preferPaths,
            bike: bike,
          );
      final route = await plan(BikeKind.road);
      await plan(BikeKind.mountain);
      await plan(BikeKind.road, preferPaths: false);
      expect(requests.first.body, 'rules');
      // Handed over once, used twice.
      expect(requests.map((r) => r.url.queryParameters['profile']), [
        null,
        'custom_1',
        'custom_1',
        'fastbike',
      ]);
      double rough(int i) => double.parse(
        requests[i].url.queryParameters['profile:ground_rough']!,
      );
      expect(rough(1), greaterThan(rough(2)));
      expect(
        requests[1].url.queryParameters['lonlats'],
        '13.377700,52.516300|13.440000,52.540000',
      );
      expect(route.bike, BikeKind.road);
      expect(PlannedRoute.fromJson(route.toJson()).bike, BikeKind.road);
    });

    test('hands the rules over again when BRouter forgot them', () async {
      var uploads = 0;
      final service = RoutingService(
        client: MockClient((r) async {
          if (r.method == 'POST') return takesProfile('custom_${++uploads}');
          return r.url.queryParameters['profile'] == 'custom_1'
              ? http.Response('', 500)
              : http.Response(fixture, 200);
        }),
        loadProfile: () async => 'rules',
        retryPause: Duration.zero,
      );
      final route = await service.route(start, destination, preferPaths: true);
      expect(route.points, isNotEmpty);
      expect(uploads, 2);
    });

    test('uses the standard profiles when BRouter refuses the rules', () async {
      final requests = <Uri>[];
      final service = RoutingService(
        client: MockClient((r) async {
          if (r.method == 'POST') {
            return http.Response('{"profileid": "x", "error": "oops"}', 200);
          }
          requests.add(r.url);
          return http.Response(fixture, 200);
        }),
        loadProfile: () async => 'rules',
      );
      await service.route(start, destination, preferPaths: true);
      expect(requests.map((r) => r.queryParameters['profile']), [
        'trekking',
        'trekking',
      ]);
      expect(requests[1].queryParameters['profile:consider_traffic'], '1');
    });

    test('knows way and ground of every stretch', () {
      final route = parseRoute(
        fixture,
        start: start,
        destination: destination,
        preferPaths: true,
      );
      final sections = route.sections;
      expect(sections.first.from, 0);
      expect(sections.last.to, route.points.length - 1);
      for (var i = 1; i < sections.length; i++) {
        expect(sections[i].from, sections[i - 1].to, reason: 'no gaps');
      }
      expect(
        sections.fold(0, (sum, s) => sum + s.metres),
        closeTo(route.distance, 20),
      );
      double share(Set<WayKind> kinds) =>
          sections
              .where((s) => kinds.contains(s.way))
              .fold(0, (sum, s) => sum + s.metres) /
          route.distance;
      expect(
        share({WayKind.own, WayKind.lane}),
        closeTo(route.pathShare, 0.01),
      );
      expect(share({WayKind.busy}), closeTo(route.busyShare, 0.01));
      final copy = PlannedRoute.fromJson(route.toJson()).sections;
      expect(copy.length, sections.length);
      expect(copy[3].ground, sections[3].ground);
      // Routes saved by version 1.4.
      expect(
        PlannedRoute.fromJson(route.toJson()..remove('sections')).sections,
        isEmpty,
      );
    });

    test('tells ways and ground apart', () {
      WayKind bike(String tags) => wayKind(tags, Sport.cycling);
      expect(bike('highway=cycleway surface=asphalt'), WayKind.own);
      expect(bike('highway=primary cycleway:right=track'), WayKind.own);
      expect(bike('highway=primary cycleway:right=lane'), WayKind.lane);
      expect(bike('highway=path bicycle=designated'), WayKind.own);
      expect(bike('highway=track tracktype=grade2'), WayKind.nature);
      expect(bike('highway=residential'), WayKind.quiet);
      expect(bike('highway=secondary'), WayKind.busy);
      expect(wayKind('highway=track', Sport.hiking), WayKind.own);
      expect(wayKind('highway=tertiary', Sport.hiking), WayKind.busy);
      expect(groundKind('surface=asphalt'), GroundKind.smooth);
      expect(groundKind('surface=sett'), GroundKind.cobbles);
      expect(groundKind('surface=sett smoothness=good'), GroundKind.smooth);
      expect(groundKind('surface=fine_gravel'), GroundKind.fine);
      expect(groundKind('surface=ground'), GroundKind.rough);
      expect(groundKind('highway=track tracktype=grade4'), GroundKind.rough);
      expect(groundKind('highway=residential'), GroundKind.unknown);
    });

    test('hiking has its own profile, paths and walking time', () async {
      final requests = <Uri>[];
      final service = RoutingService(
        client: MockClient((r) async {
          requests.add(r.url);
          return http.Response(fixture, 200);
        }),
      );
      final route = await service.route(
        start,
        destination,
        preferPaths: true,
        sport: Sport.hiking,
      );
      await service.route(
        start,
        destination,
        preferPaths: false,
        sport: Sport.hiking,
      );
      expect(requests.length, 2);
      final [on, off] = [for (final r in requests) r.queryParameters];
      expect(on['profile'], 'hiking-mountain');
      expect(on['profile:path_preference'], '20');
      expect(off.containsKey('profile:path_preference'), isFalse);
      for (final q in [on, off]) {
        expect(q['profile:SAC_scale_limit'], '2', reason: 'no exposed paths');
      }
      expect(route.sport, Sport.hiking);
      // 6.2 km with 12 m up.
      expect(route.duration.inMinutes, inInclusiveRange(92, 95));
      expect(PlannedRoute.fromJson(route.toJson()).sport, Sport.hiking);
    });

    test('walking time follows DIN 33466', () {
      // 8 km take 2 h, 600 m up and 500 m down 3 h: 3 h + half of 2 h.
      expect(
        hikingTime(distance: 8000, up: 600, down: 500),
        const Duration(hours: 4),
      );
      expect(
        hikingTime(distance: 4000, up: 0, down: -1),
        const Duration(hours: 1),
      );
    });

    test('recognises ways for walkers', () {
      expect(isFootpath('highway=path sac_scale=hiking'), isTrue);
      expect(isFootpath('highway=track surface=gravel'), isTrue);
      expect(isFootpath('highway=residential'), isFalse);
      expect(isRoadWithoutSidewalk('highway=secondary'), isTrue);
      expect(isRoadWithoutSidewalk('highway=secondary sidewalk=both'), isFalse);
      expect(isRoadWithoutSidewalk('highway=track'), isFalse);
    });

    test('explains errors', () async {
      Future<void> says(int status, String body, String text) => expectLater(
        RoutingService(
          client: MockClient((_) async => http.Response(body, status)),
          retryPause: Duration.zero,
          loadProfile: () async => throw StateError('none'),
        ).route(start, destination, preferPaths: true),
        throwsA(
          isA<RoutingException>().having(
            (e) => e.message,
            'message',
            contains(text),
          ),
        ),
      );
      await says(
        400,
        'from-position not mapped in existing datafile',
        'nicht an einem Weg',
      );
      await says(503, 'busy', 'überlastet');
      await says(403, 'Please, retry later!', 'zu lang');
      await says(200, 'oops', 'keine Route');
    });

    test('tries again when the server cancels a request', () async {
      var requests = 0;
      final service = RoutingService(
        client: MockClient((_) async {
          requests++;
          return requests == 1
              ? http.Response('operation killed by watchdog', 400)
              : http.Response(fixture, 200);
        }),
        retryPause: Duration.zero,
        loadProfile: () async => throw StateError('none'),
      );
      final route = await service.route(start, destination, preferPaths: true);
      expect(route.points, isNotEmpty);
      expect(requests, 3);
    });

    test('prefers cycle paths over main roads and detours', () {
      PlannedRoute route(double km, double cycleway, double busy) =>
          PlannedRoute.fromJson({
            ...straight([metres(0), metres(1)]).toJson(),
            'distance': km * 1000,
            'cyclewayShare': cycleway,
            'busyShare': busy,
          });
      // Measured with both profiles in Berlin and Hamburg.
      final berlin = [route(4.6, .60, .21), route(5.0, .67, .01)];
      expect(mostBikeFriendly(berlin), berlin[1]);
      final hamburg = [route(9.3, .41, .08), route(10, .29, .05)];
      expect(mostBikeFriendly(hamburg), hamburg[0]);
    });

    test('one answer is enough', () async {
      final service = RoutingService(
        client: MockClient(
          (r) async => r.url.query.contains('traffic')
              ? http.Response('killed', 400)
              : http.Response(fixture, 200),
        ),
        retryPause: Duration.zero,
        loadProfile: () async => throw StateError('none'),
      );
      final route = await service.route(start, destination, preferPaths: true);
      expect(route.distance, 6152);
    });

    test('recognises ways for bikes', () {
      expect(isBusyRoad('highway=secondary oneway=yes'), isTrue);
      expect(isBusyRoad('highway=secondary cycleway:right=lane'), isFalse);
      expect(isBusyRoad('highway=residential'), isFalse);
      expect(isCycleway('highway=cycleway surface=asphalt'), isTrue);
      expect(isCycleway('highway=path bicycle=designated'), isTrue);
      expect(isCycleway('highway=primary cycleway:right=track'), isTrue);
      expect(isCycleway('highway=primary cycleway:both=no'), isFalse);
      expect(isCycleway('highway=residential bicycle=yes'), isFalse);
      expect(isCycleway('highway=track'), isFalse);
      expect(isCycleway('highway=primary route_bicycle_ncn=yes'), isFalse);
    });
  });

  group('RouteTracker', () {
    // 500 m north, then 500 m east.
    final route = straight(
      [metres(0), metres(500), metres(500, 500)],
      const [Turn(1, TurnKind.right)],
    );

    test('announces the turn, then the destination', () {
      final tracker = RouteTracker(route);
      var p = tracker.update(metres(100, 5));
      expect(p.turn!.kind, TurnKind.right);
      expect(p.distanceToTurn, closeTo(400, 2));
      expect(p.remaining, closeTo(900, 3));
      expect(p.remainingTime.inSeconds, closeTo(540, 3));
      p = tracker.update(metres(498, 60));
      expect(p.turn!.kind, TurnKind.arrive);
      expect(p.arrived, isFalse);
      p = tracker.update(metres(500, 300));
      p = tracker.update(metres(500, 490));
      expect(p.arrived, isTrue);
    });

    test('reports leaving the route only after several fixes', () {
      final tracker = RouteTracker(route);
      tracker.update(metres(100));
      expect(tracker.update(metres(100, 90)).isOff, isFalse);
      expect(tracker.update(metres(100, 95)).isOff, isFalse);
      final p = tracker.update(metres(100, 99));
      expect(p.isOff, isTrue);
      expect(p.offDistance, closeTo(99, 1));
      expect(tracker.update(metres(120)).isOff, isFalse);
    });

    test('keeps its place where the way back uses the same road', () {
      final back = straight([metres(0), metres(1000), metres(0, 2)]);
      final tracker = RouteTracker(back);
      RouteProgress? p;
      for (var m = 0.0; m <= 1000; m += 20) {
        p = tracker.update(metres(m));
      }
      expect(p!.remaining, closeTo(1000, 30));
      for (var m = 980.0; m >= 500; m -= 20) {
        p = tracker.update(metres(m));
      }
      expect(p!.remaining, closeTo(500, 30));
      expect(p.arrived, isFalse);
    });

    test('does not count a loop as finished at the start', () {
      final loop = straight([
        metres(0),
        metres(800),
        metres(800, 800),
        metres(0, 800),
        metres(0, 5),
      ]);
      expect(RouteTracker(loop).update(metres(1)).arrived, isFalse);
    });
  });

  group('places in between', () {
    final a = Place('A', metres(500));
    final b = Place('B', metres(200));

    test('are found in riding order, also on the way back', () {
      // Out to 800 m and back, one point every 100 m.
      final points = [
        for (var m = 0.0; m <= 800; m += 100) metres(m),
        for (var m = 700.0; m >= 0; m -= 100) metres(m),
      ];
      expect(locateVias(points, [a, b]).map((v) => v.pointIndex), [5, 14]);
      expect(locateVias(points, [b, a]).map((v) => v.pointIndex), [2, 5]);
    });

    test('count down and stay behind once reached', () {
      final tracker = RouteTracker(
        straight([metres(0), metres(500), metres(1000)], const [], [Via(a, 1)]),
      );
      var p = tracker.update(metres(100));
      expect(p.via!.place.name, 'A');
      expect(p.distanceToVia, closeTo(400, 2));
      p = tracker.update(metres(480));
      expect(p.via, isNull);
      expect(tracker.update(metres(460)).via, isNull);
      expect(p.arrived, isFalse);
    });

    test('are inserted with the smallest detour', () {
      final stops = [metres(0), metres(500), metres(1000)];
      expect(bestPosition(stops, metres(300, 50)), 1);
      expect(bestPosition(stops, metres(700, 50)), 2);
      // A round trip keeps the order of input.
      expect(bestPosition([metres(0), metres(0)], metres(300)), 1);
      final round = [metres(0), metres(300), metres(0)];
      expect(bestPosition(round, metres(0, 400)), 2);
    });

    test('that are still ahead stay in a new route', () async {
      final location = FakeLocation();
      final asked = <String>[];
      final navigation = NavigationController(
        location,
        RoutingService(
          client: MockClient((r) async {
            asked.add(r.url.queryParameters['lonlats']!);
            return http.Response(fixture, 200);
          }),
        ),
      );
      final c = Place('C', metres(900));
      await navigation.start(
        straight(
          [metres(0), metres(500), metres(900), metres(2000)],
          const [],
          [Via(a, 1), Via(c, 2)],
        ),
      );
      Future<void> ride(double north, [double east = 0]) async {
        final p = metres(north, east);
        location.controller.add(
          TrackPoint(time: at(0), lat: p.latitude, lon: p.longitude),
        );
        await pumpEventQueue();
      }

      await ride(300);
      expect(navigation.reached, isNull);
      await ride(490);
      expect(navigation.reached!.name, 'A');
      for (var i = 0; i < 3; i++) {
        await ride(600, 300);
      }
      expect(asked, isNotEmpty);
      final stops = asked.first.split('|');
      expect(stops.length, 3, reason: 'A is done, C is still ahead');
      expect(
        double.parse(stops[1].split(',')[1]),
        closeTo(metres(900).latitude, 1e-5),
      );

      // Skipping C leads straight to the destination.
      asked.clear();
      expect(navigation.route!.vias.single.place.name, 'C');
      expect(await navigation.skipVia(), isNull);
      expect(asked.first.split('|').length, 2);
      expect(navigation.route!.vias, isEmpty);
      await navigation.stop();
    });
  });

  test('navigation asks for a new route after leaving the old one', () async {
    final location = FakeLocation();
    final requests = <Uri>[];
    final navigation = NavigationController(
      location,
      RoutingService(
        client: MockClient((r) async {
          requests.add(r.url);
          return http.Response(fixture, 200);
        }),
        loadProfile: () async => throw StateError('none'),
      ),
    );
    await navigation.start(straight([metres(0), metres(1000)]));
    location.controller.add(north(0, 10));
    await pumpEventQueue();
    expect(navigation.progress!.isOff, isFalse);
    for (var i = 1; i <= 6; i++) {
      location.controller.add(
        TrackPoint(time: at(i), lat: metres(10).latitude, lon: 13.005),
      );
      await pumpEventQueue();
    }
    expect(requests.length, 2, reason: 'not again within 30 seconds');
    expect(navigation.route!.points.length, 298);
    expect(navigation.route!.destination.name, 'Ziel');
    await navigation.stop();
    expect(navigation.active, isFalse);
  });
}
