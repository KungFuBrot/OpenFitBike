import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:openfitbike/language.dart';
import 'package:openfitbike/logic/given_tour.dart';
import 'package:openfitbike/logic/surroundings.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/tour_guide.dart';

/// Metres north and east of 52° N, 13° E.
LatLng _at(double north, [double east = 0]) =>
    LatLng(52 + north / 111195.08, 13 + east / 68460);

Map<String, Object> _place(
  String title,
  double north, {
  double east = 0,
  String? type,
}) {
  final p = _at(north, east);
  return {'title': title, 'lat': p.latitude, 'lon': p.longitude, 'type': ?type};
}

http.Response _json(Object? body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: status == 429 ? {'retry-after': '3'} : const {},
);

Map<String, Object> photoPage(
  String file, {
  String artist = '<a href="//commons.wikimedia.org/wiki/User:Ada">Ada</a>',
  int width = 4000,
  int height = 3000,
  Map<String, String> more = const {},
}) => {
  'title': 'File:$file',
  'imageinfo': [
    {
      'width': width,
      'height': height,
      'url': 'https://upload.wikimedia.org/a/$file',
      'thumburl': 'https://thumb.wikimedia.org/a/$file/500px-$file?x=1',
      'descriptionurl': 'https://commons.wikimedia.org/wiki/File:$file',
      'extmetadata': {
        for (final MapEntry(:key, :value) in {
          'Artist': artist,
          'LicenseShortName': 'CC BY-SA 4.0',
          'LicenseUrl': 'https://creativecommons.org/licenses/by-sa/4.0',
          ...more,
        }.entries)
          key: {'value': value},
      },
    },
  ],
};

/// Answers like Wikipedia, Wikidata and Commons.
class FakeWiki {
  FakeWiki({
    this.places = const [],
    this.photos = const [],
    this.articles = const {},
    this.pages = const {},
  });
  List<Map<String, Object>> places;
  List<Map<String, Object>> photos;
  Map<String, Map<String, Object>> articles;
  Map<String, Map<String, Object>> pages;
  final asked = <Uri>[];

  /// What to answer instead, one after the other.
  final failures = <http.Response>[];

  late final client = MockClient((r) async {
    asked.add(r.url);
    if (failures.isNotEmpty) return failures.removeAt(0);
    expect('${r.url}'.length, lessThan(4100));
    final q = r.method == 'POST' ? r.bodyFields : r.url.queryParameters;
    if (r.url.host.contains('wikidata')) {
      return _json({
        'entities': {
          q['ids']!: {
            'sitelinks': q['ids'] == 'Q1'
                ? {
                    'dewiki': {'title': 'Seeweg'},
                  }
                : <Object>[],
          },
        },
      });
    }
    final isCommons = r.url.host.contains('commons');
    if (q['list'] == 'geosearch') {
      return _json({
        'query': {'geosearch': isCommons ? photos : places},
      });
    }
    final titles = q['titles']!.split('|');
    return _json({
      'query': {
        'pages': [
          for (final title in titles)
            if (isCommons)
              photoPage(title.substring(5))
            else if (q['prop']!.contains('extracts'))
              {
                'title': title,
                ...?articles[title],
                if (articles[title] == null) 'missing': true,
              }
            else
              {'title': title, 'length': 5000, ...?pages[title]},
        ],
      },
    });
  });
}

bool _always() => true;

void main() {
  group('the map data about a way', () {
    WayFacts of(Map<String, dynamic> tags) => WayFacts.fromTags(7, tags);

    test('prefers German texts', () {
      final facts = of({
        'name': 'Seeweg',
        'description': 'Around the lake',
        'description:de': 'Rund um den See',
        'symbol': 'white flash on red square',
        'symbol:de': 'weißer Blitz auf rotem Quadrat',
        'wikipedia': 'de:Seeweg (Harz)',
        'wikidata': 'Q1',
      });
      expect(facts.text, 'Rund um den See');
      expect(facts.sign, 'weißer Blitz auf rotem Quadrat');
      expect(facts.articles, {Language.german: 'Seeweg (Harz)'});
      expect(facts.wikidata, 'Q1');
    });

    test('leaves out what says nothing', () {
      final facts = of({
        'name': 'Seeweg',
        'description': 'Seeweg',
        'symbol': 'green_cross',
        'wikipedia': 'it:Sentiero',
      });
      expect(facts.text, isEmpty);
      expect(facts.sign, isEmpty);
      expect(facts.articles, isEmpty);
    });

    test('opens only pages of the web', () {
      expect('${of({'website': 'www.weg.de'}).website}', 'https://www.weg.de');
      expect(
        '${of({'url': 'http://weg.de/a;http://weg.de/b'}).website}',
        'http://weg.de/a',
      );
      for (final bad in [
        'tel:+49123',
        'intent://weg.de/#x',
        'file:///a.b',
        'x',
      ]) {
        expect(of({'website': bad}).website, isNull, reason: bad);
      }
    });

    test('knows pictures on Commons in each spelling', () {
      for (final (key, value) in [
        ('wikimedia_commons', 'File:Der_See.jpg'),
        ('image', 'https://commons.wikimedia.org/wiki/File:Der_See.jpg'),
        (
          'image',
          'https://upload.wikimedia.org/wikipedia/commons/3/3f/Der_See.jpg',
        ),
      ]) {
        expect(of({key: value}).picture, 'Der See.jpg', reason: value);
      }
      expect(of({'image': 'https://weg.de/a.jpg'}).picture, isNull);
      expect(of({'wikimedia_commons': 'Category:Seen'}).picture, isNull);
      expect(of({'image': 'File:100%.jpg'}).picture, isNull);
    });

    test('is saved with the route', () {
      final facts = of({
        'description': 'Rund um den See',
        'symbol': 'Blauer Punkt',
        'website': 'https://weg.de/see',
        'wikipedia': 'de:Seeweg',
        'wikidata': 'Q1',
        'wikimedia_commons': 'File:Der See.jpg',
      });
      final tour = GivenTour(
        name: 'Seeweg',
        sport: Sport.hiking,
        points: [_at(0), _at(1000)],
        facts: facts,
      );
      final route = plainRoute(tour.reversed);
      final json = jsonDecode(jsonEncode(route.toJson()));
      final again = GivenTour.of(PlannedRoute.fromJson(json)).facts!;
      expect(again.toJson(), facts.toJson());
      expect(again.id, 7);
    });
  });

  group('beside the way', () {
    final line = [_at(0), _at(10000)];

    test('finds places near the line, in metres along it', () {
      final spots = spotsAlong(
        [
          _place('Weit weg', 3000, east: 900),
          _place('Mühle', 7000, east: -200),
          _place('File:See.jpg', 2000, east: 50),
          _place('Hinter dem Ende', 10300),
          _place('Kreis', 5000, type: 'adm2nd'),
          _place('Mühle', 7000, east: -200),
        ],
        line,
        reach: 500,
      );
      expect(spots.map((s) => s.title), [
        'See.jpg',
        'Mühle',
        'Hinter dem Ende',
      ]);
      expect(spots[1].along, closeTo(7000, 10));
      expect(spots[1].away, closeTo(200, 2));
      expect(spots[2].along, closeTo(10000, 10));
    });

    test('covers the way with few circles', () {
      expect(
        areasAlong([_at(0), _at(3000)], reach: 500, most: 4),
        hasLength(1),
      );
      for (final metres in [3000.0, 20000.0, 60000.0]) {
        final way = [_at(0), _at(metres / 2, 4000), _at(metres)];
        final areas = areasAlong(way, reach: 500, most: 4);
        expect(areas.length, lessThanOrEqualTo(4));
        for (var i = 0; i <= 50; i++) {
          final p = pointAlong(way, lengthOf(way) * i / 50);
          expect(
            areas.any(
              (a) => const Distance().distance(a.centre, p) <= a.radius,
            ),
            isTrue,
            reason: '$metres, $i',
          );
        }
      }
      // Wikipedia searches ten kilometres at most.
      final long = areasAlong([_at(0), _at(200000)], reach: 500, most: 4);
      expect(long.map((a) => a.radius), everyElement(10000));
    });

    test('knows in English what is worth a stop', () {
      language = Language.english;
      addTearDown(() => language = Language.german);
      final pages = <String, Map<String, dynamic>>{
        'Burg': {'description': 'Castle in the town of Wernigerode'},
        'Ort': {'description': 'Town in Saxony-Anhalt, Germany'},
        'Halt': {'description': 'Railway station in Germany'},
        'See': {'description': 'Lake in Germany'},
      };
      final sights = chooseSights(
        [
          for (final (i, title) in pages.keys.indexed)
            (title: title, along: 100.0 * i, away: 10),
        ],
        pages,
        length: 1000,
        most: 4,
      );
      expect(sights.map((s) => s.title), ['Burg', 'See']);
    });

    test('picks what is worth a stop, from the whole way', () {
      Spot spot(String title, double along) =>
          (title: title, along: along, away: 10);
      final spots = [
        for (var i = 0; i < 9; i++) spot('Kirche $i', 100.0 + i),
        spot('Amt', 4000),
        spot('Berghof', 5000),
        spot('Hexentanzplatz', 9000),
      ];
      final pages = <String, Map<String, dynamic>>{
        for (var i = 0; i < 9; i++)
          'Kirche $i': {'description': 'Kirche im Dorf', 'length': 9000 - i},
        'Amt': {'description': 'Bundesministerium', 'length': 90000},
        'Berghof': {'description': 'Bauernhof', 'length': 800},
        'Hexentanzplatz': {'length': 5000},
      };
      final sights = chooseSights(spots, pages, length: 10000, most: 4);
      expect(sights.map((s) => s.title), [
        'Kirche 0',
        'Kirche 1',
        'Berghof',
        'Hexentanzplatz',
      ]);
    });
  });

  group('pictures', () {
    test('name their author and licence', () {
      final photo = parsePhotos([
        photoPage(
          'Der See - panoramio (3).jpg',
          more: {'ImageDescription': 'Harz'},
        ),
      ]).values.single;
      expect(photo.author, 'Ada');
      expect(photo.licence, 'CC BY-SA 4.0');
      expect(photo.licenceUrl!.host, 'creativecommons.org');
      expect(photo.caption, 'Der See');
      expect(photo.large.path, contains('/1280px-'));
    });

    test('are not shown without an author or against somebody\'s rights', () {
      expect(parsePhotos([photoPage('a.jpg', artist: '')]), isEmpty);
      expect(
        parsePhotos([
          photoPage('a.jpg', more: {'Restrictions': 'personality'}),
        ]),
        isEmpty,
      );
      expect(
        parsePhotos([
          {'title': 'File:a.jpg', 'missing': true},
        ]),
        isEmpty,
      );
    });

    test('stay small when there is no larger one', () {
      final photo = parsePhotos([photoPage('a.jpg', width: 900, height: 600)])
          .values
          .single;
      expect('${photo.large}', 'https://upload.wikimedia.org/a/a.jpg');
    });

    test('from the air, maps and species do not count', () {
      expect(isView('Kramer von Süden.JPG'), isTrue);
      expect(isView('Bayerische Vermessungsverwaltung - DOP.jpg'), isFalse);
      expect(isView('Golovinomyces orontii 209820889.jpg'), isFalse);
      expect(isView('Karte.svg'), isFalse);
      expect(isView('Lok (15204745836).jpg'), isTrue);
    });

    test('come without markup', () {
      expect(
        plainText('<b>Blick</b> &amp; <a href="x">See</a> , M&#252;hle&nbsp;1'),
        'Blick & See, Mühle 1',
      );
    });
  });

  group('the guide', () {
    final line = [_at(0), _at(2500), _at(5000)];
    const facts = WayFacts(id: 7);

    TourGuide guide(FakeWiki wiki) =>
        TourGuide(client: wiki.client, patience: Duration.zero);

    test('shows sights with their picture and fills up with photos', () async {
      final wiki = FakeWiki(
        places: [
          _place('Mühle', 4000, east: 300),
          _place('Schule', 2000, type: 'edu'),
        ],
        pages: {
          'Mühle': {
            'description': 'Wassermühle',
            'pageimage': 'Alte_Mühle.jpg',
          },
        },
        photos: [
          _place('File:Blick.jpg', 1000, east: 20),
          _place('File:Fern.jpg', 1000, east: 400),
          _place('File:Karte.png', 1000),
        ],
      );
      final service = guide(wiki);
      final found = await service.along(
        line,
        facts,
        first: ['Der Weg.jpg'],
        wanted: _always,
      );
      final sight = found.sights.single;
      expect(sight.title, 'Mühle');
      expect(sight.along, closeTo(4000, 10));
      expect(sight.photo!.file, 'Alte Mühle.jpg');
      expect(found.photos.map((p) => p.caption), ['Der Weg', 'Blick', 'Mühle']);
      // Within what Wikipedia allows per minute.
      expect(wiki.asked, hasLength(5));

      await service.along(line, facts, wanted: _always);
      expect(wiki.asked, hasLength(5));
    });

    test('also asks for many long names', () async {
      String name(int i) =>
          'Blick über den schönen großen See im Harz ${i + 1}';
      final wiki = FakeWiki(
        photos: [
          for (var i = 0; i < 45; i++)
            _place('File:${name(i)}.jpg', 100.0 + i * 100),
        ],
      );
      final found = await guide(wiki).along(line, facts, wanted: _always);
      expect(found.photos, hasLength(10));
      expect(found.photos.first.caption, name(0));
    });

    test('finds the article of the way', () async {
      final wiki = FakeWiki(
        articles: {
          'Seeweg': {'extract': 'Der Seeweg () führt um den See (Harz).'},
          'Weg': {
            'extract': 'Weg steht für:',
            'pageprops': {'disambiguation': ''},
          },
        },
      );
      final service = guide(wiki);
      Future<String?> text(WayFacts facts) async =>
          (await service.aboutWay(facts, wanted: _always))?.text;
      const byNumber = WayFacts(id: 1, wikidata: 'Q1');
      expect(await text(byNumber), 'Der Seeweg führt um den See (Harz).');
      expect(await text(const WayFacts(id: 1, wikidata: 'Q2')), isNull);
      for (final title in ['Weg', 'Fehlt']) {
        final facts = WayFacts(id: 1, articles: {Language.german: title});
        expect(await text(facts), isNull, reason: title);
      }
      final asked = wiki.asked.length;
      expect(await text(const WayFacts(id: 1)), isNull);
      expect(wiki.asked, hasLength(asked));
    });

    test('prefers English articles in English', () async {
      language = Language.english;
      addTearDown(() => language = Language.german);
      final wiki = FakeWiki(
        articles: {
          'Seeweg': {'extract': 'Der Seeweg.'},
          'Lake Trail': {'extract': 'The Lake Trail.'},
        },
      );
      final service = guide(wiki);
      Future<Article?> about(Map<String, dynamic> tags) =>
          service.aboutWay(WayFacts.fromTags(1, tags), wanted: _always);
      final english = await about({
        'wikipedia': 'de:Seeweg',
        'wikipedia:en': 'Lake Trail',
      });
      expect(english!.text, 'The Lake Trail.');
      expect(english.url.host, 'en.wikipedia.org');
      // Many ways only have a German one.
      final german = await about({'wikipedia': 'de:Seeweg', 'wikidata': 'Q1'});
      expect(german!.text, 'Der Seeweg.');
      expect(german.url.host, 'de.wikipedia.org');

      await service.along(line, facts, wanted: _always);
      final hosts = wiki.asked.map((u) => u.host).toSet();
      expect(hosts, contains('en.wikipedia.org'));
    });

    test('waits when it is told to', () async {
      final wiki = FakeWiki(
        articles: {
          'Seeweg': {'extract': 'Der Seeweg.'},
        },
      );
      wiki.failures.addAll([
        _json('Too many requests', 429),
        _json({
          'error': {'code': 'cirrussearch-too-busy-error'},
        }),
      ]);
      final article = await guide(wiki).article('Seeweg', wanted: _always);
      expect(article!.text, 'Der Seeweg.');
      expect(wiki.asked, hasLength(3));
    });

    test('gives up after three attempts and tries anew later', () async {
      final wiki = FakeWiki(
        articles: {
          'Seeweg': {'extract': 'Der Seeweg.'},
        },
      );
      wiki.failures.addAll([for (var i = 0; i < 3; i++) _json('', 429)]);
      final service = guide(wiki);
      await expectLater(
        service.article('Seeweg', wanted: _always),
        throwsA(isA<http.ClientException>()),
      );
      expect(await service.article('Seeweg', wanted: _always), isNotNull);
    });

    test('asks nothing more once the page is closed', () async {
      final wiki = FakeWiki();
      await expectLater(
        guide(wiki).along(line, facts, wanted: () => wiki.asked.isEmpty),
        throwsA(isA<Exception>()),
      );
      expect(wiki.asked, hasLength(1));
    });
  });

  test('knows the article about the way by its name', () {
    expect(isAbout('Goetheweg (Harz)', 'Goetheweg'), isTrue);
    expect(isAbout('Harzer-Hexen-Stieg', 'Harzer Hexenstieg'), isTrue);
    expect(isAbout('Eckerloch', 'Eckerlochstieg'), isFalse);
  });
}
