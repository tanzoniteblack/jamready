import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:math' hide log;
import 'package:flutter/material.dart';
import 'package:logger/logger.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;
import '../models/penalty_box_state.dart';
import 'penalty_alerts.dart';
import 'penalty_engine.dart';
import 'local_penalty_engine.dart';
import 'typed_number_store.dart';

class _LongStringOutput extends LogOutput {
  @override
  void output(OutputEvent event) => log(event.lines.join('\n'));
}

final _log = Logger(
  printer: PrettyPrinter(methodCount: 0, printEmojis: false, colors: true),
  output: _LongStringOutput(),
);

/// Remote penalty engine that connects to CRG Scoreboard via WebSocket.
/// Subscribes to jam clock and roster paths, reports penalties via Penalty command.
/// Also drives on-device timers (via embedded LocalPenaltyEngine).
class RemotePenaltyEngine extends PenaltyEngine {
  WebSocketChannel? _channel;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  final PenaltyBoxState _state;
  bool _isConnected = false;
  bool _isConnecting = false;
  bool _manualDisconnect = false;
  // Whether this connection's scoreboard reports InJam. Once it has, the jam
  // clock no longer says whether a jam is running: without auto-end, CRG
  // stops the clock at 2:00 while the jam goes on until it is called.
  bool _inJamReported = false;
  String? _currentGameId;
  int _reconnectAttempts = 0;
  String? _lastUrl;
  final Random _random = Random();
  late final LocalPenaltyEngine _localEngine;
  final WebSocketChannel Function(Uri)? _channelFactoryOverride;
  final void Function()? _wakelockEnableOverride;
  final void Function()? _wakelockDisableOverride;

  // Cached regex patterns for _parsePath (compiled once, not per message)
  static final _reTeamName = RegExp(
    r'ScoreBoard\.CurrentGame\.Team\((\d)\)\.Name$',
  );
  static final _reTeamShortName = RegExp(
    r'ScoreBoard\.CurrentGame\.Team\((\d)\)\.AlternateName\(operator\)$',
  );
  static final _reTeamColor = RegExp(
    r'ScoreBoard\.CurrentGame\.Team\((\d)\)\.Color\((operator|penalty)\.(fg|bg|glow)\)$',
  );
  static final _reSkaterNumber = RegExp(
    r'ScoreBoard\.CurrentGame\.Team\((\d)\)\.Skater\(([^)]+)\)\.RosterNumber$',
  );
  static final _reSkaterRole = RegExp(
    r'ScoreBoard\.CurrentGame\.Team\((\d)\)\.Skater\(([^)]+)\)\.Role$',
  );
  static final _reLineupJammer = RegExp(
    r'ScoreBoard\.CurrentGame\.Team\((\d)\)\.Position\(Jammer\)\.Skater$',
  );
  static final _reLegacySkater = RegExp(r'Game\.Team\((\d)\)\.Skater$');
  // Lineup tracking. CRG reports these under CurrentGame for our
  // registrations, but under Game(<id>) for clients registered that way.
  static const _game = r'ScoreBoard\.(?:CurrentGame|Game\([^)]+\))';
  static final _reFielding = RegExp(
    '$_game'
    r'\.Period\((\d+)\)\.Jam\((\d+)\)\.TeamJam\((\d)\)'
    r'\.Fielding\(([^)]+)\)\.SkaterNumber$',
  );
  static final _rePositionNumber = RegExp(
    '$_game'
    r'\.Team\((\d)\)\.Position\(([^)]+)\)\.RosterNumber$',
  );

  RemotePenaltyEngine(
    this._state, {
    PenaltyAlertScheduler? alerts,
    @visibleForTesting WebSocketChannel Function(Uri)? channelFactory,
    @visibleForTesting void Function()? wakelockEnable,
    @visibleForTesting void Function()? wakelockDisable,
  }) : _channelFactoryOverride = channelFactory,
       _wakelockEnableOverride = wakelockEnable,
       _wakelockDisableOverride = wakelockDisable {
    _localEngine = LocalPenaltyEngine(
      _state,
      alerts: alerts,
      jamMayStop: () => _isConnected,
    );
  }

  @override
  PenaltyBoxState get state => _state;

  @override
  bool get isLocal => !_isConnected;

  Future<void>? _localInit;

  /// Sets up the local engine. Runs once: reconnect attempts call this too,
  /// and re-initializing would restart the jam and reset the jam number.
  @override
  Future<void> initialize() => _localInit ??= _initialize();

  // Numbers saved by an earlier run, restored if its game is still current.
  TypedNumbers? _savedNumbers;

  Future<void> _initialize() async {
    _savedNumbers = await TypedNumberStore.load();
    _state.onTypedNumbersChanged = _saveTypedNumbers;
    await _localEngine.initialize();
  }

  /// Typed numbers belong to a game, so they are only saved once it is known.
  void _saveTypedNumbers() {
    final gameId = _currentGameId;
    if (gameId == null) return;
    TypedNumberStore.save((
      gameId: gameId,
      byTeam: {
        for (final t in const [1, 2]) t: _state.typedNumbers(t),
      },
    ));
  }

  void _onGameReported(String gameId) {
    final previous = _currentGameId;
    if (previous == gameId) return;
    _currentGameId = gameId;

    if (previous != null) {
      _log.i('New remote game detected; clearing timers and skater numbers');
      _state.clearTimersForNewGame();
      _state.clearRemoteRosters();
      _state.clearTypedNumbers();
      for (final team in const [1, 2]) {
        _state.pickJerseyColor(team, null);
      }
      _state.history.startGame(gameId);
      return;
    }

    _state.history.startGame(gameId);
    final saved = _savedNumbers;
    if (saved != null && saved.gameId == gameId) {
      for (final MapEntry(key: team, value: numbers) in saved.byTeam.entries) {
        for (final number in numbers) {
          _state.addTypedNumber(team, number);
        }
      }
    }
    _saveTypedNumbers();
  }

  Future<void> connect(String url) async {
    if (_isConnected || _isConnecting) return;
    _manualDisconnect = false;
    _lastUrl = url;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await initialize();

    try {
      _isConnecting = true;
      _state.setConnectionStatus(
        ConnectionStatus.connecting,
        message: 'Connecting...',
      );

      final uri = Uri.parse(url);
      final wsUrl = uri.replace(
        scheme: uri.scheme == 'https' ? 'wss' : 'ws',
        path: '/WS/',
        queryParameters: {'source': 'jambox', 'platform': 'mobile'},
      );

      final factory = _channelFactoryOverride ?? WebSocketChannel.connect;
      final channel = factory(wsUrl);
      _channel = channel;
      await channel.ready;

      if (_manualDisconnect) {
        _closeChannel();
        _disconnectCleanup();
        return;
      }

      _isConnected = true;
      _isConnecting = false;
      _reconnectAttempts = 0;
      _state.setConnectionStatus(
        ConnectionStatus.connected,
        message: 'Connected',
      );
      (_wakelockEnableOverride ?? WakelockPlus.enable)();

      // Events from a connection that has since been closed or replaced
      // must not tear down the current one.
      bool isCurrent() => identical(_channel, channel);

      channel.stream.listen(
        (message) {
          if (isCurrent()) _handleMessage(message);
        },
        onDone: () {
          if (!isCurrent()) return;
          _log.i('WebSocket closed');
          _disconnectCleanup();
          _scheduleReconnect();
        },
        onError: (error) {
          if (!isCurrent()) return;
          _log.e('WebSocket error: $error');
          _disconnectCleanup(error: error.toString());
          _scheduleReconnect();
        },
      );

      _registerPaths();
      _startHeartbeat();
    } catch (e) {
      _isConnecting = false;
      _disconnectCleanup(error: e.toString());
      _scheduleReconnect();
    }
  }

  void _registerPaths() {
    if (!_isConnected) return;

    final paths = [
      // Current game ID lets us distinguish a new game from a normal reset
      // between jams.
      'ScoreBoard.CurrentGame.Game',
      // Jam clock
      'ScoreBoard.CurrentGame.Clock(Jam).Running',
      'ScoreBoard.CurrentGame.Clock(Jam).Number',
      // Period clock
      'ScoreBoard.CurrentGame.Clock(Period).Number',
      'ScoreBoard.CurrentGame.Clock(Period).Time',
      // In-jam flag (more reliable than clock running for jam state)
      'ScoreBoard.CurrentGame.InJam',
      // Team names and colors
      'ScoreBoard.CurrentGame.Team(1).Name',
      'ScoreBoard.CurrentGame.Team(1).AlternateName(operator)',
      'ScoreBoard.CurrentGame.Team(1).Color(operator.fg)',
      'ScoreBoard.CurrentGame.Team(1).Color(operator.bg)',
      'ScoreBoard.CurrentGame.Team(1).Color(operator.glow)',
      'ScoreBoard.CurrentGame.Team(1).Color(penalty.fg)',
      'ScoreBoard.CurrentGame.Team(1).Color(penalty.bg)',
      'ScoreBoard.CurrentGame.Team(1).Color(penalty.glow)',
      'ScoreBoard.CurrentGame.Team(2).Name',
      'ScoreBoard.CurrentGame.Team(2).AlternateName(operator)',
      'ScoreBoard.CurrentGame.Team(2).Color(operator.fg)',
      'ScoreBoard.CurrentGame.Team(2).Color(operator.bg)',
      'ScoreBoard.CurrentGame.Team(2).Color(operator.glow)',
      'ScoreBoard.CurrentGame.Team(2).Color(penalty.fg)',
      'ScoreBoard.CurrentGame.Team(2).Color(penalty.bg)',
      'ScoreBoard.CurrentGame.Team(2).Color(penalty.glow)',
      // Roster (mainline CRG path)
      'Game.Team(1).Skater',
      'Game.Team(2).Skater',
      // Roster (alternate path used in some versions)
      'ScoreBoard.CurrentGame.Team(1).Skater(*).RosterNumber',
      'ScoreBoard.CurrentGame.Team(1).Skater(*).Name',
      'ScoreBoard.CurrentGame.Team(2).Skater(*).RosterNumber',
      'ScoreBoard.CurrentGame.Team(2).Skater(*).Name',
      // Skater role, so a jammer penalty timer can auto-fill the jammer number
      'ScoreBoard.CurrentGame.Team(1).Skater(*).Role',
      'ScoreBoard.CurrentGame.Team(2).Skater(*).Role',
      // Lineup jammer: between jams this is the upcoming jam's jammer, which
      // skater roles only reflect once that jam starts.
      'ScoreBoard.CurrentGame.Team(1).Position(Jammer).Skater',
      'ScoreBoard.CurrentGame.Team(2).Position(Jammer).Skater',
      // Lineup tracking, to show which skaters are on the track: per-jam
      // fieldings, plus positions for the upcoming jam's lineup between jams.
      'ScoreBoard.CurrentGame.Period(*).Jam(*).TeamJam(*).Fielding(*).SkaterNumber',
      'ScoreBoard.CurrentGame.Team(*).Position(*).RosterNumber',
    ];

    // Names removed while disconnected aren't mentioned in the new snapshot.
    for (final team in const [1, 2]) {
      _state.updateTeam(team, shortName: '');
    }

    _log.d('Registering paths');
    _channel?.sink.add(jsonEncode({'action': 'Register', 'paths': paths}));
  }

  void _handleMessage(dynamic message) {
    _log.d('Received: $message');

    if (!_isConnected) {
      _isConnected = true;
      _isConnecting = false;
      _reconnectAttempts = 0;
      _state.setConnectionStatus(
        ConnectionStatus.connected,
        message: 'Connected',
      );
      (_wakelockEnableOverride ?? WakelockPlus.enable)();
    }

    try {
      final decoded = jsonDecode(message as String);
      if (decoded is! Map<String, dynamic>) return;

      Map<String, dynamic>? stateMap;
      if (decoded.containsKey('state')) {
        stateMap = decoded['state'] as Map<String, dynamic>?;
      } else if (decoded.containsKey('updates')) {
        stateMap = decoded['updates'] as Map<String, dynamic>?;
      }

      if (stateMap != null) {
        _parseState(stateMap);
      }
    } catch (e) {
      _log.e('Error parsing message: $e');
    }
  }

  /// Phase 1: parse a raw WS state map into a typed delta with no side effects.
  _WsDelta _buildDelta(Map<String, dynamic> stateMap) {
    final delta = _WsDelta();
    for (final entry in stateMap.entries) {
      final key = entry.key;
      final value = entry.value;

      if (key == 'ScoreBoard.CurrentGame.InJam') {
        delta.inJam = value == true || value == 'true';
        continue;
      }
      if (key == 'ScoreBoard.CurrentGame.Game') {
        delta.gameId = value?.toString();
        continue;
      }
      if (key == 'ScoreBoard.CurrentGame.Clock(Jam).Running') {
        delta.jamClockRunning = value == true || value == 'true';
        continue;
      }
      if (key == 'ScoreBoard.CurrentGame.Clock(Jam).Number') {
        final n = _parseInt(value);
        if (n != null) delta.jamNumber = n;
        continue;
      }
      if (key == 'ScoreBoard.CurrentGame.Clock(Period).Number') {
        final n = _parseInt(value);
        if (n != null) delta.periodNumber = n;
        continue;
      }

      if (key == 'ScoreBoard.CurrentGame.Clock(Period).Time') {
        delta.periodClockMs = _parseInt(value);
        continue;
      }

      final teamNameMatch = _reTeamName.firstMatch(key);
      if (teamNameMatch != null) {
        delta.teamNames[int.parse(teamNameMatch.group(1)!)] =
            value?.toString() ?? '';
        continue;
      }

      final teamShortNameMatch = _reTeamShortName.firstMatch(key);
      if (teamShortNameMatch != null) {
        // CRG sends null when the name is removed.
        delta.teamShortNames[int.parse(teamShortNameMatch.group(1)!)] =
            value?.toString() ?? '';
        continue;
      }

      final teamColorMatch = _reTeamColor.firstMatch(key);
      if (teamColorMatch != null) {
        final t = int.parse(teamColorMatch.group(1)!);
        final source = teamColorMatch.group(2)!;
        final channel = teamColorMatch.group(3)!;
        // CRG sends null when the color is removed.
        (delta.teamColors[t] ??= {})[(source, channel)] = _parseColor(
          value?.toString(),
        );
        continue;
      }

      final skaterMatch = _reSkaterNumber.firstMatch(key);
      if (skaterMatch != null) {
        final t = int.parse(skaterMatch.group(1)!);
        // CRG sends null when a skater is removed from the roster.
        (delta.rosterNumbers[t] ??= {})[skaterMatch.group(2)!] =
            value?.toString() ?? '';
        continue;
      }

      final roleMatch = _reSkaterRole.firstMatch(key);
      if (roleMatch != null) {
        delta.skaterRoles.add((
          int.parse(roleMatch.group(1)!),
          roleMatch.group(2)!,
          value?.toString() ?? '',
        ));
        continue;
      }

      final lineupJammerMatch = _reLineupJammer.firstMatch(key);
      if (lineupJammerMatch != null) {
        delta.lineupJammers[int.parse(lineupJammerMatch.group(1)!)] = value
            ?.toString();
        continue;
      }

      final fieldingMatch = _reFielding.firstMatch(key);
      if (fieldingMatch != null) {
        delta.fieldings.add((
          period: int.parse(fieldingMatch.group(1)!),
          jam: int.parse(fieldingMatch.group(2)!),
          team: int.parse(fieldingMatch.group(3)!),
          position: fieldingMatch.group(4)!,
          number: value?.toString(),
        ));
        continue;
      }

      final positionMatch = _rePositionNumber.firstMatch(key);
      if (positionMatch != null) {
        delta.positions.add((
          team: int.parse(positionMatch.group(1)!),
          position: positionMatch.group(2)!,
          number: value?.toString(),
        ));
        continue;
      }

      final legacySkaterMatch = _reLegacySkater.firstMatch(key);
      if (legacySkaterMatch != null && value is Map) {
        delta.legacyRosters.add((
          int.parse(legacySkaterMatch.group(1)!),
          value,
        ));
        continue;
      }
    }
    return delta;
  }

  /// Phase 2: apply a parsed delta to state in the correct order, at the
  /// current time so timers are caught up before the jam starts or stops.
  void _applyDelta(_WsDelta delta) =>
      _localEngine.applyNow(() => _applyDeltaNow(delta));

  void _applyDeltaNow(_WsDelta delta) {
    final jamWasRunning = _state.jamRunning;

    final gameId = delta.gameId;
    if (gameId != null && gameId.isNotEmpty) _onGameReported(gameId);

    // The jam clock is only a fallback for scoreboards without InJam.
    if (delta.inJam != null) _inJamReported = true;
    final jamRunning =
        delta.inJam ?? (_inJamReported ? null : delta.jamClockRunning);
    if (jamRunning != null) _state.jamRunning = jamRunning;
    if (delta.jamNumber != null) _state.jamNumber = delta.jamNumber!;
    if (delta.periodNumber != null) _state.periodNumber = delta.periodNumber!;
    if (delta.periodClockMs case final ms?) {
      _state.periodClock = Duration(milliseconds: ms);
    }

    for (final e in delta.teamNames.entries) {
      _state.updateTeam(e.key, name: e.value);
    }
    for (final e in delta.teamShortNames.entries) {
      _state.updateTeam(e.key, shortName: e.value);
    }
    for (final e in delta.teamColors.entries) {
      e.value.forEach(
        (key, color) => _state.updateTeamColor(e.key, key.$1, key.$2, color),
      );
    }

    for (final e in delta.rosterNumbers.entries) {
      e.value.forEach(
        (uuid, number) => _state.updateRoster(e.key, number, uuid),
      );
    }
    for (final (t, data) in delta.legacyRosters) {
      data.forEach((skaterId, skaterData) {
        if (skaterData is Map) {
          final number = skaterData['RosterNumber']?.toString() ?? '';
          if (number.isNotEmpty) {
            _state.updateRoster(t, number, skaterId.toString());
          }
        }
      });
    }

    for (final (t, uuid, role) in delta.skaterRoles) {
      _state.updateSkaterRole(t, uuid, role);
    }
    delta.lineupJammers.forEach(_state.updateLineupJammer);
    for (final f in delta.fieldings) {
      _state.updateFielding(f.period, f.jam, f.team, f.position, f.number);
    }
    for (final p in delta.positions) {
      _state.updatePosition(p.team, p.position, p.number);
    }

    final jamNowRunning = _state.jamRunning;
    if (!jamWasRunning && jamNowRunning) {
      _state.onJamStart();
    } else if (jamWasRunning && !jamNowRunning) {
      _state.onJamEnd();
    }
    // Also covers reconnecting mid-jam, and a jam number that arrives late.
    if (_inJamReported) _state.recordRunningJam();
  }

  void _parseState(Map<String, dynamic> stateMap) {
    _applyDelta(_buildDelta(stateMap));
  }

  int? _parseInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  Color? _parseColor(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    try {
      final clean = hex.replaceFirst('#', '');
      final fullHex = clean.length == 6 ? 'FF$clean' : clean;
      return Color(int.parse(fullHex, radix: 16));
    } catch (_) {
      return null;
    }
  }

  void disconnect() {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _closeChannel();
    _disconnectCleanup();
  }

  void _closeChannel({int? code}) {
    try {
      _channel?.sink.close(code ?? status.normalClosure);
    } on ArgumentError {
      _channel?.sink.close();
    }
  }

  void _disconnectCleanup({String? error}) {
    _inJamReported = false;
    _isConnected = false;
    _isConnecting = false;
    _heartbeatTimer?.cancel();
    _channel = null;
    _state.setConnectionStatus(
      error != null
          ? ConnectionStatus.disconnected
          : ConnectionStatus.disconnected,
      message: error != null ? 'Error: $error' : 'Disconnected',
    );
    (_wakelockDisableOverride ?? WakelockPlus.disable)();
  }

  void _scheduleReconnect() {
    if (_manualDisconnect || _lastUrl == null) return;
    if (_reconnectTimer != null || _isConnected || _isConnecting) return;

    final baseDelaySec = 1 << _reconnectAttempts;
    final cappedSec = baseDelaySec > 30 ? 30 : baseDelaySec;
    final jitterMs = _random.nextInt(500);
    final delay =
        Duration(seconds: cappedSec) + Duration(milliseconds: jitterMs);

    _reconnectAttempts++;
    _state.setConnectionStatus(
      ConnectionStatus.disconnected,
      message: 'Reconnecting in ${delay.inSeconds}s...',
    );

    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_manualDisconnect || _lastUrl == null) return;
      connect(_lastUrl!);
    });
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_isConnected) {
        _channel?.sink.add(jsonEncode({'action': 'Ping'}));
      }
    });
  }

  @override
  Future<void> dispose() async {
    disconnect();
    await _localEngine.dispose();
  }

  @override
  void toggleJam() {
    if (!_isConnected) _localEngine.toggleJam();
  }

  @override
  Future<void> reconnect() async {
    if (_lastUrl == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _closeChannel();
    _disconnectCleanup();
    await connect(_lastUrl!);
  }

  @override
  void reportPenalty({
    required int teamIndex,
    required String skaterNumber,
    required int periodNumber,
    required int jamNumber,
  }) {
    if (!_isConnected) return;

    final skaterId = _state.lookupSkaterId(teamIndex, skaterNumber);
    if (skaterId == null) {
      _log.w(
        'Cannot report penalty: skater #$skaterNumber not found in roster for team $teamIndex',
      );
      return;
    }

    final message = jsonEncode({
      'action': 'Penalty',
      'data': {
        'teamId': teamIndex.toString(),
        'skaterId': skaterId,
        'penaltyId': null,
        'fo_exp': false,
        'period': periodNumber,
        'jam': jamNumber,
        'code': '?', // Unknown code — refs track this
      },
    });

    _log.d('Reporting penalty: $message');
    _channel?.sink.add(message);
  }
}

/// Typed intermediate representation of a single WS state message.
/// Built in phase 1 (_buildDelta) with no side effects, applied in phase 2 (_applyDelta).
class _WsDelta {
  String? gameId;
  bool? inJam;
  bool? jamClockRunning;
  int? jamNumber;
  int? periodNumber;
  int? periodClockMs;
  final Map<int, String> teamNames = {};
  final Map<int, String> teamShortNames = {}; // empty if removed
  // team -> {(source, channel): color}, e.g. {1: {('operator','fg'): Color(...)}}
  final Map<int, Map<(String, String), Color?>> teamColors = {};
  final Map<int, Map<String, String>> rosterNumbers =
      {}; // team -> {uuid: number (empty if removed)}
  final List<(int team, String uuid, String role)> skaterRoles = [];
  final Map<int, String?> lineupJammers = {}; // team -> uuid (null if empty)
  final List<(int team, Map<dynamic, dynamic> data)> legacyRosters = [];
  final List<({int period, int jam, int team, String position, String? number})>
  fieldings = [];
  final List<({int team, String position, String? number})> positions = [];
}
