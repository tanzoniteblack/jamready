import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import 'box_trip.dart';
import 'skater_seat.dart';

/// What the scoreboard says right now; every field is null or false offline.
typedef ScoreboardMoment = ({bool connected, JamRef? jam, Duration? clock});

/// Records box trips as seats change, and holds recent games' trips.
///
/// Open trips are tracked by seat ID. Nothing here affects penalty timing.
class BoxHistory extends ChangeNotifier {
  /// Trips shorter than this are taken as mistaps and dropped on release,
  /// unless a jammer swap was involved.
  static const mistapLimit = Duration(seconds: 5);

  BoxHistory({this.describeTeams});

  /// The current teams, copied into the current game whenever it is saved.
  final Map<int, BoxHistoryTeam> Function()? describeTeams;

  /// Called with a game whose trips changed. A game left with no trips should
  /// no longer be stored.
  void Function(BoxHistoryGame game)? onGameChanged;

  final List<BoxHistoryGame> _games = [];
  final Map<String, BoxTrip> _open = {};
  BoxHistoryGame? _current;
  String? _crgGameId;

  /// The game being recorded, or null until it has a trip.
  BoxHistoryGame? get current =>
      (_current?.trips.isEmpty ?? true) ? null : _current;

  /// Recent games with trips, most recently active first.
  List<BoxHistoryGame> get games => retainedGames(_games, clock.now());

  /// Adds games saved by an earlier run.
  void restore(Iterable<BoxHistoryGame> saved) {
    final known = _games.map((g) => g.id).toSet();
    _games.addAll(saved.where((g) => !known.contains(g.id)));
    notifyListeners();
  }

  /// Switches to the scoreboard game [crgGameId], carrying on with its trips
  /// if some were already recorded.
  void startGame(String crgGameId) {
    if (_crgGameId == crgGameId) return;
    final unidentified = _crgGameId == null ? _current : null;
    _crgGameId = crgGameId;
    final existing = _games.where((g) => g.crgGameId == crgGameId).firstOrNull;

    if (unidentified == null) {
      _open.clear();
      _current = existing;
    } else if (existing == null) {
      // Trips recorded before the scoreboard named its game belong to it.
      unidentified.crgGameId = crgGameId;
      _changed(unidentified);
    } else {
      existing.trips
        ..addAll(unidentified.trips)
        ..sort((a, b) => a.inAt.compareTo(b.inAt));
      unidentified.trips.clear();
      _games.remove(unidentified);
      onGameChanged?.call(unidentified);
      _current = existing;
      _changed(existing);
    }
    notifyListeners();
  }

  /// Leaves every open trip without an out time, for when the seats are
  /// cleared without the skaters being released.
  void abandonOpenTrips() {
    if (_open.isEmpty) return;
    _open.clear();
    notifyListeners();
  }

  bool isOpen(BoxTrip trip) => seatIdOf(trip) != null;

  /// The seat [trip]'s skater is still sitting in, if any.
  String? seatIdOf(BoxTrip trip) => _open.entries
      .where((e) => identical(e.value, trip))
      .map((e) => e.key)
      .firstOrNull;

  /// Records the skater now in [seat].
  void seated(
    SkaterSeat seat, {
    required bool jamRunning,
    required ScoreboardMoment at,
  }) {
    final now = clock.now();
    final game = _current ??= _newGame(now, at.connected);
    final trip = BoxTrip(
      teamIndex: seat.teamIndex,
      inAt: now,
      inClock: at.clock,
      number: seat.skaterNumber,
      position: seat.position,
      penalties: seat.penaltyCount,
      betweenJams: !jamRunning,
      jam: jamRunning ? at.jam : null,
      afterJam: jamRunning ? null : at.jam,
    );
    _open[seat.id] = trip;
    game.trips.add(trip);
    _changed(game);
  }

  BoxHistoryGame _newGame(DateTime now, bool connected) {
    final game = BoxHistoryGame(
      id: '${now.microsecondsSinceEpoch}',
      startedAt: now,
      isRemote: connected || _crgGameId != null,
      crgGameId: _crgGameId,
      teams: const {},
    );
    _games.add(game);
    return game;
  }

  /// Records the release of the skater in [seat], before the seat is cleared.
  void released(SkaterSeat seat, {required ScoreboardMoment at}) {
    final trip = _open.remove(seat.id);
    final game = _current;
    if (trip == null || game == null) return;
    final now = clock.now();
    if (now.difference(trip.inAt) < mistapLimit && !trip.isSwap) {
      game.trips.remove(trip);
    } else {
      trip
        ..outAt = now
        ..outClock = at.clock
        // Left before their jam even started: there is no jam to leave in.
        ..outJam = trip.afterJam == null ? at.jam : null
        ..early = seat.timeRemaining
        ..late = seat.overtime;
    }
    _changed(game);
  }

  /// Copies [seat]'s number, position and penalty count to its open trip,
  /// adding [note] if given.
  void updated(SkaterSeat seat, [TripNote? note]) {
    final trip = _open[seat.id];
    final game = _current;
    if (trip == null || game == null) return;
    trip
      ..number = seat.skaterNumber
      ..position = seat.position
      ..penalties = seat.penaltyCount;
    if (note != null) trip.notes.add(note);
    _changed(game);
  }

  /// Gives trips waiting on the next jam their period and jam number. Safe to
  /// call repeatedly while [jam] is running.
  void jamRunning(JamRef jam) {
    final game = _current;
    if (game == null) return;
    var changed = false;
    for (final trip in game.trips) {
      if (trip.resolveJam(jam)) changed = true;
    }
    if (changed) _changed(game);
  }

  /// Corrects the number on a trip whose skater has left the box. This is not
  /// activity, so it doesn't keep an old game around for longer.
  void correctNumber(BoxHistoryGame game, BoxTrip trip, String number) {
    trip.number = number;
    _publish(game);
  }

  void _changed(BoxHistoryGame game) {
    game.lastActivityAt = clock.now();
    _publish(game);
  }

  void _publish(BoxHistoryGame game) {
    final teams = describeTeams;
    if (teams != null && identical(game, _current)) game.teams = teams();
    onGameChanged?.call(game);
    notifyListeners();
  }
}
