import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jam_ready/styles/team_colors.dart';

void main() {
  const black = Color(0xFF000000);
  const white = Color(0xFFFFFFFF);

  test('contrastRatio spans 1 to 21 in either order', () {
    expect(contrastRatio(white, white), 1);
    expect(contrastRatio(white, black), closeTo(21, 0.01));
    expect(contrastRatio(black, white), closeTo(21, 0.01));
  });

  test('inkOn stays readable on every team color', () {
    expect(inkOn(white), black);
    expect(inkOn(black), white);
    for (var r = 0; r <= 255; r += 15) {
      for (var g = 0; g <= 255; g += 15) {
        for (var b = 0; b <= 255; b += 15) {
          final fill = Color.fromARGB(255, r, g, b);
          expect(
            contrastRatio(inkOn(fill), fill),
            greaterThanOrEqualTo(4.5),
            reason: '$fill',
          );
        }
      }
    }
  });

  test('looksAlike only matches colors that are nearly the same', () {
    expect(looksAlike(black, const Color(0xFF1A1A1A)), isTrue);
    expect(looksAlike(black, const Color(0xFF0A1F44)), isFalse);
    expect(
      looksAlike(const Color(0xFFD32F2F), const Color(0xFF2E9E4F)),
      isFalse,
    );
  });
}
