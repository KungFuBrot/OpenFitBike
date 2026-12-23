import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openfitbike/logic/map_style.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/style_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A small style in the order of the real ones: in the dark style, the names
/// of lakes come before the streets.
Map<String, Object?> sample() => {
  'version': 8,
  'glyphs': 'g',
  'sources': {
    'openmaptiles': {'type': 'vector'},
  },
  'layers': [
    {'id': 'background', 'type': 'background'},
    {
      'id': 'water_name',
      'type': 'symbol',
      'layout': {
        'text-field': ['get', 'name_en'],
      },
    },
    {'id': 'road_minor', 'type': 'line'},
    {'id': 'road_oneway', 'type': 'symbol', 'layout': <String, Object?>{}},
    {'id': 'bridge', 'type': 'line'},
    {
      'id': 'highway_name',
      'type': 'symbol',
      'layout': {
        'text-font': ['Noto Sans Regular'],
        'text-field': [
          'coalesce',
          ['get', 'name_en'],
          ['get', 'name'],
        ],
      },
    },
    {
      'id': 'shield',
      'type': 'symbol',
      'layout': {
        'text-field': ['get', 'ref'],
      },
    },
  ],
};

Map<String, Object?> prepare(Map<String, Object?> base, [Sport? sport]) =>
    prepareStyle(
      base,
      dark: false,
      sport: sport ?? Sport.cycling,
      routeColor: '#0000ff',
      trackColor: '#ff0000',
    );

void main() {
  test('own lines lie above the streets and below the names', () {
    final style = prepare(sample());
    final ids = [for (final l in style['layers']! as List) l['id'] as String];
    for (final own in ['own-ways', 'own-route-line', 'own-track-end-line']) {
      expect(ids.indexOf(own), greaterThan(ids.indexOf('bridge')));
      expect(ids.indexOf(own), lessThan(ids.indexOf('highway_name')));
    }
    expect(ids.last, 'own-position-icons');
    expect((style['sources']! as Map).keys, containsAll(MapSource.all));
    // MapLibre gets it as text.
    expect(jsonDecode(jsonEncode(style)), isA<Map<String, dynamic>>());
  });

  test('names are German and street numbers stay', () {
    final layers = prepare(sample())['layers']! as List;
    Object? field(String id) =>
        (layers.firstWhere((l) => l['id'] == id)['layout']
            as Map)['text-field'];
    expect('${field('highway_name')}', contains('name:de'));
    expect('${field('water_name')}', isNot(contains('name_en')));
    expect(field('shield'), ['get', 'ref']);
    final names = layers.firstWhere((l) => l['id'] == 'highway_name');
    expect((names['layout'] as Map)['text-font'], ['Noto Sans Regular']);
  });

  test('highlights the ways of the sport', () {
    String ways(Sport sport) => jsonEncode(
      (prepare(sample(), sport)['layers']! as List).firstWhere(
        (l) => l['id'] == 'own-ways',
      ),
    );
    expect(ways(Sport.cycling), contains('cycleway'));
    expect(ways(Sport.hiking), contains('footway'));
    expect(ways(Sport.hiking), isNot(contains('cycleway')));
  });

  test('works without streets, so that the way shows offline', () {
    final style = prepare(plainStyle(dark: true));
    final ids = [for (final l in style['layers']! as List) l['id']];
    expect(ids, contains('own-track-line'));
    expect(ids, isNot(contains('own-ways')));
  });

  test('shapes are GeoJSON with longitude first', () {
    final line = lineShape([(52, 13), (53, 14)]);
    expect(jsonEncode(line), contains('[[13.0,52.0],[14.0,53.0]]'));
    expect(lineShape([(52, 13)]), emptyShapes);
  });

  group('style store', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('keeps a style for the next start without internet', () async {
      var requests = 0;
      final online = StyleStore(
        client: MockClient((_) async {
          requests++;
          return http.Response(jsonEncode(sample()), 200);
        }),
      );
      expect((await online.load(dark: false))['glyphs'], 'g');
      await online.load(dark: false);
      expect(requests, 1);
      final offline = StyleStore(
        client: MockClient((_) => throw http.ClientException('offline')),
      );
      expect((await offline.load(dark: false))['glyphs'], 'g');
    });

    test('has a plain style when there is nothing, and tries again', () async {
      var works = false;
      final store = StyleStore(
        client: MockClient(
          (_) async => works
              ? http.Response(jsonEncode(sample()), 200)
              : http.Response('<html>', 502),
        ),
      );
      expect((await store.load(dark: true))['sources'], isEmpty);
      works = true;
      expect((await store.load(dark: true))['sources'], isNotEmpty);
    });

    test('does not store rubbish', () async {
      final store = StyleStore(
        client: MockClient((_) async => http.Response('<html>', 200)),
      );
      expect((await store.load(dark: false))['sources'], isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('mapStyle.light'), isNull);
    });
  });
}
