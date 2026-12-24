import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/screens/box_timer/timer_view_switcher.dart';

void main() {
  group('orderedTimerViews', () {
    test('lists the current full-team view with the closest alternatives', () {
      final state = PenaltyBoxState(role: AppRole.team2Full);

      expect(orderedTimerViews(state), [
        AppRole.team1Full,
        AppRole.team2Full,
        AppRole.team2BlockersOnly,
        AppRole.team1BlockersOnly,
        AppRole.pbm,
        AppRole.solo,
      ]);
    });

    test('lists the current blockers view with the closest alternatives', () {
      final state = PenaltyBoxState(role: AppRole.team1BlockersOnly);

      expect(orderedTimerViews(state), [
        AppRole.team1BlockersOnly,
        AppRole.team2BlockersOnly,
        AppRole.team1Full,
        AppRole.team2Full,
        AppRole.pbm,
        AppRole.solo,
      ]);
    });

    test('puts the closest alternatives first for a full-team view', () {
      final state = PenaltyBoxState(role: AppRole.team1Full);

      expect(orderedTimerViews(state), [
        AppRole.team1Full,
        AppRole.team2Full,
        AppRole.team1BlockersOnly,
        AppRole.team2BlockersOnly,
        AppRole.pbm,
        AppRole.solo,
      ]);
    });

    test('keeps specialist views last when starting from all players', () {
      final state = PenaltyBoxState(role: AppRole.solo);

      expect(orderedTimerViews(state), [
        AppRole.team1Full,
        AppRole.team2Full,
        AppRole.team1BlockersOnly,
        AppRole.team2BlockersOnly,
        AppRole.pbm,
        AppRole.solo,
      ]);
    });
  });

  testWidgets('the menu marks the current view and can pick it again', (
    tester,
  ) async {
    final state = PenaltyBoxState(role: AppRole.team1Full);
    final picked = <AppRole>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TimerViewSwitcher(state: state, onSelected: picked.add),
        ),
      ),
    );
    await tester.tap(find.byType(TimerViewSwitcher));
    await tester.pumpAndSettle();

    final current = find.widgetWithText(ListTile, 'Salt · Full team');
    expect(current, findsOneWidget);
    expect(
      find.descendant(
        of: current,
        matching: find.byIcon(Icons.visibility_outlined),
      ),
      findsOneWidget,
    );
    final other = find.widgetWithText(ListTile, 'Pepper · Full team');
    expect(
      find.descendant(
        of: other,
        matching: find.byIcon(Icons.visibility_outlined),
      ),
      findsNothing,
    );

    // Picking the view already showing just closes the menu.
    await tester.tap(current);
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(picked, isEmpty);
  });

  group('team colors', () {
    const red = Color(0xFFE53935);

    Future<PenaltyBoxState> openMenu(
      WidgetTester tester, {
      Color? background,
    }) async {
      final state = PenaltyBoxState(role: AppRole.solo)
        ..updateTeamColor(1, 'operator', 'fg', red)
        ..updateTeamColor(1, 'operator', 'bg', background);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TimerViewSwitcher(state: state, onSelected: (_) {}),
          ),
        ),
      );
      await tester.tap(find.byType(TimerViewSwitcher));
      await tester.pumpAndSettle();
      return state;
    }

    testWidgets('a team with two colors can switch between them', (
      tester,
    ) async {
      final state = await openMenu(tester, background: Colors.black);
      expect(state.jerseyColor(1), Colors.black);

      // Only team 1 has a second color to switch to.
      final button = find.text('Switch color');
      expect(button, findsOneWidget);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(state.jerseyColor(1), red);
    });

    testWidgets('are left out when there is nothing to switch', (tester) async {
      await openMenu(tester);
      expect(find.text('TEAM COLORS'), findsNothing);
    });
  });
}
