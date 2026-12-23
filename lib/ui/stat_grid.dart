import 'package:material_ui/material_ui.dart';

import 'motion.dart';

class Stat {
  const Stat(this.label, this.value, {this.note, this.icon, this.amount});
  final String label;
  final String value;
  final String? note;
  final IconData? icon;

  /// Makes the number count up: the amount and how to write it.
  final (double, String Function(double))? amount;
}

/// Labelled numbers in columns.
class StatGrid extends StatelessWidget {
  const StatGrid(this.stats, {super.key, this.columns = 3});
  final List<Stat> stats;
  final int columns;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var row = 0; row < stats.length; row += columns)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = row; i < row + columns; i++)
                Expanded(
                  child: i < stats.length
                      ? Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _StatView(stats[i]),
                        )
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ),
    ],
  );
}

class _StatView extends StatelessWidget {
  const _StatView(this.stat);
  final Stat stat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (stat.icon case final icon?) ...[
              Icon(icon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                stat.label,
                style: faint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: switch (stat.amount) {
            (final value, final format) => CountUp(
              value,
              format: format,
              style: theme.textTheme.titleLarge,
            ),
            null => Text(stat.value, style: theme.textTheme.titleLarge),
          },
        ),
        if (stat.note case final note?) Text(note, style: faint),
      ],
    );
  }
}
