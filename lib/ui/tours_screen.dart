import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../services.dart';
import 'export_sheet.dart';
import 'format.dart';
import 'ride_screen.dart';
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
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Noch keine Touren. Starte eine unter „Unterwegs“ oder '
                    'importiere eine GPX-Datei.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView.separated(
                itemCount: library.tours.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) => _TourTile(library.tours[i]),
              ),
      ),
    );
  }
}

class _TourTile extends StatelessWidget {
  const _TourTile(this.tour);
  final Tour tour;

  @override
  Widget build(BuildContext context) {
    final heart = tour.averageHeartRate;
    return ListTile(
      leading: Icon(sportIcon(tour.sport)),
      title: Text(tour.name),
      subtitle: Text(
        '${formatDate(tour.start)}, ${formatTime(tour.start)} Uhr\n'
        '${[formatDistance(tour.distance), formatDuration(tour.duration), if (heart != null) 'Ø ${heart.round()} bpm'].join('  ·  ')}',
      ),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => TourScreen(tour.id))),
    );
  }
}
