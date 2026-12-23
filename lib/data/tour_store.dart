import 'dart:math';

import '../models.dart';

/// Where tours and planned routes are kept.
abstract class TourStore {
  /// Finished tours, newest first.
  Future<List<Tour>> tours();

  /// Tours that were being recorded when the app was closed.
  Future<List<Tour>> unfinishedTours();

  Future<TourData?> load(String id);

  /// Creates the tour or updates its summary.
  Future<void> saveTour(Tour tour);

  /// Adds to the track and the health samples of a tour.
  Future<void> append(
    String tourId, {
    List<TrackPoint> track = const [],
    List<HealthSample> health = const [],
  });

  Future<void> replaceHealth(String tourId, List<HealthSample> samples);

  /// Saves a complete tour in one go. Used by the import.
  Future<void> insert(TourData data);
  Future<void> deleteTour(String id);

  Future<List<PlannedRoute>> routes();
  Future<void> saveRoute(PlannedRoute route);
  Future<void> deleteRoute(String id);
}

final _random = Random.secure();

String newId() => [
  for (var i = 0; i < 16; i++)
    _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
].join();
