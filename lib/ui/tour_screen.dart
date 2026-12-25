import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../logic/given_tour.dart';
import '../logic/tour_view.dart';
import '../models.dart';
import '../services.dart';
import 'chart.dart';
import 'export_sheet.dart';
import 'format.dart';
import 'heart_colors.dart';
import 'ride_map.dart';
import 'ride_screen.dart';
import 'section_card.dart';
import 'settings_screen.dart';
import 'stat_grid.dart';
import 'tour_insights.dart';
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
  late final _settings = Services.of(context).settings;
  late final _live = Services.of(context).live;
  TourData? _data;
  TourView? _view;

  /// The way, to do the tour again.
  GivenTour? _way;
  bool _missing = false;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _settings.addListener(_calculate);
      _load();
    });
  }

  @override
  void dispose() {
    _settings.removeListener(_calculate);
    super.dispose();
  }

  /// Prepares what the page shows. Also after a change of the body data.
  Future<void> _calculate() async {
    final data = _data;
    if (data == null) return;
    final view = await calculateTourView(data, _settings.bodyFor(data.tour));
    // Newer data may have come in the meantime.
    if (mounted && identical(data, _data)) setState(() => _view = view);
  }

  Future<void> _load() async {
    final data = await _library.load(widget.id);
    if (!mounted) return;
    _data = data;
    if (data == null) return setState(() => _missing = true);
    _way = GivenTour.repeat(data);
    await _calculate();
  }

  Future<void> _refreshHealth() async {
    setState(() => _reading = true);
    final before = _data?.health.length ?? 0;
    final data = await _library.refreshHealth(widget.id);
    if (!mounted) return;
    setState(() => _reading = false);
    if (data != null) {
      _data = data;
      await _calculate();
      if (!mounted) return;
    }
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
      builder: (_) => _TextDialog('Tour umbenennen', tour.name),
    );
    if (name == null || name.isEmpty) return;
    await _library.rename(tour, name);
    await _load();
  }

  Future<void> _changeSport(Sport sport) async {
    await _library.changeSport(widget.id, sport);
    // A former hike has no bike yet.
    await _library.completeSummaries(_settings.bike);
    await _load();
  }

  Future<void> _changeBike(Tour tour) async {
    final bike = await showDialog<BikeKind>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Womit bist du gefahren?'),
        children: [
          for (final kind in BikeKind.values)
            ListTile(
              leading: Icon(kind == tour.bike ? Icons.check : null),
              title: Text(kind.label),
              onTap: () => Navigator.pop(context, kind),
            ),
        ],
      ),
    );
    if (bike == null) return;
    await _library.changeBike(tour, bike);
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
    final view = _view;
    if (view == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: _missing
              ? const Text('Diese Tour gibt es nicht mehr.')
              : const CircularProgressIndicator(),
        ),
      );
    }
    final tour = view.tour;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Auswertung'),
        actions: [
          IconButton(
            tooltip: tour.favorite ? 'Kein Favorit mehr' : 'Als Favorit merken',
            onPressed: () async {
              await _library.setFavorite(tour, !tour.favorite);
              await _load();
            },
            icon: Icon(tour.favorite ? Icons.star : Icons.star_border),
          ),
          IconButton(
            tooltip: 'Exportieren',
            onPressed: () => showExportSheet(context, [tour.id]),
            icon: const Icon(Icons.ios_share),
          ),
          PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              if (view.heart.length > 1 && _live.connected)
                PopupMenuItem(
                  value: _refreshHealth,
                  child: const Text('Gesundheitsdaten nachladen'),
                ),
              PopupMenuItem(
                value: () => _rename(tour),
                child: const Text('Umbenennen'),
              ),
              if (tour.sport == Sport.cycling)
                PopupMenuItem(
                  value: () => _changeBike(tour),
                  child: const Text('Fahrrad ändern'),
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
      body: ListView(
        children: [
          if (view.line.length > 1)
            SizedBox(
              height: 260,
              child: RideMap(
                sport: tour.sport,
                track: view.line,
                trackBreaks: view.breaks,
                drawLines: true,
                start: view.line.first,
                destination: view.line.last,
                fit: view.line,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tour.name, style: Theme.of(context).textTheme.titleLarge),
                Text(
                  [
                    '${formatDate(tour.start)}, ${formatTime(tour.start)} Uhr',
                    if (tour.bike case final bike?) bike.label,
                  ].join('  ·  '),
                ),
                const SizedBox(height: 12),
                _Insights(
                  insightsOf(
                    tour,
                    _library.tours,
                    maxHeartRate: _settings.maxHeartRate,
                  ),
                ),
                if (_way case final way?) _again(way),
                _note(tour),
                ..._sections(context, view),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _note(Tour tour) => tour.note.isEmpty
      ? Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _editNote(tour),
            icon: const Icon(Icons.edit_note),
            label: const Text('Notiz hinzufügen'),
          ),
        )
      : SectionCard(
          title: 'Notiz',
          action: IconButton(
            tooltip: 'Notiz ändern',
            visualDensity: VisualDensity.compact,
            onPressed: () => _editNote(tour),
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
          children: [Text(tour.note)],
        );

  Future<void> _editNote(Tour tour) async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _TextDialog('Notiz zur Tour', tour.note, lines: 5),
    );
    if (note == null) return;
    await _library.setNote(tour, note);
    await _load();
  }

  /// Opens the way of this tour on the planning page.
  Widget _again(GivenTour way) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: FilledButton.tonalIcon(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: () => Services.of(context).again.value = way,
      icon: const Icon(Icons.replay),
      label: Text(switch (way.sport) {
        Sport.cycling => 'Noch einmal fahren',
        Sport.hiking => 'Noch einmal wandern',
      }),
    ),
  );

  List<Widget> _sections(BuildContext context, TourView view) {
    final tour = view.tour;
    final energy = _settings.energyOf(tour);
    final maximum = _settings.maxHeartRate;
    final hasHeart = view.heart.length > 1;
    Widget chart(
      String title,
      List<ChartPoint> points,
      Color color,
      String unit, {
      String Function(double) formatX = _time,
      double maxGap = 90,
      Color Function(double)? colorAt,
    }) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: LineChart(
        label: title,
        points: points,
        color: color,
        colorAt: colorAt,
        formatX: formatX,
        maxGap: maxGap,
        formatY: (y) => '${y.round()} $unit',
      ),
    );

    return [
      SectionCard(
        title: 'Strecke und Tempo',
        children: [
          StatGrid([
            Stat(
              'Strecke',
              formatDistance(tour.distance),
              amount: (tour.distance, formatDistance),
            ),
            Stat('Zeit', formatDuration(tour.duration)),
            Stat('In Bewegung', formatDuration(tour.moving)),
            if (tour.paused > Duration.zero)
              Stat('Pausen', formatDuration(tour.paused)),
            Stat('Ø Tempo', formatSpeed(tour.averageSpeed)),
            if (tour.maxSpeed case final v? when v > 0)
              Stat('Max. Tempo', formatSpeed(v)),
            if (view.steps case final n?) Stat('Schritte', formatNumber(n)),
          ]),
          if (view.speed.length > 1)
            chart('Tempo', view.speed, ChartColors.speed(context), 'km/h'),
        ],
      ),
      SectionCard(
        title: 'Puls und Energie',
        children: [
          StatGrid([
            if (tour.averageHeartRate case final h?)
              Stat('Ø Puls', '${h.round()} bpm'),
            if (tour.maxHeartRate case final h?)
              Stat('Max. Puls', '${h.round()} bpm'),
            if (energy != null) Stat('Energie', formatEnergy(energy)),
            if (view.oxygen case final o?)
              Stat('Sauerstoff', '${formatNumber(o)} %'),
          ]),
          if (hasHeart) ...[
            chart(
              'Puls',
              view.heart,
              ChartColors.heartRate(context),
              'bpm',
              colorAt: (y) => heartColor(y, maximum),
            ),
            const SizedBox(height: 16),
            ZoneBars(tour.heartSeconds ?? const {}),
          ] else if (!_live.connected)
            const Text('Ohne Puls aufgezeichnet.')
          else ...[
            const Text(
              'Noch kein Puls. Wenn dein Tracker ihn gemessen hat, kommt er '
              'nach dem Synchronisieren von selbst dazu.',
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _reading ? null : _refreshHealth,
              icon: const Icon(Icons.sync),
              label: Text(
                _reading ? 'Wird gelesen …' : 'Gesundheitsdaten nachladen',
              ),
            ),
          ],
          if (_settings.weight == null)
            TextButton(
              onPressed: () => openSettings(context),
              child: const Text('Gewicht eintragen für Kalorien und Leistung'),
            ),
        ],
      ),
      if (view.elevation.length > 1)
        SectionCard(
          title: 'Höhe',
          children: [
            StatGrid([
              Stat('Anstieg', '${tour.ascent.round()} m'),
              Stat('Abstieg', '${view.descent.round()} m'),
              if (view.highest case final top?)
                Stat('Höchster Punkt', '${top.round()} m'),
            ]),
            chart(
              'Höhenprofil',
              view.elevation,
              ChartColors.elevation(context),
              'm',
              formatX: formatDistance,
              maxGap: double.infinity,
            ),
          ],
        ),
      if (view.power.length > 1)
        SectionCard(
          title: 'Leistung, grob geschätzt',
          children: [
            if (view.averagePower case final p?)
              StatGrid([Stat('Ø Leistung', formatPower(p))]),
            chart(
              'Leistung',
              view.power,
              ChartColors.power(context),
              'W',
              maxGap: 150,
            ),
          ],
        ),
    ];
  }

  static String _time(double x) => formatDuration(Duration(seconds: x.round()));
}

/// What stands out about the tour.
class _Insights extends StatelessWidget {
  const _Insights(this.insights);
  final List<Insight> insights;

  @override
  Widget build(BuildContext context) {
    if (insights.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        color: scheme.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              for (final (icon, text) in insights)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(icon, color: scheme.onPrimaryContainer),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          text,
                          style: TextStyle(color: scheme.onPrimaryContainer),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextDialog extends StatefulWidget {
  const _TextDialog(this.title, this.text, {this.lines = 1});
  final String title;
  final String text;
  final int lines;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _text,
      autofocus: true,
      minLines: widget.lines,
      maxLines: widget.lines == 1 ? 1 : 8,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: widget.lines == 1 ? (_) => _done() : null,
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
