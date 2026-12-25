import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services.dart';
import '../services/heart_rate_sensor.dart';
import 'battery_hint.dart';

String sensorStateLabel(SensorState state) => switch (state) {
  SensorState.off => 'nicht verbunden',
  SensorState.searching => 'nicht in Reichweite, die App sucht weiter',
  SensorState.connecting => 'verbindet …',
  SensorState.connected => 'verbunden',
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
              sensor.name ?? 'Pulssensor',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            StreamBuilder(
              stream: sensor.states,
              builder: (_, _) =>
                  Text('Pulssensor, ${sensorStateLabel(sensor.state)}'),
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: settings,
              builder: (context, _) => Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auch bei gesperrtem Bildschirm'),
                    subtitle: const Text(
                      'Der Puls läuft im Hintergrund weiter und steht in '
                      'einer Benachrichtigung. Braucht mehr Akku.',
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
              child: const Text('Trennen'),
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
            : 'Die Bluetooth-Suche ist fehlgeschlagen.';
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
            Text('Pulssensor verbinden', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'Es geht jeder Brustgurt, jede Uhr und jedes Armband, das seinen '
              'Puls über Bluetooth teilt. Bei Uhren und Armbändern musst du '
              'das meist erst einschalten. Bei Fitbit zum Beispiel in Google '
              'Health: oben links auf „Verbindungen“, dann das Gerät und '
              '„Share heart rate“ (Puls teilen) wählen.',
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
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                title: Text('Suche läuft …'),
              )
            else
              TextButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.refresh),
                label: const Text('Noch einmal suchen'),
              ),
          ],
        ),
      ),
    );
  }
}
