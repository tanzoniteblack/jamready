import 'package:shared_preferences/shared_preferences.dart';

/// Skater numbers typed during one scoreboard game, per team.
typedef TypedNumbers = ({String gameId, Map<int, List<String>> byTeam});

/// Persists the numbers typed during the current scoreboard game, so they
/// survive an app restart but never carry over into another game.
abstract final class TypedNumberStore {
  static const _gameKey = 'jambox_known_game';
  static const _teamKeys = {1: 'jambox_known_t1', 2: 'jambox_known_t2'};

  /// The last saved numbers, or null if none were saved for a known game.
  static Future<TypedNumbers?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final gameId = prefs.getString(_gameKey);
    if (gameId == null) return null;
    return (
      gameId: gameId,
      byTeam: _teamKeys.map(
        (team, key) => MapEntry(team, prefs.getStringList(key) ?? const []),
      ),
    );
  }

  static Future<void> save(TypedNumbers numbers) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setString(_gameKey, numbers.gameId),
      for (final MapEntry(key: team, value: key) in _teamKeys.entries)
        prefs.setStringList(key, numbers.byTeam[team] ?? const []),
    ]);
  }
}
