import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/data/tour_files.dart';
import 'package:openfitbike/logic/stats.dart';
import 'package:openfitbike/models.dart';

import 'helpers.dart';

TourData sample({String id = 'a', String name = 'Müggelsee & <zurück>'}) {
  final track = [
    for (var i = 0; i < 60; i++)
      north(i, i * 5.0, elevation: 40.5, speed: 5, accuracy: 3),
  ];
  final health = [
    for (var i = 0; i < 60; i += 2)
      heart(i, 100.0 + i, source: bluetoothSource),
    HealthSample(
      kind: HealthKind.activeEnergy,
      time: at(0),
      end: at(59),
      value: 12.5,
      source: 'fitbit',
    ),
  ];
  final tour = Tour(
    id: id,
    name: name,
    sport: Sport.cycling,
    bike: BikeKind.gravel,
    start: at(0),
    end: at(59),
  );
  return TourData(summarize(tour, track, health), track, health);
}

void main() {
  test('JSON keeps everything', () {
    final original = sample();
    final read = TourFiles.decode(
      TourFiles.encode([original], ExportFormat.json),
    ).single;
    expect(read.tour.id, original.tour.id);
    expect(read.tour.name, original.tour.name);
    expect(read.tour.start, original.tour.start);
    expect(read.tour.end, original.tour.end);
    expect(read.tour.distance, original.tour.distance);
    expect(read.tour.energy, 12.5);
    expect(read.tour.bike, BikeKind.gravel);
    expect(read.track.length, 60);
    expect(read.track[7].speed, 5);
    expect(read.track[7].accuracy, 3);
    expect(read.health.length, original.health.length);
    expect(read.health.first.source, bluetoothSource);
  });

  test('the weight log is only in the file with all tours', () {
    final weights = [BodyWeight(at(0), 80), BodyWeight(at(90000), 79.4)];
    final all = TourFiles.encode(
      [sample()],
      ExportFormat.json,
      weights: weights,
    );
    expect(TourFiles.decode(all).length, 1);
    final read = TourFiles.weights(all);
    expect(read.map((w) => w.kilograms), [80, 79.4]);
    expect(read.last.time, at(90000));
    final single = TourFiles.encode([sample()], ExportFormat.json);
    expect(utf8.decode(single), isNot(contains('weights')));
    expect(TourFiles.weights(single), isEmpty);
    final gpx = TourFiles.encode([sample()], ExportFormat.gpx);
    expect(TourFiles.weights(gpx), isEmpty);
  });

  test('GPX keeps track, elevation and heart rate', () {
    final original = sample();
    final bytes = TourFiles.encode([original], ExportFormat.gpx);
    expect(utf8.decode(bytes), contains('<gpxtpx:hr>100</gpxtpx:hr>'));
    final read = TourFiles.decode(bytes).single;
    expect(read.tour.name, original.tour.name);
    expect(read.tour.start, original.tour.start);
    expect(read.tour.distance, closeTo(original.tour.distance, 0.5));
    expect(read.track[5].elevation, 40.5);
    expect(read.health, isNotEmpty);
    expect(
      read.tour.averageHeartRate,
      closeTo(original.tour.averageHeartRate!, 1.5),
    );
  });

  test('reads GPX files of other apps', () {
    const gpx = '''
<?xml version="1.0"?>
<gpx version="1.1" creator="Garmin" xmlns="http://www.topografix.com/GPX/1/1"
 xmlns:ns3="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
<trk><type>hiking</type><trkseg>
<trkpt lat="47.1" lon="11.2"><ele>900</ele><time>2026-05-01T08:00:00Z</time>
<extensions><ns3:TrackPointExtension><ns3:hr>99</ns3:hr></ns3:TrackPointExtension></extensions></trkpt>
<trkpt lat="47.1005" lon="11.2"><time>2026-05-01T08:00:30.500Z</time></trkpt>
</trkseg></trk></gpx>''';
    final data = TourFiles.decode(
      utf8.encode('\uFEFF$gpx'),
      fileName: 'Alm.gpx',
    ).single;
    expect(data.tour.name, 'Alm');
    expect(data.tour.sport, Sport.hiking);
    expect(data.tour.distance, closeTo(55.6, 0.5));
    expect(data.health.single.value, 99);
  });

  test('explains unusable files', () {
    Matcher says(String text) => throwsA(
      isA<FormatException>().having(
        (e) => e.message,
        'message',
        contains(text),
      ),
    );
    void expectSays(String content, String text) =>
        expect(() => TourFiles.decode(utf8.encode(content)), says(text));
    expectSays('hello', 'Unbekanntes Format');
    expectSays('{"a":1}', 'keine OpenHikeAndBike-Datei');
    expectSays('{"format":"openfit', 'beschädigt');
    expectSays(
      '{"format":"openfitbike","version":1,"tours":[{}]}',
      'beschädigt',
    );
    expectSays('{"format":"openfitbike","version":9,"tours":[]}', 'neueren');
    expectSays('<gpx><trk>', 'beschädigt');
    expectSays('<html></html>', 'keine GPX-Datei');
    expectSays(
      '<gpx><trk><trkseg><trkpt lat="1" lon="2"/></trkseg></trk></gpx>',
      'keine Zeitstempel',
    );
    expect(
      () => TourFiles.decode(
        // Not valid UTF-8.
        TourFiles.encode(const [], ExportFormat.json)..[3] = 0xFF,
      ),
      says('keine Textdatei'),
    );
  });

  test('imports every tour only once', () async {
    final store = MemoryStore();
    expect(await importTours(store, [sample()]), (added: 1, skipped: 0));
    expect(await importTours(store, [sample()]), (added: 0, skipped: 1));
    // The same tour as GPX has another id but the same start.
    final gpx = TourFiles.decode(
      TourFiles.encode([sample()], ExportFormat.gpx),
    );
    expect(await importTours(store, gpx), (added: 0, skipped: 1));
  });
}
