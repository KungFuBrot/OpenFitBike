import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../controllers/live_controller.dart';
import '../language.dart';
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
      title: Text(tr('Gesundheit', 'Health')),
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
            listenable: Listenable.merge([_live, _sleep, _clock]),
            builder: (_) =>
                _live.sensorName == null &&
                    _live.heartRate == null &&
                    _lacksTracker(_live, hasSleep: _sleep.last != null)
                ? const SizedBox.shrink()
                : _HeartRateCard(_live),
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

/// Whether it is certain that no tracker delivers anything: the app may not
/// read Health Connect, or there is nothing in it.
bool _lacksTracker(LiveController live, {required bool hasSleep}) =>
    live.connected
    ? live.lastRead != null && !live.hasValues && !hasSleep
    : live.access != null;

class _HeartRateCard extends StatelessWidget {
  const _HeartRateCard(this.live);
  final LiveController live;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heart = live.heartRate;
    final history = live.heartChart;
    final age = heart == null ? null : DateTime.now().difference(heart.time);
    // The last value would look as if it still counted.
    final isIdle = live.sensorState.isIdle;
    final isLive = !isIdle && age != null && age <= LiveController.live;
    final maximum = Services.of(context).settings.maxHeartRate;
    final color = heart == null || isIdle
        ? theme.colorScheme.outline
        : heartColor(heart.value, maximum);
    final hrv = live.liveHrv;
    final gap = _heartGap(live);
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
                      heart == null || isIdle ? '–' : '${heart.value.round()}',
                      style: theme.textTheme.displayLarge,
                    ),
                    const SizedBox(width: 8),
                    Text('bpm', style: theme.textTheme.titleMedium),
                    const Spacer(),
                    _SensorButton(live),
                  ],
                ),
                if (!isIdle)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(switch ((heart, isLive)) {
                      (null, _) => tr('Noch kein Puls.', 'No heart rate yet.'),
                      (_, false) => tr(
                        'Gemessen ${formatAge(age!)}',
                        'Measured ${formatAge(age)}',
                      ),
                      (final heart?, true) when maximum != null => tr(
                        '${HeartZone.of(heart.value, maximum).title}, '
                            '${(100 * heart.value / maximum).round()} % vom '
                            'Maximalpuls',
                        '${HeartZone.of(heart.value, maximum).title}, '
                            '${(100 * heart.value / maximum).round()}% of the maximum heart '
                            'rate',
                      ),
                      _ => 'Live',
                    }),
                  ),
                if (gap != null) _Gap(gap),
                if (live.sensorName == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: FilledButton.tonal(
                      onPressed: () => showSensorSheet(context),
                      child: Text(
                        tr('Pulssensor verbinden', 'Connect heart rate sensor'),
                      ),
                    ),
                  ),
                if (isLive && hrv != null)
                  Text(
                    tr(
                      'HRV jetzt ${hrv.round()} ms. Aussagekräftig nur in Ruhe.',
                      'HRV now ${hrv.round()} ms. Only meaningful at rest.',
                    ),
                  ),
                if (history.length > 1) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    // A tap belongs to the card and opens the page with the big chart.
                    child: IgnorePointer(
                      child: LineChart(
                        label: tr(
                          'Puls der letzten Stunde',
                          'Heart rate of the last hour',
                        ),
                        color: ChartColors.heartRate(context),
                        colorAt: (y) => heartColor(y, maximum),
                        points: history,
                        isLive: isLive,
                        minSpanX: 300,
                        minSpanY: 20,
                        height: 130,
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

/// Why there is no current heart rate although there is a tracker. Null while
/// all is well.
String? _heartGap(LiveController live) => switch (live.sensorState) {
  SensorState.notWorn => tr(
    'Dein Tracker ist verbunden, wird aber nicht getragen.',
    'Your tracker is connected, but it is not being worn.',
  ),
  SensorState.noPulse => tr(
    'Dein Tracker ist verbunden, misst aber keinen Puls. Wahrscheinlich '
        'trägst du ihn nicht, oder er sitzt zu locker.',
    'Your tracker is connected, but it finds no pulse. Most likely you are not '
        'wearing it, or it sits too loosely.',
  ),
  SensorState.searching => tr(
    'Dein Tracker ist nicht erreichbar. Vielleicht ist er zu weit weg oder '
        'wird nicht getragen.',
    'Your tracker cannot be reached. Maybe it is too far away or not being '
        'worn.',
  ),
  _ when live.isOverdue => tr(
    'Seitdem kam kein Puls. Der Tracker wird nicht getragen, oder er hat noch '
        'nicht synchronisiert.',
    'No heart rate has come in since. The tracker is not being worn, or it has '
        'not synced yet.',
  ),
  _ => null,
};

/// Tells on the card of the heart rate why there is none.
class _Gap extends StatelessWidget {
  const _Gap(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, right: 8),
    child: Row(
      spacing: 12,
      children: [
        const Icon(Icons.watch_off_outlined),
        Expanded(child: Text(text)),
      ],
    ),
  );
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
    final connected = live.sensorState.isLinked;
    return IconButton(
      tooltip: tr(
        'Pulssensor: ${sensorStateLabel(live.sensorState)}',
        'Heart rate sensor: ${sensorStateLabel(live.sensorState)}',
      ),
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
                          tr(
                            'Schlaf: ${night.score.label}',
                            'Sleep: ${night.score.label}',
                          ),
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          '${formatSleep(night.asleep)}, '
                          '${formatDate(night.day)}',
                        ),
                        if (night.stages.isNotEmpty)
                          Text(
                            tr(
                              'Tief ${formatSleep(night.timeIn(SleepStage.deep))}'
                                  '  ·  '
                                  'REM ${formatSleep(night.timeIn(SleepStage.rem))}',
                              'Deep ${formatSleep(night.timeIn(SleepStage.deep))}  ·  REM '
                                  '${formatSleep(night.timeIn(SleepStage.rem))}',
                            ),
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

/// Everything from Health Connect, in groups.
class _Values extends StatelessWidget {
  const _Values(this.live, {required this.hasSleep});
  final LiveController live;
  final bool hasSleep;

  static List<(String, List<HealthKind>)> get _groups => [
    (
      tr('Aktivität heute', 'Activity today'),
      [HealthKind.steps, HealthKind.activeEnergy, HealthKind.totalEnergy],
    ),
    (
      tr('Erholung', 'Recovery'),
      [
        HealthKind.restingHeartRate,
        HealthKind.hrv,
        HealthKind.respiratoryRate,
        HealthKind.oxygen,
        HealthKind.skinTemperature,
      ],
    ),
    (
      tr('Fitness und Messungen', 'Fitness and measurements'),
      [HealthKind.vo2Max, HealthKind.systolic, HealthKind.bodyTemperature],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final values = live.values;
    if (_lacksTracker(live, hasSleep: hasSleep)) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: _NoTrackerCard(live),
      );
    }
    if (!live.connected) return const SizedBox.shrink();
    final empty = !live.hasValues && !hasSleep;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (live.readFailed)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
            child: Text(
              tr(
                'Lesen fehlgeschlagen. Die App versucht es gleich noch einmal.',
                'Reading failed. The app will try again in a moment.',
              ),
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
                    HealthTile(
                      HealthKind.steps,
                      '–',
                      note: tr('noch keine', 'none yet'),
                    ),
              ]
              case final tiles when tiles.isNotEmpty)
            HealthTiles(title, tiles),
        if (live.tracker case final tracker?) _Origin(tracker),
        // Only while there is something to do. Later it is in the settings.
        if (live.lastRead != null &&
            (live.moreToAllow || values.length < 4 || !hasSleep))
          TextButton(
            onPressed: () => openHealthCheck(context),
            child: Text(tr('Warum fehlen Werte?', 'Why are values missing?')),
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
              tr('Werte von ${tracker.text}', 'Values from ${tracker.text}'),
              style: theme.textTheme.bodySmall?.copyWith(color: faint),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tells that no tracker is connected and that this is why values are missing.
/// Leads to what has to be done.
class _NoTrackerCard extends StatelessWidget {
  const _NoTrackerCard(this.live);
  final LiveController live;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (String text, Widget? button) = switch (live.access) {
      HealthAccess.unavailable => (
        tr(
          'Auf diesem Gerät gibt es kein Health Connect, aus dem die App sie '
              'lesen könnte.',
          'This device has no Health Connect for the app to read from.',
        ),
        null,
      ),
      HealthAccess.needsInstall => (
        tr(
          'Die App „Health Connect“ fehlt oder ist zu alt.',
          'The app “Health Connect” is missing or too old.',
        ),
        FilledButton(
          onPressed: live.install,
          child: Text(tr('Installieren', 'Install')),
        ),
      ),
      HealthAccess.granted => (
        tr(
          'Health Connect ist verbunden, liefert aber nichts Aktuelles. Die '
              'App deines Trackers muss ihre Daten dorthin weitergeben.',
          'Health Connect is connected but has nothing recent. The app of '
              'your tracker has to pass its data on to it.',
        ),
        FilledButton(
          onPressed: () => openHealthCheck(context),
          child: Text(tr('Tracker einrichten', 'Set up tracker')),
        ),
      ),
      _ => (
        tr(
          'Sie erscheinen, sobald die App sie in Health Connect lesen darf. '
              'Welcher Tracker das ist, spielt keine Rolle. Andere Apps '
              'bekommen dadurch keinen Zugriff.',
          'Everything appears as soon as the app may read Health Connect. It '
              'makes no difference which tracker you have. Other apps get no '
              'access through this.',
        ),
        FilledButton(
          onPressed: live.requestAccess,
          child: Text(tr('Zugriff erlauben', 'Allow access')),
        ),
      ),
    };
    // A sensor is a tracker too, so then only the other values are missing.
    final hasHeart = live.sensorName != null || live.heartRate != null;
    final (icon, title, reason) = hasHeart
        ? (
            Icons.visibility_off_outlined,
            tr('Weitere Werte sind ausgeblendet', 'Other values are hidden'),
            tr(
              'Schlaf, Erholung und Schritte kommen über Health Connect.',
              'Sleep, recovery and steps come through Health Connect.',
            ),
          )
        : (
            Icons.watch_off_outlined,
            tr(
              'Kein Fitness-Tracker verbunden',
              'No fitness tracker connected',
            ),
            tr(
              'Gesundheitsdaten sind deshalb ausgeblendet.',
              'That is why health data is hidden.',
            ),
          );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Row(
              spacing: 12,
              children: [
                Icon(icon, color: theme.colorScheme.onSurfaceVariant),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            Text('$reason $text'),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                ?button,
                if (!hasHeart)
                  FilledButton.tonal(
                    onPressed: () => showSensorSheet(context),
                    child: Text(
                      tr('Pulssensor verbinden', 'Connect heart rate sensor'),
                    ),
                  ),
              ],
            ),
            if (live.access == HealthAccess.notGranted)
              Text(
                tr(
                  'Öffnet sich kein Dialog? Dann erlaube den Zugriff in den '
                      'Android-Einstellungen unter Health Connect.',
                  'No dialog opens? Then allow the access in the Android '
                      'settings under Health Connect.',
                ),
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}
