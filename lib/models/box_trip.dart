import 'skater_seat.dart';

/// Something that changed a trip's time other than the timer itself.
enum TripNoteKind {
  penaltyAdded,
  penaltyRemoved,
  timeAdjusted,
  paused,
  started,

  /// A §4.4 swap released this jammer after sitting for the note's amount.
  swapReleased,

  /// A §4.4 swap cut this sitting jammer's time down to the note's amount.
  swapReduced,

  /// A §4.4 swap left this arriving jammer owing the note's amount.
  swapOwes,
}

class TripNote {
  final TripNoteKind kind;
  final Duration amount;

  const TripNote(this.kind, [this.amount = Duration.zero]);

  bool get isSwap => switch (kind) {
    TripNoteKind.swapReleased ||
    TripNoteKind.swapReduced ||
    TripNoteKind.swapOwes => true,
    _ => false,
  };

  String get text => switch (kind) {
    TripNoteKind.penaltyAdded => '30s penalty added',
    TripNoteKind.penaltyRemoved => '30s penalty removed',
    TripNoteKind.timeAdjusted =>
      'time adjusted ${amount.isNegative ? '-' : '+'}'
          '${amount.inSeconds.abs()}s',
    TripNoteKind.paused => 'paused by hand',
    TripNoteKind.started => 'started by hand',
    TripNoteKind.swapReleased =>
      'jammer swap, sat ${formatPenaltyTime(amount)}',
    TripNoteKind.swapReduced =>
      'jammer swap, cut to ${formatPenaltyTime(amount)}',
    TripNoteKind.swapOwes => 'jammer swap, owes ${formatPenaltyTime(amount)}',
  };

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'ms': amount.inMilliseconds,
  };

  factory TripNote.fromJson(Map<String, dynamic> json) => TripNote(
    TripNoteKind.values.byName(json['kind'] as String),
    Duration(milliseconds: json['ms'] as int),
  );
}

/// A scoreboard period and jam number.
typedef JamRef = ({int period, int jam});

/// Whether [next] can be the first jam to start after [previous]. Jam numbers
/// restart each period unless the ruleset keeps counting.
bool _follows(JamRef next, JamRef previous) {
  final periods = next.period - previous.period;
  return (periods == 0 || periods == 1) &&
      (next.jam == previous.jam + 1 || next.jam == 1);
}

/// One skater's stay in the penalty box, from sitting down to release.
class BoxTrip {
  final int teamIndex;
  final DateTime inAt;

  /// Seated while no jam was running.
  final bool betweenJams;

  /// Period clock when the skater sat down, if a scoreboard was connected.
  final Duration? inClock;

  /// Empty or '?' when no number was set.
  String number;
  SkaterPosition position;
  int penalties;

  /// The jam the trip is listed under. Null while waiting for the next jam
  /// ([afterJam] is set), or when it isn't known.
  JamRef? jam;

  /// For a skater seated between jams: the jam before they sat down, until
  /// the next one starts.
  JamRef? afterJam;

  DateTime? outAt;
  Duration? outClock;
  JamRef? outJam;

  /// Penalty time left at release.
  Duration early;

  /// Jam time past 0:00 at release.
  Duration late;

  final List<TripNote> notes;

  BoxTrip({
    required this.teamIndex,
    required this.inAt,
    required this.position,
    this.number = '',
    this.betweenJams = false,
    this.inClock,
    this.penalties = 1,
    this.jam,
    this.afterJam,
    this.outAt,
    this.outClock,
    this.outJam,
    this.early = Duration.zero,
    this.late = Duration.zero,
    List<TripNote>? notes,
  }) : notes = notes ?? [];

  bool get hasNumber => number.isNotEmpty && number != '?';
  String get numberLabel => hasNumber ? '#$number' : '#?';
  String get positionLabel => position == SkaterPosition.jammer ? 'J' : 'B';
  bool get isSwap => notes.any((n) => n.isSwap);

  /// Releases less than this long after 0:00 are normal tap delay.
  static const lateThreshold = Duration(seconds: 3);

  /// Everything worth noting about the trip, as short phrases.
  List<String> get noteTexts => [
    if (penalties > 1) '$penalties penalties',
    ...notes.map((n) => n.text),
    if (early > Duration.zero) 'released ${formatPenaltyTime(early)} early',
    if (late >= lateThreshold)
      'released ${formatPenaltyTime(Duration(seconds: late.inSeconds))} late',
  ];

  /// Takes [started] as this trip's jam if it directly follows the jam the
  /// skater sat down after. Any other jam means one was missed, so the trip's
  /// jam is unknown. Returns whether the trip changed.
  bool resolveJam(JamRef started) {
    final after = afterJam;
    // An unchanged number means the new one hasn't arrived yet.
    if (after == null || started == after) return false;
    if (_follows(started, after)) jam = started;
    afterJam = null;
    return true;
  }

  Map<String, dynamic> toJson() => {
    'team': teamIndex,
    'in': inAt.millisecondsSinceEpoch,
    'betweenJams': betweenJams,
    'inClock': inClock?.inMilliseconds,
    'number': number,
    'position': position.name,
    'penalties': penalties,
    'jam': _jamToJson(jam),
    'afterJam': _jamToJson(afterJam),
    'out': outAt?.millisecondsSinceEpoch,
    'outClock': outClock?.inMilliseconds,
    'outJam': _jamToJson(outJam),
    'early': early.inMilliseconds,
    'late': late.inMilliseconds,
    'notes': [for (final n in notes) n.toJson()],
  };

  factory BoxTrip.fromJson(Map<String, dynamic> json) => BoxTrip(
    teamIndex: json['team'] as int,
    inAt: DateTime.fromMillisecondsSinceEpoch(json['in'] as int),
    betweenJams: json['betweenJams'] as bool,
    inClock: _durationFromJson(json['inClock']),
    number: json['number'] as String,
    position: SkaterPosition.values.byName(json['position'] as String),
    penalties: json['penalties'] as int,
    jam: _jamFromJson(json['jam']),
    afterJam: _jamFromJson(json['afterJam']),
    outAt: json['out'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(json['out'] as int),
    outClock: _durationFromJson(json['outClock']),
    outJam: _jamFromJson(json['outJam']),
    early: Duration(milliseconds: json['early'] as int),
    late: Duration(milliseconds: json['late'] as int),
    notes: [
      for (final n in json['notes'] as List)
        TripNote.fromJson(n as Map<String, dynamic>),
    ],
  );
}

List<int>? _jamToJson(JamRef? ref) =>
    ref == null ? null : [ref.period, ref.jam];

JamRef? _jamFromJson(dynamic json) =>
    json == null ? null : (period: json[0] as int, jam: json[1] as int);

Duration? _durationFromJson(dynamic ms) =>
    ms == null ? null : Duration(milliseconds: ms as int);

/// A team as it looked during a recorded game. Colors are ARGB values.
typedef BoxHistoryTeam = ({String name, int color, int glow});

/// Every box trip recorded during one game.
class BoxHistoryGame {
  final String id;
  final DateTime startedAt;

  /// Played against a scoreboard, so trips can have jam numbers.
  final bool isRemote;

  /// The scoreboard's ID for the game, once known.
  String? crgGameId;
  DateTime lastActivityAt;
  Map<int, BoxHistoryTeam> teams;

  /// Oldest first.
  final List<BoxTrip> trips;

  BoxHistoryGame({
    required this.id,
    required this.startedAt,
    required this.isRemote,
    required this.teams,
    this.crgGameId,
    DateTime? lastActivityAt,
    List<BoxTrip>? trips,
  }) : lastActivityAt = lastActivityAt ?? startedAt,
       trips = trips ?? [];

  String teamName(int teamIndex) => teams[teamIndex]?.name ?? 'Team $teamIndex';
  String get title => '${teamName(1)} vs ${teamName(2)}';

  /// Each numbered skater's running penalty count as of each trip, from the
  /// trips recorded here only. Trips without a number are left out.
  Map<BoxTrip, int> cumulativePenalties() {
    final counts = <(int, String), int>{};
    return {
      for (final trip in trips)
        if (trip.hasNumber)
          trip: counts.update(
            (trip.teamIndex, trip.number),
            (count) => count + trip.penalties,
            ifAbsent: () => trip.penalties,
          ),
    };
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'lastActivityAt': lastActivityAt.millisecondsSinceEpoch,
    'isRemote': isRemote,
    'crgGameId': crgGameId,
    'teams': {
      for (final MapEntry(:key, value: t) in teams.entries)
        '$key': {'name': t.name, 'color': t.color, 'glow': t.glow},
    },
    'trips': [for (final t in trips) t.toJson()],
  };

  factory BoxHistoryGame.fromJson(Map<String, dynamic> json) => BoxHistoryGame(
    id: json['id'] as String,
    startedAt: DateTime.fromMillisecondsSinceEpoch(json['startedAt'] as int),
    lastActivityAt: DateTime.fromMillisecondsSinceEpoch(
      json['lastActivityAt'] as int,
    ),
    isRemote: json['isRemote'] as bool,
    crgGameId: json['crgGameId'] as String?,
    teams: {
      for (final MapEntry(:key, value: t)
          in (json['teams'] as Map<String, dynamic>).entries)
        int.parse(key): (
          name: t['name'] as String,
          color: t['color'] as int,
          glow: t['glow'] as int,
        ),
    },
    trips: [
      for (final t in json['trips'] as List)
        BoxTrip.fromJson(t as Map<String, dynamic>),
    ],
  );
}

const maxHistoryGames = 10;
const maxHistoryAge = Duration(days: 3);

/// The games worth keeping at [now], most recently active first.
List<BoxHistoryGame> retainedGames(
  Iterable<BoxHistoryGame> games,
  DateTime now,
) =>
    (games
            .where(
              (g) =>
                  g.trips.isNotEmpty &&
                  now.difference(g.lastActivityAt) <= maxHistoryAge,
            )
            .toList()
          ..sort((a, b) => b.lastActivityAt.compareTo(a.lastActivityAt)))
        .take(maxHistoryGames)
        .toList();
