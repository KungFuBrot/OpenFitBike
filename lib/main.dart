import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'config.dart';
import 'services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = demoMode
      ? await AppServices.demo()
      : await AppServices.real();
  runApp(OpenHikeAndBikeApp(services: services));
}
