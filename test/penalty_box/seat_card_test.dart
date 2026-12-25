import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/screens/box_timer/timer_view_host.dart';
import 'package:jam_ready/services/local_penalty_engine.dart';
import 'package:jam_ready/widgets/seat_card.dart';

import 'test_helpers.dart';

Widget _jammerCard(PenaltyBoxState state, int teamIdx) =>
    ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 300,
            child: SeatCard(seat: state.jammerSeat(teamIdx)),
          ),
        ),
      ),
    );

// T1 sits 10 seconds, then T2 arrives: T1 released, T2 owes 10 seconds.
PenaltyBoxState _swappedState() {
  final state = makeState()..onJamStart();
  seatJammer(state, 1, '10');
  state.tick(const Duration(seconds: 10));
  seatJammer(state, 2, '20');
  return state;
}

// After a swap, T1 is released and returns while T2 is still serving.
PenaltyBoxState _bothSittingState() {
  final state = _swappedState();
  state.clearSeat(state.team1Jammer);
  seatJammer(state, 1, '11');
  return state;
}

// T1 sits 12 seconds, then T2 arrives after the jam ends.
PenaltyBoxState _pendingSwapState() {
  final state = makeState()..onJamStart();
  seatJammer(state, 1, '10');
  state.tick(const Duration(seconds: 12));
  state.onJamEnd();
  seatJammer(state, 2, '20');
  return state;
}

void main() {
  testWidgets('+30 and −30 controls change the seat timer by 30 seconds', (
    tester,
  ) async {
    final state = makeState();
    final seat = state.team1Blocker1;
    state.seatSkater(
      seat: seat,
      number: '22',
      position: SkaterPosition.blocker,
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer<PenaltyBoxState>(
              builder: (_, currentState, _) => SizedBox.expand(
                child: SeatCard(seat: currentState.team1Blocker1),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('+30'));
    await tester.pump();
    expect(seat.timeRemaining, const Duration(seconds: 60));

    await tester.tap(find.text('−30'));
    await tester.pump();
    expect(seat.timeRemaining, const Duration(seconds: 30));
  });

  test('timer changes read as signed seconds', () {
    expect(formatTimeChange(Duration.zero), '0s');
    expect(formatTimeChange(const Duration(seconds: 5)), '+5s');
    expect(formatTimeChange(const Duration(seconds: -90)), '−90s');
    expect(formatTimeChange(const Duration(milliseconds: -27400)), '−27s');
  });

  group('adjust sheet', () {
    // Opens with 30 seconds on the timer, then lets 3 of them run off.
    Future<PenaltyBoxState> openSheet(
      WidgetTester tester, {
      int penalties = 1,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = makeState()..onJamStart();
      seatJammer(state, 1, '10', penalties: penalties);
      await tester.pumpWidget(_jammerCard(state, 1));
      await tester.longPress(find.text('SEATED'));
      await tester.pump(const Duration(milliseconds: 500));
      state.tick(const Duration(seconds: 3));
      await tester.pump();
      return state;
    }

    const changeKey = ValueKey('pending-time-change');
    String pendingChange(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(changeKey)).data!;

    // Buttons share their labels with the pending change, so skip that.
    Future<void> tap(WidgetTester tester, String label) async {
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is Text && w.data == label && w.key != changeKey,
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('APPLY without a change keeps the time that ran', (
      tester,
    ) async {
      final state = await openSheet(tester);
      expect(pendingChange(tester), '0s'); // no change yet
      await tap(tester, 'APPLY');
      expect(state.team1Jammer.timeRemaining, const Duration(seconds: 27));
      expect(state.history.current!.trips.single.notes, isEmpty);
    });

    testWidgets('a change is added to the running timer', (tester) async {
      final state = await openSheet(tester);
      await tap(tester, '−1s');
      expect(pendingChange(tester), '−1s');
      state.tick(const Duration(seconds: 2));
      await tap(tester, 'APPLY');
      expect(state.team1Jammer.timeRemaining, const Duration(seconds: 24));
      expect(
        state.history.current!.trips.single.noteTexts,
        contains('time adjusted -1s'),
      );
    });

    testWidgets('+30s adds a penalty like the card\'s +30', (tester) async {
      final state = await openSheet(tester);
      await tap(tester, '+30s');
      expect(pendingChange(tester), '+30s');
      await tap(tester, 'APPLY');
      final seat = state.team1Jammer;
      expect(seat.penaltyCount, 2);
      expect(seat.timeRemaining, const Duration(seconds: 57));
      expect(
        state.history.current!.trips.single.noteTexts,
        contains('30s penalty added'),
      );
    });

    testWidgets('+30s on a finished seat restarts it', (tester) async {
      final state = await openSheet(tester);
      final seat = state.team1Jammer;
      state.tick(const Duration(seconds: 30)); // 3s past zero
      await tester.pump();
      await tap(tester, '+30s');
      await tap(tester, 'APPLY');
      expect(seat.timeRemaining, const Duration(seconds: 30));
      expect(seat.overtime, Duration.zero);
      expect(seat.isRunning, isTrue);
    });

    testWidgets('−30s is off for a single penalty', (tester) async {
      final state = await openSheet(tester);
      await tap(tester, '−30s');
      expect(pendingChange(tester), '0s');
      await tap(tester, 'APPLY');
      expect(state.team1Jammer.timeRemaining, const Duration(seconds: 27));
      expect(state.team1Jammer.penaltyCount, 1);
    });

    testWidgets('−30s takes back a +30s', (tester) async {
      final state = await openSheet(tester);
      await tap(tester, '+30s');
      await tap(tester, '−30s');
      expect(pendingChange(tester), '0s');
      await tap(tester, 'APPLY');
      expect(state.team1Jammer.penaltyCount, 1);
      expect(state.history.current!.trips.single.notes, isEmpty);
    });

    testWidgets('−30s removes a penalty like the card\'s −30', (tester) async {
      final state = await openSheet(tester, penalties: 2); // 0:57 left
      state.tick(const Duration(seconds: 37)); // 0:20 left
      await tester.pump();
      await tap(tester, '−30s');
      expect(pendingChange(tester), '−20s'); // stops at zero
      await tap(tester, '+1s');
      expect(pendingChange(tester), '−19s');
      await tap(tester, 'APPLY');
      final seat = state.team1Jammer;
      expect(seat.penaltyCount, 1);
      expect(seat.timeRemaining, const Duration(seconds: 1));
      expect(
        state.history.current!.trips.single.noteTexts,
        containsAll(['30s penalty removed', 'time adjusted +1s']),
      );
      // At 0:01 the card buzzes a release warning; let it finish.
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('APPLY leaves a seat alone once its skater is released', (
      tester,
    ) async {
      final state = await openSheet(tester);
      await tap(tester, '+1s');
      state.clearSeat(state.team1Jammer);
      await tap(tester, 'APPLY');
      expect(state.team1Jammer.isEmpty, isTrue);
      expect(state.team1Jammer.timeRemaining, Duration.zero);
    });
  });

  testWidgets('released jammer card shows how long they sat after a swap', (
    tester,
  ) async {
    final state = _swappedState();
    state.clearSeat(state.team1Jammer);

    await tester.pumpWidget(_jammerCard(state, 1));

    expect(find.text('SAT 0:10'), findsOneWidget);
    expect(find.text('NEW PENALTY'), findsNothing);
    expect(find.text('SWAP TIME'), findsNothing);
  });

  testWidgets('second jammer card has no swap note', (tester) async {
    await tester.pumpWidget(_jammerCard(_swappedState(), 2));

    expect(find.textContaining('SAT'), findsNothing);
  });

  testWidgets('both jammer cards say why each jammer is sitting', (
    tester,
  ) async {
    final state = _bothSittingState();

    await tester.pumpWidget(_jammerCard(state, 1));
    expect(find.text('NEW PENALTY'), findsOneWidget);
    expect(find.text('SWAP TIME'), findsNothing);

    await tester.pumpWidget(_jammerCard(state, 2));
    expect(find.text('SWAP TIME'), findsOneWidget);
    expect(find.text('NEW PENALTY'), findsNothing);
    // Swapping seats on the same card fires a stand haptic; let it finish.
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('jammers-only screen shows a banner when both are sitting', (
    tester,
  ) async {
    final state = _bothSittingState();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          home: TimerViewHost(engine: LocalPenaltyEngine(state)),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('NO SWAP — BOTH JAMMERS SERVE'), findsOneWidget);
    expect(find.text('#20 OUT FIRST IN 0:10'), findsOneWidget);

    state.tick(const Duration(seconds: 4));
    await tester.pump();
    expect(find.text('#20 OUT FIRST IN 0:06'), findsOneWidget);

    state.tick(const Duration(seconds: 6)); // T2 finishes serving.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('NO SWAP'), findsNothing);
  });

  testWidgets('cards show a swap waiting for the jam, then apply it', (
    tester,
  ) async {
    final state = _pendingSwapState();

    await tester.pumpWidget(_jammerCard(state, 2));
    expect(find.text('0:12'), findsOneWidget);
    expect(find.text('PAUSED'), findsOneWidget);
    expect(find.text('SWAP AT JAM START'), findsOneWidget);

    await tester.pumpWidget(_jammerCard(state, 1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('STAND'), findsOneWidget);
    expect(find.text('OUT AT JAM START'), findsOneWidget);
    expect(find.text('RELEASE'), findsNothing);

    // They can't leave until the jam starts, so a tap doesn't release them.
    await tester.tap(find.byType(SeatCard));
    await tester.pump();
    expect(state.team1Jammer.isOccupied, isTrue);
    expect(find.text('STAND'), findsOneWidget);

    state.onJamStart();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('RELEASE'), findsOneWidget);
    expect(find.text('OUT AT JAM START'), findsNothing);
    expect(find.text('SAT 0:12'), findsOneWidget);

    // Now a tap releases them.
    await tester.tap(find.byType(SeatCard));
    await tester.pump();
    expect(state.team1Jammer.isEmpty, isTrue);
  });

  for (final size in const [Size(360, 740), Size(844, 390), Size(667, 375)]) {
    testWidgets('jammers-only screen announces a waiting swap at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final state = _pendingSwapState();

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            home: TimerViewHost(engine: LocalPenaltyEngine(state)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('JAMMER SWAP AT JAM START'), findsOneWidget);
      expect(find.text('#10 STAND NOW, OUT AT JAM START'), findsOneWidget);
      expect(find.text('#20 SERVES 0:12'), findsOneWidget);
      expect(find.textContaining('NO SWAP'), findsNothing);

      state.onJamStart();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('JAM START'), findsNothing);
      expect(find.textContaining('NO SWAP'), findsNothing);
      expect(find.text('RELEASE'), findsOneWidget);

      state.clearSeat(state.team1Jammer); // stops the release vibration
      await tester.pump();
    });
  }

  testWidgets(
    'entering a number on an open card presets it without starting a timer',
    (tester) async {
      final state = makeState()..onJamStart();
      final seat = state.team1Blocker1;

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 300,
                child: SeatCard(seat: seat),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('#?'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(find.byType(TextField), '7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 500));

      state.tick(const Duration(seconds: 3));
      await tester.pump();

      expect(find.text('#7'), findsOneWidget);
      expect(find.text('OPEN'), findsOneWidget);
      expect(find.text('RELEASE'), findsNothing);
      expect(seat.isEmpty, isTrue);
      expect(seat.overtime, Duration.zero);

      await tester.tap(find.text('OPEN'));
      await tester.pump();

      expect(seat.skaterNumber, '7');
      expect(seat.isRunning, isTrue);
      expect(find.text('SEATED'), findsOneWidget);
    },
  );

  testWidgets('open jammer card shows the scoreboard jammer number', (
    tester,
  ) async {
    final state = makeState();
    await tester.pumpWidget(_jammerCard(state, 1));
    expect(find.text('#?'), findsOneWidget);

    state.updateRoster(1, '17', 'uuid-j1');
    state.updateSkaterRole(1, 'uuid-j1', 'Jammer');
    await tester.pump();

    expect(find.text('#17'), findsOneWidget);
    expect(find.text('OPEN'), findsOneWidget);
    expect(state.team1Jammer.isRunning, isFalse);
  });

  testWidgets('number picker follows scoreboard lineup updates while open', (
    tester,
  ) async {
    final state = makeState()
      ..setConnectionStatus(ConnectionStatus.connected)
      ..updateRoster(1, '21', 'uuid-21')
      ..updateRoster(1, '43', 'uuid-43')
      ..updatePosition(1, 'Jammer', '21');
    await tester.pumpWidget(_jammerCard(state, 1));
    await tester.tap(find.text('#?'));
    await tester.pump(const Duration(milliseconds: 500));

    BoxDecoration chip(String n) =>
        tester
                .widget<Container>(
                  find
                      .ancestor(
                        of: find.text('#$n').last,
                        matching: find.byType(Container),
                      )
                      .first,
                )
                .decoration
            as BoxDecoration;
    expect(chip('43').border, Border.all(color: Colors.white24));

    state.updatePosition(1, 'Blocker1', '43');
    await tester.pump(const Duration(milliseconds: 500));
    expect(chip('43').border, Border.all(color: Colors.blue.shade700));

    state.updatePosition(1, 'Blocker1', '');
    await tester.pump(const Duration(milliseconds: 500));
    expect(chip('43').border, Border.all(color: Colors.white24));
  });

  testWidgets('shows the team color and a readable team name', (tester) async {
    const yellow = Color(0xFFFFEB3B);
    // The operator's white on yellow would be unreadable.
    final state = makeState()
      ..updateTeam(1, name: 'G3 - Yellow')
      ..updateTeam(2, name: 'G3 - Coal')
      ..updateTeamColor(1, 'operator', 'fg', Colors.white)
      ..updateTeamColor(1, 'operator', 'bg', yellow);
    await tester.pumpWidget(_jammerCard(state, 1));

    final card = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer).first,
    );
    expect((card.decoration! as BoxDecoration).color, yellow);
    expect(tester.widget<Text>(find.text('Yellow')).style!.color, Colors.black);
  });

  for (final size in const [Size(140, 90), Size(150, 112), Size(186, 146)]) {
    testWidgets('a full card fits in ${size.width}x${size.height}', (
      tester,
    ) async {
      final state = _bothSittingState()
        ..updateTeam(1, name: 'A Very Long Team Name That Keeps Going');
      state.addPenaltyToSeat(state.team1Jammer);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            home: Center(
              child: SizedBox.fromSize(
                size: size,
                child: Material(
                  child: SeatCard(seat: state.team1Jammer, penaltyOnLeft: true),
                ),
              ),
            ),
          ),
        ),
      );
      // An overflow would be reported as an exception.
      expect(tester.takeException(), isNull);
      expect(find.text('−30'), findsOneWidget);
    });
  }
}
