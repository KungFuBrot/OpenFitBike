import 'package:flutter/foundation.dart';

import '../data/tour_files.dart';
import '../data/tour_store.dart';
import '../logic/stats.dart';
import '../logic/tour_view.dart';
import '../models.dart';
import '../services/health_source.dart';

/// The saved tours and planned routes.
class TourLibrary extends ChangeNotifier {
  TourLibrary(this._store, this._health);
  final TourStore _store;
  final HealthSource _health;

  List<Tour> tours = const [];
  List<PlannedRoute> routes = const [];

  /// Kinds that are read from Health Connect for the time of a tour.
  static const _tourKinds = {
    HealthKind.heartRate,
    HealthKind.oxygen,
    HealthKind.respiratoryRate,
    HealthKind.steps,
    HealthKind.activeEnergy,
    HealthKind.totalEnergy,
  };

  Future<void> reload() async {
    tours = await _store.tours();
    routes = await _store.routes();
    notifyListeners();
  }

  /// Finishes tours that were cut off because the app was closed.
  /// Returns how many there were.
  Future<int> recover() async {
    final unfinished = await _store.unfinishedTours();
    var kept = 0;
    for (final tour in unfinished) {
      final data = await _store.load(tour.id);
      final times = [
        ...?data?.track.map((p) => p.time),
        ...?data?.health.map((s) => s.time),
      ];
      if (data == null || times.isEmpty) {
        await _store.deleteTour(tour.id);
        continue;
      }
      final end = times.reduce((a, b) => a.isAfter(b) ? a : b);
      await _store.saveTour(
        await summarizeAside(tour.finishedAt(end), data.track, data.health),
      );
      kept++;
    }
    return kept;
  }

  Future<TourData?> load(String id) => _store.load(id);

  /// Reads the health data for the time of a tour again and saves it. The
  /// data of a tracker often arrives in Health Connect only after the tour.
  /// Returns null when Health Connect cannot be read.
  Future<TourData?> refreshHealth(String id) async {
    final known = (await _store.load(id))?.tour;
    final end = known?.end;
    if (known == null || end == null) return null;
    try {
      if (await _health.access() != HealthAccess.granted) return null;
      final fresh = await _health.read(_tourKinds, known.start, end);
      // Reading takes a while. The user may have changed the tour since then.
      final data = await _store.load(id);
      if (data == null) return null;
      final health = refreshSamples(data.health, fresh);
      final tour = await summarizeAside(data.tour, data.track, health);
      await _store.replaceHealth(id, health);
      await _store.saveTour(tour);
      await reload();
      return TourData(tour, data.track, health);
    } catch (_) {
      return null;
    }
  }

  /// Completes the health data of recent tours.
  Future<void> refreshRecent() async {
    final since = DateTime.now().subtract(const Duration(days: 2));
    final recent = tours.where((t) => t.start.isAfter(since)).take(5).toList();
    for (final tour in recent) {
      await refreshHealth(tour.id);
    }
  }

  /// Adds what newer app versions know about a tour to older ones. Bike tours
  /// without a bike, such as imported ones, get [bike].
  Future<void> completeSummaries(BikeKind bike) async {
    final old = tours
        .where(
          (t) =>
              t.outline == null ||
              t.heartSeconds == null ||
              t.maxSpeed == null ||
              (t.sport == Sport.cycling && t.bike == null),
        )
        .toList();
    for (final tour in old) {
      final data = await _store.load(tour.id);
      if (data == null) continue;
      await _store.saveTour(
        await summarizeAside(
          data.tour.copyWith(bike: data.tour.bike ?? bike),
          data.track,
          data.health,
        ),
      );
    }
    if (old.isNotEmpty) await reload();
  }

  /// Changes the sport, which also changes what counts as a rest.
  Future<void> changeSport(String id, Sport sport) async {
    final data = await _store.load(id);
    if (data == null) return;
    await _store.saveTour(
      await summarizeAside(
        data.tour.copyWith(sport: sport),
        data.track,
        data.health,
      ),
    );
    await reload();
  }

  Future<void> changeBike(Tour tour, BikeKind bike) async {
    await _store.saveTour(tour.copyWith(bike: bike));
    await reload();
  }

  Future<void> rename(Tour tour, String name) async {
    await _store.saveTour(tour.copyWith(name: name));
    await reload();
  }

  Future<void> setNote(Tour tour, String note) async {
    await _store.saveTour(tour.copyWith(note: note));
    await reload();
  }

  Future<void> setFavorite(Tour tour, bool favorite) async {
    await _store.saveTour(tour.copyWith(favorite: favorite));
    await reload();
  }

  Future<void> delete(String id) async {
    await _store.deleteTour(id);
    await reload();
  }

  Future<({int added, int skipped, List<BodyWeight> weights})> importFile(
    Uint8List bytes,
    String fileName,
  ) async {
    final result = await importTours(
      _store,
      TourFiles.decode(bytes, fileName: fileName),
    );
    await reload();
    return (
      added: result.added,
      skipped: result.skipped,
      weights: TourFiles.weights(bytes),
    );
  }

  Future<({Uint8List bytes, String name})> export(
    List<String> ids,
    ExportFormat format, {
    List<BodyWeight> weights = const [],
  }) async {
    final data = [for (final id in ids) ?await _store.load(id)];
    return (
      bytes: TourFiles.encode(data, format, weights: weights),
      name: TourFiles.fileName(data, format),
    );
  }

  Future<void> saveRoute(PlannedRoute route) async {
    await _store.saveRoute(route);
    await reload();
  }

  Future<void> deleteRoute(String id) async {
    await _store.deleteRoute(id);
    await reload();
  }
}
