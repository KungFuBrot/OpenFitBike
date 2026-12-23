import 'package:material_ui/material_ui.dart';

class Stat {
  const Stat(this.label, this.value, {this.note});
  final String label;
  final String value;
  final String? note;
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
        Text(stat.label, style: faint),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(stat.value, style: theme.textTheme.titleLarge),
        ),
        if (stat.note case final note?) Text(note, style: faint),
      ],
    );
  }
}
