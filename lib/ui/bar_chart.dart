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

/// Amounts per period. A tap selects a bar, and a bubble with its amount glides
/// there.
class BarChart extends StatefulWidget {
  const BarChart({
    super.key,
    required this.bars,
    required this.selected,
    required this.onSelected,
    this.height = 170,
    this.color,
  });

  final List<Bar> bars;
  final int selected;
  final ValueChanged<int> onSelected;
  final double height;

  /// The colour of the theme when missing.
  final Color? color;

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> {
  /// The bars start flat and grow in the next frame.
  bool _grown = false;

  static const _bubble = 28.0;
  static const _labels = 22.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _grown = true);
    });
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: LayoutBuilder(builder: _build),
  );

  Widget _build(BuildContext context, BoxConstraints box) {
    final BarChart(:bars, :selected) = widget;
    final theme = Theme.of(context);
    final color = widget.color ?? theme.colorScheme.primary;
    final highest = bars.map((b) => b.value).fold(0.0, max);
    final slot = box.maxWidth / bars.length;
    final room = box.maxHeight - _bubble - _labels;
    double heightOf(int i) => highest == 0 || !_grown
        ? 0
        // A small amount is still more than nothing.
        : bars[i].value == 0
        ? 0
        : max(4, room * bars[i].value / highest);

    final style = theme.textTheme.labelMedium!.copyWith(
      color: ThemeData.estimateBrightnessForColor(color) == Brightness.dark
          ? Colors.white
          : Colors.black,
      fontWeight: FontWeight.w600,
    );
    final text = TextPainter(
      text: TextSpan(text: bars[selected].valueLabel, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = min(text.width + 18, box.maxWidth);
    text.dispose();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: _bubble,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, bar) in bars.indexed)
                Expanded(child: _bar(context, i, bar, color, heightOf(i))),
            ],
          ),
        ),
        AnimatedPositioned(
          duration: motion(context, 380),
          curve: Curves.easeOutCubic,
          left: (slot * (selected + 0.5) - width / 2).clamp(
            0,
            box.maxWidth - width,
          ),
          bottom: _labels + heightOf(selected) + 4,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Container(
                height: _bubble - 4,
                width: width,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  // Keeps it apart from a high bar beside it.
                  border: Border.all(
                    color: theme.colorScheme.surfaceContainerLow,
                    width: 2,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  bars[selected].valueLabel,
                  maxLines: 1,
                  softWrap: false,
                  style: style,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _bar(
    BuildContext context,
    int i,
    Bar bar,
    Color color,
    double height,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSelected = i == widget.selected;
    final radius = BorderRadius.circular(8);
    return Semantics(
      button: true,
      selected: isSelected,
      label: '${bar.label}: ${bar.valueLabel}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onSelected(i),
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => Container(
                  width: min(26, box.maxWidth - 6),
                  alignment: Alignment.bottomCenter,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
                    borderRadius: radius,
                  ),
                  child: AnimatedContainer(
                    // One after the other, like a wave.
                    duration: motion(context, 380 + 45 * i),
                    curve: Curves.easeOutCubic,
                    height: height,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          color.withValues(alpha: isSelected ? 1 : 0.42),
                          color.withValues(alpha: isSelected ? 0.72 : 0.26),
                        ],
                      ),
                      borderRadius: radius,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: _labels,
              child: Center(
                child: Text(
                  bar.label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.visible,
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.3),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isSelected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    fontWeight: isSelected ? FontWeight.w700 : null,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
