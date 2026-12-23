import 'package:flutter/foundation.dart' show compute;
import 'package:latlong2/latlong.dart';

import '../models.dart';
import 'chart_data.dart';
import 'effort.dart';
import 'geo.dart';
import 'stats.dart';

/// Everything the page of a tour shows, calculated once and small enough to
/// draw quickly. A tour of some hours has tens of thousands of points.
class TourView {
  const TourView({
    required this.tour,
    required this.line,
    required this.heart,
    required this.speed,
    required this.elevation,
    required this.power,
    required this.descent,
    required this.highest,
    required this.averagePower,
    required this.steps,
    required this.oxygen,
  });

  final Tour tour;

  /// The way, without points that nobody would see.
  final List<LatLng> line;
  final List<ChartPoint> heart;

  /// Kilometres per hour over time.
  final List<ChartPoint> speed;

  /// Height over the way, not over time: a rest is no plateau.
  final List<ChartPoint> elevation;
  final List<ChartPoint> power;
  final double descent;
  final double? highest;
  final double? averagePower;
  final double? steps;
  final double? oxygen;

  static TourView of(TourData data, Body body) {
    final tour = data.tour;
    double seconds(DateTime t) =>
        t.difference(tour.start).inMilliseconds / 1000;

    final speed = <ChartPoint>[];
    final elevation = <ChartPoint>[];
    final stats = TrackStats(tour.sport);
    TrackPoint? previous;
    for (final p in data.track) {
      final before = stats.distance;
      stats.add(p);
      if (p.elevation case final e?
          when elevation.isEmpty || stats.distance > before) {
        elevation.add(ChartPoint(stats.distance, e));
      }
      final last = previous;
      previous = p;
      if (last == null) continue;
      final dt = p.time.difference(last.time).inMilliseconds / 1000;
      if (dt <= 0) continue;
      final value = p.speed ?? distanceBetween(last.position, p.position) / dt;
      if (value < 35) speed.add(ChartPoint(seconds(p.time), value * 3.6));
    }
    final cycling = tour.sport == Sport.cycling;
    return TourView(
      tour: tour,
      line: simplify([for (final p in data.track) p.position], 2),
      heart: thinOut([
        for (final s in mergeHeartRate(data.health))
          ChartPoint(seconds(s.time), s.value),
      ]),
      speed: thinOut(speed),
      elevation: thinOut(elevation),
      power: cycling
          ? thinOut([
              for (final p in estimatePower(
                data.track,
                body,
                stretch: const Duration(minutes: 1),
              ))
                ChartPoint(seconds(p.time), p.watts),
            ])
          : const [],
      descent: stats.descent,
      highest: stats.highest,
      averagePower: cycling ? meanPower(estimatePower(data.track, body)) : null,
      steps: amountWithin(
        data.health,
        HealthKind.steps,
        tour.start,
        tour.end ?? tour.start,
      ),
      oxygen: data.health
          .where((s) => s.kind == HealthKind.oxygen)
          .lastOrNull
          ?.value,
    );
  }
}

/// More points than this are worth the trip to another isolate, which keeps
/// animations smooth in the meantime.
const _large = 4000;

Future<TourView> calculateTourView(TourData data, Body body) async =>
    data.track.length + data.health.length < _large
    ? TourView.of(data, body)
    : compute(_view, (data, body));

TourView _view((TourData, Body) input) => TourView.of(input.$1, input.$2);

/// [summarize], for long tours in another isolate.
Future<Tour> summarizeAside(
  Tour tour,
  List<TrackPoint> track,
  List<HealthSample> health,
) async => track.length + health.length < _large
    ? summarize(tour, track, health)
    : compute(_summary, TourData(tour, track, health));

Tour _summary(TourData data) => summarize(data.tour, data.track, data.health);
