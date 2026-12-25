import 'dart:convert';
import 'dart:ui';

import 'package:share_plus/share_plus.dart';

import '../models/box_trip.dart';
import '../models/skater_seat.dart';

const _header = [
  'Date',
  'Period',
  'Jam',
  'Between jams',
  'Team',
  'Number',
  'Position',
  'In',
  'Out',
  'Out period',
  'Out jam',
  'Period clock in',
  'Period clock out',
  'Penalties',
  'Cumulative penalties (unofficial)',
  'Notes',
];

/// [game]'s box trips as CSV, one row per trip, oldest first.
String boxHistoryCsv(BoxHistoryGame game) {
  final totals = game.cumulativePenalties();
  return [
    _header,
    for (final t in game.trips)
      [
        _date(t.inAt),
        t.jam?.period,
        t.jam?.jam,
        t.betweenJams ? 'X' : null,
        game.teamName(t.teamIndex),
        t.hasNumber ? t.number : '#?',
        t.positionLabel,
        _time(t.inAt),
        _map(t.outAt, _time),
        t.outJam?.period,
        t.outJam?.jam,
        _map(t.inClock, formatPenaltyTime),
        _map(t.outClock, formatPenaltyTime),
        t.penalties,
        totals[t],
        t.noteTexts.join('; '),
      ],
  ].map((row) => '${row.map(_field).join(',')}\r\n').join();
}

/// File name for [game]'s CSV, safe on any platform.
String boxHistoryFileName(BoxHistoryGame game) {
  final slug = [game.teamName(1), 'vs', game.teamName(2)]
      .map(
        (s) => s
            .toLowerCase()
            .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-')
            .replaceAll(RegExp(r'^-+|-+$'), ''),
      )
      .where((s) => s.isNotEmpty)
      .map((s) => String.fromCharCodes(s.runes.take(30)))
      .join('-');
  return 'jambox-$slug-${_date(game.startedAt)}.csv';
}

/// Opens the system share sheet with [game]'s CSV. [origin] is where the
/// share button is, which iPads need to place the sheet.
Future<void> shareBoxHistory(BoxHistoryGame game, Rect origin) async {
  final name = boxHistoryFileName(game);
  // The byte order mark makes Excel read accented names correctly.
  final bytes = utf8.encode('\uFEFF${boxHistoryCsv(game)}');
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'text/csv', name: name)],
      fileNameOverrides: [name],
      subject: 'Box history: ${game.title}',
      sharePositionOrigin: origin,
    ),
  );
}

R? _map<T, R>(T? value, R Function(T) convert) =>
    value == null ? null : convert(value);

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';
String _time(DateTime t) =>
    '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

String _field(Object? value) {
  if (value == null) return '';
  var text = '$value';
  // Team names come from the scoreboard: stop a spreadsheet from running one
  // as a formula.
  if (text.startsWith(RegExp(r'[=+\-@\t\r]'))) text = "'$text";
  return text.contains(RegExp(r'[",\r\n]'))
      ? '"${text.replaceAll('"', '""')}"'
      : text;
}
