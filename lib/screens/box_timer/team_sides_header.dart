import 'package:flutter/material.dart';
import '../../models/penalty_box_state.dart';
import 'shared_helpers.dart';

/// Team names over their columns, with a button between them that swaps
/// which side each team is shown on.
class TeamSidesHeader extends StatelessWidget {
  final PenaltyBoxState state;

  const TeamSidesHeader({super.key, required this.state});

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
