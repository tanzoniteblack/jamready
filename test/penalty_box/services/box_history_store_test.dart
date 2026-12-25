import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jam_ready/models/box_history.dart';
import 'package:jam_ready/models/box_trip.dart';
import 'package:jam_ready/models/skater_seat.dart';
import 'package:jam_ready/services/box_history_store.dart';

BoxHistoryGame game(String id, {Duration age = Duration.zero}) {
  final at = DateTime.now().subtract(age);
  return BoxHistoryGame(
    id: id,
    startedAt: at,
    isRemote: false,
    teams: const {1: (name: 'Salt', color: 1, glow: 2)},
    trips: [BoxTrip(teamIndex: 1, inAt: at, position: SkaterPosition.blocker)],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({'other': 'kept'}));

  Future<Set<String>> keys() async =>
      (await SharedPreferences.getInstance()).getKeys();

  test('saves and loads a game', () async {
    final saved = game('a');
    await BoxHistoryStore.save(saved);
    expect((await BoxHistoryStore.load()).single.toJson(), saved.toJson());
  });

  test('a game left without trips is removed', () async {
    final saved = game('a');
    await BoxHistoryStore.save(saved);
    saved.trips.clear();
    await BoxHistoryStore.save(saved);
    expect(await keys(), {'other'});
  });

  test('saving an 11th game deletes the oldest', () async {
    for (var i = 11; i > 0; i--) {
      await BoxHistoryStore.save(game('$i', age: Duration(minutes: i)));
    }
    final ids = (await BoxHistoryStore.load()).map((g) => g.id).toList();
    expect(ids, [for (var i = 1; i <= 10; i++) '$i']);
    expect(await keys(), hasLength(11));
  });

  test('loading deletes old and unreadable entries only', () async {
    await BoxHistoryStore.save(game('new'));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('jambox_history_bad', '{nope');
    await prefs.setInt('jambox_history_odd', 4);
    await BoxHistoryStore.save(game('old', age: const Duration(days: 4)));
    expect((await BoxHistoryStore.load()).single.id, 'new');
    expect(await keys(), {'other', 'jambox_history_new'});
  });

  test('attach restores games and saves corrections', () async {
    await BoxHistoryStore.save(game('a'));
    final history = BoxHistory();
    await BoxHistoryStore.attach(history);
    final restored = history.games.single;
    history.correctNumber(restored, restored.trips.single, '42');
    await pumpEventQueue();
    expect((await BoxHistoryStore.load()).single.trips.single.number, '42');
  });
}
