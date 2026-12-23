import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel, StandardMessageCodec;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openfitbike/app.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/logic/stats.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services.dart';
import 'package:openfitbike/services/health_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('starts, records and shows the saved tour', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (_) async => const StandardMessageCodec().encodeMessage([null]),
        );
    // The map keeps its tile cache in this folder.
    final cache = Directory.systemTemp.createTempSync('openfitbike');
    addTearDown(() {
      try {
        cache.deleteSync(recursive: true);
      } on FileSystemException {
        // On Windows the cache still holds its file open.
      }
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
    // The size of a usual phone.
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    final location = FakeLocation();
    final sensor = FakeSensor();
    final services = AppServices(
      store: MemoryStore(),
      health: FakeHealth()..state = HealthAccess.notGranted,
      sensor: sensor,
      location: location,
    );
    await tester.pumpWidget(OpenFitBikeApp(services: services));
    await tester.pump();
    expect(find.text('Zugriff erlauben'), findsOneWidget);

    sensor.controller.add(heart(0, 123).copyAt(DateTime.now()));
    await tester.pump();
    await tester.pump();
    expect(find.text('123'), findsOneWidget);

    await tester.tap(find.text('Unterwegs'));
    await tester.pump();
    await tester.tap(find.text('Wandern'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump();
    expect(services.recorder.active, isTrue);
    await tester.tap(find.text('Stopp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    // Cancelling a stream completes outside the test's fake clock.
    for (var i = 0; i < 5; i++) {
      await tester.pump();
      await tester.runAsync(pumpEventQueue);
    }
    await tester.pumpAndSettle();
    expect(find.text('Gesundheitsdaten nachladen'), findsOneWidget);
    expect(services.library.tours.length, 1);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planen'));
    await tester.pump();
    // The sport chosen for recording also counts for planning.
    expect(find.text('Wanderwege bevorzugen'), findsOneWidget);
    await tester.tap(find.text('Touren'));
    await tester.pump();
    expect(find.text('Wanderung'), findsOneWidget);
    expect(tester.takeException(), isNull);

    services.live.pause();
  });

  testWidgets('evaluates tours and asks for the maximum heart rate', (
    tester,
  ) async {
    final cache = Directory.systemTemp.createTempSync('openfitbike');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final store = MemoryStore();
    for (final (id, sport) in [('a', Sport.cycling), ('b', Sport.hiking)]) {
      final health = [
        for (var s = 0; s <= 1200; s += 10)
          HealthSample(
            kind: HealthKind.heartRate,
            time: start.add(Duration(seconds: s)),
            value: sport == Sport.cycling ? 150 : 100,
          ),
      ];
      final tour = Tour(
        id: id,
        name: id,
        sport: sport,
        start: start,
        end: start.add(const Duration(minutes: 20)),
      );
      await store.insert(
        TourData(summarize(tour, const [], health), const [], health),
      );
    }
    final services = AppServices(
      store: store,
      health: FakeHealth()
        ..samples = [
          for (var d = 0; d < 40; d++)
            HealthSample(
              kind: HealthKind.restingHeartRate,
              time: DateTime(now.year, now.month, now.day - d),
              value: d < 7 ? 55 : 59,
            ),
        ],
      sensor: FakeSensor(),
      location: FakeLocation(),
    );
    await tester.pumpWidget(OpenFitBikeApp(services: services));
    await tester.pump();
    await tester.tap(find.text('Auswertung'));
    await tester.pumpAndSettle();
    expect(find.text('Ø Puls'), findsOneWidget);
    expect(find.text('125 bpm'), findsOneWidget);

    await tester.ensureVisible(find.text('Angeben'));
    await tester.tap(find.text('Angeben'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '20');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.textContaining('100 bis 230'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '190');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Maximalpuls 190'), findsOneWidget);
    // 150 is 79 % and 100 is 53 % of 190.
    expect(find.text('20 min\n50 %'), findsNWidgets(2));

    // Only the bike tour is left.
    await tester.drag(find.byType(ListView).last, const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Radfahren'));
    await tester.pumpAndSettle();
    expect(find.text('150 bpm'), findsOneWidget);
    expect(find.text('20 min\n100 %'), findsOneWidget);

    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Letzte 7 Tage im Schnitt 55 bpm, in den 4 Wochen davor 59 bpm',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    services.live.pause();
  });
}
