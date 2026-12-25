import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jam_ready/screens/box_timer/team_color_picker.dart';
import 'package:jam_ready/styles/team_colors.dart';

void main() {
  testWidgets('every color is distinct, visible and fits a small phone', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 480)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TeamColorPickerDialog(
          currentColor: Colors.white,
          onUseScoreboardColor: () {},
        ),
      ),
    );

    final swatches = tester
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.shape == BoxShape.circle)
        .toList();
    expect(swatches.map((d) => d.color).toSet(), hasLength(20));
    expect(swatches, hasLength(20));
    for (final swatch in swatches) {
      final outlined = (swatch.border! as Border).top.color.a > 0;
      expect(
        outlined || contrastRatio(swatch.color!, clockPlateColor) >= 3,
        isTrue,
        reason: '${swatch.color}',
      );
    }
  });
}
