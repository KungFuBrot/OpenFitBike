import 'package:material_ui/material_ui.dart';

import '../language.dart';
import '../models.dart';
import 'format.dart';
import 'motion.dart';
import 'ride_map.dart';

/// What the colours on a route mean.
enum RouteColors { ways, ground }

/// Colours for the white-edged line on the map, so they are the same on a
/// light and a dark map. Checked for colour blindness, all pairs.
Color wayColor(WayKind kind) => switch (kind) {
  WayKind.own => const Color(0xFF008A17),
  WayKind.lane => const Color(0xFF7A3FD0),
  WayKind.nature => const Color(0xFFF2A600),
  WayKind.quiet => const Color(0xFF33A7E0),
  WayKind.busy => const Color(0xFFA3174F),
};

Color groundColor(GroundKind kind) => switch (kind) {
  GroundKind.smooth => const Color(0xFF33A7E0),
  GroundKind.fine => const Color(0xFFF2A600),
  GroundKind.rough => const Color(0xFFA3174F),
  GroundKind.cobbles => const Color(0xFF7A3FD0),
  GroundKind.unknown => const Color(0xFF8B8F98),
};

/// The coloured stretches of [route] for the map.
List<RoutePart> routeParts(PlannedRoute route, RouteColors colors) => [
  for (final s in route.sections)
    RoutePart(s.from, s.to, switch (colors) {
      RouteColors.ways => wayColor(s.way),
      RouteColors.ground => groundColor(s.ground),
    }),
];

/// Shares of a route as a bar, which is also the legend for its colours on the
/// map.
class WayBar extends StatelessWidget {
  const WayBar(
    this.route, {
    super.key,
    required this.colors,
    required this.onChanged,
  });
  final PlannedRoute route;
  final RouteColors colors;
  final ValueChanged<RouteColors> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = route.sections.fold(0, (sum, s) => sum + s.metres);
    if (total == 0) return const SizedBox.shrink();
    double share(bool Function(WaySection) test) =>
        route.sections.where(test).fold(0, (sum, s) => sum + s.metres) / total;
    final entries = [
      ...switch (colors) {
        RouteColors.ways => [
          for (final kind in WayKind.values)
            (
              kind.label(route.sport),
              wayColor(kind),
              share((s) => s.way == kind),
            ),
        ],
        RouteColors.ground => [
          for (final kind in GroundKind.values)
            (kind.label, groundColor(kind), share((s) => s.ground == kind)),
        ],
      }.where((e) => e.$3 > 0),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final (value, text) in [
              (RouteColors.ways, tr('Wegart', 'Kind of way')),
              (RouteColors.ground, tr('Untergrund', 'Ground')),
            ])
              ChoiceChip(
                visualDensity: VisualDensity.compact,
                label: Text(text),
                selected: colors == value,
                onSelected: (_) => onChanged(value),
              ),
          ],
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            // Opens from the left for each new route.
            child: TweenAnimationBuilder<double>(
              key: ValueKey((route.id, route.distance, colors)),
              tween: Tween(begin: 0, end: 1),
              duration: motion(context, 700),
              curve: Curves.easeOutCubic,
              builder: (_, part, bar) => Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(widthFactor: part, child: bar),
              ),
              child: SizedBox(
                height: 14,
                child: Row(
                  spacing: 2,
                  children: [
                    for (final (_, color, part) in entries)
                      Expanded(
                        // At least a sliver, so that no colour is missing here.
                        flex: (part * 1000).ceil().clamp(8, 1000),
                        child: ColoredBox(
                          color: color,
                          child: const SizedBox.expand(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            for (final (label, color, part) in entries)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      '$label ${formatPercent(part < 0.01 ? '<1' : '${(part * 100).round()}')}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
