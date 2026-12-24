import 'dart:math';

import 'package:flutter/material.dart';
import '../styles/team_colors.dart';
import 'box_history.dart';
import 'box_trip.dart';
import 'skater_seat.dart';

enum ConnectionStatus { disconnected, connecting, connected }

/// What a §4.4 swap leaves the sitting and arriving jammers with, and how long
/// the sitting jammer had served on the swapped penalties.
typedef _JammerSwapTimes = ({
  Duration sitting,
  Duration arriving,
  int sittingUnmatched,
  int arrivingUnmatched,
  Duration sat,
});

/// Why a jammer is in the box while the other jammer is too.
enum JammerBoxReason {
  /// Serving time handed over by a §4.4 swap.
  swapTime,

  /// Returned with a new penalty that no swap can pair.
  newPenalty,

  /// Both are sitting for some other reason (e.g. both seated between jams).
  inBox,
}

class TeamInfo {
  final int index;

  /// The full team name.
  String fullName;

  /// The scoreboard's name for its operator screens, usually shorter than
  /// [fullName]. Empty if none is set.
  String shortName = '';

  /// The name to show: the short one where available.
  String get name => shortName.isNotEmpty ? shortName : fullName;

  Color? _operatorFg;
  Color? _operatorBg;
  Color? _operatorGlow;
  Color? _penaltyFg;
  Color? _penaltyBg;
  Color? _penaltyGlow;
  Color? _localColor;
  Color? _localFg;
  Color? _localBg;
  Color? _localGlow;

  TeamInfo({required this.index, String name = '', Color? color})
    : fullName = name,
      _localColor = color;

  Color get _default => index == 1 ? Colors.white : Colors.black;

  /// Foreground color: penalty > operator > local/default.
  Color get fgColor =>
      _penaltyFg ?? _operatorFg ?? _localFg ?? _localColor ?? _default;

  /// Background color: penalty > operator > local/default.
  Color get bgColor =>
      _penaltyBg ?? _operatorBg ?? _localBg ?? _localColor ?? _default;

  /// Glow/accent color: penalty > operator > local/default.
  Color get glowColor =>
      _penaltyGlow ??
      _operatorGlow ??
      _localGlow ??
      _localFg ??
      _localColor ??
      _default;

  /// Primary team color (fg). Kept for backward compat with UI.
  Color get color => fgColor;
  set color(Color c) {
    _localColor = c;
    _localFg = c;
    _localBg = c;
    _localGlow = c;
  }

  void setLocalColors({Color? fg, Color? bg, Color? glow}) {
    if (fg != null) _localFg = fg;
    if (bg != null) _localBg = bg;
    if (glow != null) _localGlow = glow;
  }

  /// The scoreboard's text and background color for this team, both from the
  /// same set: a penalty text color says nothing about an operator background.
  ({Color? text, Color? background}) get _scoreboardColors =>
      _penaltyFg != null || _penaltyBg != null
      ? (text: _penaltyFg, background: _penaltyBg)
      : (text: _operatorFg, background: _operatorBg);

  /// Whether the scoreboard has two colors that could each be the jersey.
  bool get hasJerseyChoice =>
      _scoreboardColors.text != null && _scoreboardColors.background != null;

  /// The color the team wears. The scoreboard doesn't say which of its colors
  /// that is, so [preferText] picks between them when both are set.
  Color jerseyColor({required bool preferText}) {
    final (:text, :background) = _scoreboardColors;
    return (preferText ? text ?? background : background ?? text) ??
        _localFg ??
        _localColor ??
        _default;
  }

  /// Sets a scoreboard color, or clears it when [color] is null.
  void setRemoteColor(String source, String channel, Color? color) {
    switch ((source, channel)) {
      case ('operator', 'fg'):
        _operatorFg = color;
      case ('operator', 'bg'):
        _operatorBg = color;
      case ('operator', 'glow'):
        _operatorGlow = color;
      case ('penalty', 'fg'):
        _penaltyFg = color;
      case ('penalty', 'bg'):
        _penaltyBg = color;
      case ('penalty', 'glow'):
        _penaltyGlow = color;
    }
  }
}

class PenaltyBoxState extends ChangeNotifier {
  AppRole role;
  int? teamIndex; // for boxTimer role

  ConnectionStatus connectionStatus = ConnectionStatus.disconnected;
  String connectionMessage = 'Disconnected';

  bool jamRunning = false;
  int periodNumber = 1;
  int jamNumber = 0;

  /// Time on the scoreboard's period clock. Null when not connected.
  Duration? periodClock;

  /// The log of who sat in the box and when.
  late final BoxHistory history = BoxHistory(
    describeTeams: () => {
      for (final t in [team1, team2])
        t.index: (
          name: t.name,
          color: t.bgColor.toARGB32(),
          glow: t.glowColor.toARGB32(),
        ),
    },
  );

  ScoreboardMoment get _moment {
    final connected = connectionStatus == ConnectionStatus.connected;
    return (
      connected: connected,
      jam: connected ? (period: periodNumber, jam: jamNumber) : null,
      clock: connected ? periodClock : null,
    );
  }

  void _recordSeated(SkaterSeat seat) =>
      history.seated(seat, jamRunning: jamRunning, at: _moment);

  void _recordReleased(SkaterSeat seat) => history.released(seat, at: _moment);

  /// Tells the history which jam is running, so skaters seated before it are
  /// listed under it.
  void recordRunningJam() {
    final jam = _moment.jam;
    if (jamRunning && jam != null) history.jamRunning(jam);
  }

  // Set to true when CRG sends team names; used to detect remote name updates.
  bool teamNamesFromRemote = false;

  // Team info loaded from CRG (defaults to Salt/Pepper for local/offline use)
  final TeamInfo team1 = TeamInfo(index: 1, name: 'Salt', color: Colors.white);
  final TeamInfo team2 = TeamInfo(
    index: 2,
    name: 'Pepper',
    color: Colors.black,
  );

  // Roster from CRG: skaterNumber -> skaterId (uuid)
  final Map<String, String> _rosterTeam1 = {};
  final Map<String, String> _rosterTeam2 = {};

  // Numbers typed on this device during the current game, kept apart from the
  // roster so each can be cleared on its own.
  final Map<int, Set<String>> _typedNumbers = {1: {}, 2: {}};

  // Active seats: indexed by seat id
  // Seat layout (4 per team): jammer, blocker1–3
  // Team-1: idx 0–3; Team-2: idx 4–7
  final List<SkaterSeat> seats = [
    SkaterSeat(id: 't1j', teamIndex: 1, position: SkaterPosition.jammer),
    SkaterSeat(id: 't1b1', teamIndex: 1, position: SkaterPosition.blocker),
    SkaterSeat(id: 't1b2', teamIndex: 1, position: SkaterPosition.blocker),
    SkaterSeat(id: 't1b3', teamIndex: 1, position: SkaterPosition.blocker),
    SkaterSeat(id: 't2j', teamIndex: 2, position: SkaterPosition.jammer),
    SkaterSeat(id: 't2b1', teamIndex: 2, position: SkaterPosition.blocker),
    SkaterSeat(id: 't2b2', teamIndex: 2, position: SkaterPosition.blocker),
    SkaterSeat(id: 't2b3', teamIndex: 2, position: SkaterPosition.blocker),
  ];

  // Queue: skaters waiting for a seat to open (3rd+ blocker)
  final List<SkaterSeat> queue = [];
  int _queueIdCounter = 0;

  PenaltyBoxState({this.role = AppRole.pbm, this.teamIndex});

  TeamInfo teamInfo(int idx) => idx == 1 ? team1 : team2;

  int? get teamIndexFromRole => switch (role) {
    AppRole.team1BlockersOnly || AppRole.team1Full => 1,
    AppRole.team2Full || AppRole.team2BlockersOnly => 2,
    _ => null,
  };

  /// Whether team 2 is shown on the left in two-team views. CRG's team order
  /// says nothing about which side of the box each team sits on, so the
  /// officials can flip it to match what they see.
  bool sidesSwapped = false;

  /// Team indexes in on-screen order: (left, right).
  (int, int) get sideTeamIndexes => sidesSwapped ? (2, 1) : (1, 2);

  void swapSides() {
    sidesSwapped = !sidesSwapped;
    notifyListeners();
  }

  void setTimerView(AppRole newRole) {
    role = newRole;
    teamIndex = switch (newRole) {
      AppRole.team1BlockersOnly || AppRole.team1Full => 1,
      AppRole.team2Full || AppRole.team2BlockersOnly => 2,
      _ => null,
    };
    notifyListeners();
  }

  /// Clears active and queued penalty timers when the remote scoreboard moves
  /// to a different game. Rosters and typed numbers are cleared separately.
  void clearTimersForNewGame() {
    history.abandonOpenTrips();
    for (final seat in seats) {
      seat.clear();
    }
    queue.clear();
    _jammerSwap = null;
    _swapTimeTeam = null;
    notifyListeners();
  }

  /// Discards remote roster mappings so the next game snapshot is authoritative.
  void clearRemoteRosters() {
    _rosterTeam1.clear();
    _rosterTeam2.clear();
    _uuidToNumber1.clear();
    _uuidToNumber2.clear();
    _jammerUuids.clear();
    _lineupJammerUuids.clear();
    _fieldings.clear();
    _positions.clear();
  }

  SkaterSeat get team1Jammer => seats[0];
  SkaterSeat get team1Blocker1 => seats[1];
  SkaterSeat get team1Blocker2 => seats[2];
  SkaterSeat get team1Blocker3 => seats[3];
  SkaterSeat get team2Jammer => seats[4];
  SkaterSeat get team2Blocker1 => seats[5];
  SkaterSeat get team2Blocker2 => seats[6];
  SkaterSeat get team2Blocker3 => seats[7];

  SkaterSeat jammerSeat(int teamIdx) =>
      teamIdx == 1 ? team1Jammer : team2Jammer;

  // The most recent §4.4 swap that released a sitting jammer: which team's
  // jammer was released, and how long they had sat on the swapped penalties.
  // Kept until the other jammer leaves the box so the PBM can see what the
  // second jammer owes and why.
  ({int teamIndex, Duration sat})? _jammerSwap;

  /// How long this team's jammer sat before being released by a jammer swap,
  /// while the opposing jammer is still serving that swapped time.
  Duration? swapSatTime(int teamIdx) =>
      _jammerSwap?.teamIndex == teamIdx ? _jammerSwap!.sat : null;

  // Team whose jammer is serving time handed over by a §4.4 swap. Unlike
  // [_jammerSwap], this survives the released jammer returning, so both
  // jammer cards can explain why each is sitting.
  int? _swapTimeTeam;

  /// Both jammers have penalty time left at once — no swap is releasing
  /// either, now or when the next jam starts.
  bool get bothJammersSitting =>
      !jammerSwapPending &&
      [
        team1Jammer,
        team2Jammer,
      ].every((s) => s.isOccupied && s.timeRemaining > Duration.zero);

  /// Why this team's jammer is sitting while both jammers are, else null.
  JammerBoxReason? bothSittingReason(int teamIdx) {
    if (!bothJammersSitting) return null;
    if (_swapTimeTeam == null) return JammerBoxReason.inBox;
    return teamIdx == _swapTimeTeam
        ? JammerBoxReason.swapTime
        : JammerBoxReason.newPenalty;
  }

  /// While both jammers are sitting, the one with the least time left.
  SkaterSeat? get firstJammerOut => !bothJammersSitting
      ? null
      : team1Jammer.timeRemaining <= team2Jammer.timeRemaining
      ? team1Jammer
      : team2Jammer;

  bool _isJammerSeat(SkaterSeat seat) =>
      identical(seat, jammerSeat(seat.teamIndex));

  /// A new jammer trip in [seat] supersedes any swap state on that seat.
  void _startJammerTrip(SkaterSeat seat) {
    if (!_isJammerSeat(seat)) return;
    if (_jammerSwap?.teamIndex == seat.teamIndex) _jammerSwap = null;
    if (_swapTimeTeam == seat.teamIndex) _swapTimeTeam = null;
  }

  /// The second jammer leaving the box ends the swap the note explains.
  void _endJammerTrip(SkaterSeat seat) {
    if (!_isJammerSeat(seat)) return;
    if (_jammerSwap != null && _jammerSwap!.teamIndex != seat.teamIndex) {
      _jammerSwap = null;
    }
    if (_swapTimeTeam == seat.teamIndex) _swapTimeTeam = null;
  }

  List<SkaterSeat> blockerSeats(int teamIdx) => teamIdx == 1
      ? [team1Blocker1, team1Blocker2, team1Blocker3]
      : [team2Blocker1, team2Blocker2, team2Blocker3];

  List<SkaterSeat> queueForTeam(int teamIdx) =>
      queue.where((s) => s.teamIndex == teamIdx).toList();

  void setConnectionStatus(ConnectionStatus status, {String? message}) {
    connectionStatus = status;
    connectionMessage = message ?? status.name;
    if (status != ConnectionStatus.connected) periodClock = null;
    notifyListeners();
  }

  void updateTeam(
    int teamIdx, {
    String? name,
    String? shortName,
    Color? color,
    Color? fgColor,
    Color? bgColor,
  }) {
    final t = teamInfo(teamIdx);
    if (name != null) {
      t.fullName = name.isNotEmpty ? name : (teamIdx == 1 ? 'Salt' : 'Pepper');
      teamNamesFromRemote = true;
    }
    if (shortName != null) t.shortName = shortName;
    if (color != null) t.color = color;
    if (fgColor != null || bgColor != null) {
      t.setLocalColors(fg: fgColor, bg: bgColor, glow: fgColor ?? bgColor);
    }
    notifyListeners();
  }

  void setTeamColor(int teamIdx, Color color) =>
      updateTeam(teamIdx, color: color);

  // Teams whose jersey color the user has switched to the other candidate.
  final Set<int> _jerseySwitched = {};

  /// Teams entered as colored text on the same background can only be told
  /// apart by the text.
  bool get _jerseysAreText {
    final (a, b) = (team1._scoreboardColors, team2._scoreboardColors);
    return switch ((a.background, b.background, a.text, b.text)) {
      (final bg1?, final bg2?, final text1?, final text2?) =>
        looksAlike(bg1, bg2) && !looksAlike(text1, text2),
      _ => false,
    };
  }

  /// The color a team wears, for telling the teams apart at a glance.
  Color jerseyColor(int teamIdx) => teamInfo(teamIdx).jerseyColor(
    preferText: _jerseysAreText != _jerseySwitched.contains(teamIdx),
  );

  /// A team's name without the words both names start with, for tight spaces:
  /// "G2 - Salt" and "G2 - Pepper" are "Salt" and "Pepper".
  String distinctName(int teamIdx) {
    final words = teamInfo(teamIdx).name.split(' ');
    final other = teamInfo(3 - teamIdx).name.split(' ');
    var shared = 0;
    while (shared < min(words.length, other.length) - 1 &&
        words[shared] == other[shared]) {
      shared++;
    }
    return words.skip(shared).join(' ');
  }

  /// Switches a team between its scoreboard text and background color, for
  /// when the app took the wrong one for the jersey.
  void switchJerseyColor(int teamIdx) {
    if (!_jerseySwitched.remove(teamIdx)) _jerseySwitched.add(teamIdx);
    notifyListeners();
  }

  void updateTeamColor(
    int teamIdx,
    String source,
    String channel,
    Color? color,
  ) {
    teamInfo(teamIdx).setRemoteColor(source, channel, color);
    notifyListeners();
  }

  Map<String, String> _roster(int teamIdx) =>
      teamIdx == 1 ? _rosterTeam1 : _rosterTeam2;

  /// Records a skater's roster number, replacing any earlier number they had.
  /// An empty number removes the skater from the roster.
  void updateRoster(int teamIdx, String skaterNumber, String skaterId) {
    final roster = _roster(teamIdx);
    final numbersById = _uuidToNumber(teamIdx);
    final previous = numbersById.remove(skaterId);
    if (previous != null && roster[previous] == skaterId) {
      roster.remove(previous);
    }
    if (skaterNumber.isNotEmpty) {
      roster[skaterNumber] = skaterId;
      numbersById[skaterId] = skaterNumber;
    }
    // An open jammer seat shows the scoreboard jammer's number.
    notifyListeners();
  }

  String? lookupSkaterId(int teamIdx, String skaterNumber) =>
      _roster(teamIdx)[skaterNumber];

  // Reverse UUID→number lookup, used to resolve the scoreboard's jammer.
  final Map<String, String> _uuidToNumber1 = {};
  final Map<String, String> _uuidToNumber2 = {};
  Map<String, String> _uuidToNumber(int teamIdx) =>
      teamIdx == 1 ? _uuidToNumber1 : _uuidToNumber2;

  // The skater the scoreboard reports in the jammer role, per team. This is
  // deliberately not a seat: being on the track as jammer is not a penalty.
  final Map<int, String> _jammerUuids = {};

  // The skater in each team's lineup jammer position. Between jams this is the
  // upcoming jam's jammer, which CRG only reflects in skater roles once that
  // jam starts.
  final Map<int, String> _lineupJammerUuids = {};

  String? _jammerUuid(int teamIdx) =>
      _lineupJammerUuids[teamIdx] ?? _jammerUuids[teamIdx];

  /// Records a skater's role on the scoreboard. Only tracks who the jammer is;
  /// seat timers are never touched.
  void updateSkaterRole(int teamIdx, String uuid, String role) =>
      _updateJammer(teamIdx, () {
        if (role == 'Jammer') {
          _jammerUuids[teamIdx] = uuid;
        } else if (_jammerUuids[teamIdx] == uuid) {
          _jammerUuids.remove(teamIdx);
        }
      });

  /// Records the skater in a team's lineup jammer position (null when the
  /// position is empty). Seat timers are never touched.
  void updateLineupJammer(int teamIdx, String? uuid) =>
      _updateJammer(teamIdx, () {
        if (uuid == null || uuid.isEmpty) {
          _lineupJammerUuids.remove(teamIdx);
        } else {
          _lineupJammerUuids[teamIdx] = uuid;
        }
      });

  // Lineup tracking from the scoreboard, as skater numbers. CRG records a
  // fielding per started jam; a team's positions follow the running jam, or
  // the upcoming jam's lineup between jams.
  final Map<(int period, int jam, int team, String position), String>
  _fieldings = {};
  final Map<(int team, String position), String> _positions = {};

  /// Records the skater number fielded in [position] for a team in a jam.
  /// An empty or '?' number (CRG's placeholder) clears it.
  void updateFielding(
    int period,
    int jam,
    int teamIdx,
    String position,
    String? number,
  ) => _setLineupNumber(_fieldings, (period, jam, teamIdx, position), number);

  /// Records the skater number in a team's current lineup [position].
  void updatePosition(int teamIdx, String position, String? number) =>
      _setLineupNumber(_positions, (teamIdx, position), number);

  void _setLineupNumber<K>(Map<K, String> map, K key, String? number) {
    final before = map[key];
    if (number == null || number.isEmpty || number == '?') {
      map.remove(key);
    } else {
      map[key] = number;
    }
    if (map[key] != before) notifyListeners();
  }

  /// Numbers the scoreboard has on the track for a team: fielded in the
  /// current jam, or in the team's current lineup (which between jams is the
  /// upcoming jam). Empty when not connected or no lineup is tracked.
  Set<String> onTrackNumbers(int teamIdx) {
    if (connectionStatus != ConnectionStatus.connected) return const {};
    return {
      for (final MapEntry(key: (p, j, t, _), :value) in _fieldings.entries)
        if (p == periodNumber && j == jamNumber && t == teamIdx) value,
      for (final MapEntry(key: (t, _), :value) in _positions.entries)
        if (t == teamIdx) value,
    };
  }

  /// Applies [change] to the jammer tracking. When the team's jammer changes,
  /// any number preset on its open jammer seat is replaced by the new jammer.
  void _updateJammer(int teamIdx, void Function() change) {
    final before = _jammerUuid(teamIdx);
    change();
    if (_jammerUuid(teamIdx) == before) return;
    final seat = jammerSeat(teamIdx);
    if (seat.isEmpty) seat.presetNumber = '';
    notifyListeners();
  }

  /// Roster number of the team's current jammer on the scoreboard, if known:
  /// the lineup jammer, else the skater in the jammer role.
  String? jammerNumber(int teamIdx) {
    final uuid = _jammerUuid(teamIdx);
    return uuid == null ? null : _uuidToNumber(teamIdx)[uuid];
  }

  /// Number an open seat will use when its timer is started: one entered on
  /// the seat, else the scoreboard jammer for a jammer seat. Null if unknown
  /// or if the seat is already occupied.
  String? pendingNumber(SkaterSeat seat) {
    if (seat.isOccupied) return null;
    if (seat.presetNumber.isNotEmpty) return seat.presetNumber;
    return seat.position == SkaterPosition.jammer
        ? jammerNumber(seat.teamIndex)
        : null;
  }

  /// Number shown on a seat card: the seated skater, else [pendingNumber].
  String? displayNumber(SkaterSeat seat) =>
      seat.isOccupied ? seat.skaterNumber : pendingNumber(seat);

  /// Called whenever the typed numbers change, so they can be saved.
  VoidCallback? onTypedNumbersChanged;

  /// Numbers typed on this device during the current game.
  List<String> typedNumbers(int teamIdx) =>
      _typedNumbers[teamIdx]!.toList()..sort();

  /// Numbers to offer for a team in the current game: the scoreboard roster
  /// plus any typed on this device.
  List<String> knownNumbers(int teamIdx) => {
    ..._roster(teamIdx).keys,
    ..._typedNumbers[teamIdx]!,
  }.where((n) => n != '?').toList()..sort();

  /// Remembers a typed number. Numbers already on the roster are skipped, so
  /// they leave the list if the scoreboard removes them.
  void addTypedNumber(int teamIdx, String number) {
    if (number.isEmpty || number == '?') return;
    if (_roster(teamIdx).containsKey(number)) return;
    if (!_typedNumbers[teamIdx]!.add(number)) return;
    onTypedNumbersChanged?.call();
    notifyListeners();
  }

  /// Forgets every typed number, for when the game changes.
  void clearTypedNumbers() {
    for (final numbers in _typedNumbers.values) {
      numbers.clear();
    }
    onTypedNumbersChanged?.call();
    notifyListeners();
  }

  // While connected the roster is the scoreboard's current one, so only typed
  // numbers can be stale. Once disconnected, the roster can be stale too.
  bool get _rosterIsLive => connectionStatus == ConnectionStatus.connected;

  /// Whether [flushNumbers] would remove anything for a team.
  bool canFlushNumbers(int teamIdx) =>
      _typedNumbers[teamIdx]!.isNotEmpty ||
      (!_rosterIsLive && _roster(teamIdx).isNotEmpty);

  /// Empties a team's number list at the user's request. The roster is kept
  /// while connected; otherwise it comes back with the next connection.
  void flushNumbers(int teamIdx) {
    _typedNumbers[teamIdx]!.clear();
    if (!_rosterIsLive) {
      _roster(teamIdx).clear();
      _uuidToNumber(teamIdx).clear();
    }
    onTypedNumbersChanged?.call();
    notifyListeners();
  }

  void onJamStart() {
    jamRunning = true;
    recordRunningJam();
    final arrivedJammer = _jammerArrivedBetweenJams;

    // Start all occupied seat timers (jammers included — they auto-start on jam start)
    for (final seat in seats) {
      if (seat.isOccupied && !seat.isRunning) {
        seat.isRunning = true;
      }
      seat.arrivedBetweenJams = false;
    }

    // Release jammers at 0:00 that have served their time between jams
    _applyJammerSync();
    // A swap can't happen between jams, so it takes effect now.
    if (arrivedJammer != null) _applyJammerArrivalSync(arrivedJammer);

    notifyListeners();
  }

  void onJamEnd() {
    jamRunning = false;
    // Pause all running timers
    for (final seat in seats) {
      seat.isRunning = false;
    }
    notifyListeners();
  }

  void _applyJammerSync() {
    // WFTDA 4.4: jammers who are done (0:00) at jam start are released
    for (final seat in [team1Jammer, team2Jammer]) {
      if (seat.isOccupied && seat.timeRemaining <= Duration.zero) {
        _recordReleased(seat);
        _endJammerTrip(seat);
        seat.clear();
      }
    }
  }

  /// WFTDA §4.4 — jammer arrival sync.
  /// Called when a jammer is seated while a jam is running and the other
  /// jammer is already serving time, or at jam start for a jammer who was
  /// seated between jams. Synchronizes both clocks per the rules.
  void _applyJammerArrivalSync(SkaterSeat arriving) {
    final sitting = jammerSeat(arriving.teamIndex == 1 ? 2 : 1);
    if (!sitting.isRunning) return;
    final swap = _jammerSwapTimes(sitting: sitting, arriving: arriving);
    if (swap == null) return;

    final swapped =
        swap.arriving != arriving.timeRemaining ||
        swap.sitting < sitting.timeRemaining;
    arriving.timeRemaining = swap.arriving;
    sitting.timeRemaining = swap.sitting;
    sitting.unmatchedPenalties = swap.sittingUnmatched;
    arriving.unmatchedPenalties = swap.arrivingUnmatched;
    if (sitting.timeRemaining <= Duration.zero) {
      sitting.isRunning = false;
      _jammerSwap = (teamIndex: sitting.teamIndex, sat: swap.sat);
      if (swap.arriving > Duration.zero) _swapTimeTeam = arriving.teamIndex;
    }
    if (swap.arriving <= Duration.zero) arriving.isRunning = false;

    if (swapped) {
      history.updated(
        sitting,
        sitting.timeRemaining <= Duration.zero
            ? TripNote(TripNoteKind.swapReleased, swap.sat)
            : TripNote(TripNoteKind.swapReduced, sitting.timeRemaining),
      );
      history.updated(arriving, TripNote(TripNoteKind.swapOwes, swap.arriving));
    }
  }

  /// The times a §4.4 swap leaves both jammers with, or null if no swap
  /// applies. Changes nothing.
  ///
  /// Uses [SkaterSeat.unmatchedPenalties] instead of [SkaterSeat.penaltyCount]
  /// so penalties that were already paired in a prior swap are never
  /// re-matched.
  static _JammerSwapTimes? _jammerSwapTimes({
    required SkaterSeat sitting,
    required SkaterSeat arriving,
  }) {
    const pd = Duration(seconds: 30);
    if (sitting.isEmpty || arriving.isEmpty) return null;
    if (sitting.timeRemaining <= Duration.zero) return null;
    if (arriving.timeRemaining <= Duration.zero) return null;
    // All of sitting's penalties already matched — arriving serves full time
    if (sitting.unmatchedPenalties == 0) return null;

    // A completed penalty cannot be paired with a later arrival. Limit the
    // eligible penalties to the penalties that still have time remaining.
    final activePenalties =
        (sitting.timeRemaining.inMicroseconds + pd.inMicroseconds - 1) ~/
        pd.inMicroseconds;
    var sittingMax = pd * min(sitting.unmatchedPenalties, activePenalties);
    var arrivingMax = pd * arriving.penaltyCount;
    // The arriving jammer hasn't served anything yet, so any difference from
    // full time was entered by hand. It is kept on top of the swapped time.
    final adjustment = arriving.timeRemaining - arrivingMax;
    // Clamp sitting's eligible time to the unmatched portion
    var sittingTime = sitting.timeRemaining < sittingMax
        ? sitting.timeRemaining
        : sittingMax;
    // Time still owed on penalties paired in an earlier swap can't be reduced
    // again, so it stays on the clock.
    final settledTime = sitting.timeRemaining - sittingTime;
    var arrivingTime = arrivingMax;
    var sittingUnmatched = sitting.unmatchedPenalties;
    var arrivingUnmatched = arriving.unmatchedPenalties;
    // Time the sitting jammer has already served on the eligible penalties.
    final elapsed = sittingMax - sittingTime;

    // Cancel penalty pairs one-for-one (§4.4.2)
    while (sittingTime >= pd && arrivingTime >= pd) {
      sittingTime -= pd;
      arrivingTime -= pd;
      sittingMax -= pd;
      arrivingMax -= pd;
    }

    if (sittingMax == Duration.zero || arrivingMax == Duration.zero) {
      // One side fully cancelled — values already correct after loop
      sittingUnmatched = sittingMax.inSeconds ~/ 30;
      arrivingUnmatched = arrivingMax.inSeconds ~/ 30;
    } else if (sittingMax <= arrivingMax) {
      // §4.4.1 (extended): sitting released; arriving serves elapsed + any
      // extra unmatched penalties beyond what sitting had. sittingMax and
      // sittingTime have shrunk by the same cancelled amount, so the
      // remaining elapsed equals the original.
      arrivingTime = elapsed + (arrivingMax - sittingMax);
      sittingTime = Duration.zero;
      sittingUnmatched = 0;
      arrivingUnmatched = (arrivingMax - sittingMax).inSeconds ~/ 30;
    } else {
      // §4.4.3 nightmare: sitting has more unmatched — keep existing times
      arrivingTime = arrivingMax;
      sittingTime = sitting.timeRemaining - settledTime;
      // unmatched penalties unchanged for both
    }

    final adjustedArriving = arrivingTime + adjustment;
    return (
      sitting: sittingTime + settledTime,
      arriving: adjustedArriving.isNegative ? Duration.zero : adjustedArriving,
      sittingUnmatched: sittingUnmatched,
      arrivingUnmatched: arrivingUnmatched,
      sat: elapsed,
    );
  }

  /// The jammer seated since the last jam ended, whose arrival can't swap
  /// until the next jam starts. If both were, neither has served any time and
  /// it doesn't matter which one counts as arriving.
  SkaterSeat? get _jammerArrivedBetweenJams => [
    team2Jammer,
    team1Jammer,
  ].where((s) => s.isOccupied && s.arrivedBetweenJams).firstOrNull;

  /// Whether a jammer swap is waiting for the next jam to start.
  bool get jammerSwapPending => swapTimeAtJamStart(team1Jammer) != null;

  /// The time the jammer in [seat] will have once the next jam starts, while
  /// a swap is waiting for it; otherwise null. A jammer with zero should
  /// stand now and leaves as soon as the jam starts.
  ///
  /// Worked out from the seats each time, so corrections made between jams
  /// (a mistaken jammer cleared, time adjusted) are always reflected.
  Duration? swapTimeAtJamStart(SkaterSeat seat) {
    final arriving = _jammerArrivedBetweenJams;
    if (arriving == null || !_isJammerSeat(seat)) return null;
    final swap = _jammerSwapTimes(
      sitting: jammerSeat(arriving.teamIndex == 1 ? 2 : 1),
      arriving: arriving,
    );
    return identical(seat, arriving) ? swap?.arriving : swap?.sitting;
  }

  /// [seat]'s state as the officials should act on it: a jammer whom a
  /// pending swap will release has to stand before the jam starts.
  SeatState displayState(SkaterSeat seat) =>
      swapTimeAtJamStart(seat) == Duration.zero
      ? SeatState.standing
      : seat.state;

  void setJamInfo(int period, int jam) {
    periodNumber = period;
    jamNumber = jam;
    notifyListeners();
  }

  /// Called each timer tick (typically every 100ms) to decrement running seats.
  /// Seats whose time has run out accrue overtime while the jam runs, until
  /// the skater is released.
  void tick(Duration elapsed) {
    bool changed = false;
    for (final seat in seats) {
      if (seat.isRunning && seat.timeRemaining > Duration.zero) {
        final left = seat.timeRemaining - elapsed;
        if (left > Duration.zero) {
          seat.timeRemaining = left;
        } else {
          seat.timeRemaining = Duration.zero;
          seat.overtime += -left;
          seat.isRunning = false;
        }
        changed = true;
      } else if (jamRunning && seat.state == SeatState.done) {
        seat.overtime += elapsed;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  // --- Seat management actions ---

  void seatSkater({
    required SkaterSeat seat,
    required String number,
    required SkaterPosition position,
    int penaltyCount = 1,
  }) {
    seat.setSkater(number: number, pos: position, arrivedBetween: !jamRunning);
    _startJammerTrip(seat);
    // Add extra penalties before sync so the sync sees the full count
    for (var i = 1; i < penaltyCount; i++) {
      seat.addPenalty();
    }
    _recordSeated(seat);
    if (jamRunning) {
      seat.isRunning = true;
      if (position == SkaterPosition.jammer) _applyJammerArrivalSync(seat);
    }
    notifyListeners();
  }

  /// Starts a seat immediately — timer runs if jam is running. The number is
  /// the seat's [pendingNumber], otherwise placeholder '?'.
  void startSeatAnonymously(SkaterSeat seat) {
    seat.skaterNumber = pendingNumber(seat) ?? '?';
    seat.presetNumber = '';
    _startJammerTrip(seat);
    seat.timeRemaining = const Duration(seconds: 30);
    seat.penaltyCount = 1;
    seat.unmatchedPenalties = 1;
    seat.arrivedBetweenJams = !jamRunning;
    seat.isRunning = jamRunning;
    _recordSeated(seat);
    if (jamRunning && seat.position == SkaterPosition.jammer) {
      _applyJammerArrivalSync(seat);
    }
    notifyListeners();
  }

  /// Updates the skater number (and optionally position) on a seat. On an
  /// open seat the number is only preset: no time is started or assigned
  /// until the seat's timer is started.
  void setSkaterNumber(
    SkaterSeat seat,
    String number, {
    SkaterPosition? position,
  }) {
    if (seat.isEmpty) {
      seat.presetNumber = number;
    } else {
      seat.skaterNumber = number;
    }
    if (position != null) seat.position = position;
    history.updated(seat);
    addTypedNumber(seat.teamIndex, number);
    notifyListeners();
  }

  void addPenaltyToSeat(SkaterSeat seat) {
    seat.addPenalty();
    if (jamRunning && !seat.isRunning) {
      seat.isRunning = true;
    }
    history.updated(seat, const TripNote(TripNoteKind.penaltyAdded));
    notifyListeners();
  }

  void adjustTime(SkaterSeat seat, Duration delta) {
    final oldTime = seat.timeRemaining;
    final newTime = oldTime + delta;
    seat.timeRemaining = newTime.isNegative
        ? Duration.zero
        : newTime > const Duration(minutes: 5)
        ? const Duration(minutes: 5)
        : newTime;
    if (seat.timeRemaining > Duration.zero) seat.overtime = Duration.zero;
    if (seat.timeRemaining > Duration.zero && !seat.isRunning && jamRunning) {
      seat.isRunning = true;
    }
    if (seat.timeRemaining <= Duration.zero) seat.isRunning = false;
    final adjusted = Duration(
      seconds: ((seat.timeRemaining - oldTime).inMilliseconds / 1000).round(),
    );
    if (adjusted != Duration.zero) {
      history.updated(seat, TripNote(TripNoteKind.timeAdjusted, adjusted));
    }
    notifyListeners();
  }

  void removePenaltyFromSeat(SkaterSeat seat) {
    seat.removePenalty();
    seat.timeRemaining -= const Duration(seconds: 30);
    if (seat.timeRemaining <= Duration.zero) {
      seat.timeRemaining = Duration.zero;
      seat.isRunning = false;
    }
    history.updated(seat, const TripNote(TripNoteKind.penaltyRemoved));
    notifyListeners();
  }

  void clearSeat(SkaterSeat seat) {
    _recordReleased(seat);
    _endJammerTrip(seat);
    final teamQueue = queueForTeam(seat.teamIndex);
    if (teamQueue.isNotEmpty && seat.position != SkaterPosition.jammer) {
      final next = teamQueue.first;
      queue.remove(next);
      seat.setSkater(
        number: next.skaterNumber,
        pos: next.position,
        arrivedBetween: !jamRunning,
      );
      if (jamRunning) seat.isRunning = true;
      _recordSeated(seat);
    } else {
      seat.clear();
    }
    notifyListeners();
  }

  /// Adds a blocker to the queue (3rd blocker from same team).
  SkaterSeat addToQueue({
    required int teamIdx,
    required String number,
    required SkaterPosition position,
  }) {
    final queued = SkaterSeat(
      id: 'q${_queueIdCounter++}',
      teamIndex: teamIdx,
      position: position,
    );
    queued.skaterNumber = number;
    queue.add(queued);
    notifyListeners();
    return queued;
  }

  void removeFromQueue(SkaterSeat seat) {
    queue.remove(seat);
    notifyListeners();
  }

  void toggleSeatTimer(SkaterSeat seat) {
    if (!seat.isOccupied || seat.timeRemaining <= Duration.zero) return;
    // Time served before the jam starts would change what the swap leaves.
    if (!seat.isRunning && swapTimeAtJamStart(seat) != null) return;
    seat.isRunning = !seat.isRunning;
    history.updated(
      seat,
      TripNote(seat.isRunning ? TripNoteKind.started : TripNoteKind.paused),
    );
    notifyListeners();
  }

  void startJammerTimer(int teamIdx) {
    final seat = jammerSeat(teamIdx);
    if (seat.isOccupied && jamRunning) {
      seat.isRunning = true;
      notifyListeners();
    }
  }
}
