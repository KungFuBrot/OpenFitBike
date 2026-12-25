import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../models.dart';

/// GPS of the phone.
abstract class LocationSource {
  /// Asks for permission if needed. Returns null when GPS can be used,
  /// otherwise what is wrong, in words for the user.
  Future<String?> prepare();

  /// Asks for the permission to show the recording notification.
  Future<void> requestNotifications();

  /// Continuous positions, also with the screen off. GPS runs only while
  /// somebody listens.
  Stream<TrackPoint> get positions;

  /// One position for the map, null when it is not available. Can take several
  /// seconds.
  Future<TrackPoint?> current();

  /// The position the phone still knows, at once. May be old or missing.
  Future<TrackPoint?> last();
}

class GpsLocationSource implements LocationSource {
  static const _system = MethodChannel('openfitbike/system');

  @override
  Future<String?> prepare() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return 'Der Standort ist am Handy ausgeschaltet.';
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return switch (permission) {
      LocationPermission.always || LocationPermission.whileInUse => null,
      LocationPermission.deniedForever =>
        'Die App darf den Standort nicht nutzen. '
            'Das lässt sich in den Android-Einstellungen der App ändern.',
      _ => 'Ohne Standort kann die App keine Strecke aufzeichnen.',
    };
  }

  @override
  Future<void> requestNotifications() =>
      _system.invokeMethod<void>('requestNotifications');

  @override
  late final Stream<TrackPoint> positions = _positions();

  Stream<TrackPoint> _positions() {
    StreamSubscription<Position>? gps;
    late final StreamController<TrackPoint> out;
    out = StreamController<TrackPoint>.broadcast(
      onListen: () {
        gps =
            Geolocator.getPositionStream(
              locationSettings: AndroidSettings(
                accuracy: LocationAccuracy.best,
                intervalDuration: const Duration(seconds: 1),
                useMSLAltitude: true,
                foregroundNotificationConfig:
                    const ForegroundNotificationConfig(
                      notificationTitle: 'OpenHikeAndBike läuft',
                      notificationText:
                          'Die App nutzt GPS für Aufzeichnung oder Navigation.',
                      notificationChannelName: 'Aufzeichnung und Navigation',
                      notificationIcon: AndroidResource(
                        name: 'ic_notification',
                      ),
                      enableWakeLock: true,
                      setOngoing: true,
                    ),
              ),
            ).listen(
              (p) => out.add(_point(p)),
              // GPS switched off during the ride: keep the recording alive.
              onError: (Object _) {},
            );
      },
      onCancel: () {
        gps?.cancel();
        gps = null;
      },
    );
    return out.stream;
  }

  @override
  Future<TrackPoint?> current() async {
    try {
      if (!await _allowed()) return null;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 15),
        ),
      );
      return _point(p);
    } catch (_) {
      return last();
    }
  }

  @override
  Future<TrackPoint?> last() async {
    try {
      if (!await _allowed()) return null;
      final p = await Geolocator.getLastKnownPosition();
      return p == null ? null : _point(p);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _allowed() async =>
      switch (await Geolocator.checkPermission()) {
        LocationPermission.always || LocationPermission.whileInUse => true,
        _ => false,
      };

  static TrackPoint _point(Position p) => TrackPoint(
    time: p.timestamp.toLocal(),
    lat: p.latitude,
    lon: p.longitude,
    elevation: p.hasAltitude ? p.altitude : null,
    speed: p.speed,
    accuracy: p.accuracy,
    heading: p.heading,
  );
}
