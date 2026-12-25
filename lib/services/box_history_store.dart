import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/box_history.dart';
import '../models/box_trip.dart';

/// Keeps recent games' box trips on the device, one entry per game.
abstract final class BoxHistoryStore {
  static const _prefix = 'jambox_history_';

  /// Loads saved games into [history] and saves every later change to it.
  /// History is a convenience: a storage failure must never affect timing.
  static Future<void> attach(BoxHistory history) async {
    history.onGameChanged = (game) => _bestEffort(() => save(game));
    await _bestEffort(() async => history.restore(await load()));
  }

  /// The saved games still worth keeping. The rest are deleted, as are
  /// entries that can't be read.
  static Future<List<BoxHistoryGame>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith(_prefix)).toList();
    final games = retainedGames(
      keys.map((k) => _decode(prefs.get(k))).nonNulls,
      clock.now(),
    );
    final kept = games.map(_keyFor).toSet();
    for (final key in keys.where((k) => !kept.contains(k))) {
      await prefs.remove(key);
    }
    return games;
  }

  static Future<void> save(BoxHistoryGame game) async {
    // Encode now: the game may change while waiting.
    final json = game.trips.isEmpty ? null : jsonEncode(game.toJson());
    final prefs = await SharedPreferences.getInstance();
    final key = _keyFor(game);
    if (json == null) {
      await prefs.remove(key);
      return;
    }
    final isNew = !prefs.containsKey(key);
    await prefs.setString(key, json);
    if (isNew) await load(); // drops games past the limit
  }

  static String _keyFor(BoxHistoryGame game) => '$_prefix${game.id}';

  static BoxHistoryGame? _decode(Object? json) {
    try {
      return BoxHistoryGame.fromJson(
        jsonDecode(json as String) as Map<String, dynamic>,
      );
    } catch (e) {
      debugPrint('Skipping unreadable box history: $e');
      return null;
    }
  }

  static Future<void> _bestEffort(Future<void> Function() task) async {
    try {
      await task();
    } catch (e) {
      debugPrint('Box history storage error: $e');
    }
  }
}
