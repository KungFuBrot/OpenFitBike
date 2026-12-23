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
    expect(await recorder.start(name: 'Runde'), isNull);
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

  test('keeps planned routes', () async {
    await library.saveRoute(straight([metres(0), metres(10)]));
    expect(library.routes.single.points.length, 2);
    await library.deleteRoute('r');
    expect(library.routes, isEmpty);
  });
}
