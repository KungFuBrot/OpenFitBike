import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/live_controller.dart';
import '../logic/effort.dart';
import '../logic/geo.dart';
import '../logic/stats.dart';
import '../models.dart';
import '../services.dart';
import 'battery_hint.dart';
import 'format.dart';
import 'motion.dart';
import 'navigation_screen.dart';
import 'opens_here.dart';
import 'ride_map.dart';
import 'sensor_sheet.dart';
import 'sport_picker.dart';
import 'stat_grid.dart';
import 'tour_screen.dart';
import 'visible_builder.dart';

void showProblem(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

/// The heart rate for the ride screens, null when it is not live.
int? liveHeartRate(LiveController live) {
  final heart = live.heartRate;
  if (heart == null) return null;
  final age = DateTime.now().difference(heart.time);
  return age <= LiveController.live ? heart.value.round() : null;
}

/// Asks what to do with the running tour. Returns true when it has ended.
Future<bool> confirmStop(BuildContext context) async {
  final recorder = Services.of(context).recorder;
  final navigator = Navigator.of(context);
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Aufzeichnung beenden?'),
      content: const Text('Die Tour wird unter „Touren“ gespeichert.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, 'discard'),
          child: const Text('Verwerfen'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Weiter aufzeichnen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, 'save'),
          child: const Text('Speichern'),
        ),
      ],
    ),
  );
  if (choice == 'save') {
    final tour = await recorder.stop();
    if (tour != null) {
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => TourScreen(tour.id)),
        ),
      );
    }
    return true;
  }
  if (choice == 'discard' && context.mounted) {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tour wirklich verwerfen?'),
        content: const Text('Die Aufzeichnung wird endgültig gelöscht.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Verwerfen'),
          ),
        ],
      ),
    );
    if (sure ?? false) {
      await recorder.discard();
      return true;
    }
  }
  return false;
}

/// Start, stop and the running tour.
class RideScreen extends StatefulWidget {
  const RideScreen({super.key});

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> with OpensHere {
  late final _services = Services.of(context);
  late final _recorder = _services.recorder;
  final _map = RideMapController();
  bool _follow = true;
  bool _wasActive = false;
  bool _visible = true;
  Timer? _timer;
  final _clock = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      // Every position brings the numbers up to date. The clock only steps in
      // while there are none.
      final last = _recorder.lastPoint?.time;
      final waiting =
          last == null || DateTime.now().difference(last).inSeconds >= 2;
      if (_recorder.active && waiting) _clock.value++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recorder.addListener(_onRecorder);
      _locate();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) {
      // The map rested, so it catches up.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _center(_map.move);
      });
    }
    _visible = visible;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clock.dispose();
    _recorder.removeListener(_onRecorder);
    super.dispose();
  }

  void _onRecorder() {
    if (_recorder.active != _wasActive) {
      _wasActive = _recorder.active;
      if (_wasActive) _follow = true;
    }
    final point = _recorder.lastPoint;
    final before = here;
    if (point == null || !isMovement(before, point.position, point.accuracy)) {
      return;
    }
    here = point.position;
    // Nobody sees a hidden map, and moving it costs battery.
    if (!_visible) return;
    final corrected =
        before != null && distanceBetween(before, point.position) > 25;
    _center(corrected ? _map.glide : _map.move);
  }

  /// Shows the user in the middle, unless they look around on the map.
  void _center(void Function(LatLng, double) move) {
    if (here case final here? when _follow) move(here, _map.zoomFrom(13, 16));
  }

  Future<void> _locate() async {
    if (await locate()) _center(_map.glide);
  }

  Future<void> _start() async {
    final problem = await _recorder.start(
      sport: _services.settings.sport,
      bike: _services.settings.bike,
    );
    if (problem != null && mounted) showProblem(context, problem);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    appBar: AppBar(title: const Text('Unterwegs')),
    body: Column(
      children: [
        Expanded(
          child: VisibleBuilder(
            listenable: Listenable.merge([_recorder, _services.navigation]),
            builder: _buildMap,
          ),
        ),
        VisibleBuilder(
          listenable: Listenable.merge([
            _recorder,
            _services.navigation,
            _services.settings,
            _clock,
          ]),
          builder: _buildPanel,
        ),
      ],
    ),
  );

  Widget _buildMap(BuildContext context) => Stack(
    children: [
      RideMap(
        controller: _map,
        ready: mapReady(context),
        sport: _recorder.tour?.sport ?? _services.settings.sport,
        track: _recorder.line,
        trackEnd: _recorder.lineEnd,
        route: _services.navigation.route?.points ?? const [],
        position: here,
        onReady: () => _center(_map.move),
        onMoved: () => _follow = false,
      ),
      if (_gpsProblem case final problem?)
        Positioned(
          left: 12,
          top: 12,
          child: Chip(
            avatar: const Icon(Icons.gps_not_fixed, size: 18),
            label: Text(problem),
          ),
        ),
      Positioned(
        right: 12,
        bottom: 36,
        child: FloatingActionButton.small(
          heroTag: null,
          tooltip: 'Zu meiner Position',
          onPressed: () {
            _follow = true;
            _center(_map.glide);
            if (!_recorder.active) _locate();
          },
          child: const Icon(Icons.my_location),
        ),
      ),
    ],
  );

  Widget _buildPanel(BuildContext context) {
    final tour = _recorder.tour;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Its size must not glide: the map above would change its own with
          // every frame, and wobble.
          AnimatedSwitcher(
            duration: motion(context, 250),
            child: tour != null
                ? KeyedSubtree(
                    key: const ValueKey('running'),
                    child: _stats(tour),
                  )
                : Column(
                    key: const ValueKey('idle'),
                    children: [
                      SportPicker(
                        sport: _services.settings.sport,
                        onChanged: _services.settings.chooseSport,
                      ),
                      if (_services.settings.sport == Sport.cycling)
                        BikePicker(
                          bike: _services.settings.bike,
                          onChanged: _services.settings.chooseBike,
                        )
                      else
                        const SizedBox(height: 12),
                      _hint(context),
                      const BatteryHint(),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  // The colour glides from "start" to "stop".
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    animationDuration: motion(context, 400),
                    backgroundColor: tour == null ? null : scheme.error,
                    foregroundColor: tour == null ? null : scheme.onError,
                  ),
                  onPressed: _recorder.busy
                      ? null
                      : tour == null
                      ? _start
                      : () => confirmStop(context),
                  icon: Icon(tour == null ? Icons.play_arrow : Icons.stop),
                  label: Text(tour == null ? 'Start' : 'Stopp'),
                ),
              ),
              if (_services.navigation.active) ...[
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 56),
                  ),
                  onPressed: () => openNavigation(context),
                  icon: const Icon(Icons.navigation),
                  label: const Text('Navigation'),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// Shown on the map while the position is missing or too inexact to measure.
  String? get _gpsProblem {
    if (!_recorder.active) return null;
    final point = _recorder.lastPoint;
    if (point == null) return 'Suche GPS …';
    final accuracy = point.accuracy ?? 0;
    return accuracy > TrackStats.maxAccuracy
        ? 'GPS ungenau (± ${accuracy.round()} m)'
        : null;
  }

  /// Only while something is missing: a tour also works without a sensor.
  Widget _hint(BuildContext context) => _services.live.sensorName == null
      ? TextButton.icon(
          onPressed: () => showSensorSheet(context),
          icon: const Icon(Icons.favorite_outline, size: 18),
          label: const Text('Puls mit aufzeichnen'),
        )
      : const SizedBox.shrink();

  Widget _stats(Tour tour) {
    final heart = liveHeartRate(_services.live);
    final point = _recorder.lastPoint;
    final stats = _recorder.stats;
    final settings = _services.settings;
    final energy = settings.energyOf(_recorder.snapshot!);
    final power = tour.sport == Sport.cycling
        ? currentPower(_recorder.track, settings.bodyFor(tour))
        : null;
    final accuracy = point?.accuracy;
    return StatGrid([
      Stat('Zeit', formatDuration(DateTime.now().difference(tour.start))),
      Stat('Strecke', formatDistance(stats.distance)),
      Stat('Puls', heart == null ? '–' : '$heart bpm'),
      Stat('Tempo', point == null ? '–' : formatSpeed(point.speed ?? 0)),
      Stat('Ø Tempo', formatSpeed(stats.averageSpeed)),
      if (_recorder.steps case final steps?)
        Stat('Schritte', formatNumber(steps.toDouble()))
      else
        Stat('Max. Tempo', formatSpeed(stats.maxSpeed)),
      Stat('Anstieg', '${stats.ascent.round()} m'),
      if (tour.sport == Sport.cycling)
        Stat('Leistung', power == null ? '–' : formatPower(power))
      else if (_recorder.steps != null)
        Stat(
          'Schritte/min',
          _recorder.cadence == null ? '–' : '${_recorder.cadence}',
        )
      else
        Stat('GPS', accuracy == null ? 'sucht …' : '± ${accuracy.round()} m'),
      Stat('Energie', energy == null ? '–' : formatEnergy(energy)),
    ]);
  }
}
