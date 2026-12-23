import 'dart:async';

import 'package:flutter/services.dart';

/// Counts steps live.
abstract class StepSource {
  /// Asks for the permission. False when steps cannot be counted.
  Future<bool> prepare();

  /// Steps since some moment in the past, growing.
  Stream<int> get steps;
}

/// The step counter chip of the phone.
class PhoneStepSource implements StepSource {
  static const _system = MethodChannel('openfitbike/system');
  static const _events = EventChannel('openfitbike/steps');

  @override
  Future<bool> prepare() async {
    try {
      return await _system.invokeMethod<bool>('prepareSteps') ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  late final Stream<int> steps = _events
      .receiveBroadcastStream()
      .map((n) => (n as num).toInt())
      // A phone without the chip simply counts nothing.
      .handleError((Object _) {});
}

/// For devices and tests without a step counter.
class NoSteps implements StepSource {
  const NoSteps();
  @override
  Future<bool> prepare() async => false;
  @override
  Stream<int> get steps => const Stream.empty();
}
