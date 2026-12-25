import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/controllers/recorder.dart';
import 'package:openfitbike/controllers/tour_library.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/data/sqlite_store.dart';
import 'package:openfitbike/data/tour_files.dart';
import 'package:openfitbike/logic/effort.dart';
import 'package:openfitbike/logic/stats.dart';
import 'package:openfitbike/logic/tour_view.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/health_source.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

class _BrokenStore extends MemoryStore {
  bool fails = false;
  @override
  Future<TourData?> load(String id) =>
      fails ? throw StateError('storage full') : super.load(id);
}

class _StuckHealth extends FakeHealth {
  @override
  Future<HealthAccess> access() => Completer<HealthAccess>().future;
}

void main() {
  sqfliteFfiInit();

  test('knows what lies in a pause', () {
    final pauses = [Pause(at(10), at(20)), Pause(at(30))];
    expect(pauses.between(at(0), at(40)), const Duration(seconds: 20));
    expect(pauses.between(at(15), at(35)), const Duration(seconds: 10));
    expect(pauses.between(at(20), at(30)), Duration.zero);
    expect([5, 10, 19, 20, 29, 30, 99].map((s) => pauses.cover(at(s))), [
      false,
      true,
      true,
      false,
      false,
      true,
      true,
    ]);
    expect(pauses.split([1, 9, 10, 15, 21, 25, 31], at), [
      [1, 9],
      [21, 25],
    ]);
    // Two pauses with nothing in between leave no empty stretch.
    final close = [Pause(at(10), at(20)), Pause(at(21), at(30))];
    expect(close.split([5, 40], at), [
      [5],
      [40],
    ]);
    expect(const <Pause>[].split([1, 2], at), [
      [1, 2],
    ]);
  });

  test('splits a line at its breaks', () {
    expect(splitAfter([1, 2, 3, 4], {1}), [
      [1, 2],
      [3, 4],
    ]);
    expect(splitAfter([1, 2], {1}), [
      [1, 2],
    ]);
    expect(splitAfter([1, 2], const {}), [
      [1, 2],
    ]);
  });

  /// 100 s of riding, 200 s of pause with a train ride of 3 km, 100 s more.
  TourData interrupted() {
    final track = [
      for (var s = 0; s <= 100; s++) north(s, s * 5.0, elevation: 50),
      for (var s = 300; s <= 400; s++) north(s, 3000 + s * 5.0, elevation: 150),
    ];
    final health = [
      for (var s = 0; s <= 100; s += 5) heart(s, 120),
      // The tracker goes on measuring.
      for (var s = 105; s < 300; s += 5) heart(s, 180),
      for (var s = 300; s <= 400; s += 5) heart(s, 140),
      HealthSample(
        kind: HealthKind.activeEnergy,
        time: at(0),
        end: at(400),
        value: 40,
        source: 'fitbit',
      ),
    ];
    final tour = Tour(
      id: 'x',
      name: 'x',
      sport: Sport.cycling,
      start: at(0),
      end: at(400),
      pauses: [Pause(at(101), at(299))],
      note: 'Mit Zugfahrt',
      favorite: true,
    );
    return TourData(summarize(tour, track, health), track, health);
  }

  test('a pause counts for nothing', () {
    final tour = interrupted().tour;
    expect(tour.duration, const Duration(seconds: 202));
    expect(tour.paused, const Duration(seconds: 198));
    expect(tour.moving, const Duration(seconds: 200));
    expect(tour.distance, closeTo(1000, 10));
    expect(tour.ascent, 0);
    expect(tour.maxHeartRate, 140);
    expect(tour.averageHeartRate, closeTo(130, 0.5));
    expect(tour.heartSeconds, {120: 100, 140: 100});
    expect(tour.energy, closeTo(20.2, 0.1));
  });

  test('the charts of the tour close up the pause', () {
    final view = TourView.of(interrupted(), const Body(weight: 75));
    expect(view.breaks, {1});
    expect(view.line.length, 4);
    expect(view.heart.last.x, 202);
    expect(view.heart.map((p) => p.y), isNot(contains(180)));
    expect(view.elevation.last.x, closeTo(1000, 10));
    // Without the pause, 3 km in no time would be an absurd power.
    expect(view.averagePower, lessThan(150));
  });

  test(
    'pauses survive saving, and export and import in both formats',
    () async {
      final data = interrupted();
      final store = await SqliteStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      await store.insert(data);
      final stored = (await store.tours()).single;
      expect(stored.duration, data.tour.duration);
      expect(stored.note, 'Mit Zugfahrt');
      expect(stored.favorite, isTrue);
      await store.close();

      for (final format in ExportFormat.values) {
        final bytes = TourFiles.encode([data], format);
        final read = TourFiles.decode(bytes).single.tour;
        expect(read.pauses.length, 1);
        expect(read.note, 'Mit Zugfahrt');
        expect(read.favorite, format == ExportFormat.json);
        expect(read.distance, closeTo(data.tour.distance, 1));
        expect(
          read.duration.inSeconds,
          closeTo(data.tour.duration.inSeconds, 2),
        );
      }
      // In files of other apps a new segment can also mean lost GPS.
      final foreign = TourFiles.toGpx([data])
          .replaceFirst('OpenHikeAndBike', 'Other');
      final other = TourFiles.decode(utf8.encode(foreign)).single.tour;
      expect(other.pauses, isEmpty);
      expect(other.duration, const Duration(seconds: 400));
    },
  );

  group('recording', () {
    late SqliteStore store;
    late FakeLocation location;
    late FakeSensor sensor;
    late FakeSteps steps;
    late TourLibrary library;
    late Recorder recorder;

    setUp(() async {
      store = await SqliteStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      location = FakeLocation();
      sensor = FakeSensor();
      steps = FakeSteps();
      library = TourLibrary(store, FakeHealth());
      recorder = Recorder(store, library, location, sensor, steps);
    });
    tearDown(() => store.close());

    Future<void> ride(double metres) async {
      location.controller.add(
        north(0, metres, elevation: 50).copyAt(DateTime.now()),
      );
      sensor.controller.add(heart(0, 120).copyAt(DateTime.now()));
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }

    test('leaves out what happens in a pause', () async {
      await recorder.start(sport: Sport.hiking);
      steps.controller.add(100);
      await ride(0);
      await ride(0.3);
      steps.controller.add(110);
      await pumpEventQueue();
      await recorder.pause();
      expect(recorder.paused, isTrue);
      expect(recorder.forgotPause, isFalse);
      final elapsed = recorder.elapsed;
      steps.controller.add(150);
      await ride(500);
      expect(recorder.lastPoint!.position, north(0, 500).position);
      expect(recorder.forgotPause, isTrue);
      expect(recorder.elapsed, elapsed);
      // A second tap changes nothing.
      await recorder.pause();
      expect(recorder.tour!.pauses.length, 1);

      await recorder.resume();
      expect(recorder.paused, isFalse);
      expect(recorder.breaks, {recorder.line.length - 1});
      steps.controller.add(155);
      await ride(500);
      await ride(500.3);
      expect(recorder.stats.distance, 0);
      expect(recorder.steps, 15);

      final tour = await recorder.stop();
      final saved = await store.load(tour!.id);
      expect(saved!.track.length, 4);
      expect(
        saved.health.where((s) => s.kind == HealthKind.heartRate).length,
        4,
      );
      final counted = saved.health.where((s) => s.kind == HealthKind.steps);
      expect(counted.map((s) => s.value), [10, 5]);
      expect(saved.tour.pauses.single.to, isNotNull);
      expect(saved.tour.distance, 0);
    });

    test('ended in a pause, the pause was the end', () async {
      await recorder.start();
      await ride(0);
      await recorder.pause();
      final end = recorder.tour!.pauses.single.from;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final tour = await recorder.stop();
      expect(tour!.end!.millisecondsSinceEpoch, end.millisecondsSinceEpoch);
      expect(tour.pauses, isEmpty);
    });

    test('goes on recording when saving fails', () async {
      final broken = _BrokenStore();
      recorder = Recorder(
        broken,
        TourLibrary(broken, FakeHealth()),
        location,
        sensor,
        steps,
      );
      await recorder.start();
      await ride(0);
      broken.fails = true;
      await expectLater(recorder.stop(), throwsStateError);
      expect(recorder.active, isTrue);
      expect(recorder.busy, isFalse);
      broken.fails = false;
      await ride(50);
      final tour = await recorder.stop();
      expect((await broken.load(tour!.id))!.track.length, 2);
    });

    test('does not wait for ever for Health Connect', () async {
      final stuck = _StuckHealth();
      final memory = MemoryStore();
      recorder = Recorder(
        memory,
        TourLibrary(memory, stuck),
        location,
        sensor,
        steps,
      );
      await recorder.start();
      await ride(0);
      final tour = await recorder.stop();
      expect(tour!.end, isNotNull);
      expect(recorder.busy, isFalse);
    }, timeout: const Timeout(Duration(seconds: 20)));

    test('a crash in a pause does not make it riding', () async {
      await recorder.start();
      await ride(0);
      await recorder.pause();
      // The app is gone, and the next one finds the unfinished tour.
      final open = (await store.unfinishedTours()).single;
      expect(open.pauses.single.to, isNull);
      expect(await library.recover(), 1);
      await library.reload();
      expect(library.tours.single.pauses, isEmpty);
      expect(
        library.tours.single.end!.isAfter(open.pauses.single.from),
        isFalse,
      );
      await recorder.discard();
    });
  });
}
