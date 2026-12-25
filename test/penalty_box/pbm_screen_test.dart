import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/screens/box_timer/jam_status_bar.dart';
import 'package:jam_ready/screens/box_timer/pbm_screen.dart';
import 'package:jam_ready/screens/box_timer/team_sides_header.dart';
import 'package:jam_ready/services/local_penalty_engine.dart';
import 'package:jam_ready/widgets/seat_card.dart';

import 'test_helpers.dart';

void main() {
  Future<PenaltyBoxState> pumpPbm(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = makeState(role: AppRole.pbm);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(home: PbmScreen(engine: LocalPenaltyEngine(state))),
      ),
    );
    return state;
  }

  Finder seatCard(String id) => find.byWidgetPredicate(
    (widget) => widget is SeatCard && widget.seat.id == id,
  );
  final statusBarInAppBar = find.descendant(
    of: find.byType(AppBar),
    matching: find.byType(JamStatusBar),
  );

  testWidgets('landscape puts the jam status bar in the app bar', (
    tester,
  ) async {
    await pumpPbm(tester, const Size(844, 390));

    expect(statusBarInAppBar, findsOneWidget);
    expect(find.byType(JamStatusBar), findsOneWidget);
    // Nothing sits to the right of the pause/resume button.
    final signalsRight = tester
        .getTopRight(find.byTooltip('Penalty box signals'))
        .dx;
    expect(
      signalsRight,
      lessThan(tester.getTopLeft(find.byType(JamStatusBar)).dx),
    );
    // Offline timers start paused, so the bar offers RESUME ALL.
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('RESUME ALL').hitTestable(),
      ),
      findsOneWidget,
    );
  });

  testWidgets('portrait keeps the jam status bar below the app bar', (
    tester,
  ) async {
    await pumpPbm(tester, const Size(390, 844));

    expect(find.byType(JamStatusBar), findsOneWidget);
    expect(statusBarInAppBar, findsNothing);
  });

  testWidgets('swap button moves each jammer card to the other side', (
    tester,
  ) async {
    final state = await pumpPbm(tester, const Size(844, 390));
    double x(Finder finder) => tester.getCenter(finder).dx;
    // The cards show the names too.
    Finder headerName(String name) => find.descendant(
      of: find.byType(TeamSidesHeader),
      matching: find.text(name),
    );

    expect(
      x(headerName(state.team1.name)),
      lessThan(x(headerName(state.team2.name))),
    );
    expect(x(seatCard('t1j')), lessThan(x(seatCard('t2j'))));

    await tester.tap(find.byTooltip('Swap sides'));
    await tester.pump();

    expect(
      x(headerName(state.team1.name)),
      greaterThan(x(headerName(state.team2.name))),
    );
    expect(x(seatCard('t1j')), greaterThan(x(seatCard('t2j'))));
  });

  testWidgets('portrait stacks the left-side team on top', (tester) async {
    final state = await pumpPbm(tester, const Size(390, 844));
    double y(Finder finder) => tester.getCenter(finder).dy;

    expect(y(seatCard('t1j')), lessThan(y(seatCard('t2j'))));

    state.swapSides();
    await tester.pump();

    expect(y(seatCard('t2j')), lessThan(y(seatCard('t1j'))));
  });
}
