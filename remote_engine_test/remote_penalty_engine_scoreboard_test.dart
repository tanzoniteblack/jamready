// Exercises RemotePenaltyEngine directly against a real CRG Scoreboard over
// WebSocket. This covers the mainline compatibility path where CRG supplies
// game state while JamBox maintains penalty-seat timers locally; it deliberately
// has no widget tree or emulator in the test loop.
import 'package:flutter/services.dart';
import 'package:allure_flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/services/remote_penalty_engine.dart';
import 'package:jam_ready/styles/team_colors.dart';

import 'utilities/remote_engine_test_helpers.dart';
import 'utilities/scoreboard_operator_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (ByteData? message) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
  });

  final host = scoreboardHost();
  final port = scoreboardPort();
  const jammerSkaterId = '11111111-2222-3333-4444-555555555555';
  const replacementJammerSkaterId = '66666666-7777-8888-9999-000000000000';

  late PenaltyBoxState state;
  late RemotePenaltyEngine engine;
  late ScoreboardOperatorClient operatorClient;

  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    state = PenaltyBoxState();
    engine = RemotePenaltyEngine(state);
    await engine.connect('ws://$host:$port');
    await waitUntil(
      () => state.connectionStatus == ConnectionStatus.connected,
      label: 'penalty engine connects to scoreboard server',
    );
    operatorClient = await ScoreboardOperatorClient.connect(
      operatorWsUri(host, port),
    );
  });

  tearDown(() async {
    await engine.dispose();
    await operatorClient.close();
  });

  test(
    'remote jam state controls locally tracked penalty-seat timers',
    () async {
      log('action: startNewGame');
      await operatorClient.startNewGame();
      await waitUntil(
        () => !state.jamRunning,
        label: 'remote game is between jams',
      );

      final blocker = state.team1Blocker1;
      state.seatSkater(
        seat: blocker,
        number: '42',
        position: SkaterPosition.blocker,
      );
      expect(blocker.isOccupied, isTrue);
      expect(blocker.isRunning, isFalse);

      log('action: stopJam (start lineup)');
      await clockAction(operatorClient.stopJam);
      log('action: startJam');
      await clockAction(operatorClient.startJam);
      await waitUntil(
        () => state.jamRunning && blocker.isRunning,
        label: 'remote jam start starts the occupied penalty seat timer',
      );

      log('action: stopJam (end jam)');
      await clockAction(operatorClient.stopJam);
      await waitUntil(
        () => !state.jamRunning && !blocker.isRunning,
        label: 'remote jam end pauses the occupied penalty seat timer',
      );
    },
  );

  test('history gets jam numbers and the period clock', () async {
    log('action: startNewGame');
    await operatorClient.startNewGame();
    await waitUntil(
      () => !state.jamRunning && state.history.current == null,
      label: 'new game is between jams with no history',
    );
    await clockAction(operatorClient.stopJam);
    final seat = state.team1Blocker1;
    state.seatSkater(
      seat: seat,
      number: '42',
      position: SkaterPosition.blocker,
    );
    final trip = state.history.current!.trips.single;
    expect(trip.betweenJams, isTrue);
    expect(trip.jam, isNull);
    expect(trip.inClock, isNotNull);

    log('action: startJam');
    await clockAction(operatorClient.startJam);
    await waitUntil(
      () => trip.jam == (period: 1, jam: 1),
      label: 'the trip is listed under the jam that started',
    );
    await Future.delayed(const Duration(seconds: 5));
    state.clearSeat(seat);
    expect(trip.outClock, lessThan(trip.inClock!));
    expect(trip.outJam, (period: 1, jam: 1));
    await clockAction(operatorClient.stopJam);
  });

  test('team names use the operator name where there is one', () async {
    operatorClient.prepareTeam('Box - Salt', [], operatorName: 'Salt');
    operatorClient.prepareTeam('Box - Pepper', []);
    operatorClient.prepareTeam('Box - Sugar', []);
    Future<void> waitForNames(String team1, String team2) => waitUntil(
      () => state.team1.name == team1 && state.team2.name == team2,
      label: 'team names are $team1 and $team2',
    );

    await operatorClient.startNewGame(
      team1: 'Box - Salt',
      team2: 'Box - Pepper',
    );
    await waitForNames('Salt', 'Box - Pepper');

    log('action: start a game whose teams have the names swapped around');
    await operatorClient.startNewGame(
      team1: 'Box - Pepper',
      team2: 'Box - Salt',
    );
    await waitForNames('Box - Pepper', 'Salt');

    log('action: change to a game without operator names while disconnected');
    engine.disconnect();
    await operatorClient.startNewGame(
      team1: 'Box - Pepper',
      team2: 'Box - Sugar',
    );
    await engine.reconnect();
    await waitForNames('Box - Pepper', 'Box - Sugar');

    log('action: set and remove operator names during the game');
    // CRG saves these to the team too, so they affect its later games.
    const team = 'ScoreBoard.CurrentGame.Team';
    operatorClient.setValue('$team(1).AlternateName(operator)', 'Pepper');
    await waitForNames('Pepper', 'Box - Sugar');
    operatorClient.setValue('$team(1).AlternateName(operator)', null);
    await waitForNames('Box - Pepper', 'Box - Sugar');
  });

  test('team colors come from the best set the scoreboard has', () async {
    // The colors CRG's own screens use, least preferred first.
    const colors = {
      'scoreboard.glow': 0xFF111111,
      'scoreboard.bg': 0xFF222222,
      'operator.bg': 0xFF333333,
      'penalty.bg': 0xFF444444,
      'plt.bg': 0xFF555555,
    };
    Future<void> waitForColor(int color, String label) =>
        waitUntil(() => state.jerseyColor(1).toARGB32() == color, label: label);
    void setColor(String id, String? color) => operatorClient.setValue(
      'ScoreBoard.CurrentGame.Team(1).Color($id)',
      color,
    );

    log('action: startNewGame');
    await operatorClient.startNewGame();
    for (final MapEntry(key: id, value: color) in colors.entries) {
      log('action: set $id');
      setColor(id, '#${color.toRadixString(16).substring(2)}');
      await waitForColor(color, '$id is used');
    }

    log('action: remove every color');
    for (final id in colors.keys) {
      setColor(id, null);
    }
    await waitForColor(neutralTeamColor.toARGB32(), 'no color is left');
  });

  test('the number list only holds the current game', () async {
    // Skater IDs are unique per game, unlike the IDs reused by other tests.
    const firstId = 'cccccccc-1111-2222-3333-444444444444';
    const removedId = 'cccccccc-1111-2222-3333-555555555555';
    const secondId = 'cccccccc-1111-2222-3333-666666666666';

    log('action: startNewGame');
    await operatorClient.startNewGame();
    operatorClient.addSkater(1, firstId, '17');
    operatorClient.addSkater(1, removedId, '18');
    await waitUntil(
      () => state.knownNumbers(1).join(',') == '17,18',
      label: 'only the first game roster is listed',
    );
    operatorClient.setValue(
      'ScoreBoard.CurrentGame.Team(1).Skater($removedId)',
      null,
    );
    await waitUntil(
      () => state.knownNumbers(1).join(',') == '17',
      label: 'a skater removed from the roster leaves the list',
    );
    state.setSkaterNumber(state.team1Blocker1, '77');
    expect(state.knownNumbers(1), ['17', '77']);

    log('action: reconnect during the same game');
    await engine.reconnect();
    await waitUntil(
      () => state.connectionStatus == ConnectionStatus.connected,
      label: 'penalty engine reconnects',
    );
    await Future.delayed(const Duration(seconds: 1));
    expect(state.knownNumbers(1), ['17', '77']);

    log('action: startNewGame');
    await operatorClient.startNewGame();
    await waitUntil(
      () => state.knownNumbers(1).isEmpty,
      label: 'the new game clears the list',
    );
    operatorClient.addSkater(1, secondId, '42');
    await waitUntil(
      () => state.knownNumbers(1).join(',') == '42',
      label: 'only the second game roster is listed',
    );
  });

  Future<void> waitForNumbers(
    PenaltyBoxState state,
    int team,
    List<String> numbers,
  ) => waitUntil(
    () => state.knownNumbers(team).join(',') == numbers.join(','),
    label: 'team $team number list is $numbers',
  );

  test('back-to-back games between the same teams relist their rosters, '
      'without typed numbers', () async {
    operatorClient.prepareTeam('numbers-home', ['10', '11']);
    operatorClient.prepareTeam('numbers-away', ['20', '21']);

    for (var game = 1; game <= 2; game++) {
      log('action: startNewGame ($game)');
      await operatorClient.startNewGame(
        team1: 'numbers-home',
        team2: 'numbers-away',
      );
      await waitForNumbers(state, 1, ['10', '11']);
      await waitForNumbers(state, 2, ['20', '21']);

      state.setSkaterNumber(state.team1Blocker1, '77');
      state.setSkaterNumber(state.team2Blocker1, '88');
      expect(state.knownNumbers(1), ['10', '11', '77']);
      expect(state.knownNumbers(2), ['20', '21', '88']);
    }
  });

  test(
    'a game started while disconnected clears the list on reconnect',
    () async {
      operatorClient.prepareTeam('offline-one', ['10']);
      operatorClient.prepareTeam('offline-two', ['42']);
      await operatorClient.startNewGame(team1: 'offline-one');
      await waitForNumbers(state, 1, ['10']);
      state.setSkaterNumber(state.team1Blocker1, '77');

      log('action: disconnect, then startNewGame');
      engine.disconnect();
      await operatorClient.startNewGame(team1: 'offline-two');
      expect(
        state.knownNumbers(1),
        ['10', '77'],
        reason:
            'assumed to be the same game until the scoreboard says otherwise',
      );

      await engine.reconnect();
      await waitForNumbers(state, 1, ['42']);
    },
  );

  test('typed numbers survive an app restart only within their game', () async {
    operatorClient.prepareTeam('restart-team', ['10']);
    await operatorClient.startNewGame(team1: 'restart-team');
    await waitForNumbers(state, 1, ['10']);
    state.setSkaterNumber(state.team1Blocker1, '77');

    Future<void> restartApp() async {
      await engine.dispose();
      state = PenaltyBoxState();
      engine = RemotePenaltyEngine(state);
      await engine.connect('ws://$host:$port');
    }

    log('action: restart during the same game');
    await restartApp();
    await waitForNumbers(state, 1, ['10', '77']);

    log('action: restart into a new game');
    await engine.dispose();
    await operatorClient.startNewGame(team1: 'restart-team');
    await restartApp();
    await waitForNumbers(state, 1, ['10']);
  });

  test('flushing drops typed numbers but not the live roster', () async {
    operatorClient.prepareTeam('flush-team', ['10']);
    await operatorClient.startNewGame(team1: 'flush-team');
    await waitForNumbers(state, 1, ['10']);
    state.setSkaterNumber(state.team1Blocker1, '77');

    state.flushNumbers(1);
    expect(state.knownNumbers(1), ['10']);

    log('action: flush while disconnected, then reconnect');
    engine.disconnect();
    state.flushNumbers(1);
    expect(state.knownNumbers(1), isEmpty);
    await engine.reconnect();
    await waitForNumbers(state, 1, ['10']);
  });

  test('the jam clock running out leaves the penalty timers running', () async {
    log('action: startNewGame');
    await operatorClient.startNewGame();
    await waitUntil(
      () => !state.jamRunning,
      label: 'remote game is between jams',
    );

    final blocker = state.team1Blocker1;
    state.seatSkater(
      seat: blocker,
      number: '42',
      position: SkaterPosition.blocker,
    );

    log('action: stopJam (start lineup)');
    await clockAction(operatorClient.stopJam);
    log('action: startJam');
    await clockAction(operatorClient.startJam);
    await waitUntil(
      () => state.jamRunning && blocker.isRunning,
      label: 'remote jam start starts the occupied penalty seat timer',
    );

    // Without auto-end, CRG stops the jam clock at 2:00 but the jam goes on
    // until it is called.
    log('action: run the jam clock out');
    operatorClient.setValue('ScoreBoard.CurrentGame.Clock(Jam).Time', '500');
    await Future.delayed(const Duration(seconds: 2));
    expect(state.jamRunning, isTrue, reason: 'the jam has not been called');
    expect(blocker.isRunning, isTrue);

    log('action: stopJam (end jam)');
    await clockAction(operatorClient.stopJam);
    await waitUntil(
      () => !state.jamRunning && !blocker.isRunning,
      label: 'calling the jam pauses the occupied penalty seat timer',
    );
  });

  test(
    'setting the jammer on the scoreboard does not start a penalty timer',
    () async {
      log('action: startNewGame');
      await operatorClient.startNewGame();
      await waitUntil(
        () => !state.jamRunning,
        label: 'remote game is between jams',
      );

      log('action: add skater #17 to team 1 and set as jammer');
      operatorClient.addSkater(1, jammerSkaterId, '17');
      await waitUntil(
        () => state.lookupSkaterId(1, '17') == jammerSkaterId,
        label: 'roster skater #17 reaches the penalty engine',
      );
      operatorClient.setJammer(1, jammerSkaterId);
      // Nothing observable changes when the role is ignored correctly, so give
      // the Role update time to arrive before asserting on its absence.
      await Future.delayed(const Duration(seconds: 1));

      final jammer = state.team1Jammer;
      expect(jammer.isOccupied, isFalse, reason: 'no penalty was reported');
      expect(jammer.state, SeatState.empty);

      log('action: stopJam (start lineup)');
      await clockAction(operatorClient.stopJam);
      log('action: startJam');
      await clockAction(operatorClient.startJam);
      await waitUntil(
        () => state.jamRunning,
        label: 'remote jam start reaches the penalty engine',
      );
      await Future.delayed(const Duration(seconds: 1));

      expect(jammer.isOccupied, isFalse);
      expect(jammer.isRunning, isFalse);
      expect(jammer.timeRemaining, Duration.zero);

      // Starting the jammer's timer is what seats them, using the number the
      // scoreboard reported.
      state.startSeatAnonymously(jammer);
      expect(jammer.skaterNumber, '17');
      expect(jammer.isRunning, isTrue);
    },
  );

  test(
    'changing the scoreboard jammer does not affect a running jammer seat',
    () async {
      log('action: startNewGame');
      await operatorClient.startNewGame();
      await waitUntil(
        () => !state.jamRunning,
        label: 'remote game is between jams',
      );

      operatorClient.addSkater(1, jammerSkaterId, '17');
      operatorClient.addSkater(1, replacementJammerSkaterId, '23');
      await waitUntil(
        () =>
            state.lookupSkaterId(1, '17') != null &&
            state.lookupSkaterId(1, '23') != null,
        label: 'roster skaters reach the penalty engine',
      );
      operatorClient.setJammer(1, jammerSkaterId);
      await waitUntil(
        () => state.jammerNumber(1) == '17',
        label: 'scoreboard jammer #17 reaches the penalty engine',
      );

      log('action: stopJam (start lineup)');
      await clockAction(operatorClient.stopJam);
      log('action: startJam');
      await clockAction(operatorClient.startJam);
      await waitUntil(() => state.jamRunning, label: 'remote jam starts');

      final jammer = state.team1Jammer;
      state.startSeatAnonymously(jammer);
      expect(jammer.skaterNumber, '17');
      expect(jammer.isRunning, isTrue);

      log('action: replace jammer with #23');
      operatorClient.setJammer(1, replacementJammerSkaterId);
      await waitUntil(
        () => state.jammerNumber(1) == '23',
        label: 'replacement jammer #23 reaches the penalty engine',
      );

      expect(jammer.skaterNumber, '17');
      expect(jammer.isRunning, isTrue);
      expect(jammer.penaltyCount, 1);
      expect(jammer.unmatchedPenalties, 1);
      expect(jammer.position, SkaterPosition.jammer);
    },
  );

  // Entering a lineup is bookkeeping for the scoreboard: it must never start,
  // pause or release a penalty timer. The only effect on the box is that an
  // open jammer card shows the lineup's jammer number.
  test('setting a lineup leaves penalty timers alone and fills open jammer '
      'card numbers', () async {
    // Skater IDs are unique per game, unlike the IDs reused by other tests.
    String id(int n) =>
        'eeeeeeee-1111-2222-3333-${n.toString().padLeft(12, '0')}';
    final team1Lineup = {
      'Jammer': (id(1), '17'),
      'Pivot': (id(2), '3'),
      'Blocker1': (id(3), '4'),
      'Blocker2': (id(4), '5'),
      'Blocker3': (id(5), '6'),
    };
    final team2Lineup = {
      'Jammer': (id(11), '98'),
      'Pivot': (id(12), '30'),
      'Blocker1': (id(13), '40'),
    };
    final team2BoxedJammer = (id(10), '99');

    log('action: startNewGame');
    await operatorClient.startNewGame();
    await waitUntil(
      () => !state.jamRunning,
      label: 'remote game is between jams',
    );

    for (final (uuid, number) in team1Lineup.values) {
      operatorClient.addSkater(1, uuid, number);
    }
    for (final (uuid, number) in [...team2Lineup.values, team2BoxedJammer]) {
      operatorClient.addSkater(2, uuid, number);
    }
    await waitUntil(
      () =>
          team1Lineup.values.every(
            (s) => state.lookupSkaterId(1, s.$2) != null,
          ) &&
          team2Lineup.values.every(
            (s) => state.lookupSkaterId(2, s.$2) != null,
          ) &&
          state.lookupSkaterId(2, team2BoxedJammer.$2) != null,
      label: 'roster skaters reach the penalty engine',
    );
    operatorClient.setJammer(2, team2BoxedJammer.$1);
    await waitUntil(
      () => state.jammerNumber(2) == '99',
      label: 'team 2 jammer #99 reaches the penalty engine',
    );

    log('jam 1: put skaters in the box in every timer state');
    await clockAction(operatorClient.stopJam);
    await clockAction(operatorClient.startJam);
    await waitUntil(() => state.jamRunning, label: 'jam 1 starts');

    final running = state.team1Blocker1;
    final paused = state.team1Blocker2;
    final released = state.team2Blocker1;
    final boxedJammer = state.team2Jammer;
    state.seatSkater(
      seat: running,
      number: '42',
      position: SkaterPosition.blocker,
    );
    state.seatSkater(
      seat: paused,
      number: '43',
      position: SkaterPosition.blocker,
    );
    state.toggleSeatTimer(paused);
    state.seatSkater(
      seat: released,
      number: '44',
      position: SkaterPosition.blocker,
    );
    state.adjustTime(released, const Duration(seconds: -30));
    state.startSeatAnonymously(boxedJammer);
    expect(boxedJammer.skaterNumber, '99');
    expect(released.state, SeatState.done);
    operatorClient.setJammerInPenaltyBox(2, true);

    await clockAction(operatorClient.stopJam);
    await waitUntil(
      () => !state.jamRunning && state.seats.every((s) => !s.isRunning),
      label: 'jam 1 ends and pauses every seat',
    );

    snapshot(SkaterSeat s) => (
      number: s.skaterNumber,
      preset: s.presetNumber,
      running: s.isRunning,
      remaining: s.timeRemaining,
      overtime: s.overtime,
      penalties: s.penaltyCount,
      unmatched: s.unmatchedPenalties,
      state: s.state,
    );
    final before = state.seats.map(snapshot).toList();

    log('action: set both lineups for jam 2');
    team1Lineup.forEach((pos, s) => operatorClient.setPosition(1, pos, s.$1));
    team2Lineup.forEach((pos, s) => operatorClient.setPosition(2, pos, s.$1));
    await waitUntil(
      () => state.jammerNumber(1) == '17' && state.jammerNumber(2) == '98',
      label: 'both lineup jammers reach the penalty engine',
    );
    // Blocker roles have no observable effect; give them time to arrive.
    await Future.delayed(const Duration(seconds: 1));

    expect(
      state.seats.map(snapshot).toList(),
      before,
      reason: 'a lineup never starts, pauses, or ends a penalty timer',
    );
    expect(state.team1Jammer.state, SeatState.empty);
    expect(
      state.displayNumber(state.team1Jammer),
      '17',
      reason: 'open jammer card shows the lineup jammer',
    );
    expect(
      state.displayNumber(boxedJammer),
      '99',
      reason: 'a seated jammer keeps their own number',
    );
    for (final seat in [
      state.team1Blocker1,
      state.team1Blocker2,
      state.team1Blocker3,
      state.team2Blocker1,
      state.team2Blocker2,
      state.team2Blocker3,
    ].where((s) => s.isEmpty)) {
      expect(state.displayNumber(seat), isNull, reason: 'blockers not filled');
    }

    log('action: startJam (jam 2)');
    await clockAction(operatorClient.startJam);
    await waitUntil(
      () => state.jamRunning && running.isRunning,
      label: 'jam 2 starts and resumes serving seats',
    );
    expect(state.team1Jammer.isEmpty, isTrue, reason: 'jammer not boxed');
    expect(state.team1Jammer.isRunning, isFalse);
    expect(boxedJammer.isRunning, isTrue);
    expect(released.state, SeatState.done);
  });

  // CRG resets a team's jammer role when the next jam starts, except that a
  // jammer still in the penalty box carries over into that jam.
  test('scoreboard jammer is forgotten when the next jam starts, unless the '
      'jammer is in the penalty box', () async {
    // Skater IDs are unique per game, unlike the IDs reused by other tests.
    const team1JammerId = 'bbbbbbbb-1111-2222-3333-444444444444';
    const team2JammerId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';

    log('action: startNewGame');
    await operatorClient.startNewGame();
    await waitUntil(
      () => !state.jamRunning,
      label: 'remote game is between jams',
    );

    operatorClient.addSkater(1, team1JammerId, '17');
    operatorClient.addSkater(2, team2JammerId, '99');
    await waitUntil(
      () =>
          state.lookupSkaterId(1, '17') != null &&
          state.lookupSkaterId(2, '99') != null,
      label: 'roster skaters reach the penalty engine',
    );

    Future<void> setBothJammers() async {
      operatorClient.setJammer(1, team1JammerId);
      operatorClient.setJammer(2, team2JammerId);
      await waitUntil(
        () => state.jammerNumber(1) == '17' && state.jammerNumber(2) == '99',
        label: 'both scoreboard jammers reach the penalty engine',
      );
    }

    log('jam 1: lineup, then jam, nobody boxed');
    await setBothJammers();
    await clockAction(operatorClient.stopJam);
    await clockAction(operatorClient.startJam);
    await waitUntil(() => state.jamRunning, label: 'jam 1 starts');
    await clockAction(operatorClient.stopJam);
    await waitUntil(() => !state.jamRunning, label: 'jam 1 ends');

    log('action: startJam (jam 2)');
    await clockAction(operatorClient.startJam);
    await waitUntil(
      () => state.jammerNumber(1) == null && state.jammerNumber(2) == null,
      label: 'both jammers are forgotten when the next jam starts',
    );

    log('jam 2: team 1 jammer ends the jam in the penalty box');
    await setBothJammers();
    operatorClient.setJammerInPenaltyBox(1, true);
    await clockAction(operatorClient.stopJam);
    await waitUntil(() => !state.jamRunning, label: 'jam 2 ends');

    log('action: startJam (jam 3)');
    await clockAction(operatorClient.startJam);
    await waitUntil(
      () => state.jammerNumber(2) == null,
      label: 'unboxed team 2 jammer is forgotten when the next jam starts',
    );
    expect(state.jammerNumber(1), '17', reason: 'boxed jammer carries over');

    // The carried-over jammer is still what auto-fills a jammer timer.
    state.startSeatAnonymously(state.team1Jammer);
    expect(state.team1Jammer.skaterNumber, '17');
  });

  // WFTDA §4.4 jammer swap while CRG drives the jam. The test ticks seat time
  // explicitly for the swap itself; real time also passes during each CRG
  // round trip, so later checks use bounds instead of exact times.
  test('jammer swap during a remote jam shows sat time, then flags both '
      'jammers sitting when the first returns', () async {
    // Skater IDs are unique per game, unlike the IDs reused by other tests.
    const team1JammerId = 'cccccccc-1111-2222-3333-444444444444';
    const team2JammerId = 'dddddddd-1111-2222-3333-444444444444';

    log('action: startNewGame');
    await operatorClient.startNewGame();
    await waitUntil(
      () => !state.jamRunning,
      label: 'remote game is between jams',
    );

    operatorClient.addSkater(1, team1JammerId, '17');
    operatorClient.addSkater(2, team2JammerId, '99');
    await waitUntil(
      () =>
          state.lookupSkaterId(1, '17') != null &&
          state.lookupSkaterId(2, '99') != null,
      label: 'roster skaters reach the penalty engine',
    );
    operatorClient.setJammer(1, team1JammerId);
    operatorClient.setJammer(2, team2JammerId);
    await waitUntil(
      () => state.jammerNumber(1) == '17' && state.jammerNumber(2) == '99',
      label: 'both scoreboard jammers reach the penalty engine',
    );

    log('action: stopJam (start lineup)');
    await clockAction(operatorClient.stopJam);
    log('action: startJam');
    await clockAction(operatorClient.startJam);
    await waitUntil(() => state.jamRunning, label: 'remote jam starts');

    final team1 = state.team1Jammer;
    final team2 = state.team2Jammer;

    log('team 1 jammer sits 12 seconds, then team 2 jammer arrives');
    state.startSeatAnonymously(team1);
    state.tick(const Duration(seconds: 12));
    state.startSeatAnonymously(team2);

    expect(team1.skaterNumber, '17');
    expect(team2.skaterNumber, '99');
    expect(team1.timeRemaining, Duration.zero, reason: 'swap releases #17');
    expect(team2.timeRemaining, const Duration(seconds: 12));
    expect(state.swapSatTime(1), const Duration(seconds: 12));
    expect(state.swapSatTime(2), isNull);
    expect(state.bothJammersSitting, isFalse);

    log('team 1 jammer released; the sat note stays');
    state.clearSeat(team1);
    expect(state.swapSatTime(1), const Duration(seconds: 12));

    log('action: stopJam (end jam) with team 2 jammer still serving');
    await clockAction(operatorClient.stopJam);
    await waitUntil(
      () => !state.jamRunning && !team2.isRunning,
      label: 'remote jam end pauses the swapped jammer timer',
    );
    final owedAtJamEnd = team2.timeRemaining;
    expect(owedAtJamEnd, greaterThan(Duration.zero));
    expect(owedAtJamEnd, lessThanOrEqualTo(const Duration(seconds: 12)));
    expect(state.swapSatTime(1), const Duration(seconds: 12));

    log('action: startJam (jam 2)');
    await clockAction(operatorClient.startJam);
    await waitUntil(
      () => state.jamRunning && team2.isRunning,
      label: 'next remote jam resumes the swapped jammer timer',
    );

    log('team 1 jammer returns while team 2 jammer is still serving');
    operatorClient.setJammer(1, team1JammerId);
    await waitUntil(
      () => state.jammerNumber(1) == '17',
      label: 'scoreboard jammer #17 reaches the penalty engine',
    );
    state.startSeatAnonymously(team1);
    expect(team1.timeRemaining, const Duration(seconds: 30));
    expect(team2.timeRemaining, greaterThan(Duration.zero));
    expect(team2.timeRemaining, lessThanOrEqualTo(owedAtJamEnd));
    expect(state.swapSatTime(1), isNull, reason: 'new trip replaces note');
    expect(state.bothJammersSitting, isTrue);
    expect(state.bothSittingReason(1), JammerBoxReason.newPenalty);
    expect(state.bothSittingReason(2), JammerBoxReason.swapTime);
    expect(state.firstJammerOut, same(team2));

    log('team 2 jammer finishes and is released');
    state.tick(team2.timeRemaining);
    expect(team2.timeRemaining, Duration.zero);
    expect(state.bothJammersSitting, isFalse);
    state.clearSeat(team2);
    expect(team1.isOccupied, isTrue);
    expect(team1.timeRemaining, greaterThan(Duration.zero));
  });

  // §4.4.2: a swap can't happen between jams, so a jammer arriving then swaps
  // when CRG starts the next jam. Real time passes during each CRG round trip,
  // so times are compared with what was left when the jam ended.
  for (final (first, second) in const [(1, 2), (2, 1)]) {
    test('team $second jammer arriving between remote jams swaps with the '
        'sitting team $first jammer at jam start', () async {
      log('action: startNewGame, then jam 1');
      await operatorClient.startNewGame();
      await waitUntil(
        () => !state.jamRunning && state.seats.every((s) => s.isEmpty),
        label: 'remote game is between jams with an empty box',
      );
      await clockAction(operatorClient.stopJam);
      await clockAction(operatorClient.startJam);
      await waitUntil(() => state.jamRunning, label: 'jam 1 starts');

      final sitting = state.jammerSeat(first);
      final arriving = state.jammerSeat(second);
      state.startSeatAnonymously(sitting);
      state.tick(const Duration(seconds: 12));

      log('action: stopJam (end jam 1) with the first jammer serving');
      await clockAction(operatorClient.stopJam);
      await waitUntil(() => !state.jamRunning, label: 'jam 1 ends');
      final served = const Duration(seconds: 30) - sitting.timeRemaining;
      expect(served, greaterThanOrEqualTo(const Duration(seconds: 12)));
      expect(served, lessThan(const Duration(seconds: 30)));

      log('second jammer reports to the box between jams');
      state.startSeatAnonymously(arriving);
      await Future.delayed(const Duration(seconds: 2));
      expect(state.swapTimeAtJamStart(sitting), Duration.zero);
      expect(state.swapTimeAtJamStart(arriving), served);
      expect(state.displayState(sitting), SeatState.standing);
      expect(state.displayState(arriving), SeatState.paused);
      expect(state.bothJammersSitting, isFalse);

      log('action: startJam (jam 2)');
      await clockAction(operatorClient.startJam);
      await waitUntil(() => state.jamRunning, label: 'jam 2 starts');
      expect(sitting.isOccupied, isTrue);
      expect(sitting.timeRemaining, Duration.zero);
      expect(sitting.state, SeatState.done, reason: 'told to leave at once');
      expect(state.swapSatTime(first), served);
      expect(arriving.isRunning, isTrue);
      expect(arriving.timeRemaining, lessThanOrEqualTo(served));
      expect(
        arriving.timeRemaining,
        greaterThan(served - const Duration(seconds: 5)),
      );
      expect(state.jammerSwapPending, isFalse);

      state.clearSeat(sitting);
      state.tick(arriving.timeRemaining);
      expect(arriving.state, SeatState.done);
      await clockAction(operatorClient.stopJam);
    });
  }
}
