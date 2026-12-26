import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../logic/analysis.dart';
import '../services.dart';
import 'format.dart';
import 'heart_colors.dart';
import 'motion.dart';
import 'settings_screen.dart';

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
                  child: Text(
                    tr('Pulszonen', 'Heart rate zones'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (maximum != null)
                  TextButton(
                    onPressed: () => openSettings(context),
                    child: Text(
                      tr('Maximalpuls $maximum', 'Maximum heart rate $maximum'),
                    ),
                  ),
              ],
            ),
            if (maximum == null) ...[
              const SizedBox(height: 4),
              Text(
                tr(
                  'Für die Pulszonen braucht die App deinen Maximalpuls oder '
                      'dein Geburtsjahr.',
                  'For the heart rate zones the app needs your maximum heart rate '
                      'or your year of birth.',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => openSettings(context),
                child: Text(tr('Angeben', 'Enter')),
              ),
            ] else if (total == Duration.zero)
              Text(
                tr(
                  'Keine Pulsdaten vorhanden.',
                  'There is no heart rate data.',
                ),
              )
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
                          child: Container(
                            height: 14,
                            alignment: Alignment.centerLeft,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: 0,
                                end: times[zone.index].inSeconds / longest,
                              ),
                              duration: motion(context, 500 + 60 * zone.index),
                              curve: Curves.easeOutCubic,
                              builder: (_, part, bar) => FractionallySizedBox(
                                widthFactor: part,
                                child: bar,
                              ),
                              child: Container(
                                height: 14,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      zoneColor(zone).withValues(alpha: 0.65),
                                      zoneColor(zone),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(7),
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
    return '$text\n${formatPercent('$percent')}';
  }
}
