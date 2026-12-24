import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// Near-black behind the clocks, so their state colors read the same whatever
/// color the team wears.
const clockPlateColor = Color(0xFF0B0D0F);

/// WCAG contrast ratio, from 1 (same brightness) to 21 (black on white).
double contrastRatio(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

/// Black or white, whichever reads better on [fill]. One of them always has a
/// contrast of at least 4.5, so this is safe on any team color.
Color inkOn(Color fill) =>
    contrastRatio(const Color(0xFFFFFFFF), fill) >=
        contrastRatio(const Color(0xFF000000), fill)
    ? const Color(0xFFFFFFFF)
    : const Color(0xFF000000);

/// Outline for a [fill] shown on the app's dark background. Dark fills need a
/// bright one to have a visible shape at all.
Color outlineFor(Color fill) => const Color(
  0xFFFFFFFF,
).withValues(alpha: contrastRatio(fill, clockPlateColor) < 3 ? 0.7 : 0.25);

/// Whether two team colors are too close to tell the teams apart.
bool looksAlike(Color first, Color second) {
  final (r, g, b) = (
    first.r - second.r,
    first.g - second.g,
    first.b - second.b,
  );
  return math.sqrt(r * r + g * g + b * b) < 0.24;
}
