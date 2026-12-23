import 'package:latlong2/latlong.dart';

/// Kind of activity. Hiking is planned next: tours, storage and routing
/// already carry the sport, only the profiles and screens are missing.
enum Sport {
  cycling('Radfahren', 'Radtour'),
  hiking('Wandern', 'Wanderung');

  const Sport(this.label, this.tourLabel);
  final String label;
  final String tourLabel;

  static Sport parse(String? name) =>
      values.firstWhere((s) => s.name == name, orElse: () => Sport.cycling);
}

/// Health values the app reads.
enum HealthKind {
  heartRate('Puls', 'bpm'),
  restingHeartRate('Ruhepuls', 'bpm'),
  hrv('HRV (RMSSD)', 'ms'),
  oxygen('Sauerstoff', '%'),
  respiratoryRate('Atemfrequenz', '/min'),
  steps('Schritte', ''),
  activeEnergy('Aktive Kalorien', 'kcal'),
  totalEnergy('Kalorien gesamt', 'kcal');

  const HealthKind(this.label, this.unit);
  final String label;
  final String unit;

  /// Amounts that belong to an interval and are added up. The other kinds are
  /// single measurements.
  bool get isAmount =>
      this == steps || this == activeEnergy || this == totalEnergy;

  static HealthKind? parse(String? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }
}

/// Source name of samples that came from the Bluetooth sensor.
const bluetoothSource = 'bluetooth';

class HealthSample {
  const HealthSample({
    required this.kind,
    required this.time,
    required this.value,
    this.end,
    this.source = '',
  });

  final HealthKind kind;
  final DateTime time;

  /// End of the interval for amounts, otherwise null.
  final DateTime? end;
  final double value;
  final String source;
}

class TrackPoint {
  const TrackPoint({
    required this.time,
    required this.lat,
    required this.lon,
    this.elevation,
    this.speed,
    this.accuracy,
    this.heading,
  });

  final DateTime time;
  final double lat;
  final double lon;

  /// Metres.
  final double? elevation;

  /// Metres per second.
  final double? speed;

  /// Horizontal accuracy in metres.
  final double? accuracy;

  /// Direction of travel in degrees. Only used live, not stored.
  final double? heading;

  LatLng get position => LatLng(lat, lon);
}

/// Summary of a recorded or imported tour. The track and the health samples
/// are loaded separately because they are large.
class Tour {
  const Tour({
    required this.id,
    required this.name,
    required this.sport,
    required this.start,
    this.end,
    this.distance = 0,
    this.moving = Duration.zero,
    this.ascent = 0,
    this.averageHeartRate,
    this.maxHeartRate,
    this.energy,
  });

  final String id;
  final String name;
  final Sport sport;
  final DateTime start;

  /// Null while the tour is being recorded.
  final DateTime? end;

  /// Metres.
  final double distance;
  final Duration moving;

  /// Metres climbed.
  final double ascent;
  final double? averageHeartRate;
  final double? maxHeartRate;

  /// Kilocalories.
  final double? energy;

  Duration get duration => (end ?? start).difference(start);

  /// Metres per second while moving.
  double get averageSpeed =>
      moving.inSeconds == 0 ? 0 : distance / moving.inSeconds;

  Tour copyWith({String? name, DateTime? end}) => Tour(
    id: id,
    name: name ?? this.name,
    sport: sport,
    start: start,
    end: end ?? this.end,
    distance: distance,
    moving: moving,
    ascent: ascent,
    averageHeartRate: averageHeartRate,
    maxHeartRate: maxHeartRate,
    energy: energy,
  );
}

/// A tour with everything that belongs to it.
class TourData {
  const TourData(this.tour, this.track, this.health);
  final Tour tour;
  final List<TrackPoint> track;
  final List<HealthSample> health;
}

class Place {
  const Place(this.name, this.position, {this.detail = ''});
  final String name;
  final String detail;
  final LatLng position;
}

enum TurnKind {
  straight('Geradeaus weiter'),
  slightLeft('Leicht links halten'),
  left('Links abbiegen'),
  sharpLeft('Scharf links abbiegen'),
  slightRight('Leicht rechts halten'),
  right('Rechts abbiegen'),
  sharpRight('Scharf rechts abbiegen'),
  keepLeft('Links halten'),
  keepRight('Rechts halten'),
  uTurn('Wenden'),
  roundabout('Im Kreisverkehr'),
  arrive('Ziel erreicht');

  const TurnKind(this.label);
  final String label;
}

/// A place on the way that the route has to pass.
class Via {
  const Via(this.place, this.pointIndex);
  final Place place;

  /// Index into the route's points.
  final int pointIndex;
}

class Turn {
  const Turn(this.pointIndex, this.kind, {this.roundaboutExit = 0});

  /// Index into the route's points.
  final int pointIndex;
  final TurnKind kind;
  final int roundaboutExit;

  String get text => kind == TurnKind.roundabout && roundaboutExit > 0
      ? 'Im Kreisverkehr: $roundaboutExit. Ausfahrt'
      : kind.label;
}

class PlannedRoute {
  const PlannedRoute({
    required this.id,
    required this.name,
    required this.sport,
    required this.created,
    required this.start,
    required this.destination,
    required this.points,
    required this.turns,
    required this.distance,
    required this.duration,
    required this.ascent,
    required this.cyclewayShare,
    required this.busyShare,
    required this.preferCycleways,
    this.vias = const [],
  });

  final String id;
  final String name;
  final Sport sport;
  final DateTime created;
  final Place start;
  final Place destination;
  final List<LatLng> points;
  final List<Turn> turns;

  /// Metres.
  final double distance;
  final Duration duration;
  final double ascent;

  /// Part of the distance on cycle paths, lanes and bicycle streets, 0 to 1.
  final double cyclewayShare;

  /// Part of the distance on main roads without anything for bikes, 0 to 1.
  final double busyShare;
  final bool preferCycleways;

  /// Places in between, in riding order.
  final List<Via> vias;

  bool get isRoundTrip => start.position == destination.position;

  /// What a tour along this route is called.
  String get tourName => isRoundTrip
      ? 'Rundtour über ${vias.map((v) => v.place.name).join(', ')}'
      : '${sport.tourLabel} nach ${destination.name}';

  static String nameFor(Place start, List<Place> vias, Place destination) {
    final over = vias.map((p) => p.name).join(', ');
    if (start.position == destination.position) {
      return 'Rundtour ab ${start.name} über $over';
    }
    return '${start.name} – ${destination.name}'
        '${vias.isEmpty ? '' : ' über $over'}';
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'sport': sport.name,
    'created': created.millisecondsSinceEpoch,
    'start': _placeToJson(start),
    'destination': _placeToJson(destination),
    'points': [
      for (final p in points) [p.latitude, p.longitude],
    ],
    'turns': [
      for (final t in turns) [t.pointIndex, t.kind.name, t.roundaboutExit],
    ],
    'distance': distance,
    'duration': duration.inSeconds,
    'ascent': ascent,
    'cyclewayShare': cyclewayShare,
    'busyShare': busyShare,
    'preferCycleways': preferCycleways,
    'vias': [
      for (final v in vias) {..._placeToJson(v.place), 'index': v.pointIndex},
    ],
  };

  static PlannedRoute fromJson(Map<String, dynamic> json) => PlannedRoute(
    id: json['id'] as String,
    name: json['name'] as String,
    sport: Sport.parse(json['sport'] as String?),
    created: DateTime.fromMillisecondsSinceEpoch(json['created'] as int),
    start: _placeFromJson(json['start'] as Map<String, dynamic>),
    destination: _placeFromJson(json['destination'] as Map<String, dynamic>),
    points: [
      for (final p in json['points'] as List)
        LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ],
    turns: [
      for (final t in json['turns'] as List)
        Turn(
          t[0] as int,
          TurnKind.values.byName(t[1] as String),
          roundaboutExit: t[2] as int,
        ),
    ],
    distance: (json['distance'] as num).toDouble(),
    duration: Duration(seconds: json['duration'] as int),
    ascent: (json['ascent'] as num).toDouble(),
    cyclewayShare: (json['cyclewayShare'] as num).toDouble(),
    busyShare: (json['busyShare'] as num).toDouble(),
    preferCycleways: json['preferCycleways'] as bool,
    vias: [
      // Routes saved by version 1.0 have none.
      for (final v in json['vias'] as List? ?? const [])
        Via(_placeFromJson(v as Map<String, dynamic>), v['index'] as int),
    ],
  );

  static Map<String, Object?> _placeToJson(Place p) => {
    'name': p.name,
    'detail': p.detail,
    'lat': p.position.latitude,
    'lon': p.position.longitude,
  };

  static Place _placeFromJson(Map<String, dynamic> json) => Place(
    json['name'] as String,
    LatLng((json['lat'] as num).toDouble(), (json['lon'] as num).toDouble()),
    detail: json['detail'] as String? ?? '',
  );
}
