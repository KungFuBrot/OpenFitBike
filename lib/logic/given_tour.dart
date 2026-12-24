import 'dart:math';

import 'package:latlong2/latlong.dart';

import '../data/tour_store.dart' show newId;
import '../models.dart';
import 'geo.dart';

/// A tour from elsewhere: a GPX file or a signposted way. The app guides along
/// its line instead of looking for a way of its own.
class GivenTour {
  GivenTour({
    required this.name,
    required this.sport,
    required this.points,
    List<double?>? elevations,
    this.gaps = const {},
    this.missing = 0,
    this.loose = false,
  }) : elevations = elevations ?? List.filled(points.length, null);

  /// The line of a route that was saved.
  GivenTour.of(PlannedRoute route)
    : this(name: route.name, sport: route.sport, points: route.points);

  final String name;
  final Sport sport;
  final List<LatLng> points;

  /// Metres above sea level at each point, null where unknown.
  final List<double?> elevations;

  /// Nobody knows the way between these points and the ones after them.
  final Set<int> gaps;

  /// Metres of the way that hang together with nothing and were left out.
  final double missing;

  /// Only single places on the way are known, not its line.
  final bool loose;

  late final double length = lengthOf(points);
  late final bool isLoop = closesLoop(points);

  GivenTour _with(
    List<LatLng> points,
    List<double?> elevations,
    Set<int> gaps, {
    Sport? sport,
  }) => GivenTour(
    name: name,
    sport: sport ?? this.sport,
    points: points,
    elevations: elevations,
    gaps: gaps,
    missing: missing,
    loose: loose,
  );

  GivenTour withSport(Sport sport) =>
      _with(points, elevations, gaps, sport: sport);

  GivenTour get reversed => _with(
    points.reversed.toList(),
    elevations.reversed.toList(),
    {for (final g in gaps) points.length - 2 - g},
  );

  /// Metres from [position] to the nearest place of the tour.
  double distanceFrom(LatLng position) => _nearest(position).distance;

  ({double distance, int segment, double fraction}) _nearest(LatLng position) {
    var best = (distance: double.infinity, segment: 0, fraction: 0.0);
    for (var i = 0; i < points.length - 1; i++) {
      final hit = projectOnSegment(position, points[i], points[i + 1]);
      if (hit.distance < best.distance) {
        best = (distance: hit.distance, segment: i, fraction: hit.fraction);
      }
    }
    return best;
  }

  /// The tour from its place nearest to [position]. A loop stays complete and
  /// ends there again. Another way loses the part before.
  GivenTour enteredAt(LatLng position) {
    final (distance: _, segment: i, fraction: t) = _nearest(position);
    final (a, b) = (points[i], points[i + 1]);
    final entry = LatLng(
      a.latitude + (b.latitude - a.latitude) * t,
      a.longitude + (b.longitude - a.longitude) * t,
    );
    final (up, down) = (elevations[i], elevations[i + 1]);
    final height = up == null || down == null ? null : up + (down - up) * t;
    // The last point of a closed loop is the first one again.
    final skip = isLoop && points.first == points.last ? 1 : 0;
    final before = isLoop ? i + 1 : 0;
    final rest = points.length - i - 1 - skip;
    final result = _with(
      [
        entry,
        ...points.skip(i + 1).take(rest),
        ...points.take(before),
        if (isLoop) entry,
      ],
      [
        height,
        ...elevations.skip(i + 1).take(rest),
        ...elevations.take(before),
        if (isLoop) height,
      ],
      {
        for (final g in gaps)
          if (g >= i) g - i else if (isLoop) g + rest + 1,
        if (isLoop && gaps.contains(i)) rest + before,
      },
    );
    return result.length < _shortest ? this : result;
  }

  static const _shortest = 200.0;

  /// From one point to another, without a gap in between.
  GivenTour part(int from, int to) => _with(
    points.sublist(from, to + 1),
    elevations.sublist(from, to + 1),
    const {},
  );

  /// Splits the tour at its gaps and after [limit] metres.
  List<GivenTour> pieces(double limit) {
    final result = <GivenTour>[];
    var from = 0;
    var metres = 0.0;
    void cut(int to) {
      if (to > from) {
        result.add(part(from, to));
      }
      metres = 0;
    }

    for (var i = 0; i < points.length - 1; i++) {
      if (gaps.contains(i)) {
        cut(i);
        from = i + 1;
        continue;
      }
      metres += distanceBetween(points[i], points[i + 1]);
      if (metres >= limit) {
        cut(i + 1);
        from = i + 1;
      }
    }
    cut(points.length - 1);
    return result;
  }
}

double lengthOf(List<LatLng> points) {
  var sum = 0.0;
  for (var i = 1; i < points.length; i++) {
    sum += distanceBetween(points[i - 1], points[i]);
  }
  return sum;
}

/// Whether [line] never leaves [way] by more than a few steps. Checked every
/// 50 metres.
bool staysNear(List<LatLng> line, List<LatLng> way) {
  const limit = 35.0;
  final rough = simplify(way, 3);
  var last = 0;
  bool near(LatLng p) {
    // Both lead the same way, so the search goes on where it last ended.
    for (var k = 0; k < rough.length - 1; k++) {
      final i = (last + k) % (rough.length - 1);
      if (projectOnSegment(p, rough[i], rough[i + 1]).distance <= limit) {
        last = i;
        return true;
      }
    }
    return false;
  }

  var metres = double.infinity;
  for (var i = 0; i < line.length; i++) {
    if (i > 0) metres += distanceBetween(line[i - 1], line[i]);
    if (metres < 50) continue;
    metres = 0;
    if (!near(line[i])) return false;
  }
  return near(line.last);
}

/// Whether a way ends where it begins.
bool closesLoop(List<LatLng> points) =>
    points.length > 2 &&
    distanceBetween(points.first, points.last) <= 100 &&
    lengthOf(points) > 500;

/// Metres up and down. Null without a height at every point. Small ups and
/// downs are mostly errors of the measurement and do not count.
({double up, double down})? climbOf(List<double?> elevations) {
  const threshold = 4.0;
  var up = 0.0;
  var down = 0.0;
  double? base;
  for (final e in elevations) {
    if (e == null) return null;
    base ??= e;
    if ((e - base).abs() < threshold) continue;
    if (e > base) {
      up += e - base;
    } else {
      down += base - e;
    }
    base = e;
  }
  return base == null ? null : (up: up, down: down);
}

/// Bends of at least this many degrees count as a turn.
const _bend = 50.0;

/// How far before and after a point its direction is measured, in metres.
const _reach = 25.0;

/// The change of direction at a point, right is positive.
double _bendAt(List<LatLng> points, int index) {
  LatLng at(int step) {
    var i = index;
    while (i + step >= 0 &&
        i + step < points.length &&
        distanceBetween(points[index], points[i]) < _reach) {
      i += step;
    }
    return points[i];
  }

  final (before, after) = (at(-1), at(1));
  if (before == points[index] || after == points[index]) return 0;
  final change =
      bearingBetween(points[index], after) -
      bearingBetween(before, points[index]);
  return (change + 540) % 360 - 180;
}

Turn? _turnAt(List<LatLng> points, int index) {
  final bend = _bendAt(points, index);
  if (bend.abs() < _bend) return null;
  return Turn(index, switch (bend) {
    > 165 || < -165 => TurnKind.uTurn,
    > 115 => TurnKind.sharpRight,
    > 0 => TurnKind.right,
    < -115 => TurnKind.sharpLeft,
    _ => TurnKind.left,
  });
}

/// Turns taken only from the shape of a line. Bends of the way look the same
/// as junctions, so this is the way out when no better hints are known.
List<Turn> turnsAlong(List<LatLng> points) {
  final result = <Turn>[];
  var best = 0.0;
  var sinceLast = 0.0;
  for (var i = 1; i < points.length - 1; i++) {
    sinceLast += distanceBetween(points[i - 1], points[i]);
    final turn = _turnAt(points, i);
    if (turn == null) continue;
    final bend = _bendAt(points, i).abs();
    // Several points of the same bend: the sharpest one counts.
    if (result.isNotEmpty && sinceLast < 2 * _reach) {
      if (bend > best) {
        result.last = turn;
        best = bend;
        sinceLast = 0;
      }
      continue;
    }
    result.add(turn);
    best = bend;
    sinceLast = 0;
  }
  return result;
}

/// A route from nothing but the line of [tour].
PlannedRoute plainRoute(GivenTour tour, {String? id}) {
  final climb = climbOf(tour.elevations);
  return PlannedRoute(
    id: id ?? newId(),
    name: tour.name,
    sport: tour.sport,
    created: DateTime.now(),
    start: Place('Beginn der Tour', tour.points.first),
    destination: Place(tour.name, tour.points.last),
    points: tour.points,
    turns: turnsAlong(tour.points),
    distance: tour.length,
    duration: tour.sport == Sport.hiking
        ? hikingTime(
            distance: tour.length,
            up: climb?.up ?? 0,
            down: climb?.down ?? 0,
          )
        // 18 km/h, and an hour more for every 600 m of climbing.
        : Duration(seconds: (tour.length / 5 + (climb?.up ?? 0) * 6).round()),
    ascent: climb?.up ?? 0,
    pathShare: 0,
    busyShare: 0,
    preferPaths: true,
    given: true,
  );
}

/// Puts routes together that follow one another. The result keeps its line
/// when the user leaves it.
PlannedRoute joinRoutes(
  List<PlannedRoute> parts, {
  required String id,
  required String name,
  required Place destination,
  List<Via> vias = const [],
}) {
  final points = <LatLng>[];
  final turns = <Turn>[];
  final sections = <WaySection>[];
  final seams = <int>[];
  for (final part in parts) {
    final joined =
        points.isNotEmpty &&
        distanceBetween(points.last, part.points.first) < 1;
    final offset = joined ? points.length - 1 : points.length;
    if (points.isNotEmpty) seams.add(offset);
    points.addAll(joined ? part.points.skip(1) : part.points);
    turns.addAll([
      for (final t in part.turns)
        Turn(t.pointIndex + offset, t.kind, roundaboutExit: t.roundaboutExit),
    ]);
    sections.addAll([
      for (final s in part.sections)
        WaySection(
          s.from + offset,
          s.to + offset,
          way: s.way,
          ground: s.ground,
          metres: s.metres,
        ),
    ]);
  }
  // No part knows about a turn where it meets the next one.
  for (final seam in seams) {
    if (turns.any((t) => t.pointIndex == seam)) continue;
    if (_turnAt(points, seam) case final turn?) turns.add(turn);
  }
  turns.sort((a, b) => a.pointIndex.compareTo(b.pointIndex));
  final distance = parts.fold(0.0, (sum, p) => sum + p.distance);
  // Nothing is known about the ways of a bare line.
  final known = parts.where((p) => p.sections.isNotEmpty);
  final knownDistance = known.fold(0.0, (sum, p) => sum + p.distance);
  double share(double Function(PlannedRoute) of) => knownDistance == 0
      ? 0
      : known.fold(0.0, (sum, p) => sum + of(p) * p.distance) / knownDistance;
  return PlannedRoute(
    id: id,
    name: name,
    sport: parts.first.sport,
    created: DateTime.now(),
    start: parts.first.start,
    destination: destination,
    points: points,
    turns: turns,
    distance: distance,
    duration: parts.fold(Duration.zero, (sum, p) => sum + p.duration),
    ascent: parts.fold(0.0, (sum, p) => sum + p.ascent),
    pathShare: share((p) => p.pathShare),
    busyShare: share((p) => p.busyShare),
    preferPaths: true,
    vias: vias,
    sections: sections,
    given: true,
    grade: parts.fold(0, (most, p) => p.grade > most ? p.grade : most),
  );
}

/// The part of [route] between two of its points. Time and ascent are shared
/// out by distance.
PlannedRoute sliceRoute(PlannedRoute route, int from, int to) {
  final points = route.points.sublist(from, to + 1);
  final distance = lengthOf(points);
  final whole = lengthOf(route.points);
  final share = whole == 0 ? 0.0 : distance / whole;
  return PlannedRoute(
    id: route.id,
    name: route.name,
    sport: route.sport,
    created: route.created,
    start: Place(route.start.name, points.first),
    destination: Place(route.destination.name, points.last),
    points: points,
    turns: [
      for (final t in route.turns)
        if (t.pointIndex >= from && t.pointIndex <= to)
          Turn(t.pointIndex - from, t.kind, roundaboutExit: t.roundaboutExit),
    ],
    distance: distance,
    duration: route.duration * share,
    ascent: route.ascent * share,
    pathShare: route.pathShare,
    busyShare: route.busyShare,
    preferPaths: route.preferPaths,
    bike: route.bike,
    sections: [
      for (final s in route.sections)
        if (s.to > from && s.from < to)
          WaySection(
            (s.from < from ? from : s.from) - from,
            (s.to > to ? to : s.to) - from,
            way: s.way,
            ground: s.ground,
            metres: lengthOf(
              route.points.sublist(
                s.from < from ? from : s.from,
                (s.to > to ? to : s.to) + 1,
              ),
            ).round(),
          ),
    ],
    given: route.given,
    grade: route.grade,
  );
}

/// Longest hole in a signposted way that a straight line bridges, in metres.
const _bridge = 500.0;

class _Piece {
  _Piece(this.points, [Set<int>? gaps]) : gaps = gaps ?? {};
  final List<LatLng> points;
  final Set<int> gaps;
  late final double length = lengthOf(points);

  _Piece get reversed => _Piece(points.reversed.toList(), {
    for (final g in gaps) points.length - 2 - g,
  });

  /// This piece and then [next], which begins where this one ends or, with a
  /// gap, a little farther on.
  _Piece followedBy(_Piece next) {
    final joined = points.last == next.points.first;
    final offset = joined ? points.length - 1 : points.length;
    return _Piece(
      [...points, ...next.points.skip(joined ? 1 : 0)],
      {
        ...gaps,
        if (!joined) points.length - 1,
        for (final g in next.gaps) g + offset,
      },
    );
  }
}

/// Makes one line of the [ways] that belong to a signposted way. In the map
/// data they mostly follow one another, but each can point either way, and
/// some are missing. Null when they are a net and not a single way.
GivenTour? stitch(
  List<List<LatLng>> ways, {
  required String name,
  required Sport sport,
}) {
  final pieces = <_Piece>[];
  List<LatLng>? line;
  for (final way in ways) {
    if (way.length < 2) continue;
    final last = line;
    if (last != null) {
      final back = way.reversed.toList();
      final whole = pieces.isEmpty && last.first != last.last;
      if (last.last == way.first) {
        last.addAll(way.skip(1));
        continue;
      }
      if (last.last == way.last) {
        last.addAll(back.skip(1));
        continue;
      }
      // Only the very first ways can still be turned around.
      if (whole && (last.first == way.first || last.first == way.last)) {
        final turned = last.reversed.toList();
        line = turned..addAll((last.first == way.first ? way : back).skip(1));
        continue;
      }
      pieces.add(_Piece(last));
    }
    line = [...way];
  }
  if (line == null) return null;
  pieces.add(_Piece(line));
  final total = pieces.fold(0.0, (sum, p) => sum + p.length);
  final first = pieces.first.points.first;

  // Grow the longest piece at both ends, over touching pieces first.
  pieces.sort((a, b) => b.length.compareTo(a.length));
  var main = pieces.removeAt(0);
  while (pieces.isNotEmpty) {
    var smallest = double.infinity;
    var index = -1;
    late _Piece grown;
    for (final (i, p) in pieces.indexed) {
      for (final (gap, join) in [
        (
          distanceBetween(main.points.last, p.points.first),
          () => main.followedBy(p),
        ),
        (
          distanceBetween(main.points.last, p.points.last),
          () => main.followedBy(p.reversed),
        ),
        (
          distanceBetween(p.points.last, main.points.first),
          () => p.followedBy(main),
        ),
        (
          distanceBetween(p.points.first, main.points.first),
          () => p.reversed.followedBy(main),
        ),
      ]) {
        if (gap < smallest && gap <= _bridge && gap < p.length) {
          smallest = gap;
          index = i;
          grown = join();
        }
      }
    }
    if (index < 0) break;
    pieces.removeAt(index);
    main = grown;
  }
  if (main.length < total / 2) return null;
  // The way keeps the direction in which it was entered.
  final at = main.points.indexOf(first);
  if (at > main.points.length / 2 && main.points.first != main.points.last) {
    main = main.reversed;
  }
  final missing = pieces.fold(0.0, (sum, p) => sum + p.length);
  return GivenTour(
    name: name,
    sport: sport,
    points: main.points,
    gaps: main.gaps,
    missing: missing,
  );
}

/// Walking time after the German standard DIN 33466: 4 km/h on the flat, 300 m
/// up or 500 m down per hour. The smaller of both times counts half. Without
/// breaks. Distances in metres.
Duration hikingTime({
  required double distance,
  required double up,
  required double down,
}) {
  final flat = distance / 4000;
  final climb = max(up, 0) / 300 + max(down, 0) / 500;
  return Duration(
    seconds: ((max(flat, climb) + min(flat, climb) / 2) * 3600).round(),
  );
}
