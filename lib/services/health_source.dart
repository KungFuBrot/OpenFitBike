import 'package:flutter/services.dart';
import 'package:health/health.dart';

import '../language.dart';
import '../models.dart';

enum HealthAccess {
  /// This phone has no Health Connect.
  unavailable,

  /// The Health Connect app has to be installed or updated (Android 13 and
  /// lower).
  needsInstall,

  /// No read permission yet.
  notGranted,

  /// At least one kind may be read.
  granted,
}

/// Who measured a value and who passed it on, in words for the user.
class HealthOrigin {
  const HealthOrigin(this.app, [this.device]);
  final String app;

  /// Null when the app does not name it.
  final String? device;

  String get name => device ?? app;
  String get text => device == null || device == app
      ? app
      : tr('$device, über $app', '$device, via $app');
}

extension HealthOrigins on HealthSource {
  Future<HealthOrigin> originOf(HealthSample sample) async =>
      HealthOrigin(await appName(sample.source), sample.device);
}

/// Reads health data from the phone.
abstract class HealthSource {
  Future<HealthAccess> access();
  Future<HealthAccess> requestAccess();

  /// The kinds this phone knows, and those of them that may be read. Up to date
  /// after [access].
  Set<HealthKind> get known;
  Set<HealthKind> get allowed;
  Future<void> install();

  /// The name of the app behind [HealthSample.source], as the phone shows it.
  Future<String> appName(String source);

  /// Samples of [kinds] between [from] and [to], oldest first. Kinds without
  /// permission are left out. With [newest], at most that many per kind.
  Future<List<HealthSample>> read(
    Set<HealthKind> kinds,
    DateTime from,
    DateTime to, {
    int? newest,
  });
}

/// Android's Health Connect. The apps of fitness trackers write their data into
/// it, usually after each sync with the device. Which tracker it is makes no
/// difference here.
class HealthConnectSource implements HealthSource {
  static const _system = MethodChannel('openfitbike/system');
  final _health = Health();
  final _names = <String, String>{};
  final _granted = <HealthKind>{};
  bool _configured = false;

  static const _types = {
    HealthKind.heartRate: HealthDataType.HEART_RATE,
    HealthKind.restingHeartRate: HealthDataType.RESTING_HEART_RATE,
    HealthKind.hrv: HealthDataType.HEART_RATE_VARIABILITY_RMSSD,
    HealthKind.oxygen: HealthDataType.BLOOD_OXYGEN,
    HealthKind.respiratoryRate: HealthDataType.RESPIRATORY_RATE,
    HealthKind.steps: HealthDataType.STEPS,
    HealthKind.activeEnergy: HealthDataType.ACTIVE_ENERGY_BURNED,
    HealthKind.totalEnergy: HealthDataType.TOTAL_CALORIES_BURNED,
    HealthKind.skinTemperature: HealthDataType.SKIN_TEMPERATURE,
    HealthKind.bodyTemperature: HealthDataType.BODY_TEMPERATURE,
    HealthKind.vo2Max: HealthDataType.VO2_MAX,
    HealthKind.systolic: HealthDataType.BLOOD_PRESSURE_SYSTOLIC,
    HealthKind.diastolic: HealthDataType.BLOOD_PRESSURE_DIASTOLIC,
    HealthKind.sleep: HealthDataType.SLEEP_SESSION,
    HealthKind.sleepAwake: HealthDataType.SLEEP_AWAKE,
    HealthKind.sleepLight: HealthDataType.SLEEP_LIGHT,
    HealthKind.sleepDeep: HealthDataType.SLEEP_DEEP,
    HealthKind.sleepRem: HealthDataType.SLEEP_REM,
  };

  /// Older versions of Health Connect have no skin temperature.
  Map<HealthKind, HealthDataType> _available = _types;

  @override
  Set<HealthKind> get known => _available.keys.toSet();
  @override
  Set<HealthKind> get allowed => _granted;

  @override
  Future<HealthAccess> access() async {
    if (!_configured) {
      await _health.configure();
      _configured = true;
    }
    switch (await _health.getHealthConnectSdkStatus()) {
      case HealthConnectSdkStatus.sdkAvailable:
        break;
      case HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired:
        return HealthAccess.needsInstall;
      default:
        return HealthAccess.unavailable;
    }
    if (!await _health.isSkinTemperatureAvailable()) {
      _available = {..._types}..remove(HealthKind.skinTemperature);
    }
    _granted.clear();
    for (final entry in _available.entries) {
      // Asked one by one, because the user can allow only some of them.
      if (await _health.hasPermissions([entry.value]) ?? false) {
        _granted.add(entry.key);
      }
    }
    return _granted.isEmpty ? HealthAccess.notGranted : HealthAccess.granted;
  }

  @override
  Future<HealthAccess> requestAccess() async {
    await _health.requestAuthorization(_available.values.toList());
    final result = await access();
    if (result == HealthAccess.granted &&
        await _health.isHealthDataInBackgroundAvailable() &&
        !await _health.isHealthDataInBackgroundAuthorized()) {
      await _health.requestHealthDataInBackgroundAuthorization();
    }
    return result;
  }

  @override
  Future<void> install() => _health.installHealthConnect();

  @override
  Future<String> appName(String source) async {
    if (_names[source] case final known?) return known;
    try {
      final name = await _system.invokeMethod<String>('appName', source);
      return _names[source] = name ?? source;
    } on PlatformException {
      return source;
    }
  }

  @override
  Future<List<HealthSample>> read(
    Set<HealthKind> kinds,
    DateTime from,
    DateTime to, {
    int? newest,
  }) async {
    final result = <HealthSample>[];
    for (final kind in kinds.where(_granted.contains)) {
      final points = await _health.getHealthDataFromTypes(
        types: [_types[kind]!],
        startTime: from,
        endTime: to,
        limit: newest,
      );
      for (final p in points) {
        final value = switch (p.value) {
          final NumericHealthValue v => v.numericValue.toDouble(),
          // The difference to the usual temperature of this person.
          final SkinTemperatureHealthValue v => v.temperatureDelta.toDouble(),
          _ => null,
        };
        if (value == null) continue;
        result.add(
          HealthSample(
            kind: kind,
            time: p.dateFrom.toLocal(),
            end: kind.isAmount || kind.isSleep ? p.dateTo.toLocal() : null,
            value: value,
            source: p.sourceName.isEmpty ? p.sourceId : p.sourceName,
            device: switch (p.deviceModel?.trim()) {
              '' => null,
              final model => model,
            },
          ),
        );
      }
    }
    return result..sort((a, b) => a.time.compareTo(b.time));
  }
}
