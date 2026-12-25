// Measures how long the screens need with a long tour. Run with
// `flutter test benchmark/screens_benchmark.dart`. For a short tour, add
// `--dart-define=MINUTES=5`.
//
// This is debug mode on a computer, so the numbers do not tell how fast a
// phone is. They are for comparing two versions of the code.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openfitbike/app.dart';
import 'package:openfitbike/controllers/user_settings.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/logic/stats.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services.dart';
import 'package:openfitbike/ui/tour_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/helpers.dart';

const minutes = int.fromEnvironment('MINUTES', defaultValue: 240);

TrackPoint point(DateTime start, int s) => TrackPoint(
  time: start.add(Duration(seconds: s)),
  lat: 52.5 + 0.08 * sin(s / 2300),
  lon: 13.4 + 0.13 * cos(s / 2300),
  elevation: 60 + 30 * sin(s / 700),
  speed: 5.5 + sin(s / 50),
  accuracy: 4,
);

HealthSample pulse(DateTime start, int s) => HealthSample(
  kind: HealthKind.heartRate,
  time: start.add(Duration(seconds: s)),
  value: 130 + 20 * sin(s / 300),
  source: bluetoothSource,
);

void main() {
  late AppServices services;
  late FakeLocation location;
  late FakeSensor sensor;
  late MemoryStore store;

  Future<void> start(WidgetTester tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'weights': '[[0,75.0]]'});
    final cache = Directory.systemTemp.createTempSync('openfitbike');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    store = MemoryStore();
    location = FakeLocation();
    sensor = FakeSensor();
    services = AppServices(
      store: store,
      health: FakeHealth(),
      sensor: sensor,
      location: location,
    );
    await services.settings.load();
    // There is no map engine in tests.
    services.settings.map = MapKind.classic;
    await tester.pumpWidget(OpenHikeAndBikeApp(services: services));
    await tester.pump(const Duration(seconds: 1));
  }

  String ms(Stopwatch w, int n) =>
      '${(w.elapsedMicroseconds / 1000 / n).toStringAsFixed(1)} ms';

  testWidgets('recording', (tester) async {
    await start(tester);
    await tester.tap(find.text('Unterwegs'));
    await tester.pump(const Duration(seconds: 1));
    await services.recorder.start();
    final begin = services.recorder.tour!.start;
    for (var s = 0; s < minutes * 60; s++) {
      location.controller.add(point(begin, s));
    }
    final now = DateTime.now();
    for (var s = 0; s < 3600; s++) {
      sensor.controller.add(pulse(now.subtract(const Duration(hours: 1)), s));
    }
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final watch = Stopwatch()..start();
    const rounds = 40;
    for (var i = 0; i < rounds; i++) {
      location.controller.add(point(begin, minutes * 60 + i));
      await tester.pump(const Duration(milliseconds: 100));
      sensor.controller.add(pulse(DateTime.now(), 0));
      await tester.pump(const Duration(milliseconds: 900));
    }
    // ignore: avoid_print
    print(
      'RESULT one second of recording after $minutes min: ${ms(watch, rounds)}',
    );
    services.live.pause();
    unawaited(services.recorder.discard());
    for (var i = 0; i < 5; i++) {
      await tester.pump();
      await tester.runAsync(pumpEventQueue);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('opening a tour', (tester) async {
    await start(tester);
    final begin = DateTime(2026, 6, 1, 9);
    final track = [for (var s = 0; s < minutes * 60; s++) point(begin, s)];
    final health = [for (var s = 0; s < minutes * 60; s++) pulse(begin, s)];
    final tour = Tour(
      id: 'long',
      name: 'long',
      sport: Sport.cycling,
      start: begin,
      end: track.last.time,
    );
    await store.insert(TourData(summarize(tour, track, health), track, health));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final open = Stopwatch()..start();
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const TourScreen('long')),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Strecke'), findsWidgets);
    open.stop();
    final again = Stopwatch()..start();
    const rounds = 10;
    for (var i = 0; i < rounds; i++) {
      tester.element(find.byType(TourScreen)).markNeedsBuild();
      await tester.pump(const Duration(milliseconds: 16));
    }
    // ignore: avoid_print
    print(
      'RESULT opening a tour of $minutes min: ${ms(open, 1)} '
      '(300 ms of it waiting), drawing it again: ${ms(again, rounds)}',
    );
    services.live.pause();
    await tester.pumpWidget(const SizedBox());
  });
}
