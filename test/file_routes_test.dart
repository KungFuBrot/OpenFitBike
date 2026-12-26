import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openfitbike/app.dart';
import 'package:openfitbike/controllers/tour_library.dart';
import 'package:openfitbike/controllers/user_settings.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/data/sqlite_store.dart';
import 'package:openfitbike/logic/given_tour.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services.dart';
import 'package:openfitbike/services/routing.dart';
import 'package:openfitbike/services/tour_finder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

Uint8List gpx(
  String name, {
  String tag = 'trk',
  List<double> places = const [0, 500, 1000, 1500],
}) {
  final point = tag == 'trk' ? 'trkpt' : 'rtept';
  final points = [
    for (final m in places)
      '<$point lat="${52 + m / 111195}" lon="13"><ele>50</ele></$point>',
  ].join();
  return Uint8List.fromList(
    utf8.encode(
      '<gpx><$tag><name>$name</name>'
      '${tag == 'trk' ? '<trkseg>$points</trkseg>' : points}</$tag></gpx>',
    ),
  );
}

void main() {
  group('The library', () {
    late TourLibrary library;
    setUp(() => library = TourLibrary(MemoryStore(), FakeHealth()));

    test('keeps each GPX tour once', () async {
      final first = await library.importRoute(gpx('Seerunde'), 'a.gpx');
      final again = await library.importRoute(gpx('Seerunde'), 'b.gpx');
      expect(again.fileId, first.fileId);
      expect(library.fileRoutes.single.name, 'Seerunde');
      expect(library.fileRoutes.single.isFromFile, isTrue);

      // Another way with the same name, and the same way with another one.
      await library.importRoute(gpx('Seerunde', places: [0, 900]), 'a.gpx');
      await library.importRoute(gpx('Zum Bäcker'), 'a.gpx');
      expect(library.fileRoutes, hasLength(3));
      expect(
        () => library.importRoute(Uint8List.fromList([1, 2]), 'x.gpx'),
        throwsFormatException,
      );
      expect(library.fileRoutes, hasLength(3));
    });

    test('takes a file without times as a way to follow', () async {
      final result = await library.importFile(gpx('Seerunde'), 'a.gpx');
      expect(result.routes, 1);
      expect(result.added, 0);
      expect(library.tours, isEmpty);
      expect(library.fileRoutes.single.name, 'Seerunde');
    });
  });

  test('a way with only single places stays one in the database', () async {
    sqfliteFfiInit();
    final store = await SqliteStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    final library = TourLibrary(store, FakeHealth());
    final tour = await library.importRoute(
      gpx('Lose', tag: 'rte', places: [0, 2000, 5000]),
      'a.gpx',
    );
    expect(tour.loose, isTrue);
    final saved = GivenTour.of((await store.routes()).single);
    expect(saved.loose, isTrue);
    expect(saved.fileId, tour.fileId);
    expect(saved.points, tour.points);
    // The way back is no other file.
    expect(saved.reversed.fileId, tour.fileId);
    await store.close();
  });

  testWidgets('a GPX tour can be chosen again and deleted', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = Directory.systemTemp.createTempSync('openfitbike');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final services = AppServices(
      store: MemoryStore(),
      health: FakeHealth(),
      sensor: FakeSensor(),
      location: FakeLocation(),
      routing: RoutingService(
        client: MockClient((_) async => http.Response('busy', 400)),
        retryPause: Duration.zero,
        loadProfile: () async => throw StateError('none'),
      ),
      finder: TourFinder(
        retryPause: Duration.zero,
        client: MockClient((_) async => http.Response('{"elements":[]}', 200)),
      ),
    );
    services.settings.map = MapKind.classic;
    for (var i = 1; i <= 5; i++) {
      await services.library.importRoute(gpx('Tour $i'), 'a.gpx');
    }
    await services.library.importRoute(
      gpx('Bergweg', places: [0, 700, 1600]),
      'b.gpx',
      sport: Sport.hiking,
    );
    await tester.pumpWidget(OpenHikeAndBikeApp(services: services));
    await tester.pump();
    await tester.tap(find.text('Planen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fertige Tour suchen'));
    await tester.pumpAndSettle();
    expect(find.text('Deine GPX-Touren'), findsOneWidget);
    await tester.tap(find.text('Alle 6 zeigen'));
    await tester.pumpAndSettle();
    expect(find.text('Weniger zeigen'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Deleting can be taken back.
    final row = find.ancestor(
      of: find.text('Tour 3'),
      matching: find.byType(InkWell),
    );
    await tester.tap(
      find.descendant(of: row.first, matching: find.byTooltip('Tour löschen')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tour 3'), findsNothing);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(find.text('Tour 3'), findsOneWidget);

    // Chosen again, it brings its sport along and counts as saved.
    await tester.tap(find.text('Bergweg'));
    await tester.pumpAndSettle();
    expect(find.text('Navigation starten'), findsOneWidget);
    expect(find.text('Bergweg'), findsOneWidget);
    expect(find.text('1,6 km'), findsOneWidget);
    expect(find.text('Gespeichert'), findsOneWidget);
    expect(services.settings.sport, Sport.hiking);

    // The other direction is a route of its own.
    await tester.ensureVisible(find.text('Andere Richtung'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Andere Richtung'));
    await tester.pumpAndSettle();
    expect(find.text('Speichern'), findsOneWidget);
    expect(services.library.fileRoutes, hasLength(6));

    // The saved routes show them too.
    await tester.tap(find.byTooltip('Gespeicherte Routen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('aus GPX-Datei'), findsWidgets);
    expect(tester.takeException(), isNull);
    services.live.pause();
  });
}
