import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openfitbike/app.dart';
import 'package:openfitbike/controllers/user_settings.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/services.dart';
import 'package:openfitbike/services/routing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Answers every search with one place of that name.
String place(String name) => jsonEncode({
  'features': [
    {
      'properties': {'name': name, 'city': 'Berlin'},
      'geometry': {
        'coordinates': [13 + name.length / 100, 52],
      },
    },
  ],
});

void main() {
  testWidgets('plans a round trip with places in between', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = Directory.systemTemp.createTempSync('openfitbike');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
    // A small phone, where many places have to scroll.
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final fixture = File('test/fixtures/brouter_route.json').readAsStringSync();
    final asked = <Uri>[];
    final services = AppServices(
      store: MemoryStore(),
      health: FakeHealth(),
      sensor: FakeSensor(),
      location: FakeLocation(),
      routing: RoutingService(
        client: MockClient((r) async {
          if (r.url.host.contains('photon')) {
            return http.Response(place(r.url.queryParameters['q']!), 200);
          }
          // Handing over the rules for bikes is no question about a route.
          if (r.method == 'GET') asked.add(r.url);
          return http.Response(
            fixture,
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
    );
    // There is no map engine in tests.
    services.settings.map = MapKind.classic;
    await tester.pumpWidget(OpenHikeAndBikeApp(services: services));
    await tester.pump();
    await tester.tap(find.text('Planen'));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> search(String field, String text) async {
      await tap(find.text(field));
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, text));
      await tester.pumpAndSettle();
    }

    await search('Mein Standort', 'Hof');
    await search('Zwischenziel', 'Teich');
    expect(find.text('Wähle noch ein Ziel.'), findsOneWidget);
    expect(asked, isEmpty);

    await tap(find.text('Ziel wählen'));
    await tester.tap(find.text('Zurück zum Start (Rundtour)'));
    await tester.pumpAndSettle();
    expect(asked, isNotEmpty);
    var stops = asked.last.queryParameters['lonlats']!.split('|');
    expect(stops.length, 3);
    expect(stops.first, stops.last);

    await search('Zwischenziel', 'Aussicht');
    stops = asked.last.queryParameters['lonlats']!.split('|');
    expect(stops.length, 4);
    expect(find.text('6,2 km'), findsOneWidget);
    expect(find.text('Navigation starten'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The colours on the route have a legend for the way and for the ground.
    expect(find.textContaining('Radweg '), findsOneWidget);
    await tap(find.text('Untergrund'));
    expect(find.textContaining('Glatt '), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tap(find.text('Speichern'));
    expect(services.library.routes.single.isRoundTrip, isTrue);
    expect(services.library.routes.single.vias.length, 2);

    await tap(find.byTooltip('Zwischenziel entfernen').first);
    stops = asked.last.queryParameters['lonlats']!.split('|');
    expect(stops.length, 3);
    services.live.pause();
  });
}
