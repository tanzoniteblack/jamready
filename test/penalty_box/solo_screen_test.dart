import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/screens/box_timer/solo_screen.dart';
import 'package:jam_ready/screens/box_timer/team_sides_header.dart';
import 'package:jam_ready/services/local_penalty_engine.dart';
import 'package:jam_ready/widgets/seat_card.dart';

import 'test_helpers.dart';

void main() {
  testWidgets('swap button moves team names and seat cards to the other side', (
    tester,
  ) async {
    final state = makeState(role: AppRole.solo);
    final engine = LocalPenaltyEngine(state);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(home: SoloScreen(engine: engine)),
      ),
    );

    double x(Finder finder) => tester.getCenter(finder).dx;
    Finder seatCard(String id) => find.byWidgetPredicate(
      (widget) => widget is SeatCard && widget.seat.id == id,
    );
    bool? penaltyOnLeft(String id) =>
        tester.widget<SeatCard>(seatCard(id)).penaltyOnLeft;

    // The cards show the names too.
    Finder headerName(String name) => find.descendant(
      of: find.byType(TeamSidesHeader),
      matching: find.text(name),
    );
    final team1Name = headerName(state.team1.name);
    final team2Name = headerName(state.team2.name);

    expect(x(team1Name), lessThan(x(team2Name)));
    expect(x(seatCard('t1j')), lessThan(x(seatCard('t2j'))));
    expect(x(seatCard('t1b3')), lessThan(x(seatCard('t2b3'))));
    expect(penaltyOnLeft('t1j'), isFalse);
    expect(penaltyOnLeft('t2j'), isTrue);

    await tester.tap(find.byTooltip('Swap sides'));
    await tester.pump();

    expect(state.sidesSwapped, isTrue);
    expect(x(team1Name), greaterThan(x(team2Name)));
    expect(x(seatCard('t1j')), greaterThan(x(seatCard('t2j'))));
    expect(x(seatCard('t1b3')), greaterThan(x(seatCard('t2b3'))));
    expect(penaltyOnLeft('t1j'), isTrue);
    expect(penaltyOnLeft('t2j'), isFalse);

    await tester.tap(find.byTooltip('Swap sides'));
    await tester.pump();

    expect(x(team1Name), lessThan(x(team2Name)));
    expect(x(seatCard('t1j')), lessThan(x(seatCard('t2j'))));
  });
}
