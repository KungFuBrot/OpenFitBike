import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/tour_files.dart';
import '../logic/given_tour.dart';
import '../models.dart';
import '../services.dart';
import '../services/routing.dart';
import '../services/tour_finder.dart';
import 'format.dart';
import 'ride_screen.dart';
import 'sport_picker.dart';

/// How long a tour may be to show up in the list.
enum _Length { all, short, medium, long }

/// Finds a ready-made tour: a GPX file, or a signposted way nearby. Closes
/// with the [GivenTour] that was chosen.
class TourFinderScreen extends StatefulWidget {
  const TourFinderScreen({super.key, this.around});

  /// Where to look. Null stands for the current position.
  final Place? around;

  @override
  State<TourFinderScreen> createState() => _TourFinderScreenState();
}

class _TourFinderScreenState extends State<TourFinderScreen> {
  late final _services = Services.of(context);
  late Sport _sport = _services.settings.sport;
  late Place? _around = widget.around;
  late int _radius = _radii.first;
  _Length _length = _Length.all;
  List<SignedWay>? _ways;
  String? _problem;
  SignedWay? _opening;

  /// Tells the user when the service takes its time.
  Timer? _slow;
  bool _isSlow = false;

  void _watch() {
    _slow?.cancel();
    _isSlow = false;
    _slow = Timer(
      const Duration(seconds: 6),
      () => setState(() => _isSlow = true),
    );
  }

  @override
  void dispose() {
    _slow?.cancel();
    super.dispose();
  }

  /// Counts requests, so that an old answer never replaces a newer one.
  int _request = 0;

  /// Metres around the place.
  List<int> get _radii => switch (_sport) {
    Sport.cycling => const [10000, 25000],
    Sport.hiking => const [5000, 15000],
  };

  /// Up to here a tour is short, and up to here medium, in metres.
  (double, double) get _limits => switch (_sport) {
    Sport.cycling => (25000, 60000),
    Sport.hiking => (8000, 20000),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _search());
  }

  Future<void> _search() async {
    final request = ++_request;
    _watch();
    setState(() {
      _ways = null;
      _problem = null;
    });
    List<SignedWay>? ways;
    String? problem;
    try {
      final around = _around ??= await _here();
      ways = await _services.finder.near(
        around.position,
        _sport,
        radius: _radius,
      );
    } on RoutingException catch (e) {
      problem = e.message;
    }
    if (!mounted || request != _request) return;
    _slow?.cancel();
    setState(() {
      _ways = ways;
      _problem = problem;
    });
  }

  Future<Place> _here() async {
    final location = _services.location;
    final problem = await location.prepare();
    if (problem != null) throw RoutingException(problem);
    final point = await location.last() ?? await location.current();
    if (point == null) {
      throw const RoutingException('Der Standort ist gerade nicht verfügbar.');
    }
    return Place('Mein Standort', point.position);
  }

  void _choose(Sport sport) {
    _services.settings.chooseSport(sport);
    setState(() {
      _sport = sport;
      _radius = _radii.first;
    });
    _search();
  }

  Future<void> _open(SignedWay way) async {
    if (_opening != null) return;
    _watch();
    setState(() => _opening = way);
    GivenTour? tour;
    String? problem;
    try {
      tour = await _services.finder.load(way);
    } on RoutingException catch (e) {
      problem = e.message;
    }
    if (!mounted) return;
    _slow?.cancel();
    setState(() => _opening = null);
    if (tour != null) return Navigator.pop(context, tour);
    showProblem(context, '${way.name}: $problem');
  }

  Future<void> _openFile() async {
    // Android does not know the GPX type, so all files are offered.
    final file = (await FilePicker.pickFiles()).firstOrNull;
    if (file == null) return;
    GivenTour? tour;
    String? problem;
    try {
      tour = TourFiles.readRoute(
        await file.readAsBytes(),
        fileName: file.name,
        sport: _sport,
      );
    } on FormatException catch (e) {
      problem = e.message;
    } catch (_) {
      problem = 'Die Datei ist nicht lesbar.';
    }
    if (!mounted) return;
    if (tour != null) return Navigator.pop(context, tour);
    showProblem(context, '${file.name}: $problem');
  }

  bool _fits(SignedWay way) {
    final (short, medium) = _limits;
    return switch (_length) {
      _Length.all => true,
      _Length.short => way.length <= short,
      _Length.medium => way.length > short && way.length <= medium,
      _Length.long => way.length > medium,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ways = _ways?.where(_fits).toList();
    final around = _around;
    final kilometres = _radius ~/ 1000;
    final (short, medium) = _limits;
    final header = <Widget>[
      ListTile(
        leading: const Icon(Icons.file_open_outlined),
        title: const Text('GPX-Datei öffnen'),
        subtitle: const Text('Zum Beispiel aus Komoot oder von einer Region'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _openFile,
      ),
      const Divider(height: 1),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(switch (_sport) {
              Sport.cycling => 'Ausgeschilderte Radwege',
              Sport.hiking => 'Ausgeschilderte Wanderwege',
            }, style: theme.textTheme.titleMedium),
            Text(
              'Höchstens $kilometres km entfernt'
              '${around == null || widget.around == null ? '' : ' von ${around.name}'}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          spacing: 8,
          children: [
            for (final (value, label) in [
              (_Length.all, 'Alle'),
              (_Length.short, 'bis ${short ~/ 1000} km'),
              (_Length.medium, '${short ~/ 1000}–${medium ~/ 1000} km'),
              (_Length.long, 'länger'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _length == value,
                onSelected: (_) => setState(() => _length = value),
              ),
          ],
        ),
      ),
      if (_problem case final problem?)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            spacing: 12,
            children: [
              Text(problem, textAlign: TextAlign.center),
              OutlinedButton(
                onPressed: _search,
                child: const Text('Noch einmal versuchen'),
              ),
            ],
          ),
        )
      else if (ways == null)
        Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            spacing: 24,
            children: [
              const CircularProgressIndicator(),
              if (_isSlow) const Text(_patience, textAlign: TextAlign.center),
            ],
          ),
        )
      else if (ways.isEmpty)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('Nichts gefunden.', textAlign: TextAlign.center),
        ),
    ];
    final footer = <Widget>[
      if (ways != null && _radius != _radii.last)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: OutlinedButton(
            onPressed: () {
              _radius = _radii.last;
              _search();
            },
            child: Text('Bis ${_radii.last ~/ 1000} km entfernt suchen'),
          ),
        ),
      Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          mapAttribution,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ),
    ];
    final count = ways?.length ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fertige Touren'),
        actions: [
          SportPicker(compact: true, sport: _sport, onChanged: _choose),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: ListView.builder(
          itemCount: header.length + count + footer.length,
          itemBuilder: (context, i) => i < header.length
              ? header[i]
              : i < header.length + count
              ? _tile(ways![i - header.length])
              : footer[i - header.length - count],
        ),
      ),
    );
  }

  static const _patience =
      'Der Dienst ist gerade stark ausgelastet. Das kann bis zu einer Minute '
      'dauern.';

  Widget _tile(SignedWay way) => ListTile(
    leading: Icon(way.isLoop ? Icons.loop : sportIcon(way.sport)),
    title: Text(way.name, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      identical(way, _opening) && _isSlow
          ? _patience
          : [
              // With side trips, and in towns with both sides of a street.
              '≈ ${formatDistance(way.length)}',
              if (way.isLoop) 'Rundtour',
              if (way.isLongDistance) 'Fernweg',
              if (way.isMountainBike) 'Mountainbike',
              if (way.detail.isNotEmpty) way.detail,
            ].join('  ·  '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: identical(way, _opening)
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : null,
    onTap: () => _open(way),
  );
}
