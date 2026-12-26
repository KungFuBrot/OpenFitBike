import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'controllers/user_settings.dart';
import 'language.dart';
import 'services.dart';
import 'services/phone_system.dart';
import 'ui/analysis_screen.dart';
import 'ui/live_screen.dart';
import 'ui/plan_screen.dart';
import 'ui/ride_screen.dart';
import 'ui/running_bar.dart';
import 'ui/screen_on.dart';
import 'ui/swipe_tabs.dart';
import 'ui/tours_screen.dart';

class OpenHikeAndBikeApp extends StatefulWidget {
  const OpenHikeAndBikeApp({super.key, required this.services});
  final AppServices services;

  @override
  State<OpenHikeAndBikeApp> createState() => _OpenHikeAndBikeAppState();
}

class _OpenHikeAndBikeAppState extends State<OpenHikeAndBikeApp> {
  late final _settings = widget.services.settings;
  Language _shown = language;

  /// The texts are looked up while building, so another language needs
  /// everything built again. All pages stay open as they are.
  void _onSettings() {
    if (_shown == language) return;
    _shown = language;
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  void initState() {
    super.initState();
    _settings.addListener(_onSettings);
  }

  @override
  void dispose() {
    _settings.removeListener(_onSettings);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Services(
    services: widget.services,
    child: ListenableBuilder(
      listenable: _settings,
      builder: (context, home) => MaterialApp(
        title: 'OpenHikeAndBike',
        locale: Locale(language.code),
        supportedLocales: [for (final l in Language.values) Locale(l.code)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: switch (_settings.appearance) {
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
    setState(() => _tab = _planning);
  }

  static const _planning = 2;

  /// GPX files from another app. A single tour opens for planning, several go
  /// to the list there.
  Future<void> _onFiles(List<SharedFile> files) async {
    final (:tours, :problems) = await _services.library.importRoutes([
      for (final f in files)
        (f.name, () async => f.bytes ?? (throw StateError('unreadable'))),
    ], sport: _services.settings.sport);
    if (!mounted) return;
    if (tours.length == 1) {
      _services.again.value = tours.single;
    } else if (tours.isNotEmpty) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() => _tab = _planning);
    }
    final message = [
      if (tours.length > 1)
        tr(
          '${tours.length} Touren gespeichert. Du findest sie unter „Fertige '
              'Touren“.',
          '${tours.length} tours saved. You can find them under “Find a tour”.',
        ),
      ...problems,
    ];
    if (message.isNotEmpty) showProblem(context, message.join(' '));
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
    // Not before, or the library would not know which tours it has already.
    _services.phone.receiveFiles(_onFiles);
    if (recovered > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Die App wurde während einer Aufzeichnung beendet. '
                  'Die Tour ist bis dahin gespeichert.',
              'The app was closed during a recording. The tour is saved up to '
                  'that point.',
            ),
          ),
        ),
      );
    }
    await _services.library.completeSummaries(_services.settings.bike);
    await _services.library.refreshRecent();
  }

  @override
  void didChangeLocales(List<Locale>? locales) =>
      _services.settings.applyLanguage();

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
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.favorite_outline),
              selectedIcon: Icon(Icons.favorite),
              label: 'Live',
            ),
            NavigationDestination(
              icon: const Icon(Icons.radio_button_checked),
              label: tr('Unterwegs', 'Record'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.map_outlined),
              selectedIcon: const Icon(Icons.map),
              label: tr('Planen', 'Plan'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.history),
              selectedIcon: const Icon(Icons.history),
              label: tr('Touren', 'Tours'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.insights),
              label: tr('Auswertung', 'Analysis'),
            ),
          ],
        ),
      ],
    ),
  );
}
