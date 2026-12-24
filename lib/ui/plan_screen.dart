import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/user_settings.dart';
import '../logic/route_tracker.dart';
import '../models.dart';
import '../services.dart';
import '../services/routing.dart';
import 'format.dart';
import 'navigation_screen.dart';
import 'opens_here.dart';
import 'place_search.dart';
import 'ride_map.dart';
import 'ride_screen.dart';
import 'sport_picker.dart';
import 'stat_grid.dart';
import 'way_bar.dart';

/// Plans a bike route from start to destination.
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key});

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> with OpensHere {
  late final _services = Services.of(context);
  final _map = RideMapController();

  /// Keeps the map when the layout changes.
  final _mapKey = GlobalKey();
  static const _minHeight = 640.0;
  static const _openZoom = 14.0;

  /// Null stands for the current position.
  Place? _start;
  List<Place> _vias = [];
  Place? _destination;

  /// Rides back to the start. [_destination] is not used then.
  bool _roundTrip = false;

  /// The map shows what the user looks for, so it stays there.
  bool _looking = false;
  bool _preferPaths = true;
  late Sport _sport = _services.settings.sport;
  late BikeKind _bike = _services.settings.bike;
  bool _record = true;
  PlannedRoute? _route;
  RouteColors _colors = RouteColors.ways;
  List<RoutePart> _parts = const [];
  bool _loading = false;
  String? _problem;

  /// Counts requests, so that an old answer never replaces a newer one.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _services.settings.addListener(_onSport);
      if (_sport == Sport.cycling) unawaited(_services.routing.prepare());
      if (await locate() && !_looking) _map.glide(here!, _openZoom);
    });
  }

  /// Sport and bike are the same here and for recording.
  void _onSport() {
    final UserSettings(:sport, :bike) = _services.settings;
    final otherBike = sport == Sport.cycling && bike != _bike;
    if (sport == _sport && !otherBike) return;
    setState(() {
      _sport = sport;
      _bike = bike;
    });
    // A saved route that was just opened already has this sport.
    if (_route?.sport != sport || otherBike) _calculate();
  }

  @override
  void dispose() {
    _services.settings.removeListener(_onSport);
    super.dispose();
  }

  /// What is still missing for a route, null when it can be calculated.
  String? get _missing => _roundTrip
      ? (_vias.isEmpty ? 'Füge für die Rundtour ein Zwischenziel hinzu.' : null)
      : _destination == null
      ? (_vias.isEmpty
            ? 'Wähle ein Ziel oder halte einen Punkt auf der Karte gedrückt.'
            : 'Wähle noch ein Ziel.')
      : null;

  Future<void> _calculate() async {
    if (_missing != null) {
      // Also drops an answer that is still on its way.
      _request++;
      setState(() {
        _loading = false;
        _problem = null;
        _route = null;
      });
      return;
    }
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
        _roundTrip ? start : _destination!,
        preferPaths: _preferPaths,
        vias: _vias,
        sport: _sport,
        bike: _bike,
      );
    } on RoutingException catch (e) {
      problem = e.message;
    }
    if (!mounted || request != _request) return;
    setState(() {
      _loading = false;
      _setRoute(route);
      _problem = problem;
    });
    if (route != null) _show(route);
  }

  void _setRoute(PlannedRoute? route) {
    _route = route;
    _parts = route == null ? const [] : routeParts(route, _colors);
  }

  Future<Place> _currentPlace() async {
    final problem = await _services.location.prepare();
    if (problem != null) throw RoutingException(problem);
    final point = await _services.location.current();
    if (point == null) {
      throw const RoutingException('Der Standort ist gerade nicht verfügbar.');
    }
    here = point.position;
    return Place('Mein Standort', point.position);
  }

  void _show(PlannedRoute route) {
    _looking = true;
    // The summary below makes the map smaller, so wait for the new size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _map.fit(route.points, const EdgeInsets.fromLTRB(40, 56, 40, 40));
    });
  }

  Future<PickedPlace?> _search(
    String title, {
    IconData? extraIcon,
    String? extraLabel,
  }) => Navigator.of(context).push(
    MaterialPageRoute<PickedPlace>(
      builder: (_) => PlaceSearch(
        title: title,
        near: here,
        extraIcon: extraIcon,
        extraLabel: extraLabel,
      ),
    ),
  );

  Future<void> _pickStart() async {
    final picked = await _search(
      'Start',
      extraIcon: Icons.my_location,
      extraLabel: 'Mein Standort',
    );
    if (picked == null || !mounted) return;
    _setStart(picked.place);
  }

  Future<void> _pickDestination() async {
    final picked = await _search(
      'Ziel',
      extraIcon: Icons.loop,
      extraLabel: 'Zurück zum Start (Rundtour)',
    );
    if (picked == null || !mounted) return;
    _setDestination(picked.place);
  }

  Future<void> _pickVia() async {
    final place = (await _search('Zwischenziel'))?.place;
    if (place == null || !mounted) return;
    _addVia(place);
  }

  void _setStart(Place? place) {
    setState(() => _start = place);
    _placeChanged(place);
  }

  /// Null stands for a round trip.
  void _setDestination(Place? place) {
    setState(() {
      _roundTrip = place == null;
      _destination = place;
    });
    _placeChanged(place);
  }

  void _addVia(Place place) {
    final start = _start?.position ?? here;
    final end = _roundTrip ? start : _destination?.position;
    final index = start == null || end == null
        ? _vias.length
        : bestPosition([
                start,
                for (final v in _vias) v.position,
                end,
              ], place.position) -
              1;
    setState(() => _vias = [..._vias]..insert(index, place));
    _placeChanged(place);
  }

  void _removeVia(int index) {
    setState(() => _vias = [..._vias]..removeAt(index));
    _calculate();
  }

  void _moveVia(int from, int to) {
    setState(() {
      final vias = [..._vias];
      vias.insert(to, vias.removeAt(from));
      _vias = vias;
    });
    _calculate();
  }

  void _placeChanged(Place? place) {
    _calculate();
    // Without a route the map shows the new place.
    if (_missing != null && place != null) {
      _looking = true;
      _map.move(place.position, _openZoom);
    }
  }

  Future<void> _pickOnMap(LatLng position) async {
    final place = Place('Punkt auf der Karte', position);
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (icon, text, action) in [
              (
                Icons.location_on,
                'Als Ziel nehmen',
                () => _setDestination(place),
              ),
              (
                Icons.add_location_alt_outlined,
                'Als Zwischenziel einfügen',
                () => _addVia(place),
              ),
              (Icons.trip_origin, 'Als Start nehmen', () => _setStart(place)),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(text),
                onTap: () => Navigator.pop(context, action),
              ),
          ],
        ),
      ),
    );
    if (mounted) action?.call();
  }

  void _swap() {
    if (_roundTrip) {
      setState(() => _vias = _vias.reversed.toList());
    } else {
      final destination = _destination;
      // "Current position" makes no sense as a saved destination, so it is
      // replaced by the start of the calculated route.
      final start = _start ?? _route?.start;
      if (destination == null || start == null) return;
      setState(() {
        _start = destination;
        _destination = start;
        _vias = _vias.reversed.toList();
      });
    }
    _calculate();
  }

  Future<void> _navigate(PlannedRoute route) async {
    final problem = await _services.navigation.start(route);
    if (!mounted) return;
    if (problem != null) return showProblem(context, problem);
    if (_record && !_services.recorder.active) {
      final recording = await _services.recorder.start(
        sport: route.sport,
        bike: _services.settings.bike,
        name: route.tourName,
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
      _roundTrip = route.isRoundTrip;
      _destination = route.isRoundTrip ? null : route.destination;
      _vias = [for (final v in route.vias) v.place];
      _preferPaths = route.preferPaths;
      _setRoute(route);
      _loading = false;
      _problem = null;
    });
    _services.settings.chooseSport(route.sport);
    _show(route);
  }

  @override
  Widget build(BuildContext context) {
    final route = _route;
    return Scaffold(
      // The keyboard of the search is still closing when this page is back.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('Planen'),
        actions: [
          SportPicker(
            compact: true,
            sport: _sport,
            onChanged: _services.settings.chooseSport,
          ),
          IconButton(
            tooltip: 'Gespeicherte Routen',
            onPressed: _openSaved,
            icon: const Icon(Icons.bookmarks_outlined),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final map = RideMap(
            key: _mapKey,
            controller: _map,
            ready: mapReady(context),
            openZoom: _openZoom,
            sport: _sport,
            route: route?.points ?? const [],
            routeParts: route == null ? const [] : _parts,
            drawLines: true,
            start: route?.points.first ?? _start?.position,
            destination: _destination?.position,
            vias: [for (final v in _vias) v.position],
            position: here,
            onLongPress: _pickOnMap,
            onReady: () {
              if (_route case final route?) {
                _show(route);
              } else if (here case final here? when !_looking) {
                _map.move(here, _openZoom);
              }
            },
            onMoved: () => _looking = true,
          );
          final below = [
            if (_loading) const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: route != null
                  ? _summary(context, route)
                  : Text(
                      _problem ??
                          _missing ??
                          (_loading ? 'Route wird berechnet …' : ''),
                      textAlign: TextAlign.center,
                      style: _problem == null
                          ? null
                          : TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                    ),
            ),
          ];
          // On a small display the page scrolls, or no map would be left.
          if (constraints.maxHeight < _minHeight) {
            // Not a ListView: that would drop the map when it is out of sight.
            return SingleChildScrollView(
              child: Column(
                children: [
                  _form(context),
                  SizedBox(height: 260, child: map),
                  ...below,
                ],
              ),
            );
          }
          return Column(
            children: [
              _form(context),
              Expanded(child: map),
              ...below,
            ],
          );
        },
      ),
    );
  }

  Widget _form(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            // Many places scroll, so that the map keeps its room.
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.27,
              ),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _StopTile(
                      leading: const Icon(Icons.trip_origin),
                      label: 'Start',
                      text: _start?.name ?? 'Mein Standort',
                      onTap: _pickStart,
                    ),
                    ReorderableListView(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      buildDefaultDragHandles: false,
                      onReorderItem: _moveVia,
                      children: [
                        for (final (i, via) in _vias.indexed)
                          _StopTile(
                            key: ObjectKey(via),
                            leading: ViaNumber(i + 1),
                            text: via.name,
                            trailing: [
                              IconButton(
                                tooltip: 'Zwischenziel entfernen',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _removeVia(i),
                                icon: const Icon(Icons.close, size: 20),
                              ),
                              if (_vias.length > 1)
                                ReorderableDragStartListener(
                                  index: i,
                                  child: const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: Icon(
                                      Icons.drag_handle,
                                      semanticLabel: 'Verschieben',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                    _StopTile(
                      leading: Icon(
                        _roundTrip ? Icons.loop : Icons.location_on,
                      ),
                      label: 'Ziel',
                      text: _roundTrip
                          ? 'Zurück zum Start'
                          : _destination?.name ?? 'Ziel wählen',
                      onTap: _pickDestination,
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Richtung umkehren',
            onPressed: _missing == null ? _swap : null,
            icon: const Icon(Icons.swap_vert),
          ),
          const SizedBox(width: 8),
        ],
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            ActionChip(
              avatar: const Icon(Icons.add),
              label: const Text('Zwischenziel'),
              onPressed: _pickVia,
            ),
            const SizedBox(width: 8),
            FilterChip(
              tooltip: _sport.preferLabel,
              label: Text('${_sport.waysLabel} zuerst'),
              selected: _preferPaths,
              onSelected: (value) {
                setState(() => _preferPaths = value);
                _calculate();
              },
            ),
            // Decides which ground is fine.
            if (_sport == Sport.cycling)
              BikePicker(bike: _bike, onChanged: _services.settings.chooseBike),
          ],
        ),
      ),
    ],
  );

  Widget _summary(BuildContext context, PlannedRoute route) => Column(
    children: [
      StatGrid([
        Stat('Strecke', formatDistance(route.distance)),
        Stat('Dauer', formatRoughDuration(route.duration)),
        Stat('Anstieg', '${route.ascent.round()} m'),
        // Routes saved by older versions know only these shares.
        if (route.sections.isEmpty) ...[
          Stat(route.sport.pathLabel, '${(route.pathShare * 100).round()} %'),
          Stat('Hauptstraße', '${(route.busyShare * 100).round()} %'),
        ],
      ]),
      WayBar(
        route,
        colors: _colors,
        onChanged: (colors) => setState(() {
          _colors = colors;
          _parts = routeParts(route, colors);
        }),
      ),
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

/// One line for start, destination or a place in between.
class _StopTile extends StatelessWidget {
  const _StopTile({
    super.key,
    required this.leading,
    required this.text,
    this.label,
    this.onTap,
    this.trailing = const [],
  });
  final Widget leading;
  final String text;
  final String? label;
  final VoidCallback? onTap;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              SizedBox(width: 28, child: Center(child: leading)),
              const SizedBox(width: 12),
              if (label case final label?)
                SizedBox(
                  width: 44,
                  child: Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              ...trailing,
            ],
          ),
        ),
      ),
    );
  }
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
                leading: Icon(sportIcon(route.sport)),
                title: Text(route.name),
                subtitle: Text(
                  '${formatDistance(route.distance)}, '
                  '${(route.pathShare * 100).round()} % ${route.sport.pathLabel}',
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
