import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:openfitbike/controllers/background_controller.dart';
import 'package:openfitbike/controllers/health_check.dart';
import 'package:openfitbike/controllers/live_controller.dart';
import 'package:openfitbike/controllers/navigation_controller.dart';
import 'package:openfitbike/controllers/recorder.dart';
import 'package:openfitbike/controllers/sleep_controller.dart';
import 'package:openfitbike/controllers/tour_library.dart';
import 'package:openfitbike/controllers/user_settings.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/logic/geo.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services/heart_rate_sensor.dart';
import 'package:openfitbike/services/phone_system.dart';
import 'package:openfitbike/services/routing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

class FakePhone extends NoSystem {
  final calls = <String>[];
  bool unrestricted = false;

  @override
  Future<void> keepAlive(bool alive) async => calls.add('alive $alive');
  @override
  Future<void> showPulse(String? text) async => calls.add('pulse $text');
  @override
  Future<bool> batteryUnrestricted() async => unrestricted;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('in the background', () {
    late FakePhone phone;
    late FakeSensor sensor;
    late Recorder recorder;
    late UserSettings settings;
    late BackgroundController background;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      phone = FakePhone();
      sensor = FakeSensor();
      final store = MemoryStore();
      final location = FakeLocation();
      recorder = Recorder(
        store,
        TourLibrary(store, FakeHealth()),
        location,
        sensor,
      );
      settings = UserSettings();
      background = BackgroundController(
        phone,
        sensor,
        recorder,
        NavigationController(location, RoutingService()),
        settings,
      )..start();
    });
    tearDown(() => background.dispose());

    void sensorIs(SensorState state) {
      sensor.state = state;
      sensor.stateController.add(state);
    }

    HealthSample pulse(double bpm) => HealthSample(
      kind: HealthKind.heartRate,
      time: DateTime.now(),
      value: bpm,
      source: bluetoothSource,
    );

    test('the heart rate keeps the app alive and shows itself', () async {
      expect(phone.calls, isEmpty);
      sensorIs(SensorState.connecting);
      await pumpEventQueue();
      expect(phone.calls, ['alive true', 'pulse Sucht den Pulssensor …']);
      phone.calls.clear();

      sensorIs(SensorState.connected);
      sensor.controller.add(pulse(72));
      await pumpEventQueue();
      // The next second changes nothing in the notification.
      sensor.controller.add(pulse(73));
      await pumpEventQueue();
      expect(phone.calls.length, lessThanOrEqualTo(1));

      phone.calls.clear();
      await settings.update((s) => s.backgroundPulse = false);
      expect(phone.calls, ['alive false', 'pulse null']);
    });

    test('a sensor found with the screen off waits for the screen', () async {
      background.setVisible(false);
      sensorIs(SensorState.connected);
      await pumpEventQueue();
      expect(phone.calls, ['alive true']);
      background.setVisible(true);
      expect(phone.calls.last, startsWith('pulse '));
    });

    test('a tour keeps the app alive without a sensor', () async {
      await recorder.start();
      expect(phone.calls, ['alive true']);
      await recorder.discard();
      expect(phone.calls, ['alive true', 'alive false']);
    });

    test('knows whether Android may stop the app', () async {
      await pumpEventQueue();
      expect(background.unrestricted, isFalse);
      phone.unrestricted = true;
      background.setVisible(true);
      await pumpEventQueue();
      expect(background.unrestricted, isTrue);
    });
  });

  group('health data', () {
    HealthSample sample(HealthKind kind, double value) => HealthSample(
      kind: kind,
      time: DateTime.now().subtract(const Duration(hours: 3)),
      value: value,
      source: 'Google Health',
    );

    test('one kind that fails does not take the others along', () async {
      final health = FakeHealth()
        ..samples = [
          sample(HealthKind.restingHeartRate, 57),
          sample(HealthKind.hrv, 41),
        ]
        ..broken = {HealthKind.skinTemperature};
      final live = LiveController(health, FakeSensor());
      await live.refresh();
      expect(live.readFailed, isFalse);
      expect(live.values[HealthKind.restingHeartRate]!.value, 57);

      // A value stays when its kind fails later.
      health.broken = {HealthKind.hrv};
      await live.refresh();
      expect(live.values[HealthKind.hrv]!.value, 41);
      live.dispose();
    });

    test('says when nothing can be read', () async {
      final live = LiveController(FakeHealth()..fails = true, FakeSensor());
      await live.refresh();
      expect(live.readFailed, isTrue);
      live.dispose();
    });

    test('the check tells apart what is missing and why', () async {
      final health = FakeHealth()
        ..samples = [sample(HealthKind.heartRate, 60)]
        ..broken = {HealthKind.steps}
        ..allowed = HealthKind.values.toSet().difference({HealthKind.hrv})
        ..known = HealthKind.values.toSet().difference({
          HealthKind.skinTemperature,
        });
      final found = {for (final f in await checkHealth(health)) f.kind: f};
      expect(found[HealthKind.heartRate]!.state, HealthState.found);
      expect(found[HealthKind.heartRate]!.sample!.source, 'Google Health');
      expect(found[HealthKind.sleep]!.state, HealthState.empty);
      expect(found[HealthKind.hrv]!.state, HealthState.notAllowed);
      expect(found[HealthKind.steps]!.state, HealthState.failed);
      expect(found.containsKey(HealthKind.skinTemperature), isFalse);
      expect(found[HealthKind.oxygen]!.sharedByGoogle, isFalse);
      expect(found[HealthKind.sleep]!.sharedByGoogle, isTrue);
      expect(googleShares(found.values.toList()), isFalse);
      health.samples.add(sample(HealthKind.restingHeartRate, 57));
      expect(googleShares(await checkHealth(health)), isTrue);
    });

    test('sleep that arrives late is found by refreshing', () async {
      final health = FakeHealth();
      final sleep = SleepController(health);
      await sleep.load();
      expect(sleep.loaded, isTrue);
      expect(sleep.last, isNull);
      final end = DateTime.now().subtract(const Duration(hours: 2));
      health.samples = [
        HealthSample(
          kind: HealthKind.sleep,
          time: end.subtract(const Duration(hours: 7)),
          end: end,
          value: 420,
          source: 'Google Health',
        ),
      ];
      await sleep.load(force: true);
      expect(sleep.last!.inBed, const Duration(hours: 7));
    });
  });

  group('the map stays calm', () {
    const here = LatLng(52, 13);
    LatLng metresNorth(double m) => LatLng(52 + m / 111195.08, 13);

    test('while GPS is still finding its place', () {
      expect(isMovement(null, here, 80), isTrue);
      expect(isMovement(here, metresNorth(40), 80), isFalse);
      expect(isMovement(here, metresNorth(120), 80), isTrue);
      expect(isMovement(here, metresNorth(3), 5), isTrue);
      // A position from the mobile network is off by more than it admits.
      expect(isMovement(here, metresNorth(1600), 800), isFalse);
      expect(isMovement(here, metresNorth(30000), 800), isTrue);
    });

    test('and turns only when the direction is certain', () {
      final heading = SteadyHeading(350);
      double after(double reading) => (heading..add(reading)).degrees;
      expect(after(20), 20);
      // A single reading to the side changes nothing.
      expect(after(110), 20);
      expect(after(15), 15);
      expect(after(100), 15);
      expect(after(200), 15);
      // A real turn takes one more second.
      expect(after(280), 15);
      expect(after(285), 285);
    });

    test('and opens in the direction of the route', () {
      expect(startBearing(const []), 0);
      expect(
        startBearing([
          here,
          // Two metres to the side, then north.
          const LatLng(52, 13.00003),
          metresNorth(50),
        ]),
        closeTo(0, 1),
      );
    });
  });
}
