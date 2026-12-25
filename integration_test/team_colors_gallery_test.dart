/// Shows the penalty box screens with easy and awkward team color choices, to
/// judge the seat card design by eye. Like `screenshots_test.dart` it prints a
/// `SCREENSHOT:<name>` marker at each screen and holds still for the host.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';

import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/screens/box_timer/timer_view_host.dart';
import 'package:jam_ready/screens/box_timer/timer_view_switcher.dart';
import 'package:jam_ready/services/penalty_engine.dart';

const _hold = Duration(milliseconds: 1500);

/// Only scenes whose name matches, e.g. `--dart-define=SCENES='^(03|12)'`.
const _filter = String.fromEnvironment('SCENES');

/// A connected scoreboard that never changes, so every timer stays put.
class _StillEngine extends PenaltyEngine {
  @override
  final PenaltyBoxState state;

  _StillEngine(this.state);

  @override
  bool get isLocal => false;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  void toggleJam() {}
  @override
  Future<void> reconnect() async {}
  @override
  void reportPenalty({
    required int teamIndex,
    required String skaterNumber,
    required int periodNumber,
    required int jamNumber,
  }) {}
}

/// A team as entered on the scoreboard. Colors left out were never set there.
typedef _Team = ({String name, int? text, int? background, int? halo});

_Team _team(String name, {int? text, int? background, int? halo}) =>
    (name: name, text: text, background: background, halo: halo);

const _white = 0xFFFFFF;
const _black = 0x000000;

final _frost = _team('G3 - Frost', text: _white, halo: _black);
final _coal = _team('G3 - Coal', text: _black, halo: _white);
final _salt = _team('G2 - Tootsies - Salt', text: _black, background: _white);
final _pepper = _team(
  'G2 - Tootsies - Pepper',
  text: _white,
  background: _black,
);
final _red = _team('Red', text: _white, background: 0xD32F2F);
final _green = _team('Green', text: _white, background: 0x2E9E4F);
final _teal = _team('Teal', text: _black, background: 0x26A69A);
final _pink = _team('Pink', text: _white, background: 0xEC407A);
final _blackTeam = _team('Black', text: _white, background: _black);
final _navy = _team('Navy', text: _white, background: 0x0A1F44);
final _yellow = _team('Yellow', text: _white, background: 0xFFEB3B);
final _grey = _team('Grey', text: 0x9A9A9A, background: 0x808080);
final _redOnBlack = _team('Red', text: 0xE53935, background: _black);
final _blueOnBlack = _team('Blue', text: 0x2979FF, background: _black);

// Plays in gold, but the operator put gold text on a black background.
final _gold = _team('Gold', text: 0xFFC107, background: _black);
final _whiteTeam = _team('White', text: _black, background: _white);

PenaltyBoxState _state(AppRole role, _Team team1, _Team team2) {
  final state = PenaltyBoxState(role: AppRole.pbm)
    ..setTimerView(role)
    ..setConnectionStatus(ConnectionStatus.connected)
    ..setJamInfo(2, 8)
    ..onJamStart();
  for (final (index, team) in [(1, team1), (2, team2)]) {
    state.updateTeam(index, name: team.name);
    for (final (channel, rgb) in [
      ('fg', team.text),
      ('bg', team.background),
      ('glow', team.halo),
    ]) {
      if (rgb == null) continue;
      state.updateTeamColor(
        index,
        'operator',
        channel,
        Color(0xFF000000 | rgb),
      );
    }
  }
  return state;
}

void _seat(PenaltyBoxState state, SkaterSeat seat, String number, int left) {
  state.seatSkater(
    seat: seat,
    number: number,
    position: seat.position,
    penaltyCount: left > 30 ? 2 : 1,
  );
  state.adjustTime(seat, Duration(seconds: left) - seat.timeRemaining);
}

/// Both teams with a seat in each state: seated, stand, release and open.
PenaltyBoxState _busy(AppRole role, _Team team1, _Team team2) {
  final state = _state(role, team1, team2);
  _seat(state, state.team1Jammer, '361', 24);
  _seat(state, state.team1Blocker1, '86', 8);
  _seat(state, state.team1Blocker2, '12', 0);
  _seat(state, state.team2Blocker1, '20', 47);
  _seat(state, state.team2Blocker2, '7', 6);
  _seat(state, state.team2Blocker3, '404', 0);
  return state;
}

PenaltyBoxState _bothJammers(_Team team1, _Team team2) {
  final state = _state(AppRole.pbm, team1, team2);
  _seat(state, state.team1Jammer, '361', 18);
  state.onJamEnd();
  _seat(state, state.team2Jammer, '20', 30);
  return state;
}

/// Team 1's jammer was released by a swap and came straight back, so both sit.
PenaltyBoxState _noSwap(_Team team1, _Team team2) {
  final state = _state(AppRole.pbm, team1, team2);
  _seat(state, state.team1Jammer, '361', 18);
  _seat(state, state.team2Jammer, '20', 30);
  state.clearSeat(state.team1Jammer);
  _seat(state, state.team1Jammer, '11', 30);
  return state;
}

final _scenes = <String, PenaltyBoxState Function()>{
  '01-frost-coal-jammers': () => _state(AppRole.pbm, _frost, _coal),
  '02-salt-blockers': () => _state(AppRole.team1BlockersOnly, _salt, _pepper),
  '03-frost-coal-all': () => _busy(AppRole.solo, _frost, _coal),
  '04-coal-is-team-1': () => _state(AppRole.pbm, _coal, _frost),
  '05-red-green-all': () => _busy(AppRole.solo, _red, _green),
  '06-teal-pink-all': () => _busy(AppRole.solo, _teal, _pink),
  '07-black-navy-all': () => _busy(AppRole.solo, _blackTeam, _navy),
  '08-yellow-grey-all': () => _busy(AppRole.solo, _yellow, _grey),
  '09-both-black-background': () =>
      _busy(AppRole.solo, _redOnBlack, _blueOnBlack),
  '10-pink-both-jammers': () => _bothJammers(_pink, _teal),
  '11-red-full-team': () => _busy(AppRole.team1Full, _red, _green),
  '12-salt-pepper-long-names': () => _busy(AppRole.solo, _salt, _pepper),
  '13-wrong-color-menu': () => _busy(AppRole.solo, _gold, _whiteTeam),
  '14-wrong-color-fixed': () =>
      _busy(AppRole.solo, _gold, _whiteTeam)
        ..pickJerseyColor(1, Colors.amber.shade400),
  '18-frost-picker': () =>
      _state(AppRole.pbm, _frost, _coal)..pickJerseyColor(1, Colors.white),
  '15-pink-no-swap': () => _noSwap(_pink, _teal),
  '16-no-colors-set': () => _busy(AppRole.solo, _team('Black'), _team('White')),
  '17-one-color-set': () => _busy(AppRole.solo, _blackTeam, _team('White')),
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('team colors gallery', (tester) async {
    for (final MapEntry(key: name, value: build) in _scenes.entries) {
      if (!RegExp(_filter).hasMatch(name)) continue;
      final state = build();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          key: ValueKey(name),
          value: state,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: Brightness.dark,
              primarySwatch: Colors.blue,
              scaffoldBackgroundColor: const Color(0xFF0E0F12),
              useMaterial3: true,
            ),
            home: TimerViewHost(engine: _StillEngine(state)),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      for (final (suffix, target) in [
        (RegExp(r'-(menu|picker)$'), find.byType(TimerViewSwitcher)),
        (RegExp(r'-picker$'), find.text('Set on this device')),
      ]) {
        if (!suffix.hasMatch(name)) continue;
        await tester.tap(target);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }
      // ignore: avoid_print
      print('SCREENSHOT:$name');
      final end = DateTime.now().add(_hold);
      while (DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Dispose the cards so their release vibrations stop.
      await tester.pumpWidget(const SizedBox());
    }
  });
}
