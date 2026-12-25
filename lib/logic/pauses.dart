/// A break in a tour. It is no part of the tour: time, way and heart rate do
/// not count.
class Pause {
  const Pause(this.from, [this.to]);
  final DateTime from;

  /// Null while it lasts.
  final DateTime? to;
}

/// [items] in parts that end after each of the indexes in [breaks].
List<List<T>> splitAfter<T>(List<T> items, Set<int> breaks) {
  if (breaks.isEmpty) return [items];
  final ends = {
    for (final i in breaks)
      if (i + 1 < items.length) i + 1,
    items.length,
  }.toList()..sort();
  return [
    for (final (i, end) in ends.indexed)
      items.sublist(i == 0 ? 0 : ends[i - 1], end),
  ];
}

/// The breaks of a tour, oldest first.
extension Pauses on List<Pause> {
  /// Paused time between [from] and [to].
  Duration between(DateTime from, DateTime to) {
    var sum = Duration.zero;
    for (final pause in this) {
      final start = pause.from.isAfter(from) ? pause.from : from;
      final end = pause.to ?? to;
      final last = end.isBefore(to) ? end : to;
      if (last.isAfter(start)) sum += last.difference(start);
    }
    return sum;
  }

  bool cover(DateTime time) => any(
    (p) => !time.isBefore(p.from) && (p.to == null || time.isBefore(p.to!)),
  );

  /// [items], which are sorted by [time], in stretches without a break.
  List<List<T>> split<T>(Iterable<T> items, DateTime Function(T) time) {
    final result = <List<T>>[];
    var stretch = <T>[];
    var next = 0;
    for (final item in items) {
      final at = time(item);
      while (next < length && !(this[next].to?.isAfter(at) ?? true)) {
        next++;
        if (stretch.isNotEmpty) result.add(stretch);
        stretch = [];
      }
      final resting = next < length && !at.isBefore(this[next].from);
      if (!resting) stretch.add(item);
    }
    if (stretch.isNotEmpty) result.add(stretch);
    return result;
  }
}
