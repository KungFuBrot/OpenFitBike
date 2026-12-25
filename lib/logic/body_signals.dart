import 'dart:math';

import '../language.dart';
import '../models.dart';

/// Heart rate variability (RMSSD) in milliseconds from the times between
/// heartbeats. Null with too few of them. Jumps of more than a fifth are
/// missed or extra beats of the sensor and left out.
double? rmssd(List<int> intervals, {int least = 60}) {
  var sum = 0.0;
  var count = 0;
  for (var i = 1; i < intervals.length; i++) {
    final before = intervals[i - 1];
    final change = intervals[i] - before;
    if (before <= 0 || change.abs() > before * 0.2) continue;
    sum += change * change;
    count++;
  }
  return count < least ? null : sqrt(sum / count);
}

enum SleepStage {
  awake('Wach', 'Awake', HealthKind.sleepAwake),
  rem('REM', 'REM', HealthKind.sleepRem),
  light('Leicht', 'Light', HealthKind.sleepLight),
  deep('Tief', 'Deep', HealthKind.sleepDeep);

  const SleepStage(this._german, this._english, this.kind);
  final String _german;
  final String _english;
  String get label => tr(_german, _english);
  final HealthKind kind;
}

/// A stretch of one sleep stage.
class StageSpan {
  const StageSpan(this.stage, this.start, this.end);
  final SleepStage stage;
  final DateTime start;
  final DateTime end;
}

/// One night of sleep.
class Night {
  Night({required this.start, required this.end, required this.stages});
  final DateTime start;
  final DateTime end;

  /// In order of time. Empty when the source knows no stages.
  final List<StageSpan> stages;

  /// The day of waking up.
  DateTime get day => DateTime(end.year, end.month, end.day);

  Duration get inBed => end.difference(start);

  Duration timeIn(SleepStage stage) => stages
      .where((s) => s.stage == stage)
      .fold(Duration.zero, (sum, s) => sum + s.end.difference(s.start));

  late final Duration asleep = inBed - timeIn(SleepStage.awake);

  /// Part of the time in bed spent asleep, 0 to 1.
  double get efficiency =>
      inBed.inSeconds == 0 ? 0 : asleep.inSeconds / inBed.inSeconds;

  /// Deep and REM sleep as part of the sleep, null without stages.
  double? get restorative => stages.isEmpty || asleep.inSeconds == 0
      ? null
      : (timeIn(SleepStage.deep) + timeIn(SleepStage.rem)).inSeconds /
            asleep.inSeconds;

  late final score = SleepScore.of(this);
}

/// The app's own sleep index from 0 to 100. A simple rule of thumb that shows
/// what it is made of, and neither a diagnosis nor the value of Google Health.
class SleepScore {
  const SleepScore({
    required this.duration,
    required this.depth,
    required this.calm,
  });

  /// Up to 50 points for seven and a half hours of sleep or more, none for
  /// four or less.
  final int duration;

  /// Up to 25 points when deep and REM sleep make up 40 % or more, none below
  /// 15 %. Null without sleep stages.
  final int? depth;

  /// Up to 25 points when 92 % of the time in bed is sleep, none below 70 %.
  final int calm;

  static const durationPoints = 50;
  static const depthPoints = 25;
  static const calmPoints = 25;

  /// Without stages, the other two parts are scaled up to 100.
  int get total => depth == null
      ? ((duration + calm) * 100 / (durationPoints + calmPoints)).round()
      : duration + calm + depth!;

  String get label => switch (total) {
    >= 85 => tr('Sehr gut', 'Very good'),
    >= 70 => tr('Gut', 'Good'),
    >= 50 => tr('Mittel', 'Fair'),
    _ => tr('Wenig erholsam', 'Not very restful'),
  };

  static int _points(double value, double none, double full, int points) =>
      ((value - none) / (full - none) * points).round().clamp(0, points);

  static SleepScore of(Night night) => SleepScore(
    duration: _points(night.asleep.inMinutes / 60, 4, 7.5, durationPoints),
    depth: switch (night.restorative) {
      final part? => _points(part, 0.15, 0.4, depthPoints),
      null => null,
    },
    calm: _points(night.efficiency, 0.7, 0.92, calmPoints),
  );
}

/// The nights in [samples], oldest first. A nap or a second source on the same
/// day gives way to the longest sleep.
List<Night> nightsIn(Iterable<HealthSample> samples) {
  final all = samples.toList()..sort((a, b) => a.time.compareTo(b.time));
  Duration length(HealthSample s) => s.end!.difference(s.time);
  final byDay = <DateTime, HealthSample>{};
  for (final s in all.where((s) => s.kind == HealthKind.sleep)) {
    final end = s.end!;
    final day = DateTime(end.year, end.month, end.day);
    final known = byDay[day];
    if (known == null || length(s) > length(known)) byDay[day] = s;
  }
  return [
    for (final night in byDay.values)
      Night(
        start: night.time,
        end: night.end!,
        stages: [
          for (final s in all)
            if (s.source == night.source &&
                !s.time.isBefore(night.time) &&
                !s.end!.isAfter(night.end!))
              for (final stage in SleepStage.values)
                if (stage.kind == s.kind) StageSpan(stage, s.time, s.end!),
        ],
      ),
  ]..sort((a, b) => a.end.compareTo(b.end));
}
