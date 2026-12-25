import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/live_controller.dart';
import '../logic/analysis.dart';
import '../logic/body_signals.dart';
import '../models.dart';
import '../services.dart';
import '../services/health_source.dart';
import '../services/heart_rate_sensor.dart';
import 'chart.dart';
import 'format.dart';
import 'health_check_screen.dart';
import 'health_value_screen.dart';
import 'health_values.dart';
import 'heart_colors.dart';
import 'motion.dart';
import 'sensor_sheet.dart';
import 'settings_screen.dart';
import 'sleep_screen.dart';
import 'visible_builder.dart';

/// Current health data.
class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  late final _live = Services.of(context).live;
  late final _sleep = Services.of(context).sleep;
  final _clock = ValueNotifier(0);
  Timer? _timer;
  (HealthAccess?, bool)? _allowed;
  DateTime? _seenRead;

  /// Sleep comes from Health Connect too: look again when more may be read, and
  /// now and then after a regular read.
  void _onLive() {
    final allowed = (_live.access, _live.moreToAllow);
    final changed = allowed != _allowed;
    if (!changed && _seenRead == _live.lastRead) return;
    _allowed = allowed;
    _seenRead = _live.lastRead;
    if (_live.connected) {
      _sleep.load(force: changed);
    } else {
      _sleep.forget();
    }
  }

  Future<void> _refresh() async {
    await _live.refresh();
    await _sleep.load(force: true);
  }

  @override
  void initState() {
    super.initState();
    // Keeps "12 seconds ago" up to date between two measurements.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _clock.value++);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _live.addListener(_onLive);
      _onLive();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _live.removeListener(_onLive);
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Gesundheit'),
      actions: const [SettingsButton()],
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          VisibleBuilder(
            // The heart rate itself comes every second and brings the time
            // up to date. Without a sensor the clock does.
            listenable: Listenable.merge([_live, _clock]),
            builder: (_) => _HeartRateCard(_live),
          ),
          VisibleBuilder(
            listenable: _sleep,
            builder: (_) => _SleepCard(_sleep.last),
          ),
          VisibleBuilder(
            listenable: Listenable.merge([_live, _sleep]),
            builder: (_) => _Values(_live, hasSleep: _sleep.last != null),
          ),
        ],
      ),
    ),
  );
}

class _HeartRateCard extends StatelessWidget {
  const _HeartRateCard(this.live);
  final LiveController live;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heart = live.heartRate;
    final history = live.heartChart;
    final age = heart == null ? null : DateTime.now().difference(heart.time);
    final isLive = age != null && age <= LiveController.live;
    final maximum = Services.of(context).settings.maxHeartRate;
    final color = heart == null
        ? theme.colorScheme.outline
        : heartColor(heart.value, maximum);
    final hrv = live.liveHrv;
    return AnimatedContainer(
      duration: motion(context, 800),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              color.withValues(alpha: isLive ? 0.30 : 0.10),
              theme.colorScheme.surfaceContainerLow,
            ),
            theme.colorScheme.surfaceContainerLow,
          ],
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: heart == null
              ? null
              : () => openHealthValue(context, HealthKind.heartRate),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    BeatingHeart(
                      beatsPerMinute: isLive ? heart!.value.round() : null,
                      color: isLive ? color : theme.colorScheme.outline,
                    ),
                    const SizedBox(width: 16),
                    Text(
                      heart == null ? '–' : '${heart.value.round()}',
                      style: theme.textTheme.displayLarge,
                    ),
                    const SizedBox(width: 8),
                    Text('bpm', style: theme.textTheme.titleMedium),
                    const Spacer(),
                    _SensorButton(live),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(switch ((heart, isLive)) {
                    (null, _) => 'Noch kein Puls.',
                    (_, false) => 'Gemessen ${formatAge(age!)}',
                    (final heart?, true) when maximum != null =>
                      '${HeartZone.of(heart.value, maximum).title}, '
                          '${(100 * heart.value / maximum).round()} % vom '
                          'Maximalpuls',
                    _ => 'Live',
                  }),
                ),
                if (live.sensorName == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: FilledButton.tonal(
                      onPressed: () => showSensorSheet(context),
                      child: const Text('Pulssensor verbinden'),
                    ),
                  ),
                if (isLive && hrv != null)
                  Text(
                    'HRV jetzt ${hrv.round()} ms. Aussagekräftig nur in Ruhe.',
                  ),
                if (history.length > 1) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    // A tap belongs to the card and opens the page with the big chart.
                    child: IgnorePointer(
                      child: LineChart(
                        label: 'Puls der letzten Stunde',
                        color: ChartColors.heartRate(context),
                        colorAt: (y) => heartColor(y, maximum),
                        points: history,
                        minSpanX: 300,
                        minSpanY: 20,
                        height: 120,
                        formatX: (x) => formatTime(
                          DateTime.fromMillisecondsSinceEpoch(
                            (x * 1000).round(),
                          ),
                        ),
                        formatY: (y) => '${y.round()} bpm',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows by its icon whether the sensor is connected. Everything else about it
/// is in the sheet behind.
class _SensorButton extends StatelessWidget {
  const _SensorButton(this.live);
  final LiveController live;

  @override
  Widget build(BuildContext context) {
    if (live.sensorName == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final connected = live.sensorState == SensorState.connected;
    return IconButton(
      tooltip: 'Pulssensor: ${sensorStateLabel(live.sensorState)}',
      onPressed: () => showSensorSheet(context),
      icon: Icon(
        connected ? Icons.bluetooth_connected : Icons.bluetooth_searching,
        size: 20,
        color: connected ? scheme.onSurfaceVariant : scheme.error,
      ),
    );
  }
}

/// The last night in short. Opens the page with the sleep stages.
class _SleepCard extends StatelessWidget {
  const _SleepCard(this.night);
  final Night? night;

  @override
  Widget build(BuildContext context) {
    final night = this.night;
    if (night == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Entrance(
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SleepScreen()),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  ScoreRing(night.score),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Schlaf: ${night.score.label}',
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          '${formatSleep(night.asleep)}, '
                          '${formatDate(night.day)}',
                        ),
                        if (night.stages.isNotEmpty)
                          Text(
                            'Tief ${formatSleep(night.timeIn(SleepStage.deep))}'
                            '  ·  '
                            'REM ${formatSleep(night.timeIn(SleepStage.rem))}',
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Stands in for all values while Health Connect is empty.
class _NoValuesCard extends StatelessWidget {
  const _NoValuesCard();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const Icon(Icons.watch_outlined),
        title: const Text('Noch keine Werte'),
        subtitle: const Text(
          'Health Connect ist verbunden, liefert aber nichts Aktuelles. Die '
          'App deines Trackers muss ihre Daten dorthin weitergeben. Tippe '
          'hier für die Einrichtung.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openHealthCheck(context),
      ),
    ),
  );
}

/// Everything from Health Connect, in groups.
class _Values extends StatelessWidget {
  const _Values(this.live, {required this.hasSleep});
  final LiveController live;
  final bool hasSleep;

  static const _groups = [
    (
      'Aktivität heute',
      [HealthKind.steps, HealthKind.activeEnergy, HealthKind.totalEnergy],
    ),
    (
      'Erholung',
      [
        HealthKind.restingHeartRate,
        HealthKind.hrv,
        HealthKind.respiratoryRate,
        HealthKind.oxygen,
        HealthKind.skinTemperature,
      ],
    ),
    (
      'Fitness und Messungen',
      [HealthKind.vo2Max, HealthKind.systolic, HealthKind.bodyTemperature],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final values = live.values;
    if (!live.connected) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: _AccessCard(live),
      );
    }
    final empty = !live.hasValues && !hasSleep;
    if (empty && live.lastRead != null) return const _NoValuesCard();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (live.readFailed)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 16, 4, 0),
            child: Text(
              'Lesen fehlgeschlagen. Die App versucht es gleich noch einmal.',
            ),
          ),
        for (final (title, kinds) in _groups)
          if ([
                for (final kind in kinds)
                  if (values[kind] case final sample?)
                    HealthTile(
                      kind,
                      formatHealth(
                        kind,
                        sample.value,
                        diastolic: values[HealthKind.diastolic]?.value,
                      ),
                      note: _age(sample.time),
                    )
                  // Early in the morning there are none yet, and a missing
                  // field would look forgotten.
                  else if (kind == HealthKind.steps && !empty)
                    const HealthTile(HealthKind.steps, '–', note: 'noch keine'),
              ]
              case final tiles when tiles.isNotEmpty)
            HealthTiles(title, tiles),
        if (live.tracker case final tracker?) _Origin(tracker),
        // Only while there is something to do. Later it is in the settings.
        if (live.lastRead != null &&
            (live.moreToAllow || values.length < 4 || !hasSleep))
          TextButton(
            onPressed: () => openHealthCheck(context),
            child: const Text('Warum fehlen Werte?'),
          ),
      ],
    );
  }

  /// Only for values that are older than the last night.
  static String? _age(DateTime time) {
    final age = DateTime.now().difference(time);
    return age.inHours < 24 ? null : formatAge(age);
  }
}

/// Which device the values come from.
class _Origin extends StatelessWidget {
  const _Origin(this.tracker);
  final HealthOrigin tracker;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Row(
        children: [
          Icon(Icons.watch_outlined, size: 16, color: faint),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Werte von ${tracker.text}',
              style: theme.textTheme.bodySmall?.copyWith(color: faint),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for the access to Health Connect.
class _AccessCard extends StatelessWidget {
  const _AccessCard(this.live);
  final LiveController live;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Health Connect verbinden',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            ...switch (live.access) {
              HealthAccess.unavailable => const [
                Text('Auf diesem Gerät gibt es kein Health Connect.'),
              ],
              HealthAccess.needsInstall => [
                const Text('Die App „Health Connect“ fehlt oder ist zu alt.'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: live.install,
                  child: const Text('Installieren'),
                ),
              ],
              HealthAccess.notGranted => [
                const Text(
                  'Schlaf, Erholung und Schritte deines Fitness-Trackers '
                  'erscheinen hier, sobald die App sie in Health Connect lesen '
                  'darf. Welcher Tracker das ist, spielt keine Rolle. Andere '
                  'Apps bekommen dadurch keinen Zugriff.',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: live.requestAccess,
                  child: const Text('Zugriff erlauben'),
                ),
                const SizedBox(height: 8),
                Text(
                  'Öffnet sich kein Dialog? Dann erlaube den Zugriff in den '
                  'Android-Einstellungen unter Health Connect.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              _ => const [Text('Wird geprüft …')],
            },
          ],
        ),
      ),
    );
  }
}
