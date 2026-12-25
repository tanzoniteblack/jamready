import 'package:flutter/material.dart';

import '../../models/penalty_box_state.dart';
import '../../models/skater_seat.dart';
import '../../styles/team_colors.dart';
import '../../styles/text_styles.dart';
import 'team_color_picker.dart';

/// Side margin of the menu. The rows include it, so a tap beside their text or
/// icon still counts.
const _menuMargin = EdgeInsets.symmetric(horizontal: 20);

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
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: _menuMargin,
                    child: Text('TIMER VIEW', style: AppTextStyles.clockLabel),
                  ),
                  const SizedBox(height: 8),
                  for (final role in orderedTimerViews(state))
                    _TimerViewOption(
                      role: role,
                      state: state,
                      selected: role == state.role,
                      onTap: () => Navigator.of(sheetContext).pop(role),
                    ),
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

/// The color each team's cards use. Tapping one picks another for this device.
class _JerseyColors extends StatelessWidget {
  final PenaltyBoxState state;

  const _JerseyColors({required this.state});

  Future<void> _pickColor(BuildContext context, int teamIndex) async {
    final color = await showDialog<Color>(
      context: context,
      builder: (_) => TeamColorPickerDialog(
        currentColor: state.jerseyColor(teamIndex),
        onUseScoreboardColor: state.teamInfo(teamIndex).overridesScoreboardColor
            ? () => state.pickJerseyColor(teamIndex, null)
            : null,
      ),
    );
    if (color != null) state.pickJerseyColor(teamIndex, color);
  }

  Widget _row(BuildContext context, int teamIndex) {
    final team = state.teamInfo(teamIndex);
    final jersey = state.jerseyColor(teamIndex);
    return ListTile(
      contentPadding: _menuMargin,
      onTap: () => _pickColor(context, teamIndex),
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
      subtitle: team.overridesScoreboardColor
          ? const Text('Set on this device')
          : null,
      trailing: const Icon(Icons.edit, size: 18, color: Colors.white70),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(color: Colors.white24, indent: 20, endIndent: 20),
        const SizedBox(height: 8),
        Padding(
          padding: _menuMargin,
          child: Text('TEAM COLORS', style: AppTextStyles.clockLabel),
        ),
        for (final teamIndex in [1, 2]) _row(context, teamIndex),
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
        if (role == AppRole.pbm)
          const Divider(color: Colors.white24, indent: 20, endIndent: 20),
        ListTile(
          contentPadding: _menuMargin,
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
