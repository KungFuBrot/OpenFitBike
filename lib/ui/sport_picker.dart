import 'package:material_ui/material_ui.dart';

import '../models.dart';

IconData sportIcon(Sport sport) => switch (sport) {
  Sport.cycling => Icons.directions_bike,
  Sport.hiking => Icons.hiking,
};

/// Chooses between cycling and hiking.
class SportPicker extends StatelessWidget {
  const SportPicker({
    super.key,
    required this.sport,
    required this.onChanged,
    this.compact = false,
  });
  final Sport sport;
  final ValueChanged<Sport> onChanged;

  /// Only icons, for the app bar.
  final bool compact;

  @override
  Widget build(BuildContext context) => SegmentedButton<Sport>(
    showSelectedIcon: false,
    style: compact
        ? const ButtonStyle(visualDensity: VisualDensity.compact)
        : null,
    segments: [
      for (final s in Sport.values)
        ButtonSegment(
          value: s,
          icon: Icon(sportIcon(s), semanticLabel: compact ? s.label : null),
          label: compact ? null : Text(s.label),
          tooltip: compact ? s.label : null,
        ),
    ],
    selected: {sport},
    onSelectionChanged: (s) => onChanged(s.single),
  );
}
