import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jam_ready/widgets/skater_entry_dialog.dart';

Future<void> _openDialog(
  WidgetTester tester, {
  List<String> knownNumbers = const ['21', '1', '43'],
  Set<String> onTrackNumbers = const {},
  Listenable? lineupChanges,
  Set<String> Function()? readOnTrack,
  void Function(SkaterEntryResult?)? onResult,
  List<String> Function()? readKnown,
  VoidCallback? onClear,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final result = await showSkaterEntryDialog(
              context,
              knownNumbers: readKnown ?? () => knownNumbers,
              canClearNumbers: () => onClear != null,
              onClearNumbers: onClear,
              onTrackNumbers: readOnTrack ?? () => onTrackNumbers,
              numberChanges: lineupChanges,
            );
            onResult?.call(result);
          },
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Color? _chipBorder(WidgetTester tester, String number) {
  final container = tester.widget<Container>(
    find
        .ancestor(of: find.text('#$number'), matching: find.byType(Container))
        .first,
  );
  return ((container.decoration as BoxDecoration).border as Border).top.color;
}

void main() {
  testWidgets('one tap on a number seats that skater', (tester) async {
    SkaterEntryResult? result;
    await _openDialog(tester, onResult: (r) => result = r);

    await tester.tap(find.text('#43'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(result?.number, '43');
  });

  testWidgets('on-track skaters keep the highlight, others are dimmed', (
    tester,
  ) async {
    await _openDialog(tester, onTrackNumbers: {'21'});

    expect(_chipBorder(tester, '21'), Colors.blue.shade700);
    expect(_chipBorder(tester, '1'), Colors.white24);
    expect(_chipBorder(tester, '43'), Colors.white24);
  });

  testWidgets('numbers stay in derby order regardless of who is on track', (
    tester,
  ) async {
    await _openDialog(tester, onTrackNumbers: {'43'});

    final xs = [
      '1',
      '21',
      '43',
    ].map((n) => tester.getTopLeft(find.text('#$n')).dx).toList();
    expect(xs, orderedEquals([...xs]..sort()));
  });

  testWidgets('every skater is dimmed without lineup tracking', (tester) async {
    await _openDialog(tester);

    for (final n in ['1', '21', '43']) {
      expect(_chipBorder(tester, n), Colors.white24);
    }
  });

  testWidgets('keyboard chip switches to typing, grid icon switches back', (
    tester,
  ) async {
    await _openDialog(tester);
    expect(find.byIcon(Icons.grid_view_rounded), findsNothing);

    await tester.tap(find.byIcon(Icons.keyboard));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byIcon(Icons.keyboard), findsNothing);

    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('#21'), findsOneWidget);
  });

  testWidgets('chips follow lineup updates while the picker is open', (
    tester,
  ) async {
    final onTrack = ValueNotifier<Set<String>>({'21'});
    await _openDialog(
      tester,
      lineupChanges: onTrack,
      readOnTrack: () => onTrack.value,
    );
    expect(_chipBorder(tester, '21'), Colors.blue.shade700);
    expect(_chipBorder(tester, '43'), Colors.white24);

    onTrack.value = {'43'};
    await tester.pumpAndSettle();

    expect(_chipBorder(tester, '21'), Colors.white24);
    expect(_chipBorder(tester, '43'), Colors.blue.shade700);
  });

  testWidgets('a long list scrolls and its last number can be picked', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SkaterEntryResult? result;
    await _openDialog(
      tester,
      knownNumbers: [for (var i = 100; i < 200; i++) '$i'],
      onResult: (r) => result = r,
    );
    expect(tester.takeException(), isNull, reason: 'no overflow');
    expect(find.text('CANCEL').hitTestable(), findsOneWidget);
    expect(find.text('#199').hitTestable(), findsNothing);

    await tester.scrollUntilVisible(
      find.text('#199'),
      300,
      scrollable: find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('#199'));
    await tester.pumpAndSettle();

    expect(result?.number, '199');
  });

  testWidgets('clearing the list asks first, then switches to typing', (
    tester,
  ) async {
    var numbers = ['21', '43'];
    await _openDialog(
      tester,
      readKnown: () => numbers,
      onClear: () => numbers = [],
    );

    await tester.tap(find.text('CLEAR LIST'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('KEEP'));
    await tester.pumpAndSettle();
    expect(find.text('#21'), findsOneWidget);

    await tester.tap(find.text('CLEAR LIST'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CLEAR'));
    await tester.pumpAndSettle();
    expect(numbers, isEmpty);
    expect(find.text('#21'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('no clear button when there is nothing to clear', (tester) async {
    await _openDialog(tester);
    expect(find.text('CLEAR LIST'), findsNothing);
  });
}
