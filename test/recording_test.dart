import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/controllers/recorder.dart';
import 'package:openfitbike/controllers/tour_library.dart';
import 'package:openfitbike/data/sqlite_store.dart';
import 'package:openfitbike/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';
import 'routing_test.dart' show metres, straight;

void main() {
  sqfliteFfiInit();
  late SqliteStore store;
  late FakeLocation location;
  late FakeSensor sensor;
  late FakeHealth health;
  late TourLibrary library;
  late Recorder recorder;

  setUp(() async {
    store = await SqliteStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    location = FakeLocation();
    sensor = FakeSensor();
    health = FakeHealth();
    library = TourLibrary(store, health);
    recorder = Recorder(store, library, location, sensor);
  });
  tearDown(() => store.close());

  TrackPoint live(int second, double metresNorth) => TrackPoint(
    time: recorder.tour!.start.add(Duration(seconds: second)),
    lat: metres(metresNorth).latitude,
    lon: 13,
    accuracy: 4,
  );
  HealthSample pulse(double bpm) => HealthSample(
    kind: HealthKind.heartRate,
    time: DateTime.now(),
    value: bpm,
    source: bluetoothSource,
  );

  test('records track and heart rate between start and stop', () async {
    sensor.controller.add(pulse(60));
    expect(await recorder.start(name: 'Runde', bike: BikeKind.road), isNull);
    for (var i = 0; i <= 20; i++) {
      location.controller.add(live(i, i * 5.0));
    }
    sensor.controller.add(pulse(120));
    sensor.controller.add(pulse(130));
    await pumpEventQueue();
    expect(recorder.stats.distance, closeTo(100, 1));
    final tour = await recorder.stop();
    expect(recorder.active, isFalse);
    location.controller.add(north(0, 0));
    sensor.controller.add(pulse(200));
    await pumpEventQueue();

    final saved = await store.load(tour!.id);
    expect(saved!.track.length, 21);
    expect(saved.health.map((s) => s.value), [120, 130]);
    expect(saved.tour.name, 'Runde');
    expect(saved.tour.bike, BikeKind.road);
    expect(saved.tour.maxHeartRate, 130);
    expect(saved.tour.distance, closeTo(100, 1));
    expect(library.tours.single.id, tour.id);
  });

  test('says why it cannot start', () async {
    location.problem = 'Standort aus';
    expect(await recorder.start(), 'Standort aus');
    expect(recorder.active, isFalse);
    expect(await store.unfinishedTours(), isEmpty);
  });

  test('adds Health Connect data that arrives after the tour', () async {
    final tour = Tour(
      id: 'x',
      name: 'x',
      sport: Sport.cycling,
      start: at(0),
      end: at(600),
    );
    await store.insert(TourData(tour, const [], const []));
    expect((await library.refreshHealth('x'))!.health, isEmpty);
    health.samples = [
      heart(-30, 70),
      heart(10, 110),
      heart(300, 150),
      heart(700, 90),
      HealthSample(
        kind: HealthKind.activeEnergy,
        time: at(0),
        end: at(1200),
        value: 200,
        source: 'fitbit',
      ),
    ];
    final data = await library.refreshHealth('x');
    expect(data!.tour.maxHeartRate, 150);
    expect(data.tour.energy, closeTo(100, 0.1));
    // Reading twice must not double anything.
    await library.refreshHealth('x');
    expect((await store.load('x'))!.health.length, 3);
    // An error keeps the data.
    health.fails = true;
    expect(await library.refreshHealth('x'), isNull);
    expect((await store.load('x'))!.health.length, 3);
  });

  test('discard leaves nothing behind', () async {
    await recorder.start();
    location.controller.add(live(1, 5));
    await pumpEventQueue();
    await recorder.discard();
    expect(await store.tours(), isEmpty);
    expect(await store.unfinishedTours(), isEmpty);
  });

  test('finishes a tour that was cut off by a crash', () async {
    Tour open(String id) =>
        Tour(id: id, name: id, sport: Sport.cycling, start: at(0));
    await store.saveTour(open('ride'));
    await store.saveTour(open('empty'));
    await store.append(
      'ride',
      track: [for (var i = 0; i <= 50; i++) north(i, i * 5.0)],
    );
    expect(await library.recover(), 1);
    await library.reload();
    expect(library.tours.single.id, 'ride');
    expect(library.tours.single.duration, const Duration(seconds: 50));
    expect(library.tours.single.distance, closeTo(250, 2));
    expect(await store.unfinishedTours(), isEmpty);
  });

  test('saving a tour again keeps its track, deleting removes it', () async {
    final tour = Tour(
      id: 'x',
      name: 'alt',
      sport: Sport.cycling,
      start: at(0),
      end: at(9),
    );
    await store.insert(TourData(tour, [north(1, 1)], [heart(1, 99)]));
    await library.rename(tour, 'neu');
    final data = await store.load('x');
    expect(data!.tour.name, 'neu');
    expect(data.track.length, 1);
    expect(data.health.length, 1);
    await library.delete('x');
    await store.insert(TourData(tour, const [], const []));
    expect((await store.load('x'))!.track, isEmpty);
  });

  test('changing the sport updates the moving time', () async {
    final tour = Tour(
      id: 'x',
      name: 'x',
      sport: Sport.cycling,
      start: at(0),
      end: at(200),
    );
    final climb = [for (var i = 0; i <= 100; i++) north(i * 2, i * 1.0)];
    await store.insert(TourData(tour, climb, const []));
    await library.changeSport('x', Sport.hiking);
    expect(library.tours.single.sport, Sport.hiking);
    expect(library.tours.single.moving, const Duration(seconds: 200));
    expect((await store.load('x'))!.track.length, 101);
  });

  test('the line on the map stays short and has no gap', () async {
    await recorder.start();
    for (var i = 0; i < 1000; i++) {
      location.controller.add(live(i, i * 5.0));
    }
    await pumpEventQueue();
    expect(recorder.line.length, lessThan(30));
    expect(recorder.lineEnd.length, lessThanOrEqualTo(200));
    expect(recorder.line.last, recorder.lineEnd.first);
    expect(recorder.lineEnd.last, recorder.lastPoint!.position);
    await recorder.discard();
  });

  test('counts steps on a hike and saves them', () async {
    final steps = FakeSteps();
    recorder = Recorder(store, library, location, sensor, steps);
    await recorder.start(sport: Sport.hiking);
    // The phone counts since its last start.
    for (final count in [48000, 48010, 48035]) {
      steps.controller.add(count);
      await pumpEventQueue();
    }
    expect(recorder.steps, 35);
    // Health Connect knows fewer steps later, and more samples of them.
    health.samples = [
      for (var i = 0; i < 9; i++)
        HealthSample(
          kind: HealthKind.steps,
          time: recorder.tour!.start,
          end: recorder.tour!.start.add(const Duration(microseconds: 900)),
          value: 1,
          source: 'band',
        ),
    ];
    final tour = await recorder.stop();
    final saved = await store.load(tour!.id);
    final own = saved!.health.where((s) => s.source == phoneSource);
    expect(own.single.value, 35, reason: 'a later read keeps own steps');
  });

  test('records a hike without a step counter too', () async {
    recorder = Recorder(
      store,
      library,
      location,
      sensor,
      FakeSteps()..works = false,
    );
    expect(await recorder.start(sport: Sport.hiking), isNull);
    expect(recorder.steps, isNull);
    await recorder.discard();
  });

  test('the bike of a tour can be changed', () async {
    final tour = Tour(
      id: 'x',
      name: 'x',
      sport: Sport.cycling,
      start: at(0),
      end: at(200),
      bike: BikeKind.road,
    );
    await store.insert(TourData(tour, const [], const []));
    await library.changeBike(tour, BikeKind.mountain);
    expect(library.tours.single.bike, BikeKind.mountain);
    await library.changeSport('x', Sport.hiking);
    expect(library.tours.single.bike, isNull, reason: 'no bike on a hike');
  });

  test('tours of version 1.1 survive the update', () async {
    final folder = Directory.systemTemp.createTempSync('openfitbike');
    final path = '${folder.path}/old.db';
    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          // The tables as version 1.1 created them.
          await db.execute(
            'CREATE TABLE tours(id TEXT PRIMARY KEY, name TEXT NOT NULL, '
            'sport TEXT NOT NULL, start_ms INTEGER NOT NULL, end_ms INTEGER, '
            'distance_m REAL NOT NULL, moving_ms INTEGER NOT NULL, '
            'ascent_m REAL NOT NULL, average_heart_rate REAL, '
            'max_heart_rate REAL, energy_kcal REAL)',
          );
          await db.execute(
            'CREATE TABLE track_points(tour_id TEXT NOT NULL REFERENCES '
            'tours(id) ON DELETE CASCADE, time_ms INTEGER NOT NULL, '
            'lat REAL NOT NULL, lon REAL NOT NULL, elevation REAL, '
            'speed REAL, accuracy REAL)',
          );
          await db.execute(
            'CREATE TABLE health_samples(tour_id TEXT NOT NULL REFERENCES '
            'tours(id) ON DELETE CASCADE, kind TEXT NOT NULL, '
            'time_ms INTEGER NOT NULL, end_ms INTEGER, value REAL NOT NULL, '
            'source TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE planned_routes(id TEXT PRIMARY KEY, '
            'created_ms INTEGER NOT NULL, json TEXT NOT NULL)',
          );
        },
      ),
    );
    final start = at(0).millisecondsSinceEpoch;
    await old.insert('tours', {
      'id': 'a',
      'name': 'Alt',
      'sport': 'cycling',
      'start_ms': start,
      'end_ms': start + 60000,
      'distance_m': 0.0,
      'moving_ms': 0,
      'ascent_m': 0.0,
      'average_heart_rate': 120.0,
    });
    for (var s = 0; s <= 60; s += 10) {
      await old.insert('health_samples', {
        'tour_id': 'a',
        'kind': 'heartRate',
        'time_ms': start + s * 1000,
        'value': 120.0,
        'source': 'bluetooth',
      });
    }
    await old.close();

    final updated = await SqliteStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
    );
    final tours = TourLibrary(updated, health);
    await tours.reload();
    expect(tours.tours.single.name, 'Alt');
    expect(tours.tours.single.heartSeconds, isNull);
    await tours.completeSummaries(BikeKind.gravel);
    expect(tours.tours.single.heartSeconds, {120: 60});
    expect(tours.tours.single.maxSpeed, 0);
    expect(tours.tours.single.outline, isEmpty);
    expect(tours.tours.single.bike, BikeKind.gravel);
    expect((await updated.load('a'))!.health.length, 7);
    await updated.close();
    folder.deleteSync(recursive: true);
  });

  test('keeps planned routes', () async {
    await library.saveRoute(straight([metres(0), metres(10)]));
    expect(library.routes.single.points.length, 2);
    await library.deleteRoute('r');
    expect(library.routes, isEmpty);
  });
}
