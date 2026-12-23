import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services.dart';
import '../services/heart_rate_sensor.dart';

Future<void> showSensorSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _SensorSheet(Services.of(context).sensor),
);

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
              'Schalte beim Fitbit Air zuerst das Teilen des Pulses ein: '
              'Google Health öffnen, oben links auf „Verbindungen“, dann den '
              'Fitbit Air und „Share heart rate“ (Puls teilen) wählen. '
              'Brustgurte und andere Bänder mit Bluetooth-Puls gehen auch.',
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
