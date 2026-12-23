import '../models.dart';
import 'tour_store.dart';

/// Keeps everything in memory. Used by tests and the demo mode.
class MemoryStore implements TourStore {
  final _tours = <String, Tour>{};
  final _tracks = <String, List<TrackPoint>>{};
  final _health = <String, List<HealthSample>>{};
  final _routes = <String, PlannedRoute>{};

  @override
  Future<List<Tour>> tours() async =>
      _tours.values.where((t) => t.end != null).toList()
        ..sort((a, b) => b.start.compareTo(a.start));

  @override
  Future<List<Tour>> unfinishedTours() async =>
      _tours.values.where((t) => t.end == null).toList();

  @override
  Future<TourData?> load(String id) async {
    final tour = _tours[id];
    if (tour == null) return null;
    return TourData(tour, [...?_tracks[id]], [...?_health[id]]);
  }

  @override
  Future<void> saveTour(Tour tour) async => _tours[tour.id] = tour;

  @override
  Future<void> append(
    String tourId, {
    List<TrackPoint> track = const [],
    List<HealthSample> health = const [],
  }) async {
    _tracks.putIfAbsent(tourId, () => []).addAll(track);
    _health.putIfAbsent(tourId, () => []).addAll(health);
  }

  @override
  Future<void> replaceHealth(String tourId, List<HealthSample> samples) async =>
      _health[tourId] = [...samples];

  @override
  Future<void> insert(TourData data) async {
    _tours[data.tour.id] = data.tour;
    _tracks[data.tour.id] = [...data.track];
    _health[data.tour.id] = [...data.health];
  }

  @override
  Future<void> deleteTour(String id) async {
    _tours.remove(id);
    _tracks.remove(id);
    _health.remove(id);
  }

  @override
  Future<List<PlannedRoute>> routes() async =>
      _routes.values.toList()..sort((a, b) => b.created.compareTo(a.created));

  @override
  Future<void> saveRoute(PlannedRoute route) async => _routes[route.id] = route;

  @override
  Future<void> deleteRoute(String id) async => _routes.remove(id);
}
