import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'controllers/user_settings.dart';
import 'services.dart';
import 'ui/analysis_screen.dart';
import 'ui/live_screen.dart';
import 'ui/plan_screen.dart';
import 'ui/ride_screen.dart';
import 'ui/running_bar.dart';
import 'ui/screen_on.dart';
import 'ui/swipe_tabs.dart';
import 'ui/tours_screen.dart';

class OpenHikeAndBikeApp extends StatelessWidget {
  const OpenHikeAndBikeApp({super.key, required this.services});
  final AppServices services;

  @override
  Widget build(BuildContext context) => Services(
    services: services,
    child: ListenableBuilder(
      listenable: services.settings,
      builder: (context, home) => MaterialApp(
        title: 'OpenHikeAndBike',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: switch (services.settings.appearance) {
          Appearance.system => ThemeMode.system,
          Appearance.light => ThemeMode.light,
          Appearance.dark => ThemeMode.dark,
        },
        builder: (context, child) => demoMode
            ? Banner(
                message: 'DEMO',
                location: BannerLocation.bottomEnd,
                child: child!,
              )
            : child!,
        home: home,
      ),
      child: const Home(),
    ),
  );

  static ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF00695C),
      brightness: brightness,
    );
    final base = ThemeData(colorScheme: scheme);
    // Digits of equal width, so that running numbers do not jitter.
    const digits = [FontFeature.tabularFigures()];
    final text = base.textTheme;
    TextStyle? number(TextStyle? style) =>
        style?.copyWith(fontWeight: FontWeight.w600, fontFeatures: digits);
    return base.copyWith(
      textTheme: text.copyWith(
        displayLarge: number(text.displayLarge),
        headlineMedium: number(text.headlineMedium),
        titleLarge: number(text.titleLarge),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      appBarTheme: AppBarTheme(
        titleTextStyle: text.titleLarge?.copyWith(
          color: scheme.onSurface,
          fontSize: 24,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int _tab = 0;
  late final AppServices _services = Services.of(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The services come from the widget tree, which is ready after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  /// The planning page takes a tour that is to be done again.
  void _onAgain() {
    if (_services.again.value == null) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _tab = 2);
  }

  bool _awake = false;

  /// The display stays on during a tour and while navigating, but not in a
  /// pause.
  void _keepAwake() {
    final recorder = _services.recorder;
    final awake =
        recorder.active && !recorder.paused || _services.navigation.active;
    if (awake == _awake) return;
    _awake = awake;
    keepScreenOn(awake);
  }

  Future<void> _start() async {
    _services.recorder.addListener(_keepAwake);
    _services.navigation.addListener(_keepAwake);
    _services.again.addListener(_onAgain);
    _services.live.resume();
    _services.background.start();
    unawaited(_services.sensor.restore());
    final recovered = await _services.library.recover();
    await _services.library.reload();
    if (recovered > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Die App wurde während einer Aufzeichnung beendet. '
            'Die Tour ist bis dahin gespeichert.',
          ),
        ),
      );
    }
    await _services.library.completeSummaries(_services.settings.bike);
    await _services.library.refreshRecent();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _services.live.resume();
      _services.sensor.hurry();
      _services.background.setVisible(true);
    } else if (state == AppLifecycleState.paused) {
      _services.live.pause();
      _services.background.setVisible(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _services.recorder.removeListener(_keepAwake);
    _services.navigation.removeListener(_keepAwake);
    _services.again.removeListener(_onAgain);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // Only pages on top of this one have text fields. Their keyboard must not
    // squeeze the maps down here.
    resizeToAvoidBottomInset: false,
    body: SwipeTabs(
      index: _tab,
      onChanged: (i) => setState(() => _tab = i),
      children: const [
        LiveScreen(),
        RideScreen(),
        PlanScreen(),
        ToursScreen(),
        AnalysisScreen(),
      ],
    ),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const RunningBar(),
        NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.favorite_outline),
              selectedIcon: Icon(Icons.favorite),
              label: 'Live',
            ),
            NavigationDestination(
              icon: Icon(Icons.radio_button_checked),
              label: 'Unterwegs',
            ),
            NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map),
              label: 'Planen',
            ),
            NavigationDestination(
              icon: Icon(Icons.history),
              selectedIcon: Icon(Icons.history),
              label: 'Touren',
            ),
            NavigationDestination(
              icon: Icon(Icons.insights),
              label: 'Auswertung',
            ),
          ],
        ),
      ],
    ),
  );
}
