import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/live_controller.dart';
import '../models.dart';
import '../services.dart';
import '../services/health_source.dart';
import '../services/heart_rate_sensor.dart';
import 'settings_screen.dart';
import 'chart.dart';
import 'format.dart';
import 'motion.dart';
import 'sensor_sheet.dart';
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
  final _clock = ValueNotifier(0);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Keeps "12 seconds ago" up to date between two measurements.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _clock.value++);
  }

  @override
  void dispose() {
    _timer?.cancel();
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
      onRefresh: _live.refresh,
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
            listenable: Listenable.merge([_live, _clock]),
            builder: (_) => _HealthConnectCard(_live),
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
            if (history.length > 1) ...[
              const SizedBox(height: 16),
              Text('Letzte Stunde', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              LineChart(
                label: 'Puls der letzten Stunde',
                color: ChartColors.heartRate(context),
                points: history,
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

class _SensorCard extends StatelessWidget {
  const _SensorCard(this.live);
  final LiveController live;

  @override
  Widget build(BuildContext context) {
    final name = live.sensorName;
    return Card(
      child: ListTile(
        leading: Icon(
          live.sensorState == SensorState.connected
              ? Icons.bluetooth_connected
              : Icons.bluetooth,
        ),
        title: Text(name ?? 'Live-Puls über Bluetooth'),
        subtitle: Text(switch (live.sensorState) {
          SensorState.off when name == null => 'Kein Sensor verbunden',
          SensorState.off => 'Nicht verbunden',
          SensorState.searching => 'Nicht in Reichweite. Die App sucht weiter.',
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
    );
  }
}

class _HealthConnectCard extends StatelessWidget {
  const _HealthConnectCard(this.live);
  final LiveController live;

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
                    onPressed: live.refresh,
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
                if (live.values.isEmpty)
                  const Text('Noch keine Werte vorhanden.')
                else
                  StatGrid(columns: 2, [
                    for (final kind in HealthKind.values)
                      if (live.values[kind] case final s?)
                        Stat(
                          kind.isAmount ? '${kind.label} heute' : kind.label,
                          '${formatNumber(s.value)} ${kind.unit}'.trim(),
                          note: formatAge(DateTime.now().difference(s.time)),
                          icon: _icon(kind),
                        ),
                  ]),
              ],
            },
          ],
        ),
      ),
    );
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
  };
}
