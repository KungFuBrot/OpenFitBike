import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/tour_files.dart';
import '../language.dart';
import '../services.dart';
import 'ride_screen.dart';

/// With [all], the app's own format also holds the weight log.
Future<void> showExportSheet(
  BuildContext context,
  List<String> tourIds, {
  bool all = false,
}) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  builder: (_) => _ExportSheet(tourIds, all),
);

class _ExportSheet extends StatefulWidget {
  const _ExportSheet(this.tourIds, this.all);
  final List<String> tourIds;
  final bool all;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  ExportFormat _format = ExportFormat.gpx;
  bool _busy = false;

  Future<void> _export({required bool share}) async {
    final services = Services.of(context);
    setState(() => _busy = true);
    try {
      final file = await services.library.export(
        widget.tourIds,
        _format,
        weights: widget.all ? services.settings.weights : const [],
      );
      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(file.bytes, mimeType: _format.mimeType)],
            fileNameOverrides: [file.name],
          ),
        );
      } else {
        await FilePicker.saveFile(
          fileName: file.name,
          bytes: file.bytes,
          mimeType: _format.mimeType,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showProblem(
        context,
        tr('Der Export ist fehlgeschlagen.', 'The export failed.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.tourIds.length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              count == 1
                  ? tr('Tour exportieren', 'Export tour')
                  : tr('$count Touren exportieren', 'Export $count tours'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            RadioGroup<ExportFormat>(
              groupValue: _format,
              onChanged: (f) => setState(() => _format = f!),
              child: Column(
                children: [
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: ExportFormat.gpx,
                    title: const Text('GPX'),
                    subtitle: Text(
                      tr(
                        'Strecke, Höhe und Puls. Für Komoot, Strava und andere.',
                        'Route, elevation and heart rate. For Komoot, Strava and others.',
                      ),
                    ),
                  ),
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: ExportFormat.json,
                    title: Text(
                      tr('OpenHikeAndBike-Datei', 'OpenHikeAndBike file'),
                    ),
                    subtitle: Text(
                      widget.all
                          ? tr(
                              'Alle Touren mit allen Daten und dein '
                                  'Gewichtsverlauf. Für die Sicherung oder ein '
                                  'neues Handy.',
                              'All tours with all data, and your weight log. As a backup or '
                                  'for a new phone.',
                            )
                          : tr('Alle Daten der Tour.', 'All data of the tour.'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _export(share: false),
                    icon: const Icon(Icons.save_alt),
                    label: Text(tr('Speichern', 'Save')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _export(share: true),
                    icon: const Icon(Icons.share),
                    label: Text(tr('Teilen', 'Share')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
