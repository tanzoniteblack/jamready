/// Drives the app through its key screens for App Store and website
/// screenshots. It does not capture images itself: at each screen it prints a
/// `SCREENSHOT:<name>` marker and holds still, and `scripts/screenshots.sh`
/// grabs the simulator screen (status bar included) when it sees the marker.
///
/// Run it through the script, not on its own:
///   scripts/screenshots.sh
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';

import 'package:jam_ready/main.dart';
import 'package:jam_ready/models/box_trip.dart';
import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/scoreboard_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/screens/box_timer/timer_view_host.dart';
import 'package:jam_ready/screens/jam_timer_screen.dart';
import 'package:jam_ready/widgets/jam_controls.dart';

import 'utilities/common_helpers.dart';

/// How long each screen holds still for the host to take its screenshot.
const _hold = Duration(seconds: 3);

Future<void> _settle(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 600));

/// Signals the host script and keeps frames coming while it captures.
Future<void> _snap(WidgetTester tester, String name) async {
  await _settle(tester);
  // ignore: avoid_print
  print('SCREENSHOT:$name');
  final end = DateTime.now().add(_hold);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tapButton(tester, find.text(text).first);
  await _settle(tester);
}

Future<void> _back(WidgetTester tester) async {
  await tester.pageBack();
  await _settle(tester);
}

const _minute = 60 * 1000;

Future<void> _jamTimerScreens(WidgetTester tester) async {
  await _tapText(tester, 'Jam Timer Operator');

  // Connection screen, with a scoreboard address filled in.
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Host / IP Address'),
    '192.168.1.50',
  );
  await tester.enterText(find.widgetWithText(TextFormField, 'Port'), '8000');
  FocusManager.instance.primaryFocus?.unfocus();
  await _snap(tester, '02-scoreboard-connection');

  await _tapText(tester, 'START LOCAL GAME');
  await _tapText(tester, 'START GAME');

  final engine = tester
      .widget<JamTimerScreen>(find.byType(JamTimerScreen))
      .engine!;
  final state = scoreboardState(tester);

  // Play a few jams so the screen reads like a game in progress.
  await swipeToStartLineup(tester);
  await validateActiveDisplay(tester, ActiveDisplay.lineup);
  for (var jam = 0; jam < 4; jam++) {
    engine.startJam();
    await tester.pump(const Duration(milliseconds: 100));
    engine.stopJam();
    await tester.pump(const Duration(milliseconds: 100));
  }
  engine.setClockTime('Period', 21 * _minute + 40 * 1000);

  // Jam in progress.
  engine.startJam();
  engine.setClockTime('Jam', 1 * _minute + 56 * 1000);
  await validateActiveDisplay(tester, ActiveDisplay.jam);
  await tester.pump(JamControls.cooldownDuration);
  await _snap(tester, '03-jam');

  // Lineup with the warning colour: 20-25 seconds into a 30 second lineup.
  engine.stopJam();
  await validateActiveDisplay(tester, ActiveDisplay.lineup);
  engine.setClockTime('Lineup', 19 * 1000);
  await tester.pump(JamControls.cooldownDuration);
  await _snap(tester, '04-lineup-warning');

  // Team timeout.
  engine.startTimeout();
  engine.setTimeoutOwner('1');
  await validateActiveDisplay(tester, ActiveDisplay.timeout);
  engine.setClockTime('Timeout', 18 * 1000);
  await _snap(tester, '05-timeout');

  // Jam timer signals reference.
  await tester.tap(find.byTooltip('Jam timer signals'));
  await _settle(tester);
  await _snap(tester, '06-jam-timer-signals');
  await _back(tester);

  expect(state.clocks['Timeout']!.running, isTrue);

  // Leave the game: home ends it and opens the jam timer home, then back.
  await tester.tap(find.byIcon(Icons.home_rounded));
  await _settle(tester);
  await _tapText(tester, 'END GAME');
  await _back(tester);
}

Future<void> _jamBoxScreens(WidgetTester tester) async {
  await _tapText(tester, 'Penalty Box');
  await _tapText(tester, 'START OFFLINE');
  await _snap(tester, '07-jambox-setup');

  // Full team view for the first team.
  final fullTeam = find.ancestor(
    of: find.text('Full team'),
    matching: find.byType(Material),
  );
  await tester.ensureVisible(fullTeam.first);
  await tester.tap(
    find
        .descendant(of: fullTeam.first, matching: find.byType(OutlinedButton))
        .first,
  );
  await _settle(tester);

  final state = tester
      .widget<TimerViewHost>(find.byType(TimerViewHost))
      .engine
      .state;

  for (final number in ['7', '12', '23', '31', '44', '58', '86', '99']) {
    state.addTypedNumber(1, number);
    state.addTypedNumber(2, number);
  }
  state.seatSkater(
    seat: state.team1Jammer,
    number: '23',
    position: SkaterPosition.jammer,
  );
  state.seatSkater(
    seat: state.team1Blocker1,
    number: '86',
    position: SkaterPosition.blocker,
    penaltyCount: 2,
  );
  state.seatSkater(
    seat: state.team1Blocker2,
    number: '12',
    position: SkaterPosition.blocker,
  );
  // One seat close to standing, one with time still to serve.
  state.adjustTime(state.team1Jammer, const Duration(seconds: -4));
  state.adjustTime(state.team1Blocker2, const Duration(seconds: -19));
  await _snap(tester, '08-jambox');

  // Number picker on the open seat.
  await tester.tap(find.text('#?').last);
  await _settle(tester);
  await _snap(tester, '09-jambox-number-picker');
  await tester.tapAt(const Offset(10, 10));
  await _settle(tester);

  // Every seat, with both teams in their own colors.
  state.updateTeam(1, name: 'Teal', color: const Color(0xFF26A69A));
  state.updateTeam(2, name: 'Pink', color: const Color(0xFFEC407A));
  state.setTimerView(AppRole.solo);
  state.seatSkater(
    seat: state.team2Blocker1,
    number: '7',
    position: SkaterPosition.blocker,
    penaltyCount: 2,
  );
  state.seatSkater(
    seat: state.team2Blocker2,
    number: '44',
    position: SkaterPosition.blocker,
  );
  state.adjustTime(state.team2Blocker1, const Duration(seconds: -13));
  state.adjustTime(state.team2Blocker2, const Duration(seconds: -21));
  await _snap(tester, '10-jambox-team-colors');

  // Box history, for a scoreboard game so it has jam numbers.
  state.history.restore([_sampleHistoryGame(state)]);
  await tester.tap(find.byTooltip('Box history'));
  await _settle(tester);
  await tester.tap(find.byTooltip('Choose game'));
  await _settle(tester);
  // The sample game starts at 9:02; the live one has the same teams.
  await tester.tap(find.textContaining(', 9:02 ').last);
  await _settle(tester);
  await _snap(tester, '11-jambox-history');
  await _back(tester);
}

/// A game played against a scoreboard: late in the second period, with a
/// jammer swap, a skater who sat between jams, and one without a number.
BoxHistoryGame _sampleHistoryGame(PenaltyBoxState state) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day, 9, 2);
  DateTime at(int minute, int second) =>
      start.add(Duration(minutes: minute, seconds: second));
  Duration clock(int minute, int second) =>
      Duration(minutes: minute, seconds: second);
  BoxTrip trip(
    int team,
    String number,
    SkaterPosition position, {
    required int jam,
    required DateTime inAt,
    required Duration inClock,
    required DateTime outAt,
    required Duration outClock,
    int penalties = 1,
    bool betweenJams = false,
    List<TripNote> notes = const [],
    Duration early = Duration.zero,
  }) => BoxTrip(
    teamIndex: team,
    number: number,
    position: position,
    jam: (period: 2, jam: jam),
    inAt: inAt,
    inClock: inClock,
    outAt: outAt,
    outClock: outClock,
    outJam: (period: 2, jam: jam),
    penalties: penalties,
    betweenJams: betweenJams,
    notes: [...notes],
    early: early,
  );

  const j = SkaterPosition.jammer;
  const b = SkaterPosition.blocker;
  return BoxHistoryGame(
    id: 'screenshot-sample',
    crgGameId: 'screenshot-sample',
    startedAt: start,
    isRemote: true,
    teams: {
      for (final t in [state.team1, state.team2])
        t.index: (
          name: t.name,
          color: state.jerseyColor(t.index).toARGB32(),
          glow: t.glowColor.toARGB32(),
        ),
    },
    trips: [
      trip(
        1,
        '86',
        b,
        jam: 4,
        inAt: at(0, 12),
        inClock: clock(9, 41),
        outAt: at(0, 44),
        outClock: clock(9, 9),
      ),
      trip(
        2,
        '7',
        b,
        jam: 4,
        inAt: at(0, 30),
        inClock: clock(9, 23),
        outAt: at(1, 34),
        outClock: clock(8, 19),
        penalties: 2,
        notes: const [TripNote(TripNoteKind.penaltyAdded)],
      ),
      trip(
        1,
        '23',
        j,
        jam: 5,
        inAt: at(2, 5),
        inClock: clock(7, 48),
        outAt: at(2, 19),
        outClock: clock(7, 34),
        notes: [TripNote(TripNoteKind.swapReleased, clock(0, 14))],
      ),
      trip(
        2,
        '44',
        j,
        jam: 5,
        inAt: at(2, 19),
        inClock: clock(7, 34),
        outAt: at(2, 34),
        outClock: clock(7, 19),
        notes: [TripNote(TripNoteKind.swapOwes, clock(0, 14))],
      ),
      trip(
        1,
        '86',
        b,
        jam: 6,
        inAt: at(3, 2),
        inClock: clock(6, 51),
        outAt: at(4, 8),
        outClock: clock(6, 15),
        betweenJams: true,
      ),
      trip(
        2,
        '?',
        b,
        jam: 7,
        inAt: at(5, 40),
        inClock: clock(5, 12),
        outAt: at(6, 1),
        outClock: clock(4, 51),
        early: clock(0, 9),
      ),
    ],
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('app store screenshots', (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider(create: (_) => ScoreboardState())],
        child: const MyApp(),
      ),
    );
    await _settle(tester);
    await _snap(tester, '01-home');

    await _jamTimerScreens(tester);
    await _jamBoxScreens(tester);
  });
}
