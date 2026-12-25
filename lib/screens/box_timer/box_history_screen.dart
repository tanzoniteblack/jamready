import 'package:flutter/material.dart';

import '../../models/box_history.dart';
import '../../models/box_trip.dart';
import '../../models/penalty_box_state.dart';
import '../../models/skater_seat.dart';
import '../../services/box_history_csv.dart';
import '../../styles/background.dart';
import '../../styles/text_styles.dart';
import '../../widgets/skater_entry_dialog.dart';
import 'shared_helpers.dart';

/// Who sat in the penalty box and when, for this game and recent ones.
class BoxHistoryScreen extends StatefulWidget {
  final BoxHistory history;

  /// The game in progress, if there is one.
  final PenaltyBoxState? liveState;

  final Future<void> Function(BoxHistoryGame game, Rect origin) onShare;

  const BoxHistoryScreen({
    super.key,
    required this.history,
    this.liveState,
    this.onShare = shareBoxHistory,
  });

  @override
  State<BoxHistoryScreen> createState() => _BoxHistoryScreenState();
}

class _BoxHistoryScreenState extends State<BoxHistoryScreen> {
  // Null follows the default: the live game, else the most recent one.
  BoxHistoryGame? _picked;
  int? _teamFilter;

  BoxHistory get _history => widget.history;

  BoxHistoryGame? _shownGame(List<BoxHistoryGame> games) {
    if (games.contains(_picked)) return _picked;
    return widget.liveState != null ? _history.current : games.firstOrNull;
  }

  Future<void> _share(BuildContext buttonContext, BoxHistoryGame game) async {
    final box = buttonContext.findRenderObject()! as RenderBox;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.onShare(game, box.localToGlobal(Offset.zero) & box.size);
    } catch (e) {
      debugPrint('Sharing box history failed: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't share the history")),
      );
    }
  }

  Future<void> _correctNumber(BoxHistoryGame game, BoxTrip trip) async {
    final live = identical(game, _history.current) ? widget.liveState : null;
    final team = trip.teamIndex;
    final result = await showSkaterEntryDialog(
      context,
      initialPosition: trip.position,
      teamName: game.teamName(team),
      barrierDismissible: true,
      knownNumbers: () => {
        ...?live?.knownNumbers(team),
        for (final t in game.trips)
          if (t.teamIndex == team && t.hasNumber) t.number,
      }.toList(),
      onTrackNumbers: () => live?.onTrackNumbers(team) ?? const {},
      numberChanges: live,
      submitLabel: 'SAVE',
    );
    if (result == null) return;

    // Still seated: change the seat itself, which updates the trip too.
    final seatId = _history.seatIdOf(trip);
    final seat = live?.seats.where((s) => s.id == seatId).firstOrNull;
    if (seat != null) {
      live!.setSkaterNumber(seat, result.number);
    } else {
      _history.correctNumber(game, trip, result.number);
      live?.addTypedNumber(team, result.number);
    }
  }

  @override
  Widget build(BuildContext context) => DynamicBackground(
    accentColor: null,
    child: ListenableBuilder(
      listenable: _history,
      builder: (context, _) {
        final games = _history.games;
        final game = _shownGame(games);
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text('Box history', style: AppTextStyles.appBarTitle),
            centerTitle: false,
            backgroundColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            actions: [
              Builder(
                builder: (buttonContext) => IconButton(
                  tooltip: 'Share as CSV',
                  icon: const Icon(Icons.ios_share),
                  onPressed: game == null
                      ? null
                      : () => _share(buttonContext, game),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (games.isNotEmpty)
                  _GamePicker(
                    games: games,
                    shown: game,
                    isLive: widget.liveState != null,
                    current: _history.current,
                    onPicked: (g) => setState(() {
                      _picked = g;
                      _teamFilter = null;
                    }),
                  ),
                if (game != null)
                  _TeamFilter(
                    game: game,
                    selected: _teamFilter,
                    onSelected: (t) => setState(() => _teamFilter = t),
                  ),
                Expanded(child: _buildTrips(game)),
              ],
            ),
          ),
        );
      },
    ),
  );

  Widget _buildTrips(BoxHistoryGame? game) {
    final trips = [
      ...?game?.trips.reversed.where(
        (t) => _teamFilter == null || t.teamIndex == _teamFilter,
      ),
    ];
    if (game == null || trips.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            game == null
                ? 'No box trips yet. Skaters you time show up here.'
                : 'No box trips for this team.',
            textAlign: TextAlign.center,
            style: AppTextStyles.infoText.copyWith(fontSize: 16),
          ),
        ),
      );
    }

    final isCurrent =
        widget.liveState != null && identical(game, _history.current);
    final totals = game.cumulativePenalties();
    final rows = <Widget>[];
    String? heading;
    for (final trip in trips) {
      final next = game.isRemote ? _jamHeading(trip, isCurrent) : null;
      if (next != null && next != heading) rows.add(_JamHeading(next));
      heading = next;
      rows.add(
        _TripRow(
          game: game,
          trip: trip,
          inBox: _history.isOpen(trip),
          total: totals[trip],
          onNumberTap: () => _correctNumber(game, trip),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: rows,
    );
  }
}

String _jamHeading(BoxTrip trip, bool isCurrent) {
  if (trip.jam case final jam?) return 'PERIOD ${jam.period} · JAM ${jam.jam}';
  final after = trip.afterJam;
  if (after == null) return 'JAM UNKNOWN';
  if (isCurrent) return 'NEXT JAM';
  return after.jam == 0
      ? 'BEFORE JAM 1'
      : 'AFTER PERIOD ${after.period} · JAM ${after.jam}';
}

/// Wall-clock time with seconds, following the device's 24-hour setting.
String _wallClock(BuildContext context, DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  final rest = '${two(t.minute)}:${two(t.second)}';
  if (MediaQuery.alwaysUse24HourFormatOf(context)) {
    return '${two(t.hour)}:$rest';
  }
  return '${(t.hour + 11) % 12 + 1}:$rest ${t.hour < 12 ? 'AM' : 'PM'}';
}

class _GamePicker extends StatelessWidget {
  final List<BoxHistoryGame> games;
  final BoxHistoryGame? shown;
  final bool isLive;
  final BoxHistoryGame? current;

  /// Called with null to go back to the game in progress.
  final ValueChanged<BoxHistoryGame?> onPicked;

  const _GamePicker({
    required this.games,
    required this.shown,
    required this.isLive,
    required this.current,
    required this.onPicked,
  });

  String _subtitle(BuildContext context, BoxHistoryGame game) {
    final l10n = MaterialLocalizations.of(context);
    final time = l10n.formatTimeOfDay(
      TimeOfDay.fromDateTime(game.startedAt),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return [
      if (isLive && identical(game, current)) 'Current game',
      '${l10n.formatMediumDate(game.startedAt)}, $time',
      if (!game.isRemote) 'offline',
    ].join(' · ');
  }

  Widget _label(BuildContext context, BoxHistoryGame? game) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        game?.title ?? 'Current game',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.infoText.copyWith(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      Text(
        game == null ? 'No box trips yet' : _subtitle(context, game),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.infoText.copyWith(fontSize: 13),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    PopupMenuItem<void> item(BoxHistoryGame? game) => PopupMenuItem(
      onTap: () => onPicked(identical(game, current) ? null : game),
      child: _label(context, game),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: PopupMenuButton<void>(
        tooltip: 'Choose game',
        color: const Color(0xFF1A1C21),
        position: PopupMenuPosition.under,
        itemBuilder: (_) => [
          if (isLive && current == null) item(null),
          ...games.map(item),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            border: Border.all(color: Colors.white30),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Expanded(child: _label(context, shown)),
              const Icon(Icons.expand_more),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeamFilter extends StatelessWidget {
  final BoxHistoryGame game;
  final int? selected;
  final ValueChanged<int?> onSelected;

  const _TeamFilter({
    required this.game,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        for (final (team, label) in [
          (null, 'All'),
          (1, game.teamName(1)),
          (2, game.teamName(2)),
        ])
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(label, overflow: TextOverflow.ellipsis),
                selected: selected == team,
                showCheckmark: false,
                onSelected: (_) => onSelected(team),
              ),
            ),
          ),
      ],
    ),
  );
}

class _JamHeading extends StatelessWidget {
  final String text;

  const _JamHeading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Semantics(
      header: true,
      child: Text(text, style: AppTextStyles.clockLabel.copyWith(fontSize: 14)),
    ),
  );
}

class _TripRow extends StatelessWidget {
  final BoxHistoryGame game;
  final BoxTrip trip;
  final bool inBox;
  final int? total;
  final VoidCallback onNumberTap;

  const _TripRow({
    required this.game,
    required this.trip,
    required this.inBox,
    required this.total,
    required this.onNumberTap,
  });

  /// The jam the skater left in, when it isn't the one the trip is under.
  String get _outJamNote {
    final out = trip.outJam;
    if (out == null || trip.jam == null || out == trip.jam) return '';
    return out.period == trip.jam!.period
        ? ' (J${out.jam})'
        : ' (P${out.period} J${out.jam})';
  }

  @override
  Widget build(BuildContext context) {
    final team = game.teams[trip.teamIndex];
    final outAt = trip.outAt;
    final out = outAt != null
        ? '${_wallClock(context, outAt)}$_outJamNote'
        : inBox
        ? 'in box'
        : '—';
    final inClock = trip.inClock;
    final outClock = trip.outClock;
    final small = AppTextStyles.infoText.copyWith(fontSize: 13);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (team != null)
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: colorSwatchDecoration(
                    Color(team.color),
                    glowColor: Color(team.glow),
                  ),
                ),
              // Shrinks to fit long numbers or large system text.
              Expanded(
                flex: 3,
                child: Row(
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Tooltip(
                          message: 'Correct number',
                          child: InkWell(
                            onTap: onNumberTap,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${trip.positionLabel} · ${trip.numberLabel}',
                                    style: AppTextStyles.skaterNumber.copyWith(
                                      fontSize: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.edit_rounded,
                                    size: 14,
                                    color: Colors.white54,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (total != null)
                      Text(
                        '$total total',
                        style: small.copyWith(
                          color: Colors.white38,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: Text(
                  game.teamName(trip.teamIndex),
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ),
            ],
          ),
          Text(
            '${_wallClock(context, trip.inAt)} → $out',
            style: AppTextStyles.infoText.copyWith(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (inClock != null || outClock != null)
            Text(
              'Period clock ${_clock(inClock)} → ${_clock(outClock)}',
              style: small,
            ),
          if (trip.betweenJams || trip.noteTexts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                [
                  if (trip.betweenJams) 'sat between jams',
                  ...trip.noteTexts,
                ].join(' · '),
                style: small.copyWith(color: Colors.amber.shade200),
              ),
            ),
        ],
      ),
    );
  }

  static String _clock(Duration? time) =>
      time == null ? '—' : formatPenaltyTime(time);
}
