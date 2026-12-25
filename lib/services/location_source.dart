import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../language.dart';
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
      return tr(
        'Der Standort ist am Handy ausgeschaltet.',
        'Location is switched off on the phone.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    return switch (permission) {
      LocationPermission.always || LocationPermission.whileInUse => null,
      LocationPermission.deniedForever => tr(
        'Die App darf den Standort nicht nutzen. '
            'Das lässt sich in den Android-Einstellungen der App ändern.',
        'The app may not use the location. You can change that in the '
            'Android settings of the app.',
      ),
      _ => tr(
        'Ohne Standort kann die App keine Strecke aufzeichnen.',
        'Without the location the app cannot record a route.',
      ),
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
                foregroundNotificationConfig: ForegroundNotificationConfig(
                  notificationTitle: tr(
                    'OpenHikeAndBike läuft',
                    'OpenHikeAndBike is running',
                  ),
                  notificationText: tr(
                    'Die App nutzt GPS für Aufzeichnung oder Navigation.',
                    'The app uses GPS to record or navigate.',
                  ),
                  notificationChannelName: tr(
                    'Aufzeichnung und Navigation',
                    'Recording and navigation',
                  ),
                  notificationIcon: const AndroidResource(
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
