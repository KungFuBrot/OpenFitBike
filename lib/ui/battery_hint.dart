import 'package:material_ui/material_ui.dart';

import '../services.dart';

/// Shown while Android may stop the app in the background to save battery.
class BatteryHint extends StatelessWidget {
  const BatteryHint({super.key});

  @override
  Widget build(BuildContext context) {
    final background = Services.of(context).background;
    return ListenableBuilder(
      listenable: background,
      builder: (context, _) => background.unrestricted != false
          ? const SizedBox.shrink()
          : Column(
              children: [
                const Text(
                  'Android darf die App bei gesperrtem Bildschirm anhalten, '
                  'um Akku zu sparen. Dann fehlen Daten.',
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: background.askUnrestricted,
                  child: const Text('Dauerhaft laufen lassen'),
                ),
              ],
            ),
    );
  }
}
