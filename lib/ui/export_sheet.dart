import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/tour_files.dart';
import '../services.dart';
import 'ride_screen.dart';

Future<void> showExportSheet(BuildContext context, List<String> tourIds) =>
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => _ExportSheet(tourIds),
    );

class _ExportSheet extends StatefulWidget {
  const _ExportSheet(this.tourIds);
  final List<String> tourIds;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  ExportFormat _format = ExportFormat.gpx;
  bool _busy = false;

  Future<void> _export({required bool share}) async {
    final library = Services.of(context).library;
    setState(() => _busy = true);
    try {
      final file = await library.export(widget.tourIds, _format);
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
      showProblem(context, 'Der Export ist fehlgeschlagen.');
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
              count == 1 ? 'Tour exportieren' : '$count Touren exportieren',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            RadioGroup<ExportFormat>(
              groupValue: _format,
              onChanged: (f) => setState(() => _format = f!),
              child: const Column(
                children: [
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: ExportFormat.gpx,
                    title: Text('GPX'),
                    subtitle: Text(
                      'Strecke, Höhe und Puls. Für Komoot, Strava und andere.',
                    ),
                  ),
                  RadioListTile(
                    contentPadding: EdgeInsets.zero,
                    value: ExportFormat.json,
                    title: Text('OpenFitBike-Datei'),
                    subtitle: Text(
                      'Alle Daten. Für die Sicherung oder ein neues Handy.',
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
                    label: const Text('Speichern'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _export(share: true),
                    icon: const Icon(Icons.share),
                    label: const Text('Teilen'),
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
