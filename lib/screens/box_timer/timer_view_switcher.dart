import 'package:flutter/material.dart';

import '../../models/penalty_box_state.dart';
import '../../models/skater_seat.dart';
import '../../styles/team_colors.dart';
import '../../styles/text_styles.dart';

/// A compact, always-visible control for changing the active timer view.
class TimerViewSwitcher extends StatelessWidget {
  final PenaltyBoxState state;
  final ValueChanged<AppRole> onSelected;

  const TimerViewSwitcher({
    super.key,
    required this.state,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Change timer view. Currently showing ${timerViewLabel(state)}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _showMenu(context),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              border: Border.all(color: Colors.white30),
              borderRadius: BorderRadius.circular(8),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // On a narrow phone the label needs this space more.
                  if (constraints.maxWidth >= 120) ...[
                    const Icon(Icons.visibility_outlined, size: 18),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Text(
                      timerViewLabel(state),
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.infoText.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.expand_more, size: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showMenu(BuildContext context) async {
    final selected = await showModalBottomSheet<AppRole>(
      context: context,
      backgroundColor: const Color(0xFF1A1C21),
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.9,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('TIMER VIEW', style: AppTextStyles.clockLabel),
                  const SizedBox(height: 8),
                  for (final role in orderedTimerViews(state))
                    _TimerViewOption(
                      role: role,
                      state: state,
                      selected: role == state.role,
                      onTap: () => Navigator.of(sheetContext).pop(role),
                    ),
                  if (state.team1.hasJerseyChoice ||
                      state.team2.hasJerseyChoice)
                    _JerseyColors(state: state),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (selected != null && selected != state.role) onSelected(selected);
  }
}

String timerViewLabel(PenaltyBoxState state) => switch (state.role) {
  AppRole.pbm => 'Jammers only',
  AppRole.solo => 'All players',
  AppRole.team1Full => '${state.team1.name} · Full team',
  AppRole.team2Full => '${state.team2.name} · Full team',
  AppRole.team1BlockersOnly => '${state.team1.name} · Blockers only',
  AppRole.team2BlockersOnly => '${state.team2.name} · Blockers only',
};

String timerViewLabelForRole(AppRole role, PenaltyBoxState state) =>
    switch (role) {
      AppRole.pbm => 'Jammers only',
      AppRole.solo => 'All players',
      AppRole.team1Full => '${state.team1.name} · Full team',
      AppRole.team2Full => '${state.team2.name} · Full team',
      AppRole.team1BlockersOnly => '${state.team1.name} · Blockers only',
      AppRole.team2BlockersOnly => '${state.team2.name} · Blockers only',
    };

/// Every timer view, the current one included. Views of the same kind as the
/// current one come first, then the other kind starting with the current
/// team's, then the specialist views.
List<AppRole> orderedTimerViews(PenaltyBoxState state) {
  final current = state.role;
  const fullViews = [AppRole.team1Full, AppRole.team2Full];
  const blockerViews = [AppRole.team1BlockersOnly, AppRole.team2BlockersOnly];

  if (fullViews.contains(current)) {
    final sibling = _blockerViewFor(current);
    return [
      ...fullViews,
      sibling,
      ...blockerViews.where((role) => role != sibling),
      AppRole.pbm,
      AppRole.solo,
    ];
  }
  if (blockerViews.contains(current)) {
    final sibling = _fullViewFor(current);
    return [
      ...blockerViews,
      sibling,
      ...fullViews.where((role) => role != sibling),
      AppRole.pbm,
      AppRole.solo,
    ];
  }
  return [...fullViews, ...blockerViews, AppRole.pbm, AppRole.solo];
}

AppRole _blockerViewFor(AppRole role) => switch (role) {
  AppRole.team1Full => AppRole.team1BlockersOnly,
  AppRole.team2Full => AppRole.team2BlockersOnly,
  _ => throw ArgumentError.value(role, 'role', 'Expected a full-team view'),
};

AppRole _fullViewFor(AppRole role) => switch (role) {
  AppRole.team1BlockersOnly => AppRole.team1Full,
  AppRole.team2BlockersOnly => AppRole.team2Full,
  _ => throw ArgumentError.value(role, 'role', 'Expected a blockers-only view'),
};

/// Shows the color each team's cards use, with a button to switch a team to
/// its other scoreboard color when the wrong one was picked.
class _JerseyColors extends StatelessWidget {
  final PenaltyBoxState state;

  const _JerseyColors({required this.state});

  Widget _row(PenaltyBoxState state, int teamIndex) {
    final team = state.teamInfo(teamIndex);
    final jersey = state.jerseyColor(teamIndex);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 36,
        height: 28,
        decoration: BoxDecoration(
          color: jersey,
          border: Border.all(color: outlineFor(jersey), width: 1.5),
          borderRadius: BorderRadius.circular(6),
        ),
      ),
      title: Text(team.name),
      textColor: Colors.white,
      trailing: team.hasJerseyChoice
          ? TextButton.icon(
              onPressed: () => state.switchJerseyColor(teamIndex),
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Switch color'),
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (_, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(color: Colors.white24),
        const SizedBox(height: 8),
        Text('TEAM COLORS', style: AppTextStyles.clockLabel),
        for (final teamIndex in [1, 2]) _row(state, teamIndex),
      ],
    ),
  );
}

class _TimerViewOption extends StatelessWidget {
  final AppRole role;
  final PenaltyBoxState state;
  final bool selected;
  final VoidCallback onTap;

  const _TimerViewOption({
    required this.role,
    required this.state,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (role == AppRole.pbm) const Divider(color: Colors.white24),
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: onTap,
          // The same eye as the switcher marks the view already showing;
          // the others keep the space so the names line up.
          leading: SizedBox(
            width: 24,
            child: selected
                ? const Icon(
                    Icons.visibility_outlined,
                    color: Colors.deepOrangeAccent,
                    semanticLabel: 'Showing now',
                  )
                : null,
          ),
          minLeadingWidth: 24,
          title: Text(timerViewLabelForRole(role, state)),
          textColor: selected ? Colors.deepOrange.shade200 : Colors.white,
          dense: false,
        ),
      ],
    );
  }
}
