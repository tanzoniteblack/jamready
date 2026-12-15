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
    state.addKnownNumber(1, number);
    state.addKnownNumber(2, number);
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
