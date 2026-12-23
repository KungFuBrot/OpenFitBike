import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../logic/effort.dart';
import '../logic/geo.dart';
import '../logic/stats.dart';
import '../models.dart';
import '../services.dart';
import 'settings_screen.dart';
import 'chart.dart';
import 'export_sheet.dart';
import 'format.dart';
import 'ride_map.dart';
import 'ride_screen.dart';
import 'stat_grid.dart';
import 'zone_bars.dart';

/// One saved tour: map, numbers and charts.
class TourScreen extends StatefulWidget {
  const TourScreen(this.id, {super.key});
  final String id;

  @override
  State<TourScreen> createState() => _TourScreenState();
}

class _TourScreenState extends State<TourScreen> {
  late final _library = Services.of(context).library;
  TourData? _data;
  bool _missing = false;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final data = await _library.load(widget.id);
    if (!mounted) return;
    setState(() {
      _data = data;
      _missing = data == null;
    });
  }

  Future<void> _refreshHealth() async {
    setState(() => _reading = true);
    final before = _data?.health.length ?? 0;
    final data = await _library.refreshHealth(widget.id);
    if (!mounted) return;
    setState(() {
      _reading = false;
      _data = data ?? _data;
    });
    showProblem(
      context,
      data == null
          ? 'Health Connect ist nicht verfügbar. Prüfe den Zugriff unter „Live“.'
          : data.health.length > before
          ? 'Gesundheitsdaten ergänzt.'
          : 'Health Connect hat noch keine neuen Daten für diese Zeit.',
    );
  }

  Future<void> _rename(Tour tour) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(tour.name),
    );
    if (name == null || name.isEmpty) return;
    await _library.rename(tour, name);
    await _load();
  }

  Future<void> _changeSport(Sport sport) async {
    await _library.changeSport(widget.id, sport);
    await _load();
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tour löschen?'),
        content: const Text('Strecke und Gesundheitsdaten gehen verloren.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _library.delete(widget.id);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: _missing
              ? const Text('Diese Tour gibt es nicht mehr.')
              : const CircularProgressIndicator(),
        ),
      );
    }
    final tour = data.tour;
    return Scaffold(
      appBar: AppBar(
        title: Text(tour.name),
        actions: [
          IconButton(
            tooltip: 'Exportieren',
            onPressed: () => showExportSheet(context, [tour.id]),
            icon: const Icon(Icons.ios_share),
          ),
          PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => _rename(tour),
                child: const Text('Umbenennen'),
              ),
              for (final sport in Sport.values)
                if (sport != tour.sport)
                  PopupMenuItem(
                    value: () => _changeSport(sport),
                    child: Text('In ${sport.tourLabel} ändern'),
                  ),
              PopupMenuItem(value: _delete, child: const Text('Löschen')),
            ],
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Services.of(context).settings,
        builder: (context, _) => ListView(
          children: [
            if (data.track.length > 1)
              SizedBox(
                height: 260,
                child: RideMap(
                  track: [for (final p in data.track) p.position],
                  start: data.track.first.position,
                  destination: data.track.last.position,
                  fit: [for (final p in data.track) p.position],
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatDate(tour.start)}, ${formatTime(tour.start)} Uhr',
                  ),
                  const SizedBox(height: 8),
                  StatGrid(_stats(data)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _reading ? null : _refreshHealth,
                    icon: const Icon(Icons.sync),
                    label: Text(
                      _reading
                          ? 'Wird gelesen …'
                          : 'Gesundheitsdaten nachladen',
                    ),
                  ),
                  if (Services.of(context).settings.weight == null)
                    TextButton(
                      onPressed: () => openSettings(context),
                      child: const Text(
                        'Gewicht eintragen für Kalorien und Leistung',
                      ),
                    ),
                  ..._charts(context, data),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Stat> _stats(TourData data) {
    final tour = data.tour;
    final end = tour.end ?? tour.start;
    final oxygen = data.health
        .where((s) => s.kind == HealthKind.oxygen)
        .toList();
    final steps = amountWithin(data.health, HealthKind.steps, tour.start, end);
    final settings = Services.of(context).settings;
    final energy = settings.energyOf(tour);
    final power = tour.sport == Sport.cycling
        ? meanPower(estimatePower(data.track, settings.bodyAt(tour.start)))
        : null;
    final stats = TrackStats.of(data.track, tour.sport);
    return [
      Stat('Strecke', formatDistance(tour.distance)),
      Stat('Zeit', formatDuration(tour.duration)),
      Stat('In Bewegung', formatDuration(tour.moving)),
      Stat('Ø Tempo', formatSpeed(tour.averageSpeed)),
      if (tour.maxSpeed case final v? when v > 0)
        Stat('Max. Tempo', formatSpeed(v)),
      if (power != null) Stat('Ø Leistung', formatPower(power)),
      Stat('Anstieg', '${tour.ascent.round()} m'),
      if (stats.highest case final top?) ...[
        Stat('Abstieg', '${stats.descent.round()} m'),
        Stat('Höchster Punkt', '${top.round()} m'),
      ],
      if (energy != null) Stat('Energie', formatEnergy(energy)),
      if (tour.averageHeartRate case final h?)
        Stat('Ø Puls', '${h.round()} bpm'),
      if (tour.maxHeartRate case final h?)
        Stat('Max. Puls', '${h.round()} bpm'),
      if (steps != null) Stat('Schritte', formatNumber(steps)),
      if (oxygen.isNotEmpty)
        Stat('Sauerstoff', '${formatNumber(oxygen.last.value)} %'),
    ];
  }

  List<Widget> _charts(BuildContext context, TourData data) {
    final start = data.tour.start;
    double seconds(DateTime t) => t.difference(start).inMilliseconds / 1000;
    final heart = [
      for (final s in mergeHeartRate(data.health))
        ChartPoint(seconds(s.time), s.value),
    ];
    final speed = <ChartPoint>[];
    for (var i = 1; i < data.track.length; i++) {
      final a = data.track[i - 1];
      final b = data.track[i];
      final dt = b.time.difference(a.time).inMilliseconds / 1000;
      if (dt <= 0) continue;
      final value = b.speed ?? distanceBetween(a.position, b.position) / dt;
      if (value < 35) speed.add(ChartPoint(seconds(b.time), value * 3.6));
    }
    // Height over the way, not over time: a rest is no plateau.
    final elevation = <ChartPoint>[];
    final way = TrackStats(data.tour.sport);
    for (final p in data.track) {
      final before = way.distance;
      way.add(p);
      if (p.elevation case final e?
          when elevation.isEmpty || way.distance > before) {
        elevation.add(ChartPoint(way.distance, e));
      }
    }
    final settings = Services.of(context).settings;
    final power = data.tour.sport == Sport.cycling
        ? [
            for (final p in estimatePower(
              data.track,
              settings.bodyAt(start),
              stretch: const Duration(minutes: 1),
            ))
              ChartPoint(seconds(p.time), p.watts),
          ]
        : const <ChartPoint>[];
    Widget chart(
      String title,
      List<ChartPoint> points,
      Color color,
      String unit, {
      String Function(double) formatX = _time,
      double maxGap = 90,
    }) => Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          LineChart(
            label: title,
            points: thinOut(points),
            color: color,
            formatX: formatX,
            maxGap: maxGap,
            formatY: (y) => '${y.round()} $unit',
          ),
        ],
      ),
    );

    return [
      if (heart.length > 1)
        chart('Puls (bpm)', heart, ChartColors.heartRate(context), 'bpm'),
      if (heart.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: ZoneBars(data.tour.heartSeconds ?? const {}),
        ),
      if (speed.length > 1)
        chart('Tempo (km/h)', speed, ChartColors.speed(context), 'km/h'),
      if (elevation.length > 1)
        chart(
          'Höhenprofil (m)',
          elevation,
          ChartColors.elevation(context),
          'm',
          formatX: formatDistance,
          maxGap: double.infinity,
        ),
      if (power.length > 1)
        chart(
          'Leistung, grob geschätzt (W)',
          power,
          ChartColors.power(context),
          'W',
          maxGap: 150,
        ),
    ];
  }

  static String _time(double x) => formatDuration(Duration(seconds: x.round()));
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.name);
  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _text = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Tour umbenennen'),
    content: TextField(
      controller: _text,
      autofocus: true,
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(onPressed: _done, child: const Text('Speichern')),
    ],
  );
}
