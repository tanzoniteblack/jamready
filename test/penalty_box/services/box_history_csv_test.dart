import 'package:flutter_test/flutter_test.dart';

import 'package:jam_ready/models/box_trip.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/services/box_history_csv.dart';

void main() {
  final at = DateTime(2026, 12, 20, 19, 5, 9);

  BoxHistoryGame game(String team1, List<BoxTrip> trips) => BoxHistoryGame(
    id: 'a',
    startedAt: at,
    isRemote: true,
    teams: {
      1: (name: team1, color: 0, glow: 0),
      2: (name: 'Pepper', color: 0, glow: 0),
    },
    trips: trips,
  );
  List<String> lines(BoxHistoryGame g) => boxHistoryCsv(g).split('\r\n');

  test('one row per trip, oldest first, with blanks for unknowns', () {
    final rows = lines(
      game('Salt', [
        BoxTrip(
          teamIndex: 1,
          inAt: at,
          number: '07',
          position: SkaterPosition.jammer,
          penalties: 2,
          betweenJams: true,
          jam: (period: 1, jam: 7),
          inClock: const Duration(minutes: 12, seconds: 34),
          outAt: at.add(const Duration(minutes: 1)),
          outClock: const Duration(minutes: 11, seconds: 34),
          outJam: (period: 1, jam: 8),
          early: const Duration(seconds: 4),
        ),
        BoxTrip(teamIndex: 2, inAt: at, position: SkaterPosition.blocker),
      ]),
    );
    expect(
      rows[0],
      'Date,Period,Jam,Between jams,Team,Number,Position,In,Out,Out period,'
      'Out jam,Period clock in,Period clock out,Penalties,'
      'Cumulative penalties (unofficial),Notes',
    );
    expect(
      rows[1],
      '2026-12-20,1,7,X,Salt,07,J,19:05:09,19:06:09,1,8,12:34,11:34,2,2,'
      '2 penalties; released 0:04 early',
    );
    expect(rows[2], '2026-12-20,,,,Pepper,#?,B,19:05:09,,,,,,1,,');
    expect(rows[3], isEmpty);
  });

  test('quotes team names and defuses formulas', () {
    String teamField(String name) => boxHistoryCsv(
      game(name, [
        BoxTrip(teamIndex: 1, inAt: at, position: SkaterPosition.blocker),
      ]),
    ).split('\r\n')[1].replaceFirst('2026-12-20,,,,', '');

    expect(teamField('A, "B"'), startsWith('"A, ""B""",'));
    expect(teamField('=1+1'), startsWith("'=1+1,"));
    expect(teamField('@x,y'), startsWith('"\'@x,y",'));
  });

  test('file names are safe', () {
    expect(
      boxHistoryFileName(game('Salt', [])),
      'jambox-salt-vs-pepper-2026-12-20.csv',
    );
    expect(
      boxHistoryFileName(game('../Å/B: "C"', [])),
      'jambox-å-b-c-vs-pepper-2026-12-20.csv',
    );
  });
}
