import 'package:material_ui/material_ui.dart';

import 'motion.dart';

class Stat {
  const Stat(
    this.label,
    this.value, {
    this.note,
    this.icon,
    this.color,
    this.amount,
  });
  final String label;
  final String value;
  final String? note;
  final IconData? icon;

  /// Of the icon. That of the theme when missing.
  final Color? color;

  /// Makes the number count up: the amount and how to write it.
  final (double, String Function(double))? amount;
}

/// Labelled numbers on tiles. The rows share them out evenly, so that no tile
/// is missing at the end.
class StatGrid extends StatelessWidget {
  const StatGrid(this.stats, {super.key, this.columns = 3});
  final List<Stat> stats;
  final int columns;

  static const _space = 8.0;

  @override
  Widget build(BuildContext context) {
    final rows = (stats.length / columns).ceil();
    var next = 0;
    return Column(
      spacing: _space,
      children: [
        for (var row = 0; row < rows; row++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _space,
              children: [
                for (
                  var left = ((stats.length - next) / (rows - row)).ceil();
                  left > 0;
                  left--
                )
                  Expanded(child: _StatTile(stats[next++], columns > 3)),
              ],
            ),
          ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile(this.stat, this.isNarrow);
  final Stat stat;
  final bool isNarrow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final faint = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isNarrow ? 8 : 10,
        vertical: isNarrow ? 6 : 10,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A little smaller is better than cut off.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              spacing: 4,
              children: [
                if (stat.icon case final icon?)
                  Icon(icon, size: 14, color: stat.color ?? scheme.primary),
                Text(stat.label, maxLines: 1, softWrap: false, style: faint),
              ],
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: switch (stat.amount) {
              (final value, final format) => CountUp(
                value,
                format: format,
                style: theme.textTheme.titleLarge,
              ),
              null => Text(
                stat.value,
                // Or the row would keep room for a second line.
                maxLines: 1,
                softWrap: false,
                style: theme.textTheme.titleLarge,
              ),
            },
          ),
          if (stat.note case final note?) Text(note, style: faint),
        ],
      ),
    );
  }
}
