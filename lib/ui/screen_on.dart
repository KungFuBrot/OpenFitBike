import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the display on or lets it go dark again. Not worth an error message:
/// recording works with a dark display too.
Future<void> keepScreenOn(bool on) async {
  try {
    await WakelockPlus.toggle(enable: on);
  } catch (_) {
    // Browsers refuse this for pages in the background.
  }
}
