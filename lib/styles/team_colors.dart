import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// Near-black behind the clocks, so their state colors read the same whatever
/// color the team wears.
const clockPlateColor = Color(0xFF0B0D0F);

/// For teams the scoreboard gives no color. Guessing one could contradict the
/// team's name, such as white for a team called "Black".
const neutralTeamColor = Color(0xFF4B5563);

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
