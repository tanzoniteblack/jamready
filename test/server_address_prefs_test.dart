import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:jam_ready/screens/home_screen.dart';
import 'package:jam_ready/screens/penalty_box_home_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pumpAndSettle();
  }

  Future<void> enterAddress(
    WidgetTester tester,
    String host,
    String port,
  ) async {
    await tester.enterText(find.byType(TextFormField).at(0), host);
    await tester.enterText(find.byType(TextFormField).at(1), port);
  }

  void expectAddress(String host, String port) {
    expect(find.widgetWithText(TextFormField, host), findsOneWidget);
    expect(find.widgetWithText(TextFormField, port), findsOneWidget);
  }

  testWidgets('an address typed on the JamBox screen shows on the Jam Timer '
      'screen without connecting', (tester) async {
    await show(tester, const PenaltyBoxHomeScreen());
    await enterAddress(tester, '192.168.1.50', '8123');

    await show(tester, const JamTimerHomeScreen());
    expectAddress('192.168.1.50', '8123');
  });

  testWidgets('an address typed on the Jam Timer screen shows on the JamBox '
      'screen without connecting', (tester) async {
    await show(tester, const JamTimerHomeScreen());
    await enterAddress(tester, '10.1.2.3', '9000');

    await show(tester, const PenaltyBoxHomeScreen());
    expectAddress('10.1.2.3', '9000');
  });
}
