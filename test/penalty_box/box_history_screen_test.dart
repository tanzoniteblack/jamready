import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jam_ready/models/box_history.dart';
import 'package:jam_ready/models/box_trip.dart';
import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/screens/box_timer/box_history_screen.dart';
import 'package:jam_ready/screens/box_timer_screen.dart';
import 'package:jam_ready/screens/penalty_box_home_screen.dart';
import 'package:jam_ready/services/box_history_store.dart';
import 'package:jam_ready/services/local_penalty_engine.dart';

import 'test_helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final at = DateTime.now().subtract(const Duration(hours: 1));

  BoxTrip trip(
    int team,
    String number, {
    JamRef? jam,
    Duration after = Duration.zero,
  }) => BoxTrip(
    teamIndex: team,
    number: number,
    inAt: at.add(after),
    outAt: at.add(after + const Duration(seconds: 30)),
    position: SkaterPosition.blocker,
    jam: jam,
  );

  BoxHistoryGame game(
    String team1,
    List<BoxTrip> trips, {
    bool isRemote = true,
    Duration age = Duration.zero,
  }) => BoxHistoryGame(
    id: team1,
    startedAt: at.subtract(age),
    isRemote: isRemote,
    teams: {
      1: (name: team1, color: 0xFFFFFFFF, glow: 0xFFFFFFFF),
      2: (name: 'Pepper', color: 0xFF000000, glow: 0xFFFFFFFF),
    },
    trips: trips,
  );

  Future<void> pumpHistory(
    WidgetTester tester,
    BoxHistory history, {
    PenaltyBoxState? live,
    Future<void> Function(BoxHistoryGame, Rect)? onShare,
  }) => tester.pumpWidget(
    MaterialApp(
      home: BoxHistoryScreen(
        history: history,
        liveState: live,
        onShare: onShare ?? (_, _) async {},
      ),
    ),
  );

  void useSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('groups by jam, newest first, and filters by team', (
    tester,
  ) async {
    final history = BoxHistory()
      ..restore([
        game('Salt', [
          trip(1, '10', jam: (period: 1, jam: 6)),
          trip(
            2,
            '?',
            jam: (period: 1, jam: 7),
            after: const Duration(minutes: 2),
          ),
          trip(
            1,
            '10',
            jam: (period: 1, jam: 7),
            after: const Duration(minutes: 3),
          ),
        ]),
      ]);
    await pumpHistory(tester, history);

    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('PERIOD 1 · JAM 7'), lessThan(y('PERIOD 1 · JAM 6')));
    expect(find.text('B · #?'), findsOneWidget);
    expect(find.text('B · #10'), findsNWidgets(2));
    final total = tester.widget<Text>(find.text('2 total')).style!;
    expect(total.fontStyle, FontStyle.italic);
    expect(total.color, Colors.white38);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Pepper'));
    await tester.pump();
    expect(find.text('B · #10'), findsNothing);
    expect(find.text('B · #?'), findsOneWidget);
    expect(find.text('PERIOD 1 · JAM 6'), findsNothing);
  });

  testWidgets('switches games, and offline games have no jam headings', (
    tester,
  ) async {
    final shared = <String>[];
    final history = BoxHistory()
      ..restore([
        game('Newer', [trip(1, '1', jam: (period: 1, jam: 1))]),
        game(
          'Older',
          [trip(1, '2')],
          isRemote: false,
          age: const Duration(hours: 2),
        ),
      ]);
    await pumpHistory(
      tester,
      history,
      onShare: (g, _) async => shared.add(g.teamName(1)),
    );
    expect(find.text('B · #1'), findsOneWidget);

    await tester.tap(find.text('Newer vs Pepper'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Older vs Pepper'));
    await tester.pumpAndSettle();
    expect(find.text('B · #2'), findsOneWidget);
    expect(find.textContaining('JAM'), findsNothing);

    await tester.tap(find.byTooltip('Share as CSV'));
    await tester.pump();
    expect(shared, ['Older']);
  });

  testWidgets('a failed share says so', (tester) async {
    final history = BoxHistory()
      ..restore([
        game('Salt', [trip(1, '1')]),
      ]);
    await pumpHistory(
      tester,
      history,
      onShare: (_, _) async => throw Exception('no'),
    );
    await tester.tap(find.byTooltip('Share as CSV'));
    await tester.pump();
    expect(find.text("Couldn't share the history"), findsOneWidget);
  });

  testWidgets('correcting a past number saves the trip', (tester) async {
    final history = BoxHistory()
      ..restore([
        game('Salt', [trip(1, '?')]),
      ]);
    await pumpHistory(tester, history);
    await tester.tap(find.text('B · #?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '42');
    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(find.text('B · #42'), findsOneWidget);
  });

  testWidgets('correcting a seated skater updates the seat', (tester) async {
    final state = makeState()..onJamStart();
    state.startSeatAnonymously(state.team1Blocker1);
    await pumpHistory(tester, state.history, live: state);
    expect(find.textContaining('in box'), findsOneWidget);

    await tester.tap(find.text('B · #?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '42');
    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(state.team1Blocker1.skaterNumber, '42');
    expect(find.text('B · #42'), findsOneWidget);
  });

  testWidgets('an empty live game still offers past games', (tester) async {
    final state = makeState();
    state.history.restore([
      game('Past', [trip(1, '1')]),
    ]);
    await pumpHistory(tester, state.history, live: state);
    expect(find.textContaining('No box trips yet.'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Icons.ios_share),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byTooltip('Choose game'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Past vs Pepper'));
    await tester.pumpAndSettle();
    expect(find.text('B · #1'), findsOneWidget);
  });

  testWidgets('fits a narrow phone with long team names', (tester) async {
    useSize(tester, const Size(360, 640));
    final history = BoxHistory()
      ..restore([
        game('A Very Long Roller Derby League Name', [
          trip(1, '1234', jam: (period: 2, jam: 21)),
        ]),
      ]);
    await pumpHistory(tester, history);
    expect(tester.takeException(), isNull);
  });

  for (final (role, size) in const [
    (AppRole.pbm, Size(360, 740)),
    (AppRole.pbm, Size(740, 360)),
    (AppRole.solo, Size(360, 740)),
    (AppRole.team1Full, Size(360, 740)),
  ]) {
    testWidgets('history opens from $role at $size', (tester) async {
      useSize(tester, size);
      final state = makeState(role: role)
        ..teamIndex = 1
        ..setConnectionStatus(ConnectionStatus.connected)
        ..setJamInfo(2, 18);
      final engine = _ConnectedEngine(state);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            home: switch (role) {
              AppRole.pbm => PbmScreen(engine: engine),
              AppRole.solo => SoloScreen(engine: engine),
              _ => BoxTimerScreen(engine: engine),
            },
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Penalty box signals').hitTestable(), findsOne);
      await tester.tap(find.byTooltip('Box history'));
      await tester.pumpAndSettle();
      expect(find.byType(BoxHistoryScreen), findsOneWidget);
    });
  }

  testWidgets('home page opens saved games', (tester) async {
    await BoxHistoryStore.save(game('Saved', [trip(1, '9')]));
    await tester.pumpWidget(const MaterialApp(home: PenaltyBoxHomeScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('HISTORY'));
    await tester.pumpAndSettle();
    expect(find.text('Saved vs Pepper'), findsOneWidget);
    expect(find.text('B · #9'), findsOneWidget);
  });
}

/// Lays the screens out as they are with a scoreboard connected.
class _ConnectedEngine extends LocalPenaltyEngine {
  _ConnectedEngine(super.state);

  @override
  bool get isLocal => false;
}
