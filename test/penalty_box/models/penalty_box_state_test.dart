import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:jam_ready/models/penalty_box_state.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/styles/team_colors.dart';

import '../test_helpers.dart';

void main() {
  late PenaltyBoxState state;

  setUp(() {
    state = makeState();
  });

  // ---------------------------------------------------------------------------
  // tick()
  // ---------------------------------------------------------------------------

  group('tick()', () {
    test('running seat decrements by elapsed duration', () {
      seatJammer(state, 1, '10');
      state.jamRunning = true;
      state.team1Jammer.isRunning = true;

      state.tick(const Duration(seconds: 5));

      expectTimeRemaining(state.team1Jammer, const Duration(seconds: 25));
    });

    test('paused seat is unaffected by tick', () {
      seatJammer(state, 1, '10');
      state.team1Jammer.isRunning = false;

      state.tick(const Duration(seconds: 10));

      expectTimeRemaining(state.team1Jammer, const Duration(seconds: 30));
    });

    test('seat stops when timeRemaining reaches zero', () {
      seatJammer(state, 1, '10');
      state.team1Jammer.isRunning = true;

      state.tick(const Duration(seconds: 30));

      expect(state.team1Jammer.isRunning, isFalse);
      expectTimeRemaining(state.team1Jammer, Duration.zero);
    });

    test('timeRemaining clamps to zero, never negative', () {
      seatJammer(state, 1, '10');
      state.team1Jammer.isRunning = true;

      state.tick(const Duration(seconds: 60));

      expectTimeRemaining(state.team1Jammer, Duration.zero);
    });

    test('time past zero during a tick becomes overtime', () {
      seatJammer(state, 1, '10');
      state.jamRunning = true;
      state.team1Jammer.isRunning = true;

      state.tick(const Duration(seconds: 37));

      expectTimeRemaining(state.team1Jammer, Duration.zero);
      expect(state.team1Jammer.overtime, const Duration(seconds: 7));
      expect(state.team1Jammer.timeLabel, '-0:07');
    });

    test('unreleased done seat keeps accruing overtime during the jam', () {
      seatJammer(state, 1, '10');
      state.jamRunning = true;
      state.team1Jammer.isRunning = true;
      state.tick(const Duration(seconds: 30));

      state.tick(const Duration(seconds: 3));
      expect(state.team1Jammer.overtime, const Duration(seconds: 3));

      state.onJamEnd();
      state.tick(const Duration(seconds: 10));
      expect(state.team1Jammer.overtime, const Duration(seconds: 3));
    });

    test('adding time or releasing clears overtime', () {
      seatBlocker(state, 1, '22');
      final seat = state.team1Blocker1;
      state.jamRunning = true;
      seat.isRunning = true;
      state.tick(const Duration(seconds: 35));

      state.addPenaltyToSeat(seat);
      expect(seat.overtime, Duration.zero);
      expect(seat.timeLabel, '0:30');

      state.tick(const Duration(seconds: 35));
      state.clearSeat(seat);
      expect(seat.overtime, Duration.zero);
    });

    test('multiple seats tick independently', () {
      seatJammer(state, 1, '10');
      seatBlocker(state, 1, '22');
      state.team1Jammer.isRunning = true;
      state.team1Blocker1.isRunning = false;

      state.tick(const Duration(seconds: 10));

      expectTimeRemaining(state.team1Jammer, const Duration(seconds: 20));
      expectTimeRemaining(state.team1Blocker1, const Duration(seconds: 30));
    });
  });

  // ---------------------------------------------------------------------------
  // onJamStart() / onJamEnd()
  // ---------------------------------------------------------------------------

  group('onJamStart() / onJamEnd()', () {
    test('onJamStart sets jamRunning=true and starts all occupied seats', () {
      seatJammer(state, 1, '10');
      seatBlocker(state, 1, '22');
      state.team1Jammer.isRunning = false;
      state.team1Blocker1.isRunning = false;

      state.onJamStart();

      expect(state.jamRunning, isTrue);
      expect(state.team1Jammer.isRunning, isTrue);
      expect(state.team1Blocker1.isRunning, isTrue);
    });

    test('onJamStart clears arrivedBetweenJams on all seats', () {
      seatJammer(state, 1, '10');
      state.team1Jammer.arrivedBetweenJams = true;

      state.onJamStart();

      expect(state.team1Jammer.arrivedBetweenJams, isFalse);
    });

    test('onJamStart releases jammer with 0s remaining (§4.2.5)', () {
      seatJammer(state, 1, '10');
      state.team1Jammer.timeRemaining = Duration.zero;

      state.onJamStart();

      expectSeatEmpty(state.team1Jammer);
    });

    test('onJamStart does not release jammer with time remaining', () {
      seatJammer(state, 1, '10');

      state.onJamStart();

      expectSeatOccupied(state.team1Jammer, '10');
    });

    test('onJamEnd sets jamRunning=false and pauses all running seats', () {
      seatJammer(state, 1, '10');
      seatBlocker(state, 1, '22');
      state.onJamStart();

      state.onJamEnd();

      expect(state.jamRunning, isFalse);
      expect(state.team1Jammer.isRunning, isFalse);
      expect(state.team1Blocker1.isRunning, isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // seatSkater()
  // ---------------------------------------------------------------------------

  group('seatSkater()', () {
    test('seats skater with 30s and isRunning=true when jam is running', () {
      state.jamRunning = true;
      state.seatSkater(
        seat: state.team1Blocker1,
        number: '55',
        position: SkaterPosition.blocker,
      );

      expectSeatOccupied(state.team1Blocker1, '55');
      expectTimeRemaining(state.team1Blocker1, const Duration(seconds: 30));
      expect(state.team1Blocker1.isRunning, isTrue);
    });

    test('seated skater is paused when jam is not running', () {
      state.jamRunning = false;
      state.seatSkater(
        seat: state.team1Blocker1,
        number: '55',
        position: SkaterPosition.blocker,
      );

      expect(state.team1Blocker1.isRunning, isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // startSeatAnonymously()
  // ---------------------------------------------------------------------------

  group('startSeatAnonymously()', () {
    test(
      'sets placeholder number, 30s, penaltyCount=1, unmatchedPenalties=1',
      () {
        state.startSeatAnonymously(state.team1Blocker1);

        expect(state.team1Blocker1.skaterNumber, '?');
        expectTimeRemaining(state.team1Blocker1, const Duration(seconds: 30));
        expect(state.team1Blocker1.penaltyCount, 1);
        expect(state.team1Blocker1.unmatchedPenalties, 1);
      },
    );

    test('isRunning=true when jam is running', () {
      state.jamRunning = true;
      state.startSeatAnonymously(state.team1Blocker1);
      expect(state.team1Blocker1.isRunning, isTrue);
    });

    test('isRunning=false when jam is not running', () {
      state.jamRunning = false;
      state.startSeatAnonymously(state.team1Blocker1);
      expect(state.team1Blocker1.isRunning, isFalse);
    });

    group('scoreboard jammer auto-fill', () {
      setUp(() {
        state.updateRoster(1, '17', 'uuid-j1');
        state.updateRoster(2, '99', 'uuid-j2');
        state.updateSkaterRole(1, 'uuid-j1', 'Jammer');
        state.updateSkaterRole(2, 'uuid-j2', 'Jammer');
      });

      test('a reported jammer does not occupy the seat', () {
        expect(state.team1Jammer.isOccupied, isFalse);
        expect(state.team1Jammer.isRunning, isFalse);
        expect(state.jammerNumber(1), '17');
      });

      test('fills the jammer number when a jammer timer is started', () {
        state.startSeatAnonymously(state.team1Jammer);
        expect(state.team1Jammer.skaterNumber, '17');
        expectTimeRemaining(state.team1Jammer, const Duration(seconds: 30));
      });

      test('uses each team\'s own jammer', () {
        state.startSeatAnonymously(state.team2Jammer);
        expect(state.team2Jammer.skaterNumber, '99');
      });

      test('does not fill blocker seats', () {
        state.startSeatAnonymously(state.team1Blocker1);
        expect(state.team1Blocker1.skaterNumber, '?');
      });

      test('follows a jammer change', () {
        state.updateRoster(1, '23', 'uuid-j1b');
        state.updateSkaterRole(1, 'uuid-j1b', 'Jammer');
        state.updateSkaterRole(1, 'uuid-j1', 'Blocker');
        state.startSeatAnonymously(state.team1Jammer);
        expect(state.team1Jammer.skaterNumber, '23');
      });

      test('a jammer change arriving in either order keeps the new jammer', () {
        state.updateRoster(1, '23', 'uuid-j1b');
        state.updateSkaterRole(1, 'uuid-j1', 'Blocker');
        state.updateSkaterRole(1, 'uuid-j1b', 'Jammer');
        expect(state.jammerNumber(1), '23');
      });

      test('falls back to placeholder once the jammer leaves the position', () {
        state.updateSkaterRole(1, 'uuid-j1', 'Bench');
        state.startSeatAnonymously(state.team1Jammer);
        expect(state.team1Jammer.skaterNumber, '?');
      });

      test('a jammer change leaves a running jammer seat untouched', () {
        state.jamRunning = true;
        state.startSeatAnonymously(state.team1Jammer);
        state.tick(const Duration(seconds: 5));
        state.setSkaterNumber(state.team1Jammer, '17');
        final seat = state.team1Jammer;

        state.updateRoster(1, '23', 'uuid-j1b');
        state.updateSkaterRole(1, 'uuid-j1b', 'Jammer');
        state.updateSkaterRole(1, 'uuid-j1', 'Blocker');

        expect(state.jammerNumber(1), '23');
        expect(seat.skaterNumber, '17');
        expect(seat.isRunning, isTrue);
        expectTimeRemaining(seat, const Duration(seconds: 25));
        expect(seat.penaltyCount, 1);
        expect(seat.unmatchedPenalties, 1);
      });

      test('a new game forgets the jammer', () {
        state.clearRemoteRosters();
        expect(state.jammerNumber(1), isNull);
      });
    });
  });

  // ---------------------------------------------------------------------------
  // setSkaterNumber() on an open seat
  // ---------------------------------------------------------------------------

  group('setSkaterNumber() on an open seat', () {
    for (final jamRunning in [false, true]) {
      test('only presets the number (jam running: $jamRunning)', () {
        state.jamRunning = jamRunning;
        final seat = state.team1Blocker1;
        state.setSkaterNumber(seat, '7');

        expectSeatState(seat, SeatState.empty);
        expect(seat.isRunning, isFalse);
        expect(seat.timeRemaining, Duration.zero);
        expect(seat.penaltyCount, 0);
        expect(state.pendingNumber(seat), '7');
        expect(state.displayNumber(seat), '7');
        expect(state.knownNumbers(1), contains('7'));

        state.tick(const Duration(seconds: 5));
        expect(seat.overtime, Duration.zero, reason: 'no negative countdown');
        expectSeatState(seat, SeatState.empty);
      });
    }

    test('jam start does not start a preset seat', () {
      final seat = state.team1Blocker1;
      state.setSkaterNumber(seat, '7');
      state.onJamStart();
      state.tick(const Duration(seconds: 5));
      expectSeatState(seat, SeatState.empty);
      expect(seat.isRunning, isFalse);
      expect(seat.overtime, Duration.zero);
    });

    test('starting the timer seats the preset number', () {
      state.jamRunning = true;
      final seat = state.team1Blocker1;
      state.setSkaterNumber(seat, '7');
      state.startSeatAnonymously(seat);

      expect(seat.skaterNumber, '7');
      expect(seat.presetNumber, isEmpty);
      expect(seat.isRunning, isTrue);
      expectTimeRemaining(seat, const Duration(seconds: 30));
      expect(seat.penaltyCount, 1);
    });

    test('a preset jammer number overrides the scoreboard jammer', () {
      state.updateRoster(1, '17', 'uuid-j1');
      state.updateSkaterRole(1, 'uuid-j1', 'Jammer');
      state.setSkaterNumber(state.team1Jammer, '5');
      state.startSeatAnonymously(state.team1Jammer);
      expect(state.team1Jammer.skaterNumber, '5');
    });

    test('a new scoreboard jammer replaces a preset jammer number', () {
      state.setSkaterNumber(state.team1Jammer, '5');
      state.updateRoster(1, '17', 'uuid-j1');
      state.updateSkaterRole(1, 'uuid-j1', 'Jammer');
      expect(state.displayNumber(state.team1Jammer), '17');
    });

    test('a repeated role update keeps a preset jammer number', () {
      state.updateRoster(1, '17', 'uuid-j1');
      state.updateSkaterRole(1, 'uuid-j1', 'Jammer');
      state.setSkaterNumber(state.team1Jammer, '5');
      state.updateSkaterRole(1, 'uuid-j1', 'Jammer');
      expect(state.displayNumber(state.team1Jammer), '5');
    });

    test('clearing a seat forgets its preset number', () {
      final seat = state.team1Blocker1;
      state.setSkaterNumber(seat, '7');
      state.clearSeat(seat);
      expect(state.pendingNumber(seat), isNull);
    });

    test('an open jammer seat shows the scoreboard jammer', () {
      state.updateRoster(1, '17', 'uuid-j1');
      state.updateSkaterRole(1, 'uuid-j1', 'Jammer');
      expect(state.displayNumber(state.team1Jammer), '17');
      expect(state.displayNumber(state.team1Blocker1), isNull);
      expectSeatState(state.team1Jammer, SeatState.empty);
    });
  });

  // ---------------------------------------------------------------------------
  // clearSeat() — local mode
  // ---------------------------------------------------------------------------

  group('clearSeat() — local mode (no callbacks)', () {
    test('clears an occupied seat', () {
      seatJammer(state, 1, '10');
      state.clearSeat(state.team1Jammer);
      expectSeatEmpty(state.team1Jammer);
    });

    test('promotes first queue entry into a blocker seat when available', () {
      seatBlocker(state, 1, '11', seatIndex: 0);
      seatBlocker(state, 1, '22', seatIndex: 1);
      state.addToQueue(
        teamIdx: 1,
        number: '33',
        position: SkaterPosition.blocker,
      );

      state.clearSeat(state.team1Blocker1);

      expect(state.team1Blocker1.skaterNumber, '33');
      expect(state.queueForTeam(1), isEmpty);
    });

    test('does not promote queue into jammer seat', () {
      seatJammer(state, 1, '10');
      state.addToQueue(
        teamIdx: 1,
        number: '33',
        position: SkaterPosition.blocker,
      );

      state.clearSeat(state.team1Jammer);

      expectSeatEmpty(state.team1Jammer);
      expect(state.queueForTeam(1), hasLength(1));
    });

    test('does not promote when queue is empty', () {
      seatBlocker(state, 1, '11');
      state.clearSeat(state.team1Blocker1);
      expectSeatEmpty(state.team1Blocker1);
    });
  });

  // ---------------------------------------------------------------------------
  // addPenaltyToSeat / removePenaltyFromSeat
  // ---------------------------------------------------------------------------

  group('addPenaltyToSeat() / removePenaltyFromSeat()', () {
    test('addPenalty adds 30s', () {
      seatBlocker(state, 1, '11');

      state.addPenaltyToSeat(state.team1Blocker1);

      expectTimeRemaining(state.team1Blocker1, const Duration(seconds: 60));
    });

    test('removePenalty removes 30s', () {
      seatBlocker(state, 1, '11');
      state.addPenaltyToSeat(
        state.team1Blocker1,
      ); // A second penalty adds 30 seconds.
      state.removePenaltyFromSeat(state.team1Blocker1);

      expectTimeRemaining(state.team1Blocker1, const Duration(seconds: 30));
    });

    test('removePenalty clamps timeRemaining to zero', () {
      seatBlocker(state, 1, '11');
      state.team1Blocker1.timeRemaining = const Duration(seconds: 10);

      state.removePenaltyFromSeat(state.team1Blocker1);

      expectTimeRemaining(state.team1Blocker1, Duration.zero);
      expect(state.team1Blocker1.isRunning, isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // adjustTime()
  // ---------------------------------------------------------------------------

  group('adjustTime()', () {
    test('adds time within bounds', () {
      seatBlocker(state, 1, '11');
      state.adjustTime(state.team1Blocker1, const Duration(seconds: 10));
      expectTimeRemaining(state.team1Blocker1, const Duration(seconds: 40));
    });

    test('clamps to 5:00 maximum', () {
      seatBlocker(state, 1, '11');
      state.adjustTime(state.team1Blocker1, const Duration(minutes: 10));
      expectTimeRemaining(state.team1Blocker1, const Duration(minutes: 5));
    });

    test('clamps to 0:00 minimum', () {
      seatBlocker(state, 1, '11');
      state.adjustTime(state.team1Blocker1, const Duration(seconds: -60));
      expectTimeRemaining(state.team1Blocker1, Duration.zero);
    });
  });

  // ---------------------------------------------------------------------------
  // Queue management
  // ---------------------------------------------------------------------------

  group('Queue management', () {
    test('addToQueue returns new seat, visible in queueForTeam', () {
      final q = state.addToQueue(
        teamIdx: 1,
        number: '88',
        position: SkaterPosition.blocker,
      );

      expect(q.skaterNumber, '88');
      expect(state.queueForTeam(1), contains(q));
    });

    test('queueForTeam filters by team', () {
      state.addToQueue(
        teamIdx: 1,
        number: '11',
        position: SkaterPosition.blocker,
      );
      state.addToQueue(
        teamIdx: 2,
        number: '22',
        position: SkaterPosition.blocker,
      );

      expect(state.queueForTeam(1), hasLength(1));
      expect(state.queueForTeam(2), hasLength(1));
    });

    test('removeFromQueue removes the entry', () {
      final q = state.addToQueue(
        teamIdx: 1,
        number: '11',
        position: SkaterPosition.blocker,
      );
      state.removeFromQueue(q);

      expect(state.queueForTeam(1), isEmpty);
    });

    test('multiple blockers queue in FIFO order', () {
      state.addToQueue(
        teamIdx: 1,
        number: 'A',
        position: SkaterPosition.blocker,
      );
      state.addToQueue(
        teamIdx: 1,
        number: 'B',
        position: SkaterPosition.blocker,
      );
      state.addToQueue(
        teamIdx: 1,
        number: 'C',
        position: SkaterPosition.blocker,
      );

      final q = state.queueForTeam(1);
      expect(q.map((s) => s.skaterNumber), ['A', 'B', 'C']);
    });
  });

  // ---------------------------------------------------------------------------
  // Roster / UUID mapping
  // ---------------------------------------------------------------------------

  group('Roster / UUID mapping', () {
    test('updateRoster maps number → uuid', () {
      state.updateRoster(1, '42', 'uuid-abc');
      expect(state.lookupSkaterId(1, '42'), 'uuid-abc');
    });

    test('lookupSkaterId returns null for unknown number', () {
      expect(state.lookupSkaterId(1, '999'), isNull);
    });

    test('roster is team-scoped', () {
      state.updateRoster(1, '42', 'uuid-t1');
      state.updateRoster(2, '42', 'uuid-t2');

      expect(state.lookupSkaterId(1, '42'), 'uuid-t1');
      expect(state.lookupSkaterId(2, '42'), 'uuid-t2');
    });
  });

  // ---------------------------------------------------------------------------
  // §4.4 Jammer arrival sync
  // ---------------------------------------------------------------------------

  group('_applyJammerArrivalSync() — WFTDA §4.4', () {
    // Start each test during a jam so newly seated jammers begin serving time.

    setUp(() => state.onJamStart());

    test('only one jammer seated — no sync, gets full 30s', () {
      seatJammer(state, 2, '20');

      expectTimeRemaining(state.team2Jammer, const Duration(seconds: 30));
    });

    test(
      'sitting jammer not running — no sync, arriving gets full 30s (§4.4 guard)',
      () {
        // Put T1 in the box without starting their timer.
        state.team1Jammer.setSkater(number: '10', pos: SkaterPosition.jammer);
        state.team1Jammer.isRunning =
            false; // A paused jammer cannot swap time.

        seatJammer(state, 2, '20');

        expectTimeRemaining(state.team2Jammer, const Duration(seconds: 30));
      },
    );

    test(
      'simple swap: 1-penalty each, 10s elapsed — sitting released, arriving gets 10s (§4.4.1)',
      () {
        seatJammer(state, 1, '10');
        // T1 serves 10 seconds before T2 arrives.
        state.tick(const Duration(seconds: 10));

        seatJammer(state, 2, '20');

        expectJammerTimes(
          state,
          team1: Duration.zero,
          team2: const Duration(seconds: 10),
        );
        expect(state.team1Jammer.isRunning, isFalse);
      },
    );

    test(
      'arriving just as sitting seated (0 elapsed) — sitting released, arriving gets ~0s',
      () {
        seatJammer(state, 1, '10'); // T1 has not yet served any time.

        seatJammer(state, 2, '20');

        expectJammerTimes(state, team1: Duration.zero, team2: Duration.zero);
      },
    );

    test(
      'sitting has 2 penalties with enough time: arriving 1-penalty cancels against one, sitting released of excess, arriving released (§4.4.2)',
      () {
        // T1 receives two penalties, for 60 seconds total. After 20 seconds,
        // T1 has 40 seconds left.
        seatJammer(state, 1, '10');
        state.addPenaltyToSeat(state.team1Jammer);
        state.tick(const Duration(seconds: 20));

        // T2 now arrives with one penalty. It cancels one of T1's two
        // outstanding penalties. T2 is released immediately; T1 has already
        // served 20 seconds and keeps the final 10 seconds of the remaining
        // penalty.
        seatJammer(state, 2, '20');

        expect(state.team1Jammer.timeRemaining, const Duration(seconds: 10));
        expect(state.team2Jammer.timeRemaining, Duration.zero);
        expect(state.team2Jammer.isRunning, isFalse);
      },
    );

    test(
      'completed penalties are not matched with a later arrival (Scenario 3)',
      () {
        // T1 receives two penalties, for 60 seconds total. After 55 seconds,
        // their first penalty is complete and the second has 5 seconds left.
        seatJammer(state, 1, '10');
        state.addPenaltyToSeat(state.team1Jammer);
        state.tick(const Duration(seconds: 55));

        // T2 arrives with 1 penalty. Only T1's active, second penalty is
        // eligible for the swap, so both penalties are shortened by 25s.
        seatJammer(state, 2, '20');

        expect(state.team1Jammer.timeRemaining, Duration.zero);
        expect(state.team2Jammer.timeRemaining, const Duration(seconds: 25));
      },
    );

    test(
      'sitting has 2 penalties, exactly 30s remaining: arriving gets elapsed of second penalty, sitting released',
      () {
        // T1 receives two penalties. After 30 seconds, their first penalty is
        // complete and the second has 30 seconds left.
        seatJammer(state, 1, '10');
        state.addPenaltyToSeat(state.team1Jammer);
        state.tick(const Duration(seconds: 30));

        // T2 arrives with one penalty. T1's remaining penalty and T2's new
        // penalty cancel each other completely, so both are released.
        seatJammer(state, 2, '20');

        expect(state.team1Jammer.timeRemaining, Duration.zero);
        expect(state.team2Jammer.timeRemaining, Duration.zero);
      },
    );

    test('onJamStart releases jammer at 0s (§4.2.5)', () {
      // Seat T1 jammer with expired time then trigger jam start.
      state.team1Jammer.setSkater(number: '10', pos: SkaterPosition.jammer);
      state.team1Jammer.timeRemaining = Duration.zero;
      state.onJamEnd(); // End the jam before starting the next one.
      state.onJamStart();

      expectSeatEmpty(state.team1Jammer);
      // T2 remains empty.
      expectSeatEmpty(state.team2Jammer);
    });

    test('jammer sync does not affect blocker seats', () {
      seatJammer(state, 1, '10');
      seatBlocker(state, 1, '22');
      state.tick(const Duration(seconds: 5));

      seatJammer(state, 2, '20');

      // Jammer swaps do not change blocker time.
      expectTimeRemaining(state.team1Blocker1, const Duration(seconds: 25));
    });

    // --- Scenario 6: returning jammer after a swap serves full time ---

    test(
      'returning jammer after swap serves full 30s, committed time unaffected (Scenario 6)',
      () {
        // T1 has one penalty and serves 10 seconds, leaving 20 seconds.
        seatJammer(state, 1, '10');
        state.tick(const Duration(seconds: 10));

        // T2 then arrives with one penalty. Their penalties swap: T1 is
        // released, T2 has 10 seconds left, and that penalty is fully paired.
        seatJammer(state, 2, '20');
        expect(state.team1Jammer.timeRemaining, Duration.zero);
        expect(state.team2Jammer.timeRemaining, const Duration(seconds: 10));

        // T1 leaves the box while T2 is still serving time.
        state.clearSeat(state.team1Jammer);

        // T1 returns with a new penalty. Because T2's remaining time has
        // already been paired, T1 serves the full 30 seconds.
        seatJammer(state, 1, '11');
        expectJammerTimes(
          state,
          team1: const Duration(seconds: 30),
          team2: const Duration(seconds: 10),
        );
      },
    );

    test(
      'returning jammer, sitting jammer almost done — full penalty still applies (Scenario 6b)',
      () {
        seatJammer(state, 1, '10');
        state.tick(const Duration(seconds: 10));

        seatJammer(state, 2, '20'); // T2 has 10 seconds left after the swap.
        state.clearSeat(state.team1Jammer);

        // T2 serves another 8 seconds, leaving 2 seconds.
        state.tick(const Duration(seconds: 8));

        // T1's new penalty is separate from T2's already paired time.
        seatJammer(state, 1, '11');
        expectJammerTimes(
          state,
          team1: const Duration(seconds: 30),
          team2: const Duration(seconds: 2),
        );
      },
    );

    // --- Scenario 7: arriving jammer has more penalties than sitting ---

    test(
      'arriving jammer with 2 penalties: matched pair resolved, extra penalty unaffected (Scenario 7)',
      () {
        // T1 has one penalty and has served 10 seconds, leaving 20 seconds.
        seatJammer(state, 1, '10');
        state.tick(const Duration(seconds: 10));

        // T2 arrives with two penalties. One pairs with T1's penalty; the
        // other remains to be served. T1 is released and T2 has 40 seconds.
        seatJammer(state, 2, '20', penalties: 2);

        expectJammerTimes(
          state,
          team1: Duration.zero,
          team2: const Duration(seconds: 40),
        );
        expect(state.team1Jammer.isRunning, isFalse);
        expect(state.team2Jammer.unmatchedPenalties, 1);
      },
    );

    // --- Scenario 8: second swap matches opponent's remaining unmatched penalty ---

    test(
      'second swap: returning jammer matches opponent\'s unmatched second penalty (Scenario 8)',
      () {
        // Blue has one penalty and has served 10 seconds, leaving 20 seconds.
        seatJammer(state, 1, '10');
        state.tick(const Duration(seconds: 10));

        // Pink arrives with two penalties. The first pairs with Blue's
        // penalty, leaving Pink with 40 seconds from the second penalty.
        seatJammer(state, 2, '20', penalties: 2);
        state.clearSeat(state.team1Jammer);

        // Pink serves 15 seconds, leaving 25 seconds on the unpaired penalty.
        state.tick(const Duration(seconds: 15));
        expect(state.team2Jammer.timeRemaining, const Duration(seconds: 25));

        // Blue returns with one new penalty. It pairs with Pink's remaining
        // penalty: Pink is released and Blue has 5 seconds left.
        seatJammer(state, 1, '11');
        expectJammerTimes(
          state,
          team1: const Duration(seconds: 5),
          team2: Duration.zero,
        );
        expect(state.team2Jammer.isRunning, isFalse);
      },
    );

    // --- Scenario 14: 3-penalty jammer vs sequential 1-penalty arrivals ---

    test('3-penalty jammer vs sequential 1-penalty arrivals (Scenario 14)', () {
      // T1 receives three penalties, for 90 seconds total. After 10 seconds,
      // T1 has 80 seconds left.
      seatJammer(state, 1, '10', penalties: 3);
      state.tick(const Duration(seconds: 10));

      // T2 arrives with one penalty. It pairs with one of T1's penalties, so
      // T2 is released and T1 has 50 seconds left across two unpaired penalties.
      seatJammer(state, 2, '20');
      expect(state.team2Jammer.timeRemaining, Duration.zero);
      expect(state.team2Jammer.isRunning, isFalse);
      expect(state.team1Jammer.timeRemaining, const Duration(seconds: 50));
      expect(state.team1Jammer.unmatchedPenalties, 2);

      state.clearSeat(state.team2Jammer);
      state.tick(const Duration(seconds: 5));

      // T2 returns with another penalty. It pairs with T1's next unpaired
      // penalty, so T2 is released again and T1 has 15 seconds left.
      seatJammer(state, 2, '21');
      expect(state.team2Jammer.timeRemaining, Duration.zero);
      expect(state.team1Jammer.timeRemaining, const Duration(seconds: 15));
      expect(state.team1Jammer.unmatchedPenalties, 1);
    });
  });

  // ---------------------------------------------------------------------------
  // Jammer swap visibility for the PBM
  // ---------------------------------------------------------------------------

  group('jammer swap note and both-jammers-sitting', () {
    setUp(() => state.onJamStart());

    // T1 serves 10 seconds, then T2 arrives: T1 released, T2 owes 10 seconds.
    void simpleSwap() {
      seatJammer(state, 1, '10');
      state.tick(const Duration(seconds: 10));
      seatJammer(state, 2, '20');
    }

    // T1 is paused by hand when T2 arrives, so no swap applies.
    void bothSeatedWithoutSwap() {
      seatJammer(state, 1, '11');
      state.toggleSeatTimer(state.team1Jammer);
      seatJammer(state, 2, '21');
    }

    test('swap records how long the released jammer sat', () {
      simpleSwap();

      expect(state.swapSatTime(1), const Duration(seconds: 10));
      expect(state.swapSatTime(2), isNull);
    });

    test('note survives releasing the first jammer, cleared by the second', () {
      simpleSwap();

      state.clearSeat(state.team1Jammer);
      expect(state.swapSatTime(1), const Duration(seconds: 10));

      state.clearSeat(state.team2Jammer);
      expect(state.swapSatTime(1), isNull);
    });

    test('a new trip for the first jammer clears the note', () {
      simpleSwap();
      state.clearSeat(state.team1Jammer);

      seatJammer(state, 1, '11');

      expect(state.swapSatTime(1), isNull);
    });

    test('second jammer auto-released at jam start clears the note', () {
      simpleSwap();
      state.tick(const Duration(seconds: 10));
      state.onJamEnd();

      state.onJamStart();

      expect(state.team2Jammer.isEmpty, isTrue);
      expect(state.swapSatTime(1), isNull);
    });

    test('arriving with extra penalties: note is time sat, not time owed', () {
      seatJammer(state, 1, '10');
      state.tick(const Duration(seconds: 10));

      seatJammer(state, 2, '20', penalties: 2);

      expect(state.team2Jammer.timeRemaining, const Duration(seconds: 40));
      expect(state.swapSatTime(1), const Duration(seconds: 10));
    });

    test('no note when the sitting jammer keeps serving', () {
      seatJammer(state, 1, '10');
      state.addPenaltyToSeat(state.team1Jammer);
      state.tick(const Duration(seconds: 20));

      seatJammer(state, 2, '20');

      expect(state.team1Jammer.timeRemaining, const Duration(seconds: 10));
      expect(state.swapSatTime(1), isNull);
      expect(state.swapSatTime(2), isNull);
    });

    test('new game clears the note', () {
      simpleSwap();

      state.clearTimersForNewGame();

      expect(state.swapSatTime(1), isNull);
    });

    test('both sitting only when both jammers have time left', () {
      expect(state.bothJammersSitting, isFalse);

      simpleSwap();
      expect(state.bothJammersSitting, isFalse);

      state.clearSeat(state.team1Jammer);
      seatJammer(state, 1, '11');
      expect(state.bothJammersSitting, isTrue);

      state.tick(const Duration(seconds: 10));
      expect(state.bothJammersSitting, isFalse);
    });

    test('both sitting after a swap: swap time vs new penalty', () {
      simpleSwap();
      expect(state.bothSittingReason(1), isNull);
      expect(state.bothSittingReason(2), isNull);
      expect(state.firstJammerOut, isNull);

      state.clearSeat(state.team1Jammer);
      seatJammer(state, 1, '11');

      expect(state.bothSittingReason(1), JammerBoxReason.newPenalty);
      expect(state.bothSittingReason(2), JammerBoxReason.swapTime);
      expect(state.firstJammerOut, same(state.team2Jammer));
    });

    test('swap time ends when that jammer is released', () {
      simpleSwap();
      state.clearSeat(state.team1Jammer);
      state.tick(const Duration(seconds: 10));
      state.clearSeat(state.team2Jammer);

      bothSeatedWithoutSwap();

      expect(state.bothSittingReason(1), JammerBoxReason.inBox);
      expect(state.bothSittingReason(2), JammerBoxReason.inBox);
    });

    test('both seated with no swap are just in the box', () {
      bothSeatedWithoutSwap();

      expect(state.bothSittingReason(1), JammerBoxReason.inBox);
      expect(state.bothSittingReason(2), JammerBoxReason.inBox);
    });

    test('new game clears swap time', () {
      simpleSwap();
      state.clearTimersForNewGame();
      bothSeatedWithoutSwap();

      expect(state.bothSittingReason(2), JammerBoxReason.inBox);
    });
  });

  // ---------------------------------------------------------------------------
  // The second jammer reports to the box between jams
  // ---------------------------------------------------------------------------

  group('jammer arriving between jams', () {
    const zero = Duration.zero;
    Duration secs(int s) => Duration(seconds: s);

    void expectPending(Duration? team1, Duration? team2) {
      expect(state.swapTimeAtJamStart(state.team1Jammer), team1);
      expect(state.swapTimeAtJamStart(state.team2Jammer), team2);
      expect(state.jammerSwapPending, team1 != null);
    }

    // T1 sits [served] in a jam, then T2 arrives after it ends.
    void arriveBetweenJams({
      int served = 12,
      int sittingPenalties = 1,
      int arrivingPenalties = 1,
    }) {
      state.onJamStart();
      seatJammer(state, 1, '10', penalties: sittingPenalties);
      state.tick(secs(served));
      state.onJamEnd();
      seatJammer(state, 2, '20', penalties: arrivingPenalties);
    }

    test(
      'the swap waits for the jam start, with the first jammer standing',
      () {
        arriveBetweenJams();

        expectPending(zero, secs(12));
        expect(state.displayState(state.team1Jammer), SeatState.standing);
        expect(state.displayState(state.team2Jammer), SeatState.paused);
        expect(state.bothJammersSitting, isFalse);
        expect(state.firstJammerOut, isNull);
        // Nothing has been swapped yet.
        expectJammerTimes(state, team1: secs(18), team2: secs(30));
      },
    );

    test('jam start releases the first; the second owes the time served', () {
      arriveBetweenJams();
      state.onJamStart();

      expectSeatOccupied(state.team1Jammer, '10');
      expectSeatState(state.team1Jammer, SeatState.done);
      expectJammerTimes(state, team1: zero, team2: secs(12));
      expect(state.team2Jammer.isRunning, isTrue);
      expect(state.swapSatTime(1), secs(12));
      expectPending(null, null);
      expect(state.bothJammersSitting, isFalse);

      state.tick(secs(12));
      expectSeatState(state.team2Jammer, SeatState.done);
    });

    test('works the same with the teams the other way around', () {
      state.onJamStart();
      seatJammer(state, 2, '20');
      state.tick(secs(7));
      state.onJamEnd();
      seatJammer(state, 1, '10');

      expectPending(secs(7), zero);
      state.onJamStart();
      expectJammerTimes(state, team1: secs(7), team2: zero);
      expect(state.swapSatTime(2), secs(7));
    });

    test('an arrival started from the open card swaps too', () {
      state.onJamStart();
      state.startSeatAnonymously(state.team1Jammer);
      state.tick(secs(12));
      state.onJamEnd();
      state.startSeatAnonymously(state.team2Jammer);

      expectPending(zero, secs(12));
      state.onJamStart();
      expectJammerTimes(state, team1: zero, team2: secs(12));
    });

    test('both arriving between jams are released at the jam start', () {
      seatJammer(state, 1, '10');
      seatJammer(state, 2, '20');

      expectPending(zero, zero);
      state.onJamStart();
      expectJammerTimes(state, team1: zero, team2: zero);
      expectSeatState(state.team1Jammer, SeatState.done);
      expectSeatState(state.team2Jammer, SeatState.done);
    });

    test('an extra arriving penalty is served in full', () {
      arriveBetweenJams(arrivingPenalties: 2);

      expectPending(zero, secs(42));
      state.onJamStart();
      expectJammerTimes(state, team1: zero, team2: secs(42));
      expect(state.team2Jammer.unmatchedPenalties, 1);
    });

    test('a first jammer with two penalties keeps the unpaired one', () {
      arriveBetweenJams(sittingPenalties: 2);

      expectPending(secs(18), zero);
      expect(state.displayState(state.team1Jammer), SeatState.paused);
      expect(state.displayState(state.team2Jammer), SeatState.standing);
      state.onJamStart();
      expectJammerTimes(state, team1: secs(18), team2: zero);
      expect(state.team1Jammer.isRunning, isTrue);
    });

    test('a penalty given to the first jammer between jams is included', () {
      arriveBetweenJams();
      state.addPenaltyToSeat(state.team1Jammer);

      expectPending(secs(18), zero);
    });

    test('no swap with a first jammer who finished as the jam ended', () {
      arriveBetweenJams(served: 30);

      expectPending(null, null);
      state.onJamStart();
      expectSeatEmpty(state.team1Jammer);
      expectTimeRemaining(state.team2Jammer, secs(30));
    });

    test('no swap with time already owed from an earlier swap', () {
      state.onJamStart();
      seatJammer(state, 1, '10');
      state.tick(secs(12));
      seatJammer(state, 2, '20');
      state.clearSeat(state.team1Jammer);
      state.tick(secs(2));
      state.onJamEnd();
      seatJammer(state, 1, '10');

      expectPending(null, null);
      expect(state.bothSittingReason(1), JammerBoxReason.newPenalty);
      state.onJamStart();
      expectJammerTimes(state, team1: secs(30), team2: secs(10));
    });

    test('time owed from an earlier swap is kept through a second one', () {
      state.onJamStart();
      seatJammer(state, 1, '10');
      state.tick(secs(15));
      seatJammer(state, 2, '20', penalties: 2);
      state.clearSeat(state.team1Jammer);
      state.tick(secs(10));
      state.onJamEnd();
      seatJammer(state, 1, '11');

      expectPending(zero, secs(5));
      state.onJamStart();
      expectJammerTimes(state, team1: zero, team2: secs(5));
      expect(state.team2Jammer.isRunning, isTrue);
    });

    test('clearing a jammer seated by mistake calls off the swap', () {
      arriveBetweenJams();
      state.clearSeat(state.team2Jammer);

      expectPending(null, null);
      expectSeatState(state.team1Jammer, SeatState.paused);
      state.onJamStart();
      expectTimeRemaining(state.team1Jammer, secs(18));
      expect(state.team1Jammer.isRunning, isTrue);
    });

    test('time corrected between jams counts in the swap', () {
      arriveBetweenJams();
      state.adjustTime(state.team1Jammer, secs(-3)); // sat 15, not 12
      expectPending(zero, secs(15));
      state.adjustTime(state.team2Jammer, secs(2));
      expectPending(zero, secs(17));

      state.onJamStart();
      expectJammerTimes(state, team1: zero, team2: secs(17));
    });

    test('tapping a jammer waiting on a swap does not start their timer', () {
      arriveBetweenJams();
      state.toggleSeatTimer(state.team1Jammer);
      state.toggleSeatTimer(state.team2Jammer);

      expect(state.team1Jammer.isRunning, isFalse);
      expect(state.team2Jammer.isRunning, isFalse);
    });

    test('the swap is recorded in both trips when the jam starts', () {
      arriveBetweenJams();
      final trips = state.history.current!.trips;
      expect(trips.any((t) => t.isSwap), isFalse);

      state.onJamStart();
      expect(trips.map((t) => t.noteTexts.single), [
        'jammer swap, sat 0:12',
        'jammer swap, owes 0:12',
      ]);
    });

    test('a blocker arriving between jams does not cause a swap', () {
      state.onJamStart();
      seatJammer(state, 1, '10');
      state.tick(secs(12));
      state.onJamEnd();
      final blocker = seatBlocker(state, 2, '22');

      expectPending(null, null);
      expect(state.swapTimeAtJamStart(blocker), isNull);
      state.onJamStart();
      expectTimeRemaining(state.team1Jammer, secs(18));
      expectTimeRemaining(blocker, secs(30));
    });
  });

  group('jerseyColor()', () {
    const white = Color(0xFFFFFFFF);
    const black = Color(0xFF000000);
    const red = Color(0xFFE53935);
    const blue = Color(0xFF2979FF);

    void setColors(
      int team, {
      Color? text,
      Color? background,
      Color? halo,
      String source = 'operator',
    }) {
      state.updateTeamColor(team, source, 'fg', text);
      state.updateTeamColor(team, source, 'bg', background);
      state.updateTeamColor(team, source, 'glow', halo);
    }

    void expectJerseys(Color team1, Color team2) {
      expect(state.jerseyColor(1), team1);
      expect(state.jerseyColor(2), team2);
    }

    test('defaults to white and black offline', () {
      expectJerseys(white, black);
    });

    test('teams without scoreboard colors look the same', () {
      state
        ..setConnectionStatus(ConnectionStatus.connected)
        ..updateTeam(1, name: 'Black')
        ..updateTeam(2, name: 'White');
      expectJerseys(neutralTeamColor, neutralTeamColor);

      state.setConnectionStatus(ConnectionStatus.disconnected);
      expectJerseys(neutralTeamColor, neutralTeamColor);
    });

    test('a team without a scoreboard color stays neutral', () {
      state.setConnectionStatus(ConnectionStatus.connected);
      setColors(1, background: black);
      expectJerseys(black, neutralTeamColor);
    });

    test('box history uses the same colors as the cards', () {
      state.setConnectionStatus(ConnectionStatus.connected);
      setColors(1, background: white);
      setColors(2, halo: black);
      final teams = state.history.describeTeams!();
      expect(teams[1]!.color, white.toARGB32());
      expect(teams[2]!.color, black.toARGB32());
    });

    test('uses the background, then the halo', () {
      setColors(1, text: white, background: red, halo: black);
      setColors(2, text: white, halo: blue);
      expectJerseys(red, blue);
    });

    test('never uses the text', () {
      state.setConnectionStatus(ConnectionStatus.connected);
      setColors(1, text: red);
      setColors(2, text: blue, source: 'penalty');
      expectJerseys(neutralTeamColor, neutralTeamColor);
    });

    test('takes PLT, penalty, operator, then scoreboard colors', () {
      setColors(1, background: black, source: 'scoreboard');
      expect(state.jerseyColor(1), black);
      setColors(1, halo: white);
      expect(state.jerseyColor(1), white);
      setColors(1, background: blue, source: 'penalty');
      expect(state.jerseyColor(1), blue);
      setColors(1, halo: red, source: 'plt');
      expect(state.jerseyColor(1), red);
      // Text alone doesn't count, so the next set is used.
      setColors(1, text: black, source: 'plt');
      expect(state.jerseyColor(1), blue);
    });

    test('a color picked here replaces the scoreboard one until cleared', () {
      state.setConnectionStatus(ConnectionStatus.connected);
      setColors(1, background: black);
      setColors(2, background: white, source: 'penalty');
      state.pickJerseyColor(1, red);
      state.pickJerseyColor(2, blue);
      expectJerseys(red, blue);

      setColors(1, background: blue);
      expect(state.jerseyColor(1), red);
      state.pickJerseyColor(1, null);
      expectJerseys(blue, blue);
    });

    test('uses the jersey color picked in the app, not its background', () {
      state.updateTeam(1, bgColor: blue);
      expect(state.jerseyColor(1), white);
      state.updateTeam(1, fgColor: red);
      expect(state.jerseyColor(1), red);
    });
  });

  group('distinctName()', () {
    (String, String) distinct(String name1, String name2) {
      final state = makeState()
        ..updateTeam(1, name: name1)
        ..updateTeam(2, name: name2);
      return (state.distinctName(1), state.distinctName(2));
    }

    test('drops the words both names start with', () {
      expect(distinct('G2 - Tootsies - Salt', 'G2 - Tootsies - Pepper'), (
        'Salt',
        'Pepper',
      ));
    });

    test('keeps names that share nothing at the start', () {
      expect(distinct('River City', 'Lake City'), ('River City', 'Lake City'));
    });

    test('never leaves a name empty', () {
      expect(distinct('Salt', 'Salt'), ('Salt', 'Salt'));
      expect(distinct('River City', 'River City B'), ('City', 'City B'));
    });
  });
}
