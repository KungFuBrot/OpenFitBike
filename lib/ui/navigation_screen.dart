import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../logic/geo.dart';
import '../models.dart';
import '../services.dart';
import 'format.dart';
import 'motion.dart';
import 'ride_map.dart';
import 'ride_screen.dart';
import 'stat_grid.dart';
import 'way_bar.dart';

Future<void> openNavigation(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const NavigationScreen()));

IconData turnIcon(TurnKind kind) => switch (kind) {
  TurnKind.straight => Icons.straight,
  TurnKind.slightLeft => Icons.turn_slight_left,
  TurnKind.left => Icons.turn_left,
  TurnKind.sharpLeft => Icons.turn_sharp_left,
  TurnKind.slightRight => Icons.turn_slight_right,
  TurnKind.right => Icons.turn_right,
  TurnKind.sharpRight => Icons.turn_sharp_right,
  TurnKind.keepLeft => Icons.fork_left,
  TurnKind.keepRight => Icons.fork_right,
  TurnKind.uTurn => Icons.u_turn_left,
  TurnKind.roundabout => Icons.roundabout_right,
  TurnKind.arrive => Icons.flag,
};

/// Full-screen guidance along the planned route.
class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key});

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  late final _services = Services.of(context);
  late final _navigation = _services.navigation;
  final _map = RideMapController();
  bool _follow = true;
  late final SteadyHeading _heading;

  /// Stays the same while following. Reading it from the map would catch
  /// values in the middle of a movement.
  double _zoom = RideMap.guideZoom;

  /// Where the map shows the user, before the first position the start of the
  /// route. The first rough positions do not move it.
  LatLng? _shown;
  Place? _announced;

  @override
  void initState() {
    super.initState();
    final way = _navigation.route?.points ?? const <LatLng>[];
    _heading = SteadyHeading(startBearing(way));
    _shown = _position ?? way.firstOrNull;
    _turn();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _navigation.addListener(_onProgress),
    );
  }

  @override
  void dispose() {
    _navigation.removeListener(_onProgress);
    super.dispose();
  }

  LatLng? get _position {
    final progress = _navigation.progress;
    if (progress != null && !progress.isOff) return progress.position;
    return _navigation.position?.position;
  }

  void _onProgress() {
    final reached = _navigation.reached;
    if (reached != null && !identical(reached, _announced)) {
      _announced = reached;
      showProblem(context, 'Zwischenziel erreicht: ${reached.name}');
    }
    _turn();
    final position = _position;
    if (position == null ||
        !isMovement(_shown, position, _navigation.position?.accuracy)) {
      return;
    }
    _shown = position;
    if (_follow) _center();
  }

  /// Takes over the direction of the ride. At a standstill GPS knows none.
  void _turn() {
    final p = _navigation.position;
    final fastEnough =
        (p?.speed ?? 0) >= (_navigation.route?.sport.minHeadingSpeed ?? 0);
    final exact = (p?.accuracy ?? 0) <= roughAccuracy;
    if (fastEnough && exact && p?.heading != null) _heading.add(p!.heading!);
  }

  void _center() {
    if (_shown case final shown?) _map.follow(shown, _zoom, _heading.degrees);
  }

  (PlannedRoute, List<RoutePart>)? _parts;

  /// Calculated once per route: the map draws the line again for a new list.
  List<RoutePart> _partsOf(PlannedRoute route) {
    final known = _parts;
    if (known != null && identical(known.$1, route)) return known.$2;
    final parts = routeParts(route, RouteColors.ways);
    _parts = (route, parts);
    return parts;
  }

  Future<void> _end() async {
    final navigator = Navigator.of(context);
    await _navigation.stop();
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // Positions come every second and bring the heart rate along.
    listenable: Listenable.merge([_navigation, _services.recorder]),
    builder: (context, _) {
      final route = _navigation.route;
      final progress = _navigation.progress;
      return Scaffold(
        body: Column(
          children: [
            _banner(context),
            // Already there before the first position, so that the map keeps
            // its size.
            if ((progress == null ? route?.vias.firstOrNull : progress.via)
                case final via?)
              _viaStrip(context, via.place, progress?.distanceToVia),
            Expanded(
              child: Stack(
                children: [
                  if (route != null)
                    RideMap(
                      controller: _map,
                      sport: route.sport,
                      route: route.points,
                      routeParts: _partsOf(route),
                      destination: route.destination.position,
                      vias: [for (final v in route.vias) v.place.position],
                      position: _navigation.position == null ? null : _shown,
                      heading: _heading.degrees,
                      guide: (
                        position: _shown ?? route.points.first,
                        bearing: _heading.degrees,
                      ),
                      onReady: () {
                        if (_follow) _center();
                      },
                      onMoved: () {
                        if (_follow) setState(() => _follow = false);
                      },
                    ),
                  if (!_follow)
                    Positioned(
                      right: 12,
                      bottom: 36,
                      child: FloatingActionButton.extended(
                        heroTag: null,
                        onPressed: () {
                          setState(() => _follow = true);
                          _zoom = _map.zoomFrom(15, RideMap.guideZoom);
                          _center();
                        },
                        icon: const Icon(Icons.navigation),
                        label: const Text('Zentrieren'),
                      ),
                    ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  children: [
                    StatGrid(
                      columns: 4,
                      _stats(progress?.remaining, progress?.remainingTime),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: _recordButton(context)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                            ),
                            onPressed: _end,
                            child: const Text('Navigation beenden'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  List<Stat> _stats(double? remaining, Duration? time) {
    final heart = liveHeartRate(_services.live);
    final speed = _navigation.position?.speed;
    return [
      Stat('Noch', remaining == null ? '–' : formatDistance(remaining)),
      Stat(
        'Ankunft',
        time == null ? '–' : formatTime(DateTime.now().add(time)),
      ),
      Stat('Tempo', speed == null ? '–' : formatSpeed(speed)),
      Stat('Puls', heart == null ? '–' : '$heart bpm'),
    ];
  }

  Widget _recordButton(BuildContext context) {
    final recorder = _services.recorder;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: recorder.busy
          ? null
          : recorder.active
          ? () => confirmStop(context)
          : () async {
              final problem = await recorder.start(
                sport: _navigation.route?.sport ?? Sport.cycling,
                bike: _services.settings.bike,
              );
              if (problem != null && context.mounted) {
                showProblem(context, problem);
              }
            },
      icon: Icon(recorder.active ? Icons.stop : Icons.fiber_manual_record),
      label: Text(recorder.active ? 'Tour stoppen' : 'Aufzeichnen'),
    );
  }

  Widget _viaStrip(BuildContext context, Place place, double? distance) =>
      Padding(
        padding: const EdgeInsets.only(left: 16, right: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                distance == null
                    ? 'Zwischenziel: ${place.name}'
                    : 'Zwischenziel in ${formatDistance(distance)}: '
                          '${place.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              onPressed: _navigation.rerouting || distance == null
                  ? null
                  : () async {
                      final problem = await _navigation.skipVia();
                      if (problem != null && context.mounted) {
                        showProblem(context, problem);
                      }
                    },
              child: const Text('Überspringen'),
            ),
          ],
        ),
      );

  Widget _banner(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = _navigation.progress;
    final off = progress?.isOff ?? false;
    final turn = progress?.turn;
    final (icon, title, subtitle) = switch (null) {
      _ when _navigation.arrived => (
        Icons.flag,
        'Ziel erreicht',
        _navigation.route?.destination.name ?? '',
      ),
      _ when _navigation.rerouting => (
        Icons.sync,
        _navigation.route?.given ?? false
            ? 'Weg zur Tour wird berechnet'
            : 'Neue Route wird berechnet',
        '',
      ),
      _ when off => (
        Icons.wrong_location_outlined,
        'Abseits der Route',
        _navigation.message ??
            '${formatDistance(progress!.offDistance)} entfernt',
      ),
      _ when progress == null => (Icons.gps_not_fixed, 'Suche GPS …', ''),
      _ => (
        turnIcon(turn!.kind),
        formatTurnDistance(progress.distanceToTurn!),
        turn.kind == TurnKind.arrive ? 'bis zum Ziel' : turn.text,
      ),
    };
    final background = off ? scheme.errorContainer : scheme.primaryContainer;
    final ink = off ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    return AnimatedContainer(
      duration: motion(context, 300),
      color: background,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              // A new instruction pops in, so that it is noticed.
              AnimatedSwitcher(
                duration: motion(context, 300),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: animation,
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: Icon(
                  icon,
                  key: ValueKey((icon, turn?.pointIndex)),
                  size: 56,
                  color: ink,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ConstrainedBox(
                  // Room for two lines below the title. A banner that grows
                  // and shrinks would change the size of the map.
                  constraints: BoxConstraints(
                    minHeight: MediaQuery.textScalerOf(context).scale(84),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: ink,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: ink,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
