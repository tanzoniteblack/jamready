import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

/// Acts as the scoreboard operator/NSO: a second, independent WebSocket
/// connection to the CRG server used to drive game state (start a game, fast
/// forward clocks, confirm the official score) so the [RemoteGameEngine]
/// under test can be exercised as it would be from the app.
class ScoreboardOperatorClient {
  ScoreboardOperatorClient(this._channel);

  final WebSocketChannel _channel;

  static Future<ScoreboardOperatorClient> connect(Uri uri) async {
    final channel = WebSocketChannel.connect(uri);
    await channel.ready;
    return ScoreboardOperatorClient(channel);
  }

  Future<void> startNewGame({
    Duration? timeToDerby,
    String ruleset = 'WFTDARuleset',
    String team1 = '',
    String team2 = '',
  }) async {
    _channel.sink.add(
      jsonEncode({
        'action': 'Register',
        'paths': ['ScoreBoard.CurrentGame.Game'],
      }),
    );
    final message = {
      'action': 'StartNewGame',
      'data': {
        'Team1': team1,
        'Team2': team2,
        'Ruleset': ruleset,
        'IntermissionClock': timeToDerby != null
            ? '${timeToDerby.inMilliseconds}'
            : null,
        'Advance': false,
        'Points1': 0,
        'Points2': 0,
        'TO1': 0,
        'TO2': 0,
        'OR1': 0,
        'OR2': 0,
        'Period': 0,
        'Jam': 0,
        'PeriodClock': '0',
      },
    };

    _channel.sink.add(jsonEncode(message));
    // give the server a few seconds to actually get going
    await Future.delayed(const Duration(seconds: 2));
  }

  /// Sets a clock time on the server
  void setClockTime(String gameId, String clockName, int timeMs) {
    _channel.sink.add(
      jsonEncode({
        'action': 'Set',
        'key': 'ScoreBoard.Game($gameId).Clock($clockName).Time',
        'value': timeMs.toString(),
        'flag': '',
      }),
    );
  }

  /// Starts the current jam, as the scoreboard's primary control does.
  void startJam() => _setCurrentGame('StartJam', true);

  /// Advances the current game out of its current phase. Before the first
  /// jam, this starts lineup; while a jam is active, it ends that jam.
  void stopJam() => _setCurrentGame('StopJam', true);

  void _setCurrentGame(String property, dynamic value) {
    setValue('ScoreBoard.CurrentGame.$property', value);
  }

  /// Adds a skater with [number] to a team's roster, as the scoreboard's
  /// roster editor does.
  void addSkater(int teamNumber, String skaterId, String number) {
    setValue(
      'ScoreBoard.CurrentGame.Team($teamNumber).Skater($skaterId).RosterNumber',
      number,
    );
  }

  /// Creates a reusable team with a roster of [numbers], as the scoreboard's
  /// team editor does. Pass [teamId] to [startNewGame] to play that team.
  /// [operatorName] is its alternate name for operator screens.
  void prepareTeam(
    String teamId,
    List<String> numbers, {
    String? operatorName,
  }) {
    setValue('ScoreBoard.PreparedTeam($teamId).TeamName', teamId);
    if (operatorName != null) {
      setValue(
        'ScoreBoard.PreparedTeam($teamId).AlternateName(operator)',
        operatorName,
      );
    }
    for (final number in numbers) {
      final skater = 'ScoreBoard.PreparedTeam($teamId).Skater($teamId-$number)';
      setValue('$skater.Name', 'Skater $number');
      setValue('$skater.RosterNumber', number);
    }
  }

  /// Puts a rostered skater in a team's jammer position, as the scoreboard's
  /// lineup screen does. This is what makes CRG report the skater's Role as
  /// "Jammer".
  void setJammer(int teamNumber, String skaterId) =>
      setPosition(teamNumber, 'Jammer', skaterId);

  /// Puts a rostered skater in a team's lineup [position] (Jammer, Pivot,
  /// Blocker1, Blocker2 or Blocker3), as the scoreboard's lineup screen does.
  void setPosition(int teamNumber, String position, String skaterId) {
    setValue(
      'ScoreBoard.CurrentGame.Team($teamNumber).Position($position).Skater',
      skaterId,
    );
  }

  /// Sends or releases a team's jammer to/from the penalty box, as the
  /// scoreboard's penalty box screen does.
  void setJammerInPenaltyBox(int teamNumber, bool inBox) {
    setValue(
      'ScoreBoard.CurrentGame.Team($teamNumber).Position(Jammer).PenaltyBox',
      inBox,
    );
  }

  /// Sets an arbitrary scoreboard value as an independent operator client.
  /// This lets compatibility tests verify state changes originating outside
  /// the engine under test.
  void setValue(String key, dynamic value) {
    _channel.sink.add(
      jsonEncode({'action': 'Set', 'key': key, 'value': value, 'flag': ''}),
    );
  }

  /// Awards [points] to a team's current scoring trip — the same WS key a
  /// real operator's "+4"-style scoring button sends. Only takes effect
  /// while a jam is actually running (`Team.TRIP_SCORE`'s handler in
  /// TeamImpl checks `game.isInJam()`); Team.Score itself is a derived value
  /// computed from trip scores and can't be set directly.
  void addTripScore(String gameId, int teamNumber, int points) {
    _channel.sink.add(
      jsonEncode({
        'action': 'Set',
        'key': 'ScoreBoard.Game($gameId).Team($teamNumber).TripScore',
        'value': points.toString(),
        'flag': '',
      }),
    );
  }

  void disableOfficialScoreRule(String gameId) {
    // v2025.9+ enforces a timing gate (INHIBIT_FINAL_SCORE) before OfficialScore
    // can be set. Disable the rule so tests don't have to wait 30s after final
    // jam end.
    _channel.sink.add(
      jsonEncode({
        'action': 'Set',
        'key': 'ScoreBoard.Game($gameId).Rule(Score.EnforceTimeToOr)',
        'value': 'false',
        'flag': '',
      }),
    );
  }

  void setOfficialScore(String gameId) {
    _channel.sink.add(
      jsonEncode({
        'action': 'Set',
        'key': 'ScoreBoard.Game($gameId).OfficialScore',
        'value': true,
        'flag': '',
      }),
    );
  }

  Future<void> close() async {
    await _channel.sink.close();
  }
}
