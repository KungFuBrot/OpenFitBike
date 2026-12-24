import '../models.dart';
import '../services/health_source.dart';

enum HealthState { notAllowed, empty, found, failed }

/// What Health Connect has of one kind of data.
class HealthFinding {
  const HealthFinding(this.kind, this.state, {this.sample, this.problem});
  final HealthKind kind;
  final HealthState state;

  /// The newest sample.
  final HealthSample? sample;
  final String? problem;

  String get label => switch (kind) {
    HealthKind.systolic => 'Blutdruck',
    HealthKind.sleepLight => 'Schlafphasen',
    _ => kind.label,
  };

  /// Whether Google Health passes this kind on to Health Connect, after the
  /// list in Google's help (answer 14506680, read on 2026-12-24).
  bool get sharedByGoogle => !const {
    HealthKind.oxygen,
    HealthKind.activeEnergy,
    HealthKind.systolic,
  }.contains(kind);
}

/// Whether Google Health passes anything on. The nightly values tell: only a
/// band has them, while steps and heart rate can come from elsewhere.
bool googleShares(List<HealthFinding> findings) => findings.any(
  (f) =>
      f.state == HealthState.found &&
      const {
        HealthKind.sleep,
        HealthKind.restingHeartRate,
        HealthKind.hrv,
        HealthKind.respiratoryRate,
      }.contains(f.kind),
);

/// Looks for the newest value of every kind in the last 30 days. Tells apart
/// what the app may not read, what is not there, and what fails.
Future<List<HealthFinding>> checkHealth(HealthSource health) async {
  final now = DateTime.now();
  final result = <HealthFinding>[];
  for (final kind in const [
    HealthKind.heartRate,
    HealthKind.sleep,
    HealthKind.sleepLight,
    HealthKind.restingHeartRate,
    HealthKind.hrv,
    HealthKind.respiratoryRate,
    HealthKind.skinTemperature,
    HealthKind.steps,
    HealthKind.totalEnergy,
    HealthKind.vo2Max,
    HealthKind.bodyTemperature,
    HealthKind.oxygen,
    HealthKind.activeEnergy,
    HealthKind.systolic,
  ]) {
    if (!health.known.contains(kind)) continue;
    if (!health.allowed.contains(kind)) {
      result.add(HealthFinding(kind, HealthState.notAllowed));
      continue;
    }
    try {
      final samples = await health.read(
        {kind},
        now.subtract(const Duration(days: 30)),
        now,
        newest: 1,
      );
      final sample = samples.lastOrNull;
      result.add(
        HealthFinding(
          kind,
          sample == null ? HealthState.empty : HealthState.found,
          sample: sample,
        ),
      );
    } catch (e) {
      result.add(HealthFinding(kind, HealthState.failed, problem: '$e'));
    }
  }
  return result;
}
