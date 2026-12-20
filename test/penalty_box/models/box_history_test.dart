import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jam_ready/models/box_trip.dart';
import 'package:jam_ready/models/penalty_box_state.dart';

import '../test_helpers.dart';

void main() {
  late DateTime now;
  late PenaltyBoxState state;

  setUp(() {
    now = DateTime(2026, 12, 20, 19);
    state = makeState();
  });

  /// Runs [body] on a clock that [wait] moves, along with the seat timers.
  void timed(void Function() body) => withClock(Clock(() => now), body);
  void wait(int seconds) {
    now = now.add(Duration(seconds: seconds));
    state.tick(Duration(seconds: seconds));
  }

  void connect({int period = 1, int jam = 3, int clockSeconds = 600}) {
    state.setConnectionStatus(ConnectionStatus.connected);
    state.setJamInfo(period, jam);
    state.periodClock = Duration(seconds: clockSeconds);
  }

  void startJam(int period, int jam) {
    state.setJamInfo(period, jam);
    state.onJamStart();
  }

  List<BoxTrip> trips() => state.history.current?.trips ?? const [];

  group('in and out', () {
    test(
      'records times, jam, and period clock',
      () => timed(() {
        connect();
        state.onJamStart();
        final start = now;
        final seat = seatBlocker(state, 1, '42');
        expect(state.history.isOpen(trips().single), isTrue);
        wait(30);
        state.periodClock = const Duration(seconds: 570);
        state.clearSeat(seat);

        final trip = trips().single;
        expect(trip.inAt, start);
        expect(trip.outAt, start.add(const Duration(seconds: 30)));
        expect(trip.jam, (period: 1, jam: 3));
        expect(trip.inClock, const Duration(minutes: 10));
        expect(trip.outClock, const Duration(seconds: 570));
        expect(trip.number, '42');
        expect(trip.betweenJams, isFalse);
        expect(trip.noteTexts, isEmpty);
        expect(state.history.isOpen(trip), isFalse);
      }),
    );

    test(
      'a number set later replaces "#?"',
      () => timed(() {
        state.onJamStart();
        state.startSeatAnonymously(state.team1Blocker1);
        expect(trips().single.numberLabel, '#?');
        state.setSkaterNumber(state.team1Blocker1, '7');
        expect(trips().single.numberLabel, '#7');
      }),
    );

    test(
      'a jammer at 0:00 is out when the next jam starts',
      () => timed(() {
        connect();
        state.onJamStart();
        seatJammer(state, 1, '10');
        wait(30);
        state.onJamEnd();
        wait(20);
        startJam(1, 4);
        expect(trips().single.outAt, now);
        expect(trips().single.jam, (period: 1, jam: 3));
        expect(trips().single.outJam, (period: 1, jam: 4));
      }),
    );

    test(
      'offline trips have no jam or clock',
      () => timed(() {
        state.onJamStart();
        seatBlocker(state, 1, '42');
        expect(trips().single.jam, isNull);
        expect(trips().single.afterJam, isNull);
        expect(trips().single.inClock, isNull);
        expect(state.history.current!.isRemote, isFalse);
      }),
    );

    test(
      'a queued skater gets their own trip',
      () => timed(() {
        state.onJamStart();
        final seat = seatBlocker(state, 1, '1');
        state.addToQueue(teamIdx: 1, number: '2', position: seat.position);
        wait(30);
        state.clearSeat(seat);
        expect(trips().map((t) => t.number), ['1', '2']);
        expect(trips().map(state.history.isOpen), [false, true]);
      }),
    );
  });

  group('early and late', () {
    List<String> releaseAfter(int seconds) {
      state.onJamStart();
      final seat = seatBlocker(state, 1, '42');
      wait(seconds);
      state.clearSeat(seat);
      return trips().single.noteTexts;
    }

    test(
      'early',
      () => timed(() {
        expect(releaseAfter(18), ['released 0:12 early']);
      }),
    );
    test(
      '2s late is tap delay',
      () => timed(() {
        expect(releaseAfter(32), isEmpty);
      }),
    );
    test(
      '3s late is flagged',
      () => timed(() {
        expect(releaseAfter(33), ['released 0:03 late']);
      }),
    );
  });

  group('mistaps', () {
    test(
      'under 5 seconds is dropped, 5 seconds is kept',
      () => timed(() {
        state.onJamStart();
        var seat = seatBlocker(state, 1, '42');
        wait(4);
        state.clearSeat(seat);
        expect(trips(), isEmpty);
        expect(state.history.games, isEmpty);

        seat = seatBlocker(state, 1, '42');
        wait(5);
        state.clearSeat(seat);
        expect(trips(), hasLength(1));
      }),
    );

    test(
      'a short trip in a jammer swap is kept',
      () => timed(() {
        state.onJamStart();
        final first = seatJammer(state, 1, '10');
        wait(3);
        final second = seatJammer(state, 2, '20');
        state.clearSeat(first);
        wait(3);
        state.clearSeat(second);

        expect(trips().map((t) => t.noteTexts), [
          ['jammer swap, sat 0:03'],
          ['jammer swap, owes 0:03'],
        ]);
      }),
    );

    test(
      'both jammers sitting without a swap is not a swap',
      () => timed(() {
        state.onJamStart();
        seatJammer(state, 1, '10');
        wait(12);
        final second = seatJammer(state, 2, '20');
        state.clearSeat(state.team1Jammer);
        // No unmatched penalty on #20: the returning jammer serves in full.
        seatJammer(state, 1, '10');
        expect(trips().last.isSwap, isFalse);
        state.clearSeat(second);
      }),
    );
  });

  test(
    'corrections are noted',
    () => timed(() {
      state.onJamStart();
      final seat = seatBlocker(state, 1, '42');
      state.addPenaltyToSeat(seat);
      state.adjustTime(seat, const Duration(seconds: -5));
      state.toggleSeatTimer(seat);
      state.toggleSeatTimer(seat);
      expect(trips().single.noteTexts, [
        '2 penalties',
        '30s penalty added',
        'time adjusted -5s',
        'paused by hand',
        'started by hand',
      ]);
      state.removePenaltyFromSeat(seat);
      expect(trips().single.penalties, 1);
      expect(trips().single.noteTexts.last, '30s penalty removed');
    }),
  );

  group('sitting between jams', () {
    BoxTrip sitAfter(int period, int jam) {
      connect(period: period, jam: jam);
      seatBlocker(state, 1, '42');
      final trip = trips().single;
      expect(trip.betweenJams, isTrue);
      expect(trip.jam, isNull);
      return trip;
    }

    test(
      'takes the next jam',
      () => timed(() {
        final trip = sitAfter(1, 3);
        startJam(1, 4);
        expect(trip.jam, (period: 1, jam: 4));
      }),
    );

    test(
      'takes jam 1 of period 2 at halftime',
      () => timed(() {
        final trip = sitAfter(1, 18);
        startJam(2, 1);
        expect(trip.jam, (period: 2, jam: 1));
      }),
    );

    test(
      'is unknown if a jam was missed',
      () => timed(() {
        final trip = sitAfter(1, 3);
        startJam(1, 5);
        expect(trip.jam, isNull);
        expect(trip.afterJam, isNull);
      }),
    );

    test(
      'waits while the jam number has not changed yet',
      () => timed(() {
        final trip = sitAfter(1, 3);
        state.onJamStart();
        expect(trip.afterJam, isNotNull);
        state.setJamInfo(1, 4);
        state.recordRunningJam();
        expect(trip.jam, (period: 1, jam: 4));
      }),
    );

    test(
      'leaving before the jam starts has no out jam',
      () => timed(() {
        final trip = sitAfter(1, 3);
        now = now.add(const Duration(seconds: 10));
        state.clearSeat(state.team1Blocker1);
        startJam(1, 4);
        expect(trip.jam, (period: 1, jam: 4));
        expect(trip.outJam, isNull);
      }),
    );
  });

  test(
    'cumulative penalties follow numbers per team',
    () => timed(() {
      state.onJamStart();
      void trip(int team, String number, {int extra = 0}) {
        final seat = seatBlocker(state, team, number);
        for (var i = 0; i < extra; i++) {
          state.addPenaltyToSeat(seat);
        }
        wait(10);
        state.clearSeat(seat);
      }

      trip(1, '42');
      trip(2, '42');
      trip(1, '?');
      trip(1, '42', extra: 1);
      final game = state.history.current!;
      List<int?> totals() {
        final counts = game.cumulativePenalties();
        return [for (final t in game.trips) counts[t]];
      }

      expect(totals(), [1, 1, null, 3]);
      state.history.correctNumber(game, game.trips[2], '42');
      expect(totals(), [1, 1, 2, 4]);
    }),
  );

  group('games', () {
    test(
      'a new game leaves open trips without an out time',
      () => timed(() {
        connect();
        state.history.startGame('one');
        seatBlocker(state, 1, '42');
        final trip = trips().single;
        state.clearTimersForNewGame();
        state.history.startGame('two');
        expect(state.history.current, isNull);
        expect(state.history.isOpen(trip), isFalse);
        expect(trip.outAt, isNull);

        state.history.startGame('one');
        expect(trips().single, same(trip));
      }),
    );

    test(
      'trips from before the game was identified join it',
      () => timed(() {
        connect();
        final history = state.history;
        history.restore([
          BoxHistoryGame(
            id: 'saved',
            crgGameId: 'one',
            startedAt: now,
            isRemote: true,
            teams: const {},
            trips: [
              BoxTrip(
                teamIndex: 1,
                inAt: now.subtract(const Duration(minutes: 1)),
                position: state.team1Blocker1.position,
                number: '1',
              ),
            ],
          ),
        ]);
        seatBlocker(state, 1, '2');
        history.startGame('one');
        expect(trips().map((t) => t.number), ['1', '2']);
        expect(history.games, hasLength(1));
        expect(history.isOpen(trips().last), isTrue);
      }),
    );

    test('keeps 10 games, and none older than 3 days', () {
      BoxHistoryGame game(int i, Duration age) => BoxHistoryGame(
        id: '$i',
        startedAt: now.subtract(age),
        isRemote: false,
        teams: const {},
        trips: [
          BoxTrip(
            teamIndex: 1,
            inAt: now,
            position: state.team1Blocker1.position,
          ),
        ],
      );
      final recent = [for (var i = 0; i < 12; i++) game(i, Duration(hours: i))];
      expect(retainedGames(recent.reversed, now).map((g) => g.id), [
        for (var i = 0; i < 10; i++) '$i',
      ]);
      expect(
        retainedGames([game(0, const Duration(days: 3))], now),
        isNotEmpty,
      );
      expect(
        retainedGames([game(0, const Duration(days: 3, seconds: 1))], now),
        isEmpty,
      );
    });
  });

  test(
    'survives a JSON round trip',
    () => timed(() {
      connect();
      state.onJamStart();
      final first = seatJammer(state, 1, '10');
      wait(12);
      seatJammer(state, 2, '20');
      state.clearSeat(first);
      state.onJamEnd();
      seatBlocker(state, 2, '?');
      final json = state.history.current!.toJson();
      expect(BoxHistoryGame.fromJson(json).toJson(), json);
    }),
  );
}
