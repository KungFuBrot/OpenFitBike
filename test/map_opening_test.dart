import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openfitbike/data/memory_store.dart';
import 'package:openfitbike/models.dart';
import 'package:openfitbike/services.dart';
import 'package:openfitbike/ui/opens_here.dart';
import 'package:openfitbike/ui/swipe_tabs.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// Remembers how often it was created and what it was told last.
class _Page extends StatefulWidget {
  const _Page(this.number, this.log);
  final int number;
  final Map<int, ({int created, bool runs, bool atRest})> log;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late final int _created = (widget.log[widget.number]?.created ?? 0) + 1;

  @override
  Widget build(BuildContext context) {
    widget.log[widget.number] = (
      created: _created,
      runs: TickerMode.valuesOf(context).enabled,
      atRest: TabAtRest.of(context),
    );
    return Text('page ${widget.number}');
  }
}

class _MapPage extends StatefulWidget {
  const _MapPage();
  @override
  State<_MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<_MapPage> with OpensHere {
  bool? moved;

  @override
  Widget build(BuildContext context) => Text(
    mapReady(context) ? 'open at ${here?.latitude}' : 'waiting',
    textDirection: TextDirection.ltr,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('tabs', () {
    late Map<int, ({int created, bool runs, bool atRest})> log;
    late int index;
    late StateSetter update;

    Future<void> show(WidgetTester tester) async {
      log = {};
      index = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return SwipeTabs(
                index: index,
                onChanged: (i) => setState(() => index = i),
                children: [for (var i = 0; i < 4; i++) _Page(i, log)],
              );
            },
          ),
        ),
      );
    }

    testWidgets('a swipe slides to the next page and back', (tester) async {
      await show(tester);
      expect(log.keys, [0]);
      final finger = await tester.startGesture(const Offset(600, 300));
      await finger.moveBy(const Offset(-40, 0));
      await finger.moveBy(const Offset(-200, 0));
      await tester.pump();
      // Both pages can be seen, so both are up to date. Slow work waits.
      expect(log[0], (created: 1, runs: true, atRest: false));
      expect(log[1], (created: 1, runs: true, atRest: false));
      await finger.moveBy(const Offset(-300, 0));
      await finger.up();
      await tester.pumpAndSettle();
      expect(index, 1);
      expect(log[0], (created: 1, runs: false, atRest: false));
      expect(log[1], (created: 1, runs: true, atRest: true));

      await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
      await tester.pumpAndSettle();
      expect(index, 0);
      // The pages stayed alive.
      expect(log[0], (created: 1, runs: true, atRest: true));
      expect(log[1], (created: 1, runs: false, atRest: false));
    });

    testWidgets('a tap goes straight to its page', (tester) async {
      await show(tester);
      update(() => index = 3);
      await tester.pumpAndSettle();
      expect(find.text('page 3'), findsOneWidget);
      expect(log.keys, [0, 3]);
      expect(log[3], (created: 1, runs: true, atRest: true));
      expect(index, 3);
    });

    testWidgets('there is nothing beyond the last page', (tester) async {
      await show(tester);
      await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
      await tester.pumpAndSettle();
      expect(index, 0);
    });
  });

  group('a map opens where the user is', () {
    late FakeLocation location;
    TrackPoint known(double metres, Duration age) => TrackPoint(
      time: DateTime.now().subtract(age),
      lat: north(0, metres).lat,
      lon: 13,
      accuracy: 15,
    );

    /// The answers arrive between two frames.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump();
    }

    Future<_MapPageState> show(WidgetTester tester) async {
      await tester.pumpWidget(
        Services(
          services: AppServices(
            store: MemoryStore(),
            health: FakeHealth(),
            sensor: FakeSensor(),
            location: location,
          ),
          child: const _MapPage(),
        ),
      );
      final page = tester.state<_MapPageState>(find.byType(_MapPage));
      unawaited(page.locate().then((moved) => page.moved = moved));
      await settle(tester);
      return page;
    }

    setUp(() => location = FakeLocation());

    testWidgets('at once with a recent position', (tester) async {
      final gps = Completer<TrackPoint?>();
      location
        ..known = known(0, const Duration(minutes: 1))
        ..now = gps.future;
      final page = await show(tester);
      expect(find.text('open at 52.0'), findsOneWidget);
      // GPS that only finds its place is no reason to move.
      gps.complete(north(0, 40, accuracy: 60));
      await settle(tester);
      expect(page.moved, isFalse);
      expect(find.text('open at 52.0'), findsOneWidget);
    });

    testWidgets('after GPS when the known position is old', (tester) async {
      final gps = Completer<TrackPoint?>();
      location
        ..known = known(50000, const Duration(hours: 5))
        ..now = gps.future;
      final page = await show(tester);
      expect(find.text('waiting'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      gps.complete(north(0, 0));
      await settle(tester);
      expect(page.moved, isTrue);
      expect(find.text('open at 52.0'), findsOneWidget);
    });

    testWidgets('but does not wait for ever', (tester) async {
      final gps = Completer<TrackPoint?>();
      location.now = gps.future;
      final page = await show(tester);
      await tester.pump(OpensHere.patience);
      await tester.pump();
      expect(find.text('open at null'), findsOneWidget);
      gps.complete(north(0, 0));
      await settle(tester);
      expect(page.moved, isTrue);
      expect(find.text('open at 52.0'), findsOneWidget);
    });

    testWidgets('and not at all without permission', (tester) async {
      final page = await show(tester);
      await settle(tester);
      expect(find.text('open at null'), findsOneWidget);
      await tester.pump();
      expect(page.moved, isFalse);
    });
  });
}
