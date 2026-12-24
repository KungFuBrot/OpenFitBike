import 'dart:collection';

import 'package:latlong2/latlong.dart';

import '../models.dart';
import 'geo.dart';
import 'given_tour.dart';

/// A part of a signposted way in the map data. [oneWay] parts belong only to
/// the direction in which they are drawn.
typedef WayPart = ({List<LatLng> points, bool oneWay});

/// Makes one line of the [parts] of a signposted way. Null when they are a net
/// and not a single way.
GivenTour? stitch(
  List<WayPart> parts, {
  required String name,
  required Sport sport,
}) {
  final usable = [
    for (final p in parts)
      if (p.points.length > 1) p,
  ];
  if (usable.isEmpty) return null;
  final total = usable.fold(0.0, (sum, p) => sum + lengthOf(p.points));
  GivenTour tour(TourLine line, double missing, [TourLine? back]) => GivenTour(
    name: name,
    sport: sport,
    points: line.points,
    gaps: line.gaps,
    missing: missing,
    back: back,
  );

  // Most ways are listed in their order. That also keeps a stretch that is
  // walked twice.
  GivenTour? inOrder;
  if (!usable.any((p) => p.oneWay)) {
    final (line, missing) = _chain([for (final p in usable) p.points]);
    if (missing <= total * 0.1) return tour(line, missing);
    if (missing < total / 2) inOrder = tour(line, missing);
  }
  final (:out, :back, :missing) = _WayGraph(usable).through();
  final length = lengthOf(out.points);
  if (length > missing && (inOrder == null || length > inOrder.length)) {
    return tour(out, missing, back);
  }
  return inOrder;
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

/// Joins [ways] that mostly follow one another. Each can point either way, and
/// some are missing. Also returns the metres that were left out.
(TourLine, double) _chain(List<List<LatLng>> ways) {
  final pieces = <_Piece>[];
  List<LatLng>? line;
  for (final way in ways) {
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
  pieces.add(_Piece(line!));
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
  // The way keeps the direction in which it was entered.
  final at = main.points.indexOf(first);
  if (at > main.points.length / 2 && main.points.first != main.points.last) {
    main = main.reversed;
  }
  return (
    (points: main.points, gaps: main.gaps),
    pieces.fold(0.0, (sum, p) => sum + p.length),
  );
}

class _Edge {
  _Edge(
    this.from,
    this.to,
    this.points, {
    this.oneWay = false,
    this.gap = false,
  }) : length = lengthOf(points);
  final int from;
  final int to;
  final List<LatLng> points;
  final bool oneWay;
  final bool gap;
  final double length;

  /// Bridges are the last choice.
  double get cost => gap ? length * 3 : length;
  int other(int node) => node == from ? to : from;
}

/// The parts of a way as a net of junctions, to find the way through it. In
/// towns both directions often have their own side of the street.
class _WayGraph {
  _WayGraph(List<WayPart> parts) {
    final seen = <LatLng, int>{};
    for (final part in parts) {
      for (final p in part.points.toSet()) {
        seen[p] = (seen[p] ?? 0) + 1;
      }
    }
    for (final (:points, :oneWay) in parts) {
      var from = 0;
      for (var i = 1; i < points.length; i++) {
        if (i < points.length - 1 && seen[points[i]] == 1) continue;
        _add(
          _Edge(
            _node(points[from]),
            _node(points[i]),
            points.sublist(from, i + 1),
            oneWay: oneWay,
          ),
        );
        from = i;
      }
    }
    _bridgeHoles();
  }

  final _ids = <LatLng, int>{};
  final _places = <LatLng>[];
  final _edges = <_Edge>[];
  final _at = <List<_Edge>>[];

  int _node(LatLng place) => _ids.putIfAbsent(place, () {
    _places.add(place);
    _at.add([]);
    return _places.length - 1;
  });

  void _add(_Edge edge) {
    _edges.add(edge);
    _at[edge.from].add(edge);
    if (edge.to != edge.from) _at[edge.to].add(edge);
  }

  /// Connects loose ends with the nearest place of another group.
  void _bridgeHoles() {
    final group = List.generate(_places.length, (i) => i);
    int root(int i) {
      while (group[i] != i) {
        i = group[i] = group[group[i]];
      }
      return i;
    }

    for (final e in _edges) {
      group[root(e.from)] = root(e.to);
    }
    if ({for (var i = 0; i < group.length; i++) root(i)}.length == 1) return;
    final bridges = <(double, int, int)>[];
    for (var a = 0; a < _places.length; a++) {
      if (_at[a].length > 1) continue;
      for (var b = 0; b < _places.length; b++) {
        // Quicker than the exact distance, which is rarely needed.
        if ((_places[a].latitude - _places[b].latitude).abs() > 0.005 ||
            (_places[a].longitude - _places[b].longitude).abs() > 0.02 ||
            root(a) == root(b)) {
          continue;
        }
        final distance = distanceBetween(_places[a], _places[b]);
        if (distance <= _bridge) bridges.add((distance, a, b));
      }
    }
    bridges.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, a, b) in bridges) {
      if (root(a) == root(b)) continue;
      group[root(a)] = root(b);
      _add(_Edge(a, b, [_places[a], _places[b]], gap: true));
    }
  }

  /// Shortest ways from [start] to everywhere: the cost and the last edge.
  ({List<double> cost, List<_Edge?> last}) _from(
    int start, {
    bool directed = true,
    Set<_Edge> without = const {},
  }) {
    final cost = List.filled(_places.length, double.infinity);
    final last = List<_Edge?>.filled(_places.length, null);
    cost[start] = 0;
    final open = SplayTreeSet<(double, int)>((a, b) {
      final byCost = a.$1.compareTo(b.$1);
      return byCost != 0 ? byCost : a.$2.compareTo(b.$2);
    })..add((0, start));
    while (open.isNotEmpty) {
      final next = open.first;
      open.remove(next);
      final (reached, node) = next;
      for (final e in _at[node]) {
        if (directed && e.oneWay && e.from != node || without.contains(e)) {
          continue;
        }
        final to = e.other(node);
        final total = reached + e.cost;
        if (total >= cost[to]) continue;
        open
          ..remove((cost[to], to))
          ..add((total, to));
        cost[to] = total;
        last[to] = e;
      }
    }
    return (cost: cost, last: last);
  }

  static int _farthest(List<double> cost) {
    var best = 0;
    for (var i = 1; i < cost.length; i++) {
      if (cost[i].isFinite && (cost[i] > cost[best] || cost[best].isInfinite)) {
        best = i;
      }
    }
    return best;
  }

  /// The edges from [start] to [end], null when there is no way.
  List<_Edge>? _path(int start, int end, {Set<_Edge> without = const {}}) {
    var (:cost, :last) = _from(start, without: without);
    if (cost[end].isInfinite) {
      if (without.isNotEmpty) return null;
      // One-way parts that contradict each other are mistakes in the map.
      last = _from(start, directed: false).last;
    }
    final result = <_Edge>[];
    for (var node = end; node != start;) {
      final e = last[node];
      if (e == null) return null;
      result.add(e);
      node = e.other(node);
    }
    return result.reversed.toList();
  }

  TourLine _line(int start, List<_Edge> path) {
    final points = [_places[start]];
    final gaps = <int>{};
    var node = start;
    for (final e in path) {
      if (e.gap) gaps.add(points.length - 1);
      points.addAll((e.from == node ? e.points : e.points.reversed).skip(1));
      node = e.other(node);
    }
    return (points: points, gaps: gaps);
  }

  /// The way from one end to the other and back. The ends are the two places
  /// farthest from each other. A loop has none, so there the way goes on until
  /// it is back at its beginning.
  ({TourLine out, TourLine? back, double missing}) through() {
    // Begin in the biggest group.
    var begin = 0;
    var most = -1.0;
    final done = <int>{};
    for (var i = 0; i < _places.length; i++) {
      if (done.contains(i)) continue;
      final cost = _from(i, directed: false).cost;
      var metres = 0.0;
      for (final e in _edges) {
        if (cost[e.from].isFinite) metres += e.length;
      }
      for (var k = 0; k < cost.length; k++) {
        if (cost[k].isFinite) done.add(k);
      }
      if (metres > most) (most, begin) = (metres, i);
    }
    final fromBegin = _from(begin, directed: false).cost;
    var start = _farthest(fromBegin);
    var end = _farthest(_from(start, directed: false).cost);
    // In the direction in which the parts are listed.
    if (fromBegin[end] < fromBegin[start]) (start, end) = (end, start);

    final out = _path(start, end) ?? const [];
    final other = _path(end, start, without: {...out});
    final loop = other != null && !other.any((e) => e.gap);
    final back = loop ? null : _path(end, start);
    final line = _line(start, [...out, if (loop) ...other]);
    final backLine = back == null ? null : _line(end, back);
    final used = {...out, ...?other, ...?back};
    final near = [
      for (final way in [line.points, ?backLine?.points]) simplify(way, 3),
    ];
    var missing = 0.0;
    for (final e in _edges) {
      if (e.gap || used.contains(e)) continue;
      // The other side of the same street is not missing.
      if (near.any((way) => staysNear(e.points, way, isSimplified: true))) {
        continue;
      }
      missing += e.length;
    }
    return (out: line, back: backLine, missing: missing);
  }
}
