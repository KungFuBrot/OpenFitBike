import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../services.dart';
import '../services/heart_rate_sensor.dart';
import 'battery_hint.dart';

String sensorStateLabel(SensorState state) => switch (state) {
  SensorState.off => tr('nicht verbunden', 'not connected'),
  SensorState.searching => tr(
    'nicht in Reichweite, die App sucht weiter',
    'out of reach, the app keeps looking',
  ),
  SensorState.connecting => tr('verbindet …', 'connecting …'),
  SensorState.connected => tr('verbunden', 'connected'),
  SensorState.notWorn => tr(
    'verbunden, wird aber nicht getragen',
    'connected, but not being worn',
  ),
  SensorState.noPulse => tr(
    'verbunden, misst aber keinen Puls',
    'connected, but finds no pulse',
  ),
};

/// The connected sensor with its options, or the search for one.
Future<void> showSensorSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) {
    final sensor = Services.of(context).sensor;
    return sensor.name == null ? _SensorSheet(sensor) : _ChosenSensor(sensor);
  },
);

class _ChosenSensor extends StatelessWidget {
  const _ChosenSensor(this.sensor);
  final HeartRateSensor sensor;

  @override
  Widget build(BuildContext context) {
    final settings = Services.of(context).settings;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sensor.name ?? tr('Pulssensor', 'Heart rate sensor'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            StreamBuilder(
              stream: sensor.states,
              builder: (_, _) => Text(
                tr(
                  'Pulssensor, ${sensorStateLabel(sensor.state)}',
                  'Heart rate sensor, ${sensorStateLabel(sensor.state)}',
                ),
              ),
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: settings,
              builder: (context, _) => Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      tr(
                        'Auch bei gesperrtem Bildschirm',
                        'Also with the screen locked',
                      ),
                    ),
                    subtitle: Text(
                      tr(
                        'Der Puls läuft im Hintergrund weiter und steht in '
                            'einer Benachrichtigung. Braucht mehr Akku.',
                        'The heart rate goes on in the background and is shown in a '
                            'notification. Uses more battery.',
                      ),
                    ),
                    value: settings.backgroundPulse,
                    onChanged: (on) =>
                        settings.update((s) => s.backgroundPulse = on),
                  ),
                  if (settings.backgroundPulse) const BatteryHint(),
                ],
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () {
                Navigator.pop(context);
                sensor.forget();
              },
              child: Text(tr('Trennen', 'Disconnect')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Looks for heart rate sensors and connects to the chosen one.
class _SensorSheet extends StatefulWidget {
  const _SensorSheet(this.sensor);
  final HeartRateSensor sensor;

  @override
  State<_SensorSheet> createState() => _SensorSheetState();
}

class _SensorSheetState extends State<_SensorSheet> {
  StreamSubscription<List<FoundSensor>>? _search;
  List<FoundSensor> _found = const [];
  String? _problem;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _search?.cancel();
    setState(() {
      _problem = null;
      _searching = true;
    });
    _search = widget.sensor.search().listen(
      (found) => setState(() => _found = found),
      onError: (Object e) => setState(() {
        _searching = false;
        _problem = e is SensorException
            ? e.message
            : tr(
                'Die Bluetooth-Suche ist fehlgeschlagen.',
                'The Bluetooth search failed.',
              );
      }),
      onDone: () {
        if (mounted) setState(() => _searching = false);
      },
    );
  }

  Future<void> _choose(FoundSensor sensor) async {
    Navigator.pop(context);
    await _search?.cancel();
    _search = null;
    await widget.sensor.choose(sensor);
  }

  @override
  void dispose() {
    _search?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Pulssensor verbinden', 'Connect heart rate sensor'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'Es geht jeder Brustgurt, jede Uhr und jedes Armband, das seinen '
                    'Puls über Bluetooth teilt. Bei Uhren und Armbändern musst du '
                    'das meist erst einschalten. Bei Fitbit zum Beispiel in Google '
                    'Health: oben links auf „Verbindungen“, dann das Gerät und '
                    '„Share heart rate“ (Puls teilen) wählen.',
                'Any chest strap, watch or band works that shares its heart '
                    'rate over Bluetooth. On watches and bands you mostly have to '
                    'switch that on first. For a Fitbit, for example, in Google '
                    'Health: “Connections” at the top left, then the device and '
                    '“Share heart rate”.',
              ),
            ),
            const SizedBox(height: 12),
            for (final sensor in _found)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.monitor_heart_outlined),
                title: Text(sensor.name),
                onTap: () => _choose(sensor),
              ),
            if (_problem case final problem?)
              Text(problem, style: TextStyle(color: theme.colorScheme.error)),
            if (_searching)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                title: Text(tr('Suche läuft …', 'Searching …')),
              )
            else
              TextButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.refresh),
                label: Text(tr('Noch einmal suchen', 'Search again')),
              ),
          ],
        ),
      ),
    );
  }
}
