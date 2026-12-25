import 'package:latlong2/latlong.dart';

import '../language.dart';
import 'geo.dart';
import 'given_tour.dart';

/// An article of Wikipedia: its beginning and where to read on.
class Article {
  const Article({
    required this.title,
    required this.language,
    required this.text,
    this.picture,
  });
  final String title;
  final Language language;
  final String text;

  /// The file of its picture on Wikimedia Commons, without the namespace.
  final String? picture;

  Uri get url => articleUrl(title, language);
}

Uri articleUrl(String title, Language language) => Uri.https(
  '${language.code}.wikipedia.org',
  '/wiki/${title.replaceAll(' ', '_')}',
);

/// A free picture from Wikimedia Commons. Its licence asks to name the author,
/// so a picture without that is never shown.
class Photo {
  const Photo({
    required this.file,
    required this.caption,
    required this.small,
    required this.large,
    required this.page,
    required this.author,
    required this.licence,
    this.licenceUrl,
    this.width = 0,
    this.height = 0,
    this.isAssessed = false,
  });

  /// The name of the file, without the namespace.
  final String file;
  final String caption;
  final Uri small;
  final Uri large;
  final Uri page;
  final String author;
  final String licence;
  final Uri? licenceUrl;
  final int width;
  final int height;

  /// Whether the community has marked it as a good picture.
  final bool isAssessed;

  Photo withCaption(String caption) => Photo(
    file: file,
    caption: caption,
    small: small,
    large: large,
    page: page,
    author: author,
    licence: licence,
    licenceUrl: licenceUrl,
    width: width,
    height: height,
    isAssessed: isAssessed,
  );
}

/// Something with an article on Wikipedia that a tour passes.
class Sight {
  const Sight({
    required this.title,
    required this.detail,
    required this.along,
    required this.away,
    this.photo,
  });
  final String title;

  /// What it is, in a few words.
  final String detail;

  /// Metres from the beginning of the tour, and from the tour to the sight.
  final double along;
  final double away;
  final Photo? photo;

  Sight withPhoto(Photo? photo) => Sight(
    title: title,
    detail: detail,
    along: along,
    away: away,
    photo: photo,
  );
}

/// What there is to see on a tour, both in its order.
class Surroundings {
  const Surroundings({this.sights = const [], this.photos = const []});
  final List<Sight> sights;
  final List<Photo> photos;
}

/// A place beside the line: a title or a file, where the line passes it, and
/// how far away it is.
typedef Spot = ({String title, double along, double away});

/// Places from an answer of Wikipedia's search by position that are at most
/// [reach] metres away from [line].
List<Spot> spotsAlong(
  Iterable<Map<String, dynamic>> found,
  List<LatLng> line, {
  required double reach,
}) {
  final starts = <double>[0];
  for (var i = 1; i < line.length; i++) {
    starts.add(starts.last + distanceBetween(line[i - 1], line[i]));
  }
  final result = <String, Spot>{};
  for (final place in found) {
    final title = bareTitle(place['title'] as String);
    if (result.containsKey(title) || _isDullKind(place['type'] as String?)) {
      continue;
    }
    final position = LatLng(
      (place['lat'] as num).toDouble(),
      (place['lon'] as num).toDouble(),
    );
    var away = double.infinity;
    var along = 0.0;
    for (var i = 0; i < line.length - 1; i++) {
      final hit = projectOnSegment(position, line[i], line[i + 1]);
      if (hit.distance < away) {
        away = hit.distance;
        along = starts[i] + hit.fraction * (starts[i + 1] - starts[i]);
      }
    }
    if (away <= reach) {
      result[title] = (title: title, along: along, away: away);
    }
  }
  return result.values.toList()..sort((a, b) => a.away.compareTo(b.away));
}

/// A circle to search in.
typedef Area = ({LatLng centre, int radius});

/// Circles that cover [line], at most [most] of them. Wikipedia searches up to
/// ten kilometres around a point, so of a long way they cover only parts.
List<Area> areasAlong(
  List<LatLng> line, {
  required double reach,
  required int most,
}) {
  final length = lengthOf(line);
  final count = (length / 8000).ceil().clamp(1, most);
  // Points at least every 200 m, also on a long straight line.
  final dense = <LatLng>[line.first];
  for (var i = 1; i < line.length; i++) {
    final (a, b) = (line[i - 1], line[i]);
    final steps = (distanceBetween(a, b) / 200).ceil();
    for (var k = 1; k <= steps; k++) {
      dense.add(_between(a, b, k / steps));
    }
  }
  final result = <Area>[];
  var from = 0;
  var metres = 0.0;
  for (var i = 1; i < dense.length; i++) {
    metres += distanceBetween(dense[i - 1], dense[i]);
    final isLast = i == dense.length - 1;
    if (!isLast && metres < length / count * (result.length + 1)) continue;
    final part = dense.sublist(from, i + 1);
    final centre = _middle(part);
    final radius = part.fold(0.0, (most, p) {
      final d = distanceBetween(centre, p);
      return d > most ? d : most;
    });
    result.add((
      centre: centre,
      radius: (radius + reach).ceil().clamp(10, 10000),
    ));
    from = i;
  }
  return result;
}

LatLng _between(LatLng a, LatLng b, double t) => LatLng(
  a.latitude + (b.latitude - a.latitude) * t,
  a.longitude + (b.longitude - a.longitude) * t,
);

LatLng _middle(List<LatLng> points) {
  var (south, north) = (points.first.latitude, points.first.latitude);
  var (west, east) = (points.first.longitude, points.first.longitude);
  for (final p in points) {
    if (p.latitude < south) south = p.latitude;
    if (p.latitude > north) north = p.latitude;
    if (p.longitude < west) west = p.longitude;
    if (p.longitude > east) east = p.longitude;
  }
  return LatLng((south + north) / 2, (west + east) / 2);
}

/// The point [metres] after the beginning of [line].
LatLng pointAlong(List<LatLng> line, double metres) {
  var rest = metres;
  for (var i = 1; i < line.length; i++) {
    final step = distanceBetween(line[i - 1], line[i]);
    if (rest <= step && step > 0) {
      return _between(line[i - 1], line[i], rest / step);
    }
    rest -= step;
  }
  return line.last;
}

/// Kinds of places in Wikipedia's coordinates that nobody goes to see.
bool _isDullKind(String? type) =>
    type != null &&
    (type.startsWith('adm') ||
        const {
          'country',
          'state',
          'city',
          'edu',
          'railwaystation',
          'airport',
          'event',
          'satellite',
        }.contains(type));

/// Institutions, streets and events also have a position on Wikipedia.
final _dullGerman = RegExp(
  r'ministerium|botschaft|vertretung|behörde|verwaltung|(?<!erinnerungs)amt\b|'
  r'verband|verein\b|organisation|unternehmen|hersteller|konzern|betrieb\b|'
  r'schule\b|gymnasium|universität|fakultät|institut|akademie|'
  r'regiment|division|partei\b|fraktion|gesellschaft|agentur|verlag|sender\b|'
  r'gericht\b|klinik|krankenhaus|stiftung|liga\b|mannschaft|festival|'
  r'straße in|straßen|autobahn|bahnstrecke|bahnhof|haltepunkt|haltestelle|'
  r'stadtteil|ortsteil|gemeindeteil|stadtbezirk|wohnplatz|siedlung in|'
  r'ffh-gebiet|vogelschutzgebiet|wahlkreis|gemarkung|'
  r'nicht (mehr )?erhalten|abgerissen|abgegangen|'
  r'unglück|unfall|absturz|anschlag|attentat|mord|'
  r'karte von|liste|zeitschrift|zeitung',
  caseSensitive: false,
);

final _dullEnglish = RegExp(
  r'ministry|embassy|authority|agency|association|organi[sz]ation|company|'
  r'manufacturer|corporation|business\b|school\b|university|faculty|'
  r'institute|academy|regiment|division|political party|society|publisher|'
  r'broadcaster|court (in|of)\b|clinic|hospital|foundation|league|team\b|'
  r'\bclub\b|festival|(street|road) in\b|motorway|autobahn|'
  r'railway (line|station|company|junction|stop)|'
  r'\bstation (in|on|of)\b|train station|metro station|bus stop|'
  // But not a castle in the town of somewhere.
  r'(?<!the |a )(quarter|borough|suburb|locality|village|municipality|town|'
  r'city|settlement|part) (in|of)\b|constituency|human settlement|'
  r'demolished|disaster|accident|crash|attack|murder|bombing|massacre|'
  r'\blist of|newspaper|magazine',
  caseSensitive: false,
);

/// What people stop for on a tour.
final _worthSeeingGerman = RegExp(
  r'\bberge?s?\b|gipfel|kuppe|erhebung|anhöhe|fels|klippe|\bstein|findling|'
  r'höhle|schlucht|klamm|\btal\b|pass\b|'
  r'see\b|teich|weiher|talsperre|stausee|gewässer|wasserfall|quelle|moor\b|'
  r'\bburg|burg(ruine|anlage|stall)?\b|schloss|ruine|festung|befestigung|'
  r'palais|herrenhaus|gutshaus|rathaus|\btor\b|stadttor|'
  r'kirche|kapelle|kloster|\bdom\b|synagoge|friedhof|'
  r'museum|denkmal|mahnmal|gedenk|sehenswürdigkeit|skulptur|brunnen|'
  r'turm\b|warte\b|aussicht|hütte\b|mühle|brücke|schleuse|leuchtturm|'
  r'bergwerk|stollen|grube|steinbruch|'
  r'park\b|garten\b|gärten|naturschutzgebiet|naturdenkmal|baum\b|'
  r'theater|oper\b|zoo\b|insel\b|\bplatz\b',
  caseSensitive: false,
);

final _worthSeeingEnglish = RegExp(
  r'mountain|\bhill\b|\bpeak\b|summit|\brocks?\b|cliff|boulder|\bcaves?\b|'
  r'gorge|canyon|valley|\bpass\b|\blake\b|\bpond\b|reservoir|\bdam\b|'
  r'waterfall|\bspring\b|\bbog\b|\bmoor\b|castle|palace|\bruins?\b|fort\b|'
  r'fortress|fortification|manor|town hall|city hall|\bgate\b|church|chapel|'
  r'cathedral|abbey|monastery|synagogue|cemetery|museum|monument|memorial|'
  r'landmark|attraction|sculpture|statue|fountain|tower\b|viewpoint|lookout|'
  r'\bhut\b|mill\b|bridge\b|\block\b|lighthouse|\bmine\b|quarry|\bpark\b|'
  r'garden|nature reserve|\btree\b|theatre|opera\b|\bzoo\b|'
  r'island\b|\bsquare\b',
  caseSensitive: false,
);

/// Picks what is worth showing among [spots], spread over the whole tour.
/// [pages] are the articles by title, with description and length.
List<Sight> chooseSights(
  List<Spot> spots,
  Map<String, Map<String, dynamic>> pages, {
  required double length,
  required int most,
}) {
  final (dull, worthSeeing, former) = switch (language) {
    Language.german => (_dullGerman, _worthSeeingGerman, 'ehemalig'),
    Language.english => (_dullEnglish, _worthSeeingEnglish, 'ormer'),
  };
  final rated = <({Spot spot, String detail, double worth})>[];
  for (final spot in spots) {
    final page = pages[spot.title];
    if (page == null) continue;
    final detail = page['description'] as String? ?? '';
    final about = detail.isEmpty ? spot.title : detail;
    if (dull.hasMatch('${spot.title} $detail')) continue;
    // The longer an article, the more there is to say. A picture helps too.
    final size = ((page['length'] as int? ?? 0) / 1000).clamp(0, 30);
    rated.add((
      spot: spot,
      detail: detail,
      worth:
          size +
          (worthSeeing.hasMatch(about) ? 40 : 0) -
          // Often there is not much left of it.
          (about.contains(former) ? 25 : 0) +
          (page['pageimage'] == null ? 0 : 10),
    ));
  }
  rated.sort((a, b) => b.worth.compareTo(a.worth));
  final chosen = _spread(rated, (r) => r.spot.along, length, most);
  chosen.sort((a, b) => a.spot.along.compareTo(b.spot.along));
  return [
    for (final (:spot, :detail, worth: _) in chosen)
      Sight(
        title: spot.title,
        detail: detail,
        along: spot.along,
        away: spot.away,
      ),
  ];
}

/// Takes the best of each stretch in turn, so that one town does not fill the
/// list. [items] come best first.
List<T> _spread<T>(
  List<T> items,
  double Function(T) along,
  double length,
  int most,
) {
  final stretches = <int, List<T>>{};
  for (final item in items) {
    final share = length == 0 ? 0.0 : along(item) / length;
    stretches
        .putIfAbsent((share * most).floor().clamp(0, most - 1), () => [])
        .add(item);
  }
  final result = <T>[];
  for (var round = 0; result.length < most; round++) {
    final next = [
      for (final s in stretches.values)
        if (s.length > round) s[round],
    ];
    if (next.isEmpty) break;
    // In the last round not everybody has a place.
    next.sort((a, b) => items.indexOf(a).compareTo(items.indexOf(b)));
    result.addAll(next.take(most - result.length));
  }
  return result;
}

/// Picks up to [most] pictures that were taken beside the way, not several of
/// the same spot.
List<Photo> choosePhotos(
  List<(Spot, Photo)> photos, {
  required double length,
  required int most,
}) {
  double worth(Photo p) =>
      (p.isAssessed ? 2 : 0) + (p.width > p.height ? 1 : 0).toDouble();
  final best = [
    for (final (spot, photo) in photos)
      if (_isPhoto(photo)) (spot, photo),
  ]..sort((a, b) => worth(b.$2).compareTo(worth(a.$2)));
  final apart = <(Spot, Photo)>[];
  for (final item in best) {
    if (apart.every((o) => (o.$1.along - item.$1.along).abs() >= 100)) {
      apart.add(item);
    }
  }
  final chosen = _spread(apart, (p) => p.$1.along, length, most)
    ..sort((a, b) => a.$1.along.compareTo(b.$1.along));
  return [for (final (_, photo) in chosen) photo];
}

/// Pictures from the air, maps, signs, and records of species, which end with
/// a long number.
final _noView = RegExp(
  r'vermessung|luftbild|orthofoto|aerial|\bkarte\b|\bmap\b|wappen|logo|'
  r'infotafel|schild\b|stolperstein|\s\d{7,}$',
  caseSensitive: false,
);

bool isView(String file) =>
    RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(file) &&
    !_noView.hasMatch(_withoutEnding(file));

bool _isPhoto(Photo p) {
  if (!isView(p.file) || p.width < 800 || p.height == 0) return false;
  final shape = p.width / p.height;
  return shape > 0.6 && shape < 2.5;
}

/// Reads the pictures in an answer of Wikimedia Commons, by file name.
Map<String, Photo> parsePhotos(List pages) {
  final result = <String, Photo>{};
  for (final page in pages.cast<Map<String, dynamic>>()) {
    final info = (page['imageinfo'] as List?)?.firstOrNull;
    if (info is! Map<String, dynamic>) continue;
    final about = info['extmetadata'] as Map<String, dynamic>? ?? const {};
    String field(String name) =>
        plainText('${(about[name] as Map<String, dynamic>?)?['value'] ?? ''}');
    final file = bareTitle(page['title'] as String);
    final licence = field('LicenseShortName');
    final custom = field('Attribution');
    final author = (custom.isEmpty ? field('Artist') : custom)
        .replaceFirst(RegExp(r'^(\w{2,3}:)?(User|Benutzer(in)?):'), '')
        .replaceFirst(
          RegExp('^(Autor/-in unbekannt|Unknown).*'),
          tr('unbekannt', 'unknown'),
        );
    final small = _https(info['thumburl']);
    final page_ = _https(info['descriptionurl']);
    if (licence.isEmpty || author.isEmpty || small == null || page_ == null) {
      continue;
    }
    // Rights of the people in the picture.
    if (field('Restrictions').contains('personality')) continue;
    final width = info['width'] as int? ?? 0;
    final description = field('ImageDescription');
    result[file] = Photo(
      file: file,
      // A single word is mostly just the name of the town.
      caption: description.contains(' ') && description.length <= 120
          ? description
          : _captionOf(file),
      small: small,
      large: _larger(small, width) ?? _https(info['url']) ?? small,
      page: page_,
      author: author.length > 80 ? '${author.substring(0, 79)}…' : author,
      licence: licence == 'Public domain'
          ? tr('Gemeinfrei', 'Public domain')
          : licence,
      licenceUrl: _https(field('LicenseUrl')),
      width: width,
      height: info['height'] as int? ?? 0,
      isAssessed: field('Assessments').isNotEmpty,
    );
  }
  return result;
}

/// Commons only makes pictures in certain widths, 500 and 1280 are two of them.
const photoWidth = 500;
const _largeWidth = 1280;

Uri? _larger(Uri small, int width) {
  final path = small.path;
  if (width <= _largeWidth || !path.contains('/${photoWidth}px-')) return null;
  return small.replace(
    path: path.replaceFirst('/${photoWidth}px-', '/${_largeWidth}px-'),
  );
}

Uri? _https(Object? text) {
  final uri = Uri.tryParse('${text ?? ''}');
  if (uri == null || uri.host.isEmpty) return null;
  return uri.replace(scheme: 'https');
}

/// The name without the namespace, "File:" or "Datei:".
String bareTitle(String title) =>
    title.replaceFirst(RegExp('^(File|Datei|Image|Bild):'), '');

String _withoutEnding(String file) =>
    file.replaceFirst(RegExp(r'\.\w{3,4}$'), '');

String _captionOf(String file) =>
    _withoutEnding(file)
        .replaceAll('_', ' ')
        .replaceFirst(RegExp(r'\s*-\s*panoramio.*$', caseSensitive: false), '')
        // Numbers of the site where the picture comes from.
        .replaceAll(RegExp(r'\s*\(\d+\)'), '')
        .trim();

const _entities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
};

/// The text of a piece of HTML.
String plainText(String html) => html
    .replaceAll(
      RegExp(r'<(style|script)\b.*?</\1>', dotAll: true, caseSensitive: false),
      '',
    )
    .replaceAll(RegExp('<[^>]*>'), ' ')
    .replaceAllMapped(RegExp(r'&(#x?)?(\w+);'), (m) {
      final code = switch (m[1]) {
        null => null,
        '#' => int.tryParse(m[2]!),
        _ => int.tryParse(m[2]!, radix: 16),
      };
      if (code != null && code > 0 && code <= 0x10ffff) {
        return String.fromCharCode(code);
      }
      return _entities[m[2]] ?? m[0]!;
    })
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAllMapped(RegExp(r' ([,.;:)])'), (m) => m[1]!)
    .trim();

/// Whether an article beside the way is about the way itself: "Eckerlochstieg"
/// or "Goetheweg (Harz)".
bool isAbout(String article, String name) {
  String key(String s) => s
      .replaceFirst(RegExp(r'\s*\([^)]*\)$'), '')
      .toLowerCase()
      .replaceAll(RegExp('[^a-zäöüß0-9]'), '');
  return key(article) == key(name);
}
