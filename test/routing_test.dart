import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:openfitbike/controllers/navigation_controller.dart';
import 'package:openfitbike/logic/route_tracker.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/routing.dart';

import 'helpers.dart';

const start = Place('Start', LatLng(52.5163, 13.3777));
const destination = Place('Ziel', LatLng(52.54, 13.44));

PlannedRoute straight(List<LatLng> points, [List<Turn> turns = const []]) =>
    PlannedRoute(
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
      cyclewayShare: 0,
      busyShare: 0,
      preferCycleways: true,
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
        preferCycleways: true,
      );
      expect(route.points.length, 298);
      expect(route.distance, 6152);
      expect(route.duration, const Duration(seconds: 1096));
      expect(route.cyclewayShare, inInclusiveRange(0.3, 0.95));
      expect(route.turns, isNotEmpty);
      expect(route.turns.first.kind, TurnKind.left);
      final copy = PlannedRoute.fromJson(route.toJson());
      expect(copy.points, route.points);
      expect(copy.turns.length, route.turns.length);
      expect(copy.destination.name, 'Ziel');
    });

    test('the switch changes the request', () async {
      final requests = <Uri>[];
      final service = RoutingService(
        client: MockClient((r) async {
          requests.add(r.url);
          return http.Response(fixture, 200);
        }),
      );
      await service.route(start, destination, preferCycleways: true);
      await service.route(start, destination, preferCycleways: false);
      expect(requests.map((r) => r.queryParameters['profile']), [
        'trekking',
        'trekking',
        'fastbike',
      ]);
      expect(requests[1].queryParameters['profile:consider_traffic'], '1');
      expect(
        requests[0].queryParameters['lonlats'],
        '13.377700,52.516300|13.440000,52.540000',
      );
    });

    test('explains errors', () async {
      Future<void> says(int status, String body, String text) => expectLater(
        RoutingService(
          client: MockClient((_) async => http.Response(body, status)),
          retryPause: Duration.zero,
        ).route(start, destination, preferCycleways: true),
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
      );
      final route = await service.route(
        start,
        destination,
        preferCycleways: true,
      );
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
      );
      final route = await service.route(
        start,
        destination,
        preferCycleways: true,
      );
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
