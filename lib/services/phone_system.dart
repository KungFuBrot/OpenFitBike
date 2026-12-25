import 'package:flutter/services.dart';

import '../language.dart';

/// What the app asks of Android itself.
abstract class PhoneSystem {
  /// While [alive], swiping the app away does not end it.
  Future<void> keepAlive(bool alive);

  /// Shows [text] about the heart rate in a notification, which lets the app
  /// receive it with the screen off. Null takes the notification away.
  Future<void> showPulse(String? text);

  /// Whether Android leaves the app alone in the background.
  Future<bool> batteryUnrestricted();

  /// Opens Android's question about that.
  Future<void> askBatteryUnrestricted();

  /// Opens the settings of Health Connect. False when there are none.
  Future<bool> openHealthConnect();
}

class AndroidSystem implements PhoneSystem {
  static const _system = MethodChannel('openfitbike/system');

  @override
  Future<void> keepAlive(bool alive) =>
      _system.invokeMethod<void>('keepAlive', alive);
  @override
  Future<void> showPulse(String? text) =>
      _system.invokeMethod<void>('showPulse', switch (text) {
        null => null,
        // Android's own texts would follow the phone and not the app.
        _ => {
          'title': text,
          'text': tr(
            'OpenHikeAndBike empfängt den Live-Puls.',
            'OpenHikeAndBike receives the live heart rate.',
          ),
          'channel': tr(
            'Live-Puls im Hintergrund',
            'Live heart rate in the background',
          ),
        },
      });
  @override
  Future<bool> batteryUnrestricted() async =>
      await _system.invokeMethod<bool>('batteryUnrestricted') ?? true;
  @override
  Future<void> askBatteryUnrestricted() =>
      _system.invokeMethod<void>('askBatteryUnrestricted');
  @override
  Future<bool> openHealthConnect() async =>
      await _system.invokeMethod<bool>('openHealthConnect') ?? false;
}

/// For the browser demo and tests.
class NoSystem implements PhoneSystem {
  const NoSystem();
  @override
  Future<void> keepAlive(bool alive) async {}
  @override
  Future<void> showPulse(String? text) async {}
  @override
  Future<bool> batteryUnrestricted() async => true;
  @override
  Future<void> askBatteryUnrestricted() async {}
  @override
  Future<bool> openHealthConnect() async => false;
}
