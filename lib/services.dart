import 'package:flutter/widgets.dart';

import 'controllers/live_controller.dart';
import 'controllers/navigation_controller.dart';
import 'controllers/recorder.dart';
import 'controllers/tour_library.dart';
import 'controllers/trends_controller.dart';
import 'controllers/user_settings.dart';
import 'data/sqlite_store.dart';
import 'data/tour_store.dart';
import 'demo/demo_services.dart';
import 'services/health_source.dart';
import 'services/heart_rate_sensor.dart';
import 'services/location_source.dart';
import 'services/routing.dart';
import 'services/style_store.dart';

/// Everything the screens work with.
class AppServices {
  AppServices({
    required TourStore store,
    required HealthSource health,
    required this.sensor,
    required this.location,
    RoutingService? routing,
  }) : routing = routing ?? RoutingService() {
    live = LiveController(health, sensor);
    library = TourLibrary(store, health);
    trends = TrendsController(health);
    recorder = Recorder(store, library, location, sensor);
    navigation = NavigationController(location, this.routing);
  }

  final HeartRateSensor sensor;
  final LocationSource location;
  final RoutingService routing;
  late final LiveController live;
  late final TourLibrary library;
  late final TrendsController trends;
  final settings = UserSettings();
  final styles = StyleStore();
  late final Recorder recorder;
  late final NavigationController navigation;

  static Future<AppServices> real() async {
    final services = AppServices(
      store: await SqliteStore.open(),
      health: HealthConnectSource(),
      sensor: BluetoothHeartRateSensor(),
      location: GpsLocationSource(),
    );
    // Before the first frame, or a dark app would start with a light flash.
    await services.settings.load();
    return services;
  }

  static Future<AppServices> demo() async {
    final location = DemoLocation();
    final services = AppServices(
      store: await demoStore(),
      health: DemoHealth(),
      sensor: DemoSensor(),
      location: location,
    );
    final navigation = services.navigation;
    navigation.addListener(
      () => location.path = navigation.route?.points ?? demoLoop,
    );
    services.settings.addListener(
      () => location.sport = services.settings.sport,
    );
    await services.settings.load();
    return services;
  }
}

/// Hands the services down the widget tree.
class Services extends InheritedWidget {
  const Services({super.key, required this.services, required super.child});
  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<Services>()!.services;

  @override
  bool updateShouldNotify(Services oldWidget) => false;
}
