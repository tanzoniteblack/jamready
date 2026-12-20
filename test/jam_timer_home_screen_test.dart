import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jam_ready/models/scoreboard_state.dart';
import 'package:jam_ready/screens/home_screen.dart';

void main() {
  setUp(() {
    // Port 1 on loopback: nothing listens there, so the connect never lands.
    SharedPreferences.setMockInitialValues({
      'server_host': '127.0.0.1',
      'server_port': '1',
    });
  });

  Future<void> connectWithNoServer(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ScoreboardState(),
        child: const MaterialApp(home: JamTimerHomeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('START REMOTE SESSION'));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }

  testWidgets('shows "No server found" when the scoreboard is unreachable', (
    tester,
  ) async {
    await connectWithNoServer(tester);

    expect(find.text('No server found'), findsOneWidget);
    expect(find.text('BACK'), findsOneWidget);
    expect(find.text('START LOCAL'), findsOneWidget);
  });

  testWidgets('Back closes the alert and stays on the setup screen', (
    tester,
  ) async {
    await connectWithNoServer(tester);

    await tester.tap(find.text('BACK'));
    await tester.pumpAndSettle();

    expect(find.text('No server found'), findsNothing);
    expect(find.text('START REMOTE SESSION'), findsOneWidget);
  });

  testWidgets('Start Local moves on to the offline game setup', (tester) async {
    await connectWithNoServer(tester);

    await tester.tap(find.text('START LOCAL'));
    await tester.pumpAndSettle();

    expect(find.text('No server found'), findsNothing);
    expect(find.text('NEW GAME'), findsOneWidget);
  });

  testWidgets('host field uses the URL keyboard and strips whitespace', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ScoreboardState(),
        child: const MaterialApp(home: JamTimerHomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final hostField = find.byType(TextField).first;
    final field = tester.widget<TextField>(hostField);
    expect(field.keyboardType, TextInputType.url);
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);

    await tester.enterText(hostField, ' 192. 168.1.\t100 ');
    expect(field.controller!.text, '192.168.1.100');
  });
}
