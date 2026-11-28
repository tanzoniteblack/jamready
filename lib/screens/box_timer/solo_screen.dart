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
import 'timer_view_switcher.dart';

/// Solo view — all seats for both teams.
class SoloScreen extends StatelessWidget {
  final PenaltyEngine engine;
  final ValueChanged<AppRole>? onViewSelected;

  const SoloScreen({super.key, required this.engine, this.onViewSelected});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PenaltyBoxState>();
    final (left, right) = state.sideTeamIndexes;

    return DynamicBackground(
      accentColor: null,
      child: PopScope(
        canPop: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          appBar: _buildAppBar(context, state, engine),
          body: RefreshIndicator(
            onRefresh: engine.reconnect,
            child: OrientationBuilder(
              builder: (ctx, orientation) {
                final isLandscape = orientation == Orientation.landscape;
                final teamGap = isLandscape ? 16.0 : 10.0;

                return LayoutBuilder(
                  builder: (ctx2, constraints) => SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: constraints.maxHeight,
                      child: SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [
                              JamStatusBar(state: state, engine: engine),
                              const SizedBox(height: 10),
                              _SoloHeaderRow(state: state),
                              SizedBox(height: isLandscape ? 8.0 : 6.0),
                              Expanded(
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: _SoloTeamColumn(
                                        key: ValueKey('solo-team-$left'),
                                        teamIndex: left,
                                        onLeft: true,
                                        state: state,
                                        landscape: isLandscape,
                                        teamGap: teamGap,
                                      ),
                                    ),
                                    SizedBox(width: teamGap),
                                    Expanded(
                                      child: _SoloTeamColumn(
                                        key: ValueKey('solo-team-$right'),
                                        teamIndex: right,
                                        onLeft: false,
                                        state: state,
                                        landscape: isLandscape,
                                        teamGap: teamGap,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  AppBar _buildAppBar(
    BuildContext context,
    PenaltyBoxState state,
    PenaltyEngine engine,
  ) {
    return standardAppBar(
      context: context,
      leading: const Icon(Icons.arrow_back, color: Colors.white70),
      title: Row(
        children: [
          Expanded(
            child: TimerViewSwitcher(
              state: state,
              onSelected: onViewSelected ?? state.setTimerView,
            ),
          ),
          const SizedBox(width: 8),
          if (!engine.isLocal)
            Text(
              'P${state.periodNumber}  J${state.jamNumber}',
              style: AppTextStyles.clockLabel.copyWith(fontSize: 14),
            ),
          const SizedBox(width: 8),
          ConnectionDot(state: state),
        ],
      ),
    );
  }
}

/// Team names over their columns, with a button between them that swaps
/// which side each team is shown on.
class _SoloHeaderRow extends StatelessWidget {
  final PenaltyBoxState state;

  const _SoloHeaderRow({required this.state});

  Widget _header(int teamIndex, {required bool alignRight}) {
    final info = state.teamInfo(teamIndex);
    return buildTeamHeader(
      info.name,
      info.fgColor,
      info.bgColor,
      info.glowColor,
      alignRight: alignRight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final (left, right) = state.sideTeamIndexes;
    return Row(
      children: [
        Expanded(child: _header(left, alignRight: false)),
        IconButton(
          key: const ValueKey('swap-sides'),
          tooltip: 'Swap sides',
          onPressed: state.swapSides,
          icon: const Icon(Icons.swap_horiz, color: Colors.white70),
          iconSize: 22,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          constraints: const BoxConstraints(minHeight: 28),
        ),
        Expanded(child: _header(right, alignRight: true)),
      ],
    );
  }
}

class _SoloTeamColumn extends StatelessWidget {
  final int teamIndex;
  final bool onLeft;
  final PenaltyBoxState state;
  final bool landscape;
  final double teamGap;

  const _SoloTeamColumn({
    super.key,
    required this.teamIndex,
    required this.onLeft,
    required this.state,
    this.landscape = false,
    required this.teamGap,
  });

  @override
  Widget build(BuildContext context) {
    final jammer = state.jammerSeat(teamIndex);
    final blockers = state.blockerSeats(teamIndex);
    final teamInfo = state.teamInfo(teamIndex);

    // Penalty buttons sit on the inside edge, next to the other team.
    final penaltyOnLeft = !onLeft;

    final rowGap = landscape ? 8.0 : 6.0;
    final columnGap = landscape ? 8.0 : 6.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (landscape) ...[
          Expanded(
            child: SeatCard(seat: jammer, penaltyOnLeft: penaltyOnLeft),
          ),
          SizedBox(height: rowGap),
          _buildSharedDivider(teamInfo.glowColor),
          SizedBox(height: rowGap),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: SeatCard(
                    seat: blockers[0],
                    penaltyOnLeft: penaltyOnLeft,
                  ),
                ),
                SizedBox(width: columnGap),
                Expanded(
                  child: SeatCard(
                    seat: blockers[1],
                    penaltyOnLeft: penaltyOnLeft,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: rowGap),
          Expanded(
            child: SeatCard(seat: blockers[2], penaltyOnLeft: penaltyOnLeft),
          ),
        ] else ...[
          Expanded(
            child: SeatCard(seat: jammer, penaltyOnLeft: penaltyOnLeft),
          ),
          SizedBox(height: rowGap),
          _buildSharedDivider(teamInfo.glowColor),
          SizedBox(height: rowGap),
          Expanded(
            child: SeatCard(seat: blockers[0], penaltyOnLeft: penaltyOnLeft),
          ),
          SizedBox(height: rowGap),
          Expanded(
            child: SeatCard(seat: blockers[1], penaltyOnLeft: penaltyOnLeft),
          ),
          SizedBox(height: rowGap),
          Expanded(
            child: SeatCard(seat: blockers[2], penaltyOnLeft: penaltyOnLeft),
          ),
        ],
      ],
    );
  }

  Widget _buildSharedDivider(Color color) {
    final extension = teamGap / 2;
    return SizedBox(
      height: jammerBlockerDividerHeight,
      child: LayoutBuilder(
        builder: (context, constraints) => Transform.translate(
          offset: Offset(onLeft ? 0 : -extension, 0),
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            minWidth: constraints.maxWidth + extension,
            maxWidth: constraints.maxWidth + extension,
            child: SizedBox(
              width: constraints.maxWidth + extension,
              child: buildJammerBlockerDivider(color),
            ),
          ),
        ),
      ),
    );
  }
}
