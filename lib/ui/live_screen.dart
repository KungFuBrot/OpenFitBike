import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/live_controller.dart';
import '../logic/analysis.dart';
import '../logic/body_signals.dart';
import '../models.dart';
import '../services.dart';
import '../services/health_source.dart';
import '../services/heart_rate_sensor.dart';
import 'battery_hint.dart';
import 'chart.dart';
import 'format.dart';
import 'health_check_screen.dart';
import 'motion.dart';
import 'sensor_sheet.dart';
import 'settings_screen.dart';
import 'sleep_screen.dart';
import 'stat_grid.dart';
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
    if (_live.access == HealthAccess.granted) _sleep.load(force: changed);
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
      title: const Text('Gesundheit live'),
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
          const SizedBox(height: 12),
          VisibleBuilder(listenable: _live, builder: (_) => _SensorCard(_live)),
          const SizedBox(height: 12),
          VisibleBuilder(
            listenable: _sleep,
            builder: (_) => _sleep.last == null && _sleep.loaded
                ? const _NoSleepCard()
                : _SleepCard(_sleep.last),
          ),
          VisibleBuilder(
            listenable: Listenable.merge([_live, _clock]),
            builder: (_) => _HealthConnectCard(_live, onRefresh: _refresh),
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
    final red = ChartColors.heartRate(context);
    final maximum = Services.of(context).settings.maxHeartRate;
    final hrv = live.liveHrv;
    return AnimatedContainer(
      duration: motion(context, 500),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              red.withValues(alpha: isLive ? 0.22 : 0),
              theme.colorScheme.surfaceContainerLow,
            ),
            theme.colorScheme.surfaceContainerLow,
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BeatingHeart(
                  beatsPerMinute: isLive ? heart!.value.round() : null,
                  color: isLive ? red : theme.colorScheme.outline,
                ),
                const SizedBox(width: 16),
                Text(
                  heart == null ? '–' : '${heart.value.round()}',
                  style: theme.textTheme.displayLarge,
                ),
                const SizedBox(width: 8),
                Text('bpm', style: theme.textTheme.titleMedium),
              ],
            ),
            Text(
              heart == null
                  ? 'Noch kein Puls. Verbinde den Fitbit Air oder erlaube '
                        'den Zugriff auf Health Connect.'
                  : isLive
                  ? 'Live, ${_source(heart)}'
                  : 'Gemessen ${formatAge(age!)}, ${_source(heart)}',
            ),
            if (isLive && maximum != null)
              Text(
                'Zone ${HeartZone.of(heart!.value, maximum).label} '
                '(${(100 * heart.value / maximum).round()} % vom Maximalpuls)',
              ),
            if (isLive && hrv != null)
              Text('HRV jetzt ${hrv.round()} ms. Aussagekräftig nur in Ruhe.'),
            if (history.length > 1) ...[
              const SizedBox(height: 16),
              Text('Letzte Stunde', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              LineChart(
                label: 'Puls der letzten Stunde',
                color: ChartColors.heartRate(context),
                points: history,
                minSpanX: 300,
                minSpanY: 20,
                formatX: (x) => formatTime(
                  DateTime.fromMillisecondsSinceEpoch((x * 1000).round()),
                ),
                formatY: (y) => '${y.round()} bpm',
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _source(HealthSample s) =>
      s.source == bluetoothSource ? 'über Bluetooth' : 'aus ${s.source}';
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
        padding: const EdgeInsets.only(bottom: 12),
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

void _openCheck(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const HealthCheckScreen()));

/// Stands in for the last night while Health Connect has none.
class _NoSleepCard extends StatelessWidget {
  const _NoSleepCard();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const Icon(Icons.bedtime_outlined),
        title: const Text('Noch kein Schlaf'),
        subtitle: const Text(
          'Das Armband erkennt ihn, aber Google Health hat ihn noch nicht an '
          'Health Connect weitergegeben. Tippe hier für die Einrichtung.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openCheck(context),
      ),
    ),
  );
}

class _SensorCard extends StatelessWidget {
  const _SensorCard(this.live);
  final LiveController live;

  @override
  Widget build(BuildContext context) {
    final name = live.sensorName;
    final settings = Services.of(context).settings;
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: Icon(
              live.sensorState == SensorState.connected
                  ? Icons.bluetooth_connected
                  : Icons.bluetooth,
            ),
            title: Text(name ?? 'Live-Puls über Bluetooth'),
            subtitle: Text(switch (live.sensorState) {
              SensorState.off when name == null => 'Kein Sensor verbunden',
              SensorState.off => 'Nicht verbunden',
              SensorState.searching =>
                'Nicht in Reichweite. Die App sucht weiter.',
              SensorState.connecting => 'Verbindet …',
              SensorState.connected => 'Verbunden',
            }),
            trailing: name == null
                ? FilledButton(
                    onPressed: () => showSensorSheet(context),
                    child: const Text('Verbinden'),
                  )
                : TextButton(
                    onPressed: Services.of(context).sensor.forget,
                    child: const Text('Trennen'),
                  ),
          ),
          if (name != null)
            ListenableBuilder(
              listenable: settings,
              builder: (context, _) => Column(
                children: [
                  SwitchListTile(
                    title: const Text('Auch bei gesperrtem Bildschirm'),
                    subtitle: const Text(
                      'Der Puls läuft im Hintergrund weiter und steht in '
                      'einer Benachrichtigung. Braucht mehr Akku.',
                    ),
                    value: settings.backgroundPulse,
                    onChanged: (on) =>
                        settings.update((s) => s.backgroundPulse = on),
                  ),
                  if (settings.backgroundPulse)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: BatteryHint(),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _HealthConnectCard extends StatelessWidget {
  const _HealthConnectCard(this.live, {required this.onRefresh});
  final LiveController live;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lastRead = live.lastRead;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Health Connect',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (live.access == HealthAccess.granted)
                  IconButton(
                    tooltip: 'Jetzt neu lesen',
                    onPressed: onRefresh,
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
            ...switch (live.access) {
              null => const [Text('Wird geprüft …')],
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
                  'Google Health legt die Daten des Fitbit Air in Health '
                  'Connect ab. Erlaube der App, sie zu lesen.',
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
              HealthAccess.granted => [
                Text(
                  live.readFailed
                      ? 'Lesen fehlgeschlagen. Die App versucht es gleich '
                            'noch einmal.'
                      : lastRead == null
                      ? 'Wird gelesen …'
                      : 'Gelesen ${formatAge(DateTime.now().difference(lastRead))}. '
                            'Neue Werte kommen, sobald Google Health das '
                            'Armband synchronisiert.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                StatGrid(columns: 2, [
                  // Always shown: early in the morning there are none yet,
                  // and a missing field would look forgotten.
                  if (!live.values.containsKey(HealthKind.steps))
                    Stat(
                      '${HealthKind.steps.label} heute',
                      '–',
                      note: 'noch keine',
                      icon: _icon(HealthKind.steps),
                    ),
                  for (final kind in HealthKind.values)
                    if (_value(live.values, kind) case final text?)
                      Stat(
                        kind.isAmount
                            ? '${kind.label} heute'
                            : kind == HealthKind.systolic
                            ? 'Blutdruck'
                            : kind.label,
                        text,
                        note: formatAge(
                          DateTime.now().difference(live.values[kind]!.time),
                        ),
                        icon: _icon(kind),
                      ),
                ]),
                if (live.moreToAllow)
                  TextButton(
                    onPressed: live.requestAccess,
                    child: const Text('Weitere Werte freigeben'),
                  ),
                TextButton(
                  onPressed: () => _openCheck(context),
                  child: const Text('Warum fehlen Werte?'),
                ),
              ],
            },
          ],
        ),
      ),
    );
  }

  /// How a value is written, null when there is none or it is shown elsewhere.
  static String? _value(Map<HealthKind, HealthSample> values, HealthKind kind) {
    final value = values[kind]?.value;
    if (value == null) return null;
    final rounded = formatNumber((value * 10).round() / 10);
    return switch (kind) {
      HealthKind.diastolic => null,
      HealthKind.systolic =>
        '${value.round()}/${values[HealthKind.diastolic]?.value.round() ?? '–'} '
            '${kind.unit}',
      // The difference to the usual temperature.
      HealthKind.skinTemperature =>
        '${value >= 0 ? '+' : ''}$rounded ${kind.unit}',
      _ => '$rounded ${kind.unit}'.trim(),
    };
  }

  static IconData _icon(HealthKind kind) => switch (kind) {
    HealthKind.heartRate => Icons.favorite,
    HealthKind.restingHeartRate => Icons.bedtime,
    HealthKind.hrv => Icons.show_chart,
    HealthKind.oxygen => Icons.water_drop,
    HealthKind.respiratoryRate => Icons.air,
    HealthKind.steps => Icons.directions_walk,
    HealthKind.activeEnergy ||
    HealthKind.totalEnergy => Icons.local_fire_department,
    HealthKind.skinTemperature ||
    HealthKind.bodyTemperature => Icons.thermostat,
    HealthKind.vo2Max => Icons.speed,
    HealthKind.systolic || HealthKind.diastolic => Icons.compress,
    _ => Icons.hotel,
  };
}
