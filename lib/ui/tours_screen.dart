import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services.dart';
import 'export_sheet.dart';
import 'format.dart';
import 'motion.dart';
import 'ride_screen.dart';
import 'route_thumbnail.dart';
import 'sport_picker.dart';
import 'tour_screen.dart';
import 'visible_builder.dart';

/// All saved tours, with import and export.
class ToursScreen extends StatelessWidget {
  const ToursScreen({super.key});

  Future<void> _import(BuildContext context) async {
    final services = Services.of(context);
    final library = services.library;
    // Android does not know the GPX type, so all files are offered.
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    var added = 0;
    var skipped = 0;
    final problems = <String>[];
    for (final file in files) {
      try {
        final result = await library.importFile(
          await file.readAsBytes(),
          file.name,
        );
        added += result.added;
        skipped += result.skipped;
        if (result.weights.isNotEmpty) {
          await services.settings.addWeights(result.weights);
        }
      } on FormatException catch (e) {
        problems.add('${file.name}: ${e.message}');
      } catch (_) {
        problems.add('${file.name}: Die Datei ist nicht lesbar.');
      }
    }
    // Files know nothing about the bike.
    await library.completeSummaries(services.settings.bike);
    if (!context.mounted) return;
    showProblem(
      context,
      [
        if (added > 0)
          added == 1 ? '1 Tour importiert.' : '$added Touren importiert.',
        if (skipped > 0) '$skipped schon vorhanden.',
        ...problems,
      ].join(' '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = Services.of(context).library;
    return VisibleBuilder(
      listenable: library,
      builder: (context) => Scaffold(
        appBar: AppBar(
          title: const Text('Touren'),
          actions: [
            IconButton(
              tooltip: 'Touren importieren',
              onPressed: () => _import(context),
              icon: const Icon(Icons.file_open_outlined),
            ),
            IconButton(
              tooltip: 'Alle exportieren',
              onPressed: library.tours.isEmpty
                  ? null
                  : () => showExportSheet(context, [
                      for (final t in library.tours) t.id,
                    ], all: true),
              icon: const Icon(Icons.ios_share),
            ),
          ],
        ),
        body: library.tours.isEmpty
            ? Center(
                child: Entrance(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.route,
                          size: 72,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Noch keine Touren. Starte eine unter „Unterwegs“ '
                          'oder importiere eine GPX-Datei.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: library.tours.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) => Entrance(
                  key: ValueKey(library.tours[i].id),
                  index: i,
                  child: _TourCard(library.tours[i]),
                ),
              ),
      ),
    );
  }
}

class _TourCard extends StatelessWidget {
  const _TourCard(this.tour);
  final Tour tour;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final heart = tour.averageHeartRate;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => TourScreen(tour.id))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              RouteThumbnail(
                tour.outline ?? const [],
                fallback: sportIcon(tour.sport),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tour.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      '${formatDate(tour.start)}, ${formatTime(tour.start)} Uhr',
                      style: faint,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        formatDistance(tour.distance),
                        formatDuration(tour.duration),
                        if (heart != null) 'Ø ${heart.round()} bpm',
                      ].join('  ·  '),
                    ),
                  ],
                ),
              ),
              Icon(sportIcon(tour.sport), color: theme.colorScheme.primary),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
