import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/penalty_box_state.dart';
import '../../models/skater_seat.dart';
import '../../styles/text_styles.dart';
import '../../widgets/seat_card.dart';
import '../penalty_box_procedure_helper_screen.dart';
import 'box_history_screen.dart';

const jammerBlockerDividerHeight = 7.0;

/// Standard AppBar used across all box timer screens.
/// Pass [helperActions] false when [title] places [BoxHistoryButton] and
/// [SignalsHelperButton] itself.
AppBar standardAppBar({
  required BuildContext context,
  required Widget leading,
  required Widget title,
  bool helperActions = true,
}) {
  return AppBar(
    toolbarHeight: 60,
    titleSpacing: 8,
    backgroundColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    title: title,
    leading: IconButton(
      icon: leading,
      onPressed: () => Navigator.of(context).pop(),
    ),
    actions: [
      if (helperActions) ...[
        const BoxHistoryButton(),
        const SignalsHelperButton(),
      ],
    ],
    flexibleSpace: Align(
      alignment: Alignment.bottomCenter,
      child: Container(height: 1, color: Colors.white.withValues(alpha: 0.1)),
    ),
  );
}

// Two buttons share the app bar with the view switcher, so keep them narrow.
const _appBarButtonConstraints = BoxConstraints(minWidth: 40, minHeight: 48);

/// Opens the current game's box trip history.
class BoxHistoryButton extends StatelessWidget {
  const BoxHistoryButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Box history',
      constraints: _appBarButtonConstraints,
      padding: EdgeInsets.zero,
      onPressed: () {
        final state = context.read<PenaltyBoxState>();
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                BoxHistoryScreen(history: state.history, liveState: state),
          ),
        );
      },
      icon: const Icon(Icons.history),
    );
  }
}

/// Opens the penalty box signals helper.
class SignalsHelperButton extends StatelessWidget {
  const SignalsHelperButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Penalty box signals',
      constraints: _appBarButtonConstraints,
      padding: EdgeInsets.zero,
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const PenaltyBoxProcedureHelperScreen(),
        ),
      ),
      icon: const Icon(Icons.record_voice_over_outlined),
    );
  }
}

/// Builds a vertical stack of blocker seat cards.
Widget buildBlockerStack(List<SkaterSeat> blockers) {
  return Column(
    children: [
      Expanded(child: SeatCard(seat: blockers[0])),
      const SizedBox(height: 8),
      Expanded(child: SeatCard(seat: blockers[1])),
      const SizedBox(height: 8),
      Expanded(child: SeatCard(seat: blockers[2])),
    ],
  );
}

/// Separates the jammer timer from the blocker timer group.
Widget buildJammerBlockerDivider(Color color) {
  final accent = _contrastSafeTimerAccent(color);
  return Container(
    height: jammerBlockerDividerHeight,
    decoration: BoxDecoration(
      color: const Color(0xFF0B0D0F),
      border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      borderRadius: BorderRadius.circular(jammerBlockerDividerHeight / 2),
      boxShadow: [
        BoxShadow(color: accent.withValues(alpha: 0.36), blurRadius: 8),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 1),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              accent.withValues(alpha: 0.52),
              accent,
              accent.withValues(alpha: 0.52),
            ],
          ),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    ),
  );
}

Color _contrastSafeTimerAccent(Color color) {
  const surface = Color(0xFF0E1012);
  var accent = color;
  for (var step = 1; step <= 10; step++) {
    if (_contrastRatio(accent, surface) >= 3) return accent;
    accent = Color.lerp(color, Colors.white, step / 10)!;
  }
  return Colors.white;
}

double _contrastRatio(Color first, Color second) {
  final lighter = first.computeLuminance() > second.computeLuminance()
      ? first.computeLuminance()
      : second.computeLuminance();
  final darker = first.computeLuminance() > second.computeLuminance()
      ? second.computeLuminance()
      : first.computeLuminance();
  return (lighter + 0.05) / (darker + 0.05);
}

/// Computes the dynamic accent color based on seat states.
Color? computeAccentFromSeats(
  PenaltyBoxState state,
  Iterable<SkaterSeat> seats, [
  Color? teamColor,
]) {
  final seatStates = seats.map(state.displayState).toSet();
  if (seatStates.contains(SeatState.done)) return Colors.red.shade700;
  if (seatStates.contains(SeatState.standing)) return Colors.amber.shade600;
  if (teamColor != null && seatStates.contains(SeatState.running)) {
    return teamColor;
  }
  return null;
}

/// Builds a team header with color swatch and name.
/// [fgColor] is the text color, [bgColor] is the swatch fill, [glowColor] the glow/shadow.
/// [alignRight] mirrors the header so it hugs the right edge.
Widget buildTeamHeader(
  String name,
  Color fgColor,
  Color bgColor,
  Color glowColor, {
  bool alignRight = false,
}) {
  final darkText = fgColor.computeLuminance() < 0.22;
  final shadow = Shadow(color: glowColor.withValues(alpha: 0.8), blurRadius: 8);
  return SizedBox(
    height: 28,
    child: Row(
      textDirection: alignRight ? TextDirection.rtl : TextDirection.ltr,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: colorSwatchDecoration(bgColor, glowColor: glowColor),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Align(
            alignment: alignRight
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: Container(
              padding: darkText
                  ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
                  : EdgeInsets.zero,
              decoration: BoxDecoration(
                color: darkText
                    ? Colors.white.withValues(alpha: 0.88)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                name,
                style: AppTextStyles.clockLabel.copyWith(
                  color: fgColor,
                  fontSize: 13,
                  letterSpacing: 1.2,
                  shadows: darkText ? [] : [shadow],
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// BoxDecoration for a color swatch circle.
/// [glowColor] overrides the auto-computed shadow (used when CRG provides an explicit glow).
/// Black gets a persistent white glow so it's visible on the dark background.
/// White gets a subtle grey border. Others glow with their own color when selected.
BoxDecoration colorSwatchDecoration(
  Color color, {
  bool selected = false,
  Color? glowColor,
}) {
  final isBlack = color == Colors.black;
  final isWhite = color == Colors.white;

  final border = Border.all(
    color: selected
        ? Colors.white
        : (isBlack || isWhite)
        ? Colors.white38
        : Colors.transparent,
    width: selected ? 3 : 1.5,
  );

  final List<BoxShadow> shadows = glowColor != null
      ? [
          BoxShadow(
            color: glowColor.withValues(alpha: selected ? 0.9 : 0.6),
            blurRadius: 12,
            spreadRadius: 2,
          ),
        ]
      : isBlack
      ? [
          BoxShadow(
            color: Colors.white.withValues(alpha: selected ? 0.7 : 0.35),
            blurRadius: 10,
            spreadRadius: 1,
          ),
        ]
      : selected
      ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 8)]
      : [];

  return BoxDecoration(
    color: color,
    shape: BoxShape.circle,
    border: border,
    boxShadow: shadows,
  );
}
