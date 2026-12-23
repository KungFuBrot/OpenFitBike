import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/user_settings.dart';
import '../logic/analysis.dart';
import '../services.dart';
import 'chart.dart';
import 'format.dart';

/// Time in each heart rate zone.
class ZoneBars extends StatelessWidget {
  const ZoneBars(this.heartSeconds, {super.key});
  final Map<int, int> heartSeconds;

  @override
  Widget build(BuildContext context) {
    final settings = Services.of(context).settings;
    final theme = Theme.of(context);
    final faint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final maximum = settings.maxHeartRate;
        final times = maximum == null
            ? const <Duration>[]
            : timeInZones(heartSeconds, maximum);
        final total = times.fold(Duration.zero, (a, b) => a + b);
        final longest = times.fold(1, (a, b) => max(a, b.inSeconds));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Pulszonen', style: theme.textTheme.titleSmall),
                ),
                if (maximum != null)
                  TextButton(
                    onPressed: () => showHeartRateDialog(context),
                    child: Text('Maximalpuls $maximum'),
                  ),
              ],
            ),
            if (maximum == null) ...[
              const SizedBox(height: 4),
              const Text(
                'Für die Pulszonen braucht die App deinen Maximalpuls oder '
                'dein Geburtsjahr.',
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => showHeartRateDialog(context),
                child: const Text('Angeben'),
              ),
            ] else if (total == Duration.zero)
              const Text('Keine Pulsdaten vorhanden.')
            else
              for (final zone in HeartZone.values)
                if (zone != HeartZone.below || times[0] > Duration.zero)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 104,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                zone.label,
                                style: theme.textTheme.bodyMedium,
                              ),
                              Text('${zone.range(maximum)} bpm', style: faint),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor:
                                  times[zone.index].inSeconds / longest,
                              child: Container(
                                height: 14,
                                decoration: BoxDecoration(
                                  color: ChartColors.heartRate(context),
                                  borderRadius: const BorderRadius.horizontal(
                                    right: Radius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 88,
                          child: Text(
                            _amount(times[zone.index], total),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                  ),
          ],
        );
      },
    );
  }

  static String _amount(Duration time, Duration total) {
    if (time == Duration.zero) return '–';
    final percent = (100 * time.inSeconds / total.inSeconds).round();
    final text = time.inSeconds < 60
        ? '${time.inSeconds} s'
        : formatRoughDuration(time);
    return '$text\n$percent %';
  }
}

/// Asks for what the heart rate zones need.
Future<void> showHeartRateDialog(BuildContext context) => showDialog(
  context: context,
  builder: (_) => _HeartRateDialog(Services.of(context).settings),
);

class _HeartRateDialog extends StatefulWidget {
  const _HeartRateDialog(this.settings);
  final UserSettings settings;

  @override
  State<_HeartRateDialog> createState() => _HeartRateDialogState();
}

class _HeartRateDialogState extends State<_HeartRateDialog> {
  late final _year = TextEditingController(
    text: widget.settings.birthYear?.toString(),
  );
  late final _measured = TextEditingController(
    text: widget.settings.measuredMaxHeartRate?.toString(),
  );
  String? _yearProblem;
  String? _measuredProblem;

  @override
  void dispose() {
    _year.dispose();
    _measured.dispose();
    super.dispose();
  }

  void _save() {
    final now = DateTime.now().year;
    final year = int.tryParse(_year.text);
    final measured = int.tryParse(_measured.text);
    setState(() {
      _yearProblem =
          _year.text.isNotEmpty &&
              (year == null || year < now - 110 || year > now - 5)
          ? 'Bitte ein Jahr wie 1985 eingeben'
          : null;
      _measuredProblem =
          _measured.text.isNotEmpty &&
              (measured == null || measured < 100 || measured > 230)
          ? 'Bitte einen Wert von 100 bis 230 eingeben'
          : null;
    });
    if (_yearProblem != null || _measuredProblem != null) return;
    widget.settings.saveHeartRate(measuredMax: measured, birthYear: year);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Maximalpuls'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Aus dem Geburtsjahr schätzt die App den Maximalpuls. Ein '
            'gemessener Wert ist genauer und geht vor. Beides bleibt auf '
            'dem Handy.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _year,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Geburtsjahr',
              errorText: _yearProblem,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _measured,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Gemessener Maximalpuls',
              helperText: 'Nur wenn bekannt',
              errorText: _measuredProblem,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _save, child: const Text('Speichern')),
    ],
  );
}
