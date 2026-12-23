import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel, StandardMessageCodec;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openfitbike/app.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/services.dart';
import 'package:openfitbike/services/health_source.dart';

import 'helpers.dart';

void main() {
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

    await tester.tap(find.text('Fahrt'));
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
    expect(find.text('Radwege bevorzugen'), findsOneWidget);
    await tester.tap(find.text('Touren'));
    await tester.pump();
    expect(find.text('Radtour'), findsOneWidget);
    expect(tester.takeException(), isNull);

    services.live.pause();
  });
}
