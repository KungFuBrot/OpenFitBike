import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openfitbike/app.dart';
import 'package:openfitbike/controllers/user_settings.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/language.dart';
import 'package:openfitbike/logic/analysis.dart';
import 'package:openfitbike/logic/health_info.dart';
import 'package:openfitbike/logic/map_style.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services.dart';
import 'package:openfitbike/services/health_source.dart';
import 'package:openfitbike/ui/format.dart';
import 'package:openfitbike/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Letters and words that only a German text has.
final _german = RegExp(
  r'[äöüßÄÖÜ„]|\b(der|die|das|und|nicht|mit|für|Puls|Touren|Strecke|Karte)\b',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => language = Language.testPhone = Language.german);

  test('follows the phone until the user chooses', () async {
    Language.testPhone = Language.english;
    final settings = UserSettings();
    await settings.load();
    expect(language, Language.english);
    await settings.update((s) => s.chosenLanguage = Language.german);
    expect(language, Language.german);

    language = Language.english;
    final next = UserSettings();
    await next.load();
    expect(language, Language.german);
    // Back to the phone, which then changes its language.
    await next.update((s) => s.chosenLanguage = null);
    expect(language, Language.english);
    var told = 0;
    next.addListener(() => told++);
    Language.testPhone = Language.german;
    next.applyLanguage();
    next.applyLanguage();
    expect(language, Language.german);
    expect(told, 1);
  });

  test('writes numbers and dates in both languages', () {
    final day = DateTime(2026, 6, 1);
    List<String> all() => [
      formatDistance(12345),
      formatNumber(12345),
      formatPercent('97'),
      formatDate(day),
      formatAge(const Duration(days: 3)),
      formatAge(const Duration(seconds: -2)),
      Period.last(PeriodKind.week, day).last.label,
      Period.last(PeriodKind.month, day).last.label,
    ];
    expect(all(), [
      '12,3 km',
      '12.345',
      '97 %',
      'Mo, 1.6.2026',
      'vor 3 Tagen',
      'vor 0 s',
      '1.6. bis 7.6.2026',
      'Juni 2026',
    ]);
    language = Language.english;
    expect(all(), [
      '12.3 km',
      '12,345',
      '97%',
      'Mon, 1 Jun 2026',
      '3 days ago',
      '0 s ago',
      '1 Jun to 7 Jun 2026',
      'June 2026',
    ]);
  });

  test('has an English text for every name', () {
    language = Language.english;
    final texts = [
      for (final s in Sport.values) ...[
        s.label,
        s.tourLabel,
        s.preferLabel,
        s.waysLabel,
        s.pathLabel,
        for (final w in WayKind.values) w.label(s),
      ],
      for (final b in BikeKind.values) b.label,
      for (final k in HealthKind.values) ...[
        k.label,
        HealthInfo.of(k).meaning,
        HealthInfo.of(k).usual,
        ?HealthInfo.of(k).influences,
      ],
      for (final t in TurnKind.values) t.label,
      for (final g in GroundKind.values) g.label,
      for (final z in HeartZone.values) ...[z.title, z.range(180)],
      for (final m in MapKind.values) ...[m.label, m.description],
    ];
    expect(texts.where(_german.hasMatch), isEmpty);
  });

  test('names places on the map in the language of the app', () {
    String names() =>
        '${prepareStyle({
          'sources': {'openmaptiles': {}},
          'layers': [
            {
              'id': 'city',
              'type': 'symbol',
              'layout': {'text-field': 'name_en'},
            },
          ],
        }, dark: false, sport: Sport.hiking, routeColor: '#000', trackColor: '#000')}';
    expect(names(), contains('name:de'));
    language = Language.english;
    expect(names(), isNot(contains('name:de')));
    expect(names(), contains('name:en'));
  });

  testWidgets('changes all pages at once', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final services = AppServices(
      store: MemoryStore(),
      health: FakeHealth()..state = HealthAccess.notGranted,
      sensor: FakeSensor(),
      location: FakeLocation(),
    );
    // There is no map engine in tests.
    services.settings.map = MapKind.classic;
    await tester.pumpWidget(OpenHikeAndBikeApp(services: services));
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    Iterable<String> german(Type page) {
      Iterable<T> all<T extends Widget>() => tester.widgetList<T>(
        find.descendant(of: find.byType(page), matching: find.byType(T)),
      );
      return [
        for (final t in all<RichText>()) t.text.toPlainText(),
        for (final t in all<Tooltip>()) t.message ?? '',
      ].where(_german.hasMatch);
    }

    await settle();
    // Every page has been open before the language changes.
    for (final tab in ['Unterwegs', 'Planen', 'Touren', 'Auswertung', 'Live']) {
      await tester.tap(find.text(tab).last);
      await settle();
    }
    expect(find.text('Kein Fitness-Tracker verbunden'), findsOneWidget);
    await tester.tap(find.byTooltip('Einstellungen und Körperdaten').first);
    await settle();
    expect(german(SettingsScreen), isNotEmpty);

    await tester.tap(find.text('English'));
    await settle();
    expect(find.text('Settings'), findsOneWidget);
    expect(german(SettingsScreen), isEmpty);
    await goBack(tester);
    await settle();
    expect(find.text('No fitness tracker connected'), findsOneWidget);
    for (final tab in ['Record', 'Plan', 'Tours', 'Analysis', 'Live']) {
      await tester.tap(find.text(tab).last);
      await settle();
    }
    // A hidden page is built anew when it is shown, and now all of them were.
    expect(german(Home), isEmpty);
    services.live.pause();
  });
}
