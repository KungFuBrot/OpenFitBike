import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../language.dart' as app show language;
import '../language.dart';
import '../logic/geo.dart';
import '../logic/given_tour.dart' show lengthOf;
import '../logic/surroundings.dart';
import '../models.dart';

/// Nobody waits for the answer any more.
class _Unwanted implements Exception {}

/// Texts and pictures for ready-made tours, from Wikipedia and Wikimedia
/// Commons. They allow a program without a login few requests per minute, so
/// this one asks one after the other, asks for much at once and waits when it
/// is told to.
class TourGuide {
  TourGuide({http.Client? client, this.patience = const Duration(seconds: 1)})
    : _client = client ?? http.Client();
  final http.Client _client;

  /// How long one second of waiting takes. Tests are in a hurry.
  final Duration patience;

  /// Answers of this run of the app.
  final _articles = <(Language, String), Article?>{};
  final _surroundings = <String, Surroundings>{};

  /// Beside the way, in metres: what one can see or walk to, and where
  /// somebody on the way took a picture.
  static const _reach = 500.0;
  static const _photoReach = 120.0;

  /// How much one page shows.
  static const _mostSights = 12;
  static const _mostPhotos = 10;

  /// The article about the way itself. Null when there is none. Many ways only
  /// have a German one, and in English that is better than nothing.
  Future<Article?> aboutWay(
    WayFacts facts, {
    required bool Function() wanted,
  }) async {
    var titles = facts.articles;
    if (titles[language] == null) {
      if (facts.wikidata case final id?) {
        titles = {...await _titlesOf(id, wanted), ...titles};
      }
    }
    for (final l in {language, Language.german}) {
      if (titles[l] case final title?) {
        return article(title, language: l, wanted: wanted);
      }
    }
    return null;
  }

  /// The beginning of an article, by default in the language of the app.
  Future<Article?> article(
    String title, {
    Language? language,
    required bool Function() wanted,
  }) async {
    final from = language ?? app.language;
    final key = (from, title);
    if (_articles.containsKey(key)) return _articles[key];
    final answer = await _ask(wikipediaUrl(from), {
      'action': 'query',
      'prop': 'extracts|pageimages|pageprops',
      'titles': title,
      'redirects': '1',
      'exintro': '1',
      'explaintext': '1',
      'piprop': 'name',
      'ppprop': 'disambiguation',
    }, wanted);
    final page = _pages(answer).firstOrNull;
    final text = (page?['extract'] as String? ?? '')
        // Here was a sound or a sign that plain text leaves out.
        .replaceAll(RegExp(r'\s*\([\s,;]*\)'), '')
        .trim();
    final isList = (page?['pageprops'] as Map?)?['disambiguation'] != null;
    return _articles[key] = page == null || text.isEmpty || isList
        ? null
        : Article(
            title: page['title'] as String,
            language: from,
            text: text,
            picture: (page['pageimage'] as String?)?.replaceAll('_', ' '),
          );
  }

  /// What there is to see along [points], the line of the way with [facts].
  /// [first] are pictures of the way itself. [onSights] gets the sights before
  /// their pictures are there.
  Future<Surroundings> along(
    List<LatLng> points,
    WayFacts facts, {
    List<String> first = const [],
    void Function(List<Sight>)? onSights,
    required bool Function() wanted,
  }) async {
    // A saved tour can begin elsewhere or go the other way.
    final key =
        '${language.code}/${facts.id}/${points.first}/${points.last}/'
        '${points.length}';
    if (_surroundings[key] case final known?) return known;
    final wikipedia = wikipediaUrl(language);
    final line = outline(points, limit: 400);
    final length = lengthOf(line);
    final found = [
      for (final area in areasAlong(line, reach: _reach, most: 4))
        ...await _near(wikipedia, area, wanted, {'gsprop': 'type'}),
    ];
    // One request takes 50 titles. The nearest ones go first.
    final spots = spotsAlong(found, line, reach: _reach).take(50).toList();
    final pages = spots.isEmpty
        ? const <Map<String, dynamic>>[]
        : _pages(
            await _ask(wikipedia, {
              'action': 'query',
              'prop': 'pageimages|description|info',
              'titles': spots.map((s) => s.title).join('|'),
              'piprop': 'name',
              'pilimit': '50',
            }, wanted),
          );
    final byTitle = {for (final p in pages) p['title'] as String: p};
    var sights = chooseSights(
      spots,
      byTitle,
      length: length,
      most: _mostSights,
    );
    if (sights.isNotEmpty) onSights?.call(sights);
    final files = {
      for (final sight in sights)
        if (byTitle[sight.title]!['pageimage'] case final String file)
          if (isView(file)) sight.title: file.replaceAll('_', ' '),
    };

    // In the open country few places have an article, but somebody was there
    // with a camera.
    var taken = const <Spot>[];
    if (first.length + files.length < _mostPhotos) {
      final radius = (length / 4 + _photoReach).ceil().clamp(500, 10000);
      final photos = [
        for (final share in const [0.25, 0.75])
          ...await _near(
            commonsUrl,
            (centre: pointAlong(line, length * share), radius: radius),
            wanted,
            {'gsnamespace': '6'},
          ),
      ];
      taken = [
        for (final spot in spotsAlong(photos, line, reach: _photoReach))
          if (isView(spot.title) && !files.containsValue(spot.title)) spot,
      ].take(50 - first.length - files.length).toList();
    }
    final wantedFiles = {
      ...first,
      ...files.values,
      for (final spot in taken) spot.title,
    };
    final photos = wantedFiles.isEmpty
        ? const <String, Photo>{}
        : parsePhotos(
            _pages(
              await _ask(commonsUrl, {
                'action': 'query',
                'prop': 'imageinfo',
                'titles': wantedFiles.map((f) => 'File:$f').join('|'),
                'iiprop': 'url|size|extmetadata',
                'iiurlwidth': '$photoWidth',
                'iiextmetadatalanguage': language.code,
                'iiextmetadatafilter':
                    'Artist|Attribution|LicenseShortName|LicenseUrl|'
                    'ImageDescription|Assessments|Restrictions',
              }, wanted),
            ),
          );
    sights = [
      for (final s in sights)
        s.withPhoto(photos[files[s.title]]?.withCaption(s.title)),
    ];
    final own = [for (final file in first) ?photos[file]];
    final ofSights = [for (final s in sights) ?s.photo];
    final others = choosePhotos(
      [
        for (final spot in taken)
          if (photos[spot.title] case final photo?) (spot, photo),
      ],
      length: length,
      most: (_mostPhotos - own.length - ofSights.length).clamp(0, _mostPhotos),
    );
    return _surroundings[key] = Surroundings(
      sights: sights,
      photos: {
        for (final p in [...own, ...others, ...ofSights]) p.file: p,
      }.values.toList(),
    );
  }

  /// The titles of the articles about something on Wikidata.
  Future<Map<Language, String>> _titlesOf(
    String id,
    bool Function() wanted,
  ) async {
    if (!RegExp(r'^Q\d+$').hasMatch(id)) return const {};
    final answer = await _ask(wikidataUrl, {
      'action': 'wbgetentities',
      'ids': id,
      'props': 'sitelinks',
      'sitefilter': Language.values.map((l) => '${l.code}wiki').join('|'),
    }, wanted);
    final entity = (answer['entities'] as Map?)?[id] as Map?;
    final links = entity?['sitelinks'];
    // Without any link this is a list instead of a map.
    if (links is! Map) return const {};
    return {
      for (final l in Language.values)
        if (links['${l.code}wiki'] case {'title': final String title}) l: title,
    };
  }

  Future<List<Map<String, dynamic>>> _near(
    Uri url,
    Area area,
    bool Function() wanted,
    Map<String, String> more,
  ) async {
    final answer = await _ask(url, {
      'action': 'query',
      'list': 'geosearch',
      'gscoord':
          '${area.centre.latitude.toStringAsFixed(4)}|'
          '${area.centre.longitude.toStringAsFixed(4)}',
      'gsradius': '${area.radius}',
      'gslimit': '500',
      ...more,
    }, wanted);
    return ((answer['query'] as Map?)?['geosearch'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
  }

  static List<Map<String, dynamic>> _pages(Map<String, dynamic> answer) => [
    for (final page
        in ((answer['query'] as Map?)?['pages'] as List? ?? const [])
            .cast<Map<String, dynamic>>())
      if (page['missing'] != true) page,
  ];

  // Browsers do not let pages set this header.
  static const headers = kIsWeb
      ? <String, String>{}
      : {'User-Agent': userAgent};

  /// The request before this one.
  Future<void> _last = Future.value();

  Future<Map<String, dynamic>> _ask(
    Uri url,
    Map<String, String> query,
    bool Function() wanted,
  ) {
    final result = _last.then((_) => _get(url, query, wanted));
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<Map<String, dynamic>> _get(
    Uri url,
    Map<String, String> query,
    bool Function() wanted,
  ) async {
    final fields = {...query, 'format': 'json', 'formatversion': '2'};
    // Lets the demo in a browser read the answer.
    const open = {'origin': '*'};
    final address = url.replace(queryParameters: {...fields, ...open});
    // Many long titles make an address that servers turn down.
    final isLong = '$address'.length > 4000;
    for (var attempt = 1; ; attempt++) {
      if (!wanted()) throw _Unwanted();
      var seconds = 5;
      final response =
          await (isLong
                  ? _client.post(
                      url.replace(queryParameters: open),
                      headers: headers,
                      body: fields,
                    )
                  : _client.get(address, headers: headers))
              .timeout(networkTimeout);
      if (response.statusCode == 200) {
        final answer =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        // A busy search is reported here, with status 200.
        if (answer['error'] == null) return answer;
      } else if (response.statusCode == 429 || response.statusCode == 503) {
        final told = int.tryParse(response.headers['retry-after'] ?? '');
        seconds = (told ?? 15).clamp(1, 60) + 1;
      }
      if (attempt == 3) {
        throw http.ClientException('No answer', url);
      }
      for (var i = 0; i < seconds && wanted(); i++) {
        await Future<void>.delayed(patience);
      }
    }
  }
}
