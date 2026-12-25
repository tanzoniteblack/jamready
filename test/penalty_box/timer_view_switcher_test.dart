import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/screens/box_timer/team_color_picker.dart';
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

  testWidgets('a team color can be picked here and put back', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 850)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = PenaltyBoxState(role: AppRole.solo)
      ..setConnectionStatus(ConnectionStatus.connected)
      ..updateTeamColor(1, 'operator', 'bg', Colors.black);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TimerViewSwitcher(state: state, onSelected: (_) {}),
        ),
      ),
    );
    await tester.tap(find.byType(TimerViewSwitcher));
    await tester.pumpAndSettle();

    Future<void> openPicker() async {
      final team = find.widgetWithText(ListTile, 'Salt');
      await tester.ensureVisible(team);
      await tester.pumpAndSettle();
      // Beside the pencil, at the very edge of the menu.
      final menu = tester.getRect(find.byType(BottomSheet));
      await tester.tapAt(Offset(menu.right - 4, tester.getCenter(team).dy));
      await tester.pumpAndSettle();
      expect(find.byType(TeamColorPickerDialog), findsOneWidget);
    }

    final white = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration! as BoxDecoration).shape == BoxShape.circle &&
          (w.decoration! as BoxDecoration).color == Colors.white,
    );
    final useScoreboard = find.text('Use scoreboard color');

    await openPicker();
    expect(useScoreboard, findsNothing);
    await tester.tap(white);
    await tester.pumpAndSettle();
    expect(state.jerseyColor(1), Colors.white);
    expect(find.text('Set on this device'), findsOneWidget);

    await openPicker();
    await tester.tap(useScoreboard);
    await tester.pumpAndSettle();
    expect(state.jerseyColor(1), Colors.black);
    expect(find.text('Set on this device'), findsNothing);
  });
}
