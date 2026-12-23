import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

class Bar {
  const Bar(this.label, this.value, this.valueLabel);

  /// Below the bar.
  final String label;
  final double value;

  /// Above the bar while it is selected, and for screen readers.
  final String valueLabel;
}

/// Amounts per period. A tap selects a bar.
class BarChart extends StatefulWidget {
  const BarChart({
    super.key,
    required this.bars,
    required this.selected,
    required this.onSelected,
    this.height = 150,
  });

  final List<Bar> bars;
  final int selected;
  final ValueChanged<int> onSelected;
  final double height;

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> {
  /// The bars start flat and grow in the next frame.
  bool _grown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _grown = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final BarChart(:bars, :selected, :onSelected, :height) = widget;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final highest = bars.map((b) => b.value).fold(0.0, max);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, bar) in bars.indexed)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selected,
                label: '${bar.label}: ${bar.valueLabel}',
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelected(i),
                  child: Column(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, box) => Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              SizedBox(
                                height: 20,
                                child: i == selected
                                    ? OverflowBox(
                                        maxWidth: 90,
                                        child: Text(
                                          bar.valueLabel,
                                          textAlign: TextAlign.center,
                                          style: theme.textTheme.labelMedium,
                                        ),
                                      )
                                    : null,
                              ),
                              AnimatedContainer(
                                duration: motion(context, 350),
                                curve: Curves.easeOutCubic,
                                width: min(24, box.maxWidth - 6),
                                height: highest == 0 || !_grown
                                    ? 0
                                    : (box.maxHeight - 20) *
                                          bar.value /
                                          highest,
                                decoration: BoxDecoration(
                                  color: i == selected
                                      ? scheme.primary
                                      : scheme.outlineVariant,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(4),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Divider(height: 1, color: scheme.outlineVariant),
                      const SizedBox(height: 4),
                      Text(
                        bar.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: i == selected
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
