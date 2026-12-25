import 'package:material_ui/material_ui.dart';

import '../language.dart';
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
                Text(
                  tr(
                    'Android darf die App bei gesperrtem Bildschirm anhalten, '
                        'um Akku zu sparen. Dann fehlen Daten.',
                    'Android may stop the app while the screen is locked, to save '
                        'battery. Then data is missing.',
                  ),
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: background.askUnrestricted,
                  child: Text(
                    tr('Dauerhaft laufen lassen', 'Let it keep running'),
                  ),
                ),
              ],
            ),
    );
  }
}
