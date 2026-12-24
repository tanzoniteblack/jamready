import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/penalty_box_state.dart';
import '../../models/skater_seat.dart';
import '../../services/penalty_engine.dart';
import '../../styles/background.dart';
import '../../styles/text_styles.dart';
import '../../widgets/seat_card.dart';
import 'connection_dot.dart';
import 'jam_status_bar.dart';
import 'shared_helpers.dart';
import 'team_sides_header.dart';
import 'timer_view_switcher.dart';

/// PBM center view — both teams' jammers side by side.
///
/// In landscape the jam status bar moves into the app bar (right side, so the
/// offline pause/resume button stays under the thumb) to give the timers the
/// vertical space.
class PbmScreen extends StatelessWidget {
  final PenaltyEngine engine;
  final ValueChanged<AppRole>? onViewSelected;

  const PbmScreen({super.key, required this.engine, this.onViewSelected});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PenaltyBoxState>();
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final (first, second) = state.sideTeamIndexes;

    Widget column(int teamIndex) => Expanded(
      child: _PbmTeamColumn(
        key: ValueKey('pbm-team-$teamIndex'),
        teamIndex: teamIndex,
        state: state,
        showHeader: !isLandscape,
      ),
    );

    return DynamicBackground(
      accentColor: computeAccentFromSeats(state, state.seats),
      child: PopScope(
        canPop: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          appBar: _buildAppBar(context, state, isLandscape),
          body: RefreshIndicator(
            onRefresh: engine.reconnect,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: constraints.maxHeight,
                  child: SafeArea(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: isLandscape ? 10 : 16,
                      ),
                      child: Column(
                        children: [
                          if (!isLandscape) ...[
                            JamStatusBar(state: state, engine: engine),
                            const SizedBox(height: 16),
                          ],
                          _JammersBanner(state: state),
                          if (isLandscape) ...[
                            TeamSidesHeader(state: state),
                            const SizedBox(height: 8),
                          ],
                          Expanded(
                            child: isLandscape
                                ? Row(
                                    children: [
                                      column(first),
                                      const SizedBox(width: 16),
                                      column(second),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      column(first),
                                      const SizedBox(height: 12),
                                      column(second),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  AppBar _buildAppBar(
    BuildContext context,
    PenaltyBoxState state,
    bool isLandscape,
  ) {
    final switcher = TimerViewSwitcher(
      state: state,
      onSelected: onViewSelected ?? state.setTimerView,
    );
    return standardAppBar(
      context: context,
      leading: const Icon(Icons.arrow_back, color: Colors.white70),
      // In landscape the helper buttons sit left of the status bar, so the
      // pause/resume button alone holds the far right edge.
      helperActions: !isLandscape,
      title: Row(
        children: [
          if (isLandscape)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: switcher,
            )
          else
            Expanded(child: switcher),
          const SizedBox(width: 8),
          if (!engine.isLocal)
            Text(
              'P${state.periodNumber}  J${state.jamNumber}',
              style: AppTextStyles.clockLabel.copyWith(fontSize: 14),
            ),
          const SizedBox(width: 8),
          ConnectionDot(state: state),
          if (isLandscape) ...[
            const SizedBox(width: 8),
            const BoxHistoryButton(),
            const SignalsHelperButton(),
            const SizedBox(width: 8),
            Expanded(
              child: JamStatusBar(state: state, engine: engine, compact: true),
            ),
          ],
        ],
      ),
    );
  }
}

class _PbmTeamColumn extends StatelessWidget {
  final int teamIndex;
  final PenaltyBoxState state;
  final bool showHeader;

  const _PbmTeamColumn({
    super.key,
    required this.teamIndex,
    required this.state,
    required this.showHeader,
  });

  @override
  Widget build(BuildContext context) {
    final teamInfo = state.teamInfo(teamIndex);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader) ...[
          buildTeamHeader(
            teamInfo.name,
            teamInfo.fgColor,
            teamInfo.bgColor,
            teamInfo.glowColor,
          ),
          const SizedBox(height: 10),
        ],
        Expanded(child: SeatCard(seat: state.jammerSeat(teamIndex))),
      ],
    );
  }
}

/// Full-width banner shown while both jammers are in the box. It says either
/// what a pending swap does when the jam starts, or that no swap applies and
/// who leaves first, so the PBM knows what the app expects of each jammer.
class _JammersBanner extends StatelessWidget {
  final PenaltyBoxState state;

  const _JammersBanner({required this.state});

  String _jammerName(SkaterSeat seat) {
    final number = state.displayNumber(seat);
    return number == null || number.isEmpty || number == '?'
        ? state.teamInfo(seat.teamIndex).name.toUpperCase()
        : '#$number';
  }

  String _pendingSwapLine(SkaterSeat seat) {
    final time = state.swapTimeAtJamStart(seat)!;
    return time <= Duration.zero
        ? '${_jammerName(seat)} STAND NOW, OUT AT JAM START'
        : '${_jammerName(seat)} SERVES ${formatPenaltyTime(time)}';
  }

  ({Color color, IconData icon, String title, List<String> lines})?
  get _content {
    if (state.jammerSwapPending) {
      final (first, second) = state.sideTeamIndexes;
      return (
        color: pendingSwapColor,
        icon: Icons.swap_horiz_rounded,
        title: 'JAMMER SWAP AT JAM START',
        lines: [
          for (final team in [first, second])
            _pendingSwapLine(state.jammerSeat(team)),
        ],
      );
    }
    final firstOut = state.firstJammerOut;
    if (firstOut == null) return null;
    return (
      color: bothJammersColor,
      icon: Icons.link_rounded,
      title: 'NO SWAP — BOTH JAMMERS SERVE',
      lines: [
        '${_jammerName(firstOut)} OUT FIRST IN '
            '${formatPenaltyTime(firstOut.timeRemaining)}',
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = _content;
    final textStyle = AppTextStyles.alertLabel.copyWith(
      color: Colors.white,
      fontSize: 18,
      fontWeight: FontWeight.w900,
      letterSpacing: 0,
      height: 1.1,
    );
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: content == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: content.color,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(content.icon, color: Colors.white, size: 28),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(content.title, style: textStyle),
                          const SizedBox(height: 2),
                          // Side by side in landscape, where height is short.
                          Wrap(
                            spacing: 20,
                            children: [
                              for (final line in content.lines)
                                Text(
                                  line,
                                  style: textStyle.copyWith(
                                    fontSize: 15,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
