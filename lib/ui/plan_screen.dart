import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services.dart';
import '../services/routing.dart';
import 'format.dart';
import 'navigation_screen.dart';
import 'place_search.dart';
import 'ride_map.dart';
import 'ride_screen.dart';
import 'stat_grid.dart';

/// Plans a bike route from start to destination.
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  late final _services = Services.of(context);
  final _map = MapController();
  bool _mapReady = false;

  /// Null stands for the current position.
  Place? _start;
  Place? _destination;
  LatLng? _here;
  bool _preferCycleways = true;
  bool _record = true;
  PlannedRoute? _route;
  bool _loading = false;
  String? _problem;

  /// Counts requests, so that an old answer never replaces a newer one.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final here = (await _services.location.current())?.position;
      if (here == null || !mounted) return;
      setState(() => _here = here);
      if (_mapReady && _route == null) _map.move(here, 14);
    });
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  Future<void> _calculate() async {
    final destination = _destination;
    if (destination == null) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _problem = null;
      _route = null;
    });
    String? problem;
    PlannedRoute? route;
    try {
      final start = _start ?? await _currentPlace();
      route = await _services.routing.route(
        start,
        destination,
        preferCycleways: _preferCycleways,
      );
    } on RoutingException catch (e) {
      problem = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _loading = false;
      _route = route;
      _problem = problem;
    });
    if (route != null) _show(route);
  }

  Future<Place> _currentPlace() async {
    final problem = await _services.location.prepare();
    if (problem != null) throw RoutingException(problem);
    final point = await _services.location.current();
    if (point == null) {
      throw const RoutingException('Der Standort ist gerade nicht verfügbar.');
    }
    _here = point.position;
    return Place('Mein Standort', point.position);
  }

  void _show(PlannedRoute route) {
    // The summary below makes the map smaller, so wait for the new size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_mapReady) return;
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: route.points,
          padding: const EdgeInsets.fromLTRB(40, 56, 40, 40),
          maxZoom: 17,
        ),
      );
    });
  }

  Future<void> _pick({required bool start}) async {
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<PickedPlace>(
        builder: (_) => PlaceSearch(
          title: start ? 'Start' : 'Ziel',
          near: _here,
          offerCurrent: start,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _set(picked.place, start: start);
  }

  void _set(Place? place, {required bool start}) {
    setState(() => start ? _start = place : _destination = place);
    if (_destination != null) {
      _calculate();
    } else if (place != null && _mapReady) {
      _map.move(place.position, 14);
    }
  }

  Future<void> _pickOnMap(LatLng position) async {
    final start = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.location_on),
              title: const Text('Als Ziel nehmen'),
              onTap: () => Navigator.pop(context, false),
            ),
            ListTile(
              leading: const Icon(Icons.trip_origin),
              title: const Text('Als Start nehmen'),
              onTap: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ),
    );
    if (start == null || !mounted) return;
    _set(Place('Punkt auf der Karte', position), start: start);
  }

  void _swap() {
    final destination = _destination;
    // "Current position" makes no sense as a saved destination, so it is
    // replaced by the start of the calculated route.
    final start = _start ?? _route?.start;
    if (destination == null || start == null) return;
    setState(() {
      _start = destination;
      _destination = start;
    });
    _calculate();
  }

  Future<void> _navigate(PlannedRoute route) async {
    final problem = await _services.navigation.start(route);
    if (!mounted) return;
    if (problem != null) return showProblem(context, problem);
    if (_record && !_services.recorder.active) {
      final recording = await _services.recorder.start(
        sport: route.sport,
        name: 'Radtour nach ${route.destination.name}',
      );
      if (!mounted) return;
      if (recording != null) showProblem(context, recording);
    }
    await openNavigation(context);
  }

  Future<void> _openSaved() async {
    final route = await showModalBottomSheet<PlannedRoute>(
      context: context,
      showDragHandle: true,
      builder: (_) => _SavedRoutes(_services),
    );
    if (route == null || !mounted) return;
    _request++;
    setState(() {
      _start = route.start;
      _destination = route.destination;
      _preferCycleways = route.preferCycleways;
      _route = route;
      _loading = false;
      _problem = null;
    });
    _show(route);
  }

  @override
  Widget build(BuildContext context) {
    final route = _route;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Radtour planen'),
        actions: [
          IconButton(
            tooltip: 'Gespeicherte Routen',
            onPressed: _openSaved,
            icon: const Icon(Icons.bookmarks_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          _form(context),
          Expanded(
            child: RideMap(
              controller: _map,
              route: route?.points ?? const [],
              start: route?.points.first ?? _start?.position,
              destination: _destination?.position,
              position: _here,
              onLongPress: _pickOnMap,
              onReady: () {
                _mapReady = true;
                if (_here case final here?) _map.move(here, 14);
              },
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: route != null
                ? _summary(context, route)
                : Text(
                    _problem ??
                        (_loading
                            ? 'Route wird berechnet …'
                            : 'Wähle ein Ziel oder halte einen Punkt auf der '
                                  'Karte gedrückt.'),
                    textAlign: TextAlign.center,
                    style: _problem == null
                        ? null
                        : TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _form(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: Column(
              children: [
                _PlaceTile(
                  icon: Icons.trip_origin,
                  label: 'Start',
                  text: _start?.name ?? 'Mein Standort',
                  onTap: () => _pick(start: true),
                ),
                _PlaceTile(
                  icon: Icons.location_on,
                  label: 'Ziel',
                  text: _destination?.name ?? 'Ziel wählen',
                  onTap: () => _pick(start: false),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Start und Ziel tauschen',
            onPressed: _destination == null ? null : _swap,
            icon: const Icon(Icons.swap_vert),
          ),
          const SizedBox(width: 8),
        ],
      ),
      SwitchListTile(
        dense: true,
        title: const Text('Radwege bevorzugen'),
        subtitle: Text(
          _preferCycleways
              ? 'Viel Radweg, wenig Hauptstraße'
              : 'Zügige Strecke, auch auf Hauptstraßen',
        ),
        value: _preferCycleways,
        onChanged: (value) {
          setState(() => _preferCycleways = value);
          _calculate();
        },
      ),
    ],
  );

  Widget _summary(BuildContext context, PlannedRoute route) => Column(
    children: [
      StatGrid([
        Stat('Strecke', formatDistance(route.distance)),
        Stat('Dauer', formatRoughDuration(route.duration)),
        Stat('Anstieg', '${route.ascent.round()} m'),
        Stat('Radweg', '${(route.cyclewayShare * 100).round()} %'),
        Stat('Hauptstraße', '${(route.busyShare * 100).round()} %'),
      ]),
      CheckboxListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Tour dabei aufzeichnen'),
        value: _record,
        onChanged: (value) => setState(() => _record = value!),
      ),
      Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => _navigate(route),
              icon: const Icon(Icons.navigation),
              label: const Text('Navigation starten'),
            ),
          ),
          const SizedBox(width: 12),
          ListenableBuilder(
            listenable: _services.library,
            builder: (context, _) {
              final saved = _services.library.routes.any(
                (r) => r.id == route.id,
              );
              return OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: saved
                    ? null
                    : () => _services.library.saveRoute(route),
                child: Text(saved ? 'Gespeichert' : 'Speichern'),
              );
            },
          ),
        ],
      ),
    ],
  );
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({
    required this.icon,
    required this.label,
    required this.text,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: Icon(icon),
    title: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(label),
    onTap: onTap,
  );
}

class _SavedRoutes extends StatelessWidget {
  const _SavedRoutes(this.services);
  final AppServices services;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListenableBuilder(
      listenable: services.library,
      builder: (context, _) {
        final routes = services.library.routes;
        if (routes.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Noch keine gespeicherten Routen.'),
          );
        }
        return ListView(
          shrinkWrap: true,
          children: [
            for (final route in routes)
              ListTile(
                title: Text(route.name),
                subtitle: Text(
                  '${formatDistance(route.distance)}, '
                  '${(route.cyclewayShare * 100).round()} % Radweg',
                ),
                onTap: () => Navigator.pop(context, route),
                trailing: IconButton(
                  tooltip: 'Route löschen',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => services.library.deleteRoute(route.id),
                ),
              ),
          ],
        );
      },
    ),
  );
}
