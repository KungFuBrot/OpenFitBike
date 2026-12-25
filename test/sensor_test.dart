import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/services/heart_rate_sensor.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_ble/universal_ble.dart';

const _id = 'AA:BB:CC:DD:EE:FF';

/// A phone with one band in range, or with none.
class FakeBluetooth extends UniversalBlePlatform {
  bool inRange = true;
  int links = 0;

  void send(List<int> packet) => updateCharacteristicValue(
    _id,
    '00002a37-0000-1000-8000-00805f9b34fb',
    Uint8List.fromList(packet),
    null,
  );

  @override
  Future<void> connect(
    String deviceId, {
    Duration? connectionTimeout,
    bool autoConnect = false,
    ConnectionPlatformConfig? platformConfig,
  }) async {
    if (!inRange) return;
    links++;
    scheduleMicrotask(() => updateConnection(deviceId, true));
  }

  @override
  Future<void> disconnect(String deviceId) async =>
      scheduleMicrotask(() => updateConnection(deviceId, false));
  @override
  Future<BleConnectionState> getConnectionState(String deviceId) async =>
      BleConnectionState.disconnected;
  @override
  Future<AvailabilityState> getBluetoothAvailabilityState() async =>
      AvailabilityState.poweredOn;
  @override
  Future<List<BleService>> discoverServices(
    String deviceId,
    bool withDescriptors, {
    DiscoverServicesPlatformConfig? platformConfig,
  }) async => [];
  @override
  Future<void> setNotifiable(
    String deviceId,
    String service,
    String characteristic,
    BleInputProperty bleInputProperty,
  ) async {}
  @override
  Future<void> startScan({
    ScanFilter? scanFilter,
    PlatformConfig? platformConfig,
  }) async {}
  @override
  Future<void> stopScan() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('reads from a packet whether the sensor touches the skin', () {
    bool? contact(List<int> bytes) => parseContact(Uint8List.fromList(bytes));
    expect(contact([0x06, 72]), isTrue);
    expect(contact([0x04, 72]), isFalse);
    // It cannot tell, and that must not look like lying on the table.
    expect(contact([0x00, 72]), isNull);
    expect(contact([0x02, 72]), isNull);
    expect(contact([]), isNull);
  });

  group('a band', () {
    late FakeBluetooth bluetooth;
    late BluetoothHeartRateSensor sensor;
    late List<SensorState> states;
    late List<double> values;

    Future<void> wear(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      UniversalBle.setInstance(bluetooth = FakeBluetooth());
      sensor = BluetoothHeartRateSensor();
      states = [];
      values = [];
      sensor.states.listen(states.add);
      sensor.samples.listen((s) => values.add(s.value));
      await sensor.choose(const FoundSensor(_id, 'Band'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      bluetooth.send([0x06, 72]);
      await tester.pump();
      expect(sensor.state, SensorState.connected);
      states.clear();
    }

    /// The same packet every second.
    Future<void> sendFor(WidgetTester tester, int seconds, List<int> p) async {
      for (var i = 0; i < seconds; i++) {
        bluetooth.send(p);
        await tester.pump(const Duration(seconds: 1));
      }
    }

    /// Without a packet. Ending a subscription needs a moment of real time.
    Future<void> wait(WidgetTester tester, int seconds) async {
      for (var i = 0; i < seconds; i++) {
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      await tester.pump();
    }

    /// Ends its loop, which would wait forever.
    Future<void> end(WidgetTester tester) async {
      sensor.forget().ignore();
      await wait(tester, 3);
      await tester.pump(const Duration(minutes: 10));
      await wait(tester, 3);
      expect(sensor.state, SensorState.off);
    }

    testWidgets('tells when it is taken off and put on', (tester) async {
      await wear(tester);
      // It slips for a moment.
      await sendFor(tester, 6, [0x04, 72]);
      await sendFor(tester, 3, [0x06, 90]);
      expect(states, isEmpty);

      await sendFor(tester, 12, [0x04, 72]);
      expect(states, [SensorState.notWorn]);
      expect(values.last, 90);
      // Much longer, and still over the same link.
      await sendFor(tester, 120, [0x04, 72]);
      expect(states, [SensorState.notWorn]);
      expect(bluetooth.links, 1);

      await sendFor(tester, 1, [0x06, 80]);
      expect(states.last, SensorState.connected);
      expect(values.last, 80);
      await end(tester);
    });

    testWidgets('can also send zeros', (tester) async {
      await wear(tester);
      await sendFor(tester, 12, [0x00, 0]);
      expect(states, [SensorState.noPulse]);
      await sendFor(tester, 1, [0x00, 75]);
      expect(states.last, SensorState.connected);
      await end(tester);
    });

    testWidgets('can also fall silent', (tester) async {
      await wear(tester);
      await wait(tester, 11);
      expect(states, [SensorState.noPulse]);
      // The app connects again now and then, but nobody has to see that.
      await wait(tester, 90);
      expect(states, [SensorState.noPulse]);
      expect(bluetooth.links, greaterThan(1));

      // Gone for good is something else.
      bluetooth.inRange = false;
      await wait(tester, 120);
      expect(states, contains(SensorState.searching));

      bluetooth.inRange = true;
      sensor.hurry();
      for (var i = 0; i < 60; i++) {
        await wait(tester, 1);
        bluetooth.send([0x00, 66]);
      }
      await wait(tester, 1);
      expect(sensor.state, SensorState.connected);
      expect(values.last, 66);
      await end(tester);
    });
  });
}
