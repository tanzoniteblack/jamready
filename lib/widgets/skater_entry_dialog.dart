import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/skater_seat.dart';
import '../styles/text_styles.dart';

Set<String> _noneOnTrack() => const {};
List<String> _noneKnown() => const [];
bool _neverClear() => false;

class SkaterEntryResult {
  final String number;
  final SkaterPosition position;

  const SkaterEntryResult({required this.number, required this.position});
}

/// Shows the skater picker. If [knownNumbers] is non-empty, displays a button
/// grid first, where one tap on a number seats that skater; a keyboard button
/// falls back to keyboard entry. Numbers in
/// [onTrackNumbers] keep the team highlight; the rest are shown dimmed. The
/// grid re-reads its numbers whenever [numberChanges] notifies, so it follows
/// roster and lineup updates while the picker is open.
/// While [canClearNumbers] is true, a button offers to empty the list, calling
/// [onClearNumbers] once the user confirms.
/// [submitLabel] names the button that accepts a typed number.
/// Set [barrierDismissible] to true when the timer is already running.
Future<SkaterEntryResult?> showSkaterEntryDialog(
  BuildContext context, {
  SkaterPosition initialPosition = SkaterPosition.blocker,
  String? teamName,
  bool barrierDismissible = false,
  List<String> Function() knownNumbers = _noneKnown,
  Set<String> Function() onTrackNumbers = _noneOnTrack,
  bool Function() canClearNumbers = _neverClear,
  VoidCallback? onClearNumbers,
  Listenable? numberChanges,
  String submitLabel = 'SEAT SKATER',
}) {
  return showDialog<SkaterEntryResult>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) => _SkaterEntryDialog(
      initialPosition: initialPosition,
      teamName: teamName,
      knownNumbers: knownNumbers,
      onTrackNumbers: onTrackNumbers,
      canClearNumbers: canClearNumbers,
      onClearNumbers: onClearNumbers,
      numberChanges: numberChanges,
      submitLabel: submitLabel,
    ),
  );
}

class _SkaterEntryDialog extends StatefulWidget {
  final SkaterPosition initialPosition;
  final String? teamName;
  final List<String> Function() knownNumbers;
  final Set<String> Function() onTrackNumbers;
  final bool Function() canClearNumbers;
  final VoidCallback? onClearNumbers;
  final Listenable? numberChanges;
  final String submitLabel;

  const _SkaterEntryDialog({
    required this.initialPosition,
    this.teamName,
    required this.knownNumbers,
    required this.onTrackNumbers,
    required this.canClearNumbers,
    this.onClearNumbers,
    this.numberChanges,
    required this.submitLabel,
  });

  @override
  State<_SkaterEntryDialog> createState() => _SkaterEntryDialogState();
}

class _SkaterEntryDialogState extends State<_SkaterEntryDialog> {
  final _controller = TextEditingController();
  late bool _keyboardMode;

  @override
  void initState() {
    super.initState();
    _keyboardMode = widget.knownNumbers().isEmpty;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submitNumber(String number) {
    if (number.isEmpty) return;
    Navigator.of(
      context,
    ).pop(SkaterEntryResult(number: number, position: widget.initialPosition));
  }

  void _submitFromField() => _submitNumber(_controller.text.trim());

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1C21),
        title: const Text('Clear numbers?'),
        content: const Text(
          'This empties the number list for this team. Numbers on the '
          "connected scoreboard's roster stay, and penalty timers are not "
          'affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('KEEP'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: const Text('CLEAR'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    widget.onClearNumbers?.call();
    setState(() => _keyboardMode = widget.knownNumbers().isEmpty);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.numberChanges ?? Listenable.merge(const []),
    builder: (context, _) => _buildDialog(context),
  );

  Widget _buildDialog(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF1A1C21),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.teamName != null
                        ? widget.teamName!.toUpperCase()
                        : 'REPORTING SKATER',
                    style: AppTextStyles.clockLabel.copyWith(
                      color: Colors.white54,
                      fontSize: 13,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                // Back to the number grid; the grid itself has a keyboard chip.
                if (_keyboardMode && widget.knownNumbers().isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() => _keyboardMode = false),
                    child: const Icon(
                      Icons.grid_view_rounded,
                      color: Colors.white38,
                      size: 20,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Number input — grid or keyboard
            // Scrolls when a long list doesn't fit; the buttons stay put.
            Flexible(
              child: SingleChildScrollView(
                child: _keyboardMode ? _buildKeyboard() : _buildGrid(),
              ),
            ),

            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        'CANCEL',
                        style: AppTextStyles.buttonText.copyWith(
                          color: Colors.white38,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),
                ),
                if (!_keyboardMode && widget.canClearNumbers())
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: TextButton(
                        onPressed: _confirmClear,
                        child: Text(
                          'CLEAR LIST',
                          style: AppTextStyles.buttonText.copyWith(
                            color: Colors.redAccent,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ),
                // The grid seats on tap; only typed numbers need a button.
                if (_keyboardMode) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: _submitFromField,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue.shade700,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          widget.submitLabel,
                          style: AppTextStyles.buttonText.copyWith(
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeyboard() {
    return TextField(
      controller: _controller,
      autofocus: true,
      style: AppTextStyles.skaterNumber.copyWith(fontSize: 28),
      keyboardType: TextInputType.numberWithOptions(
        signed: false,
        decimal: false,
      ),
      textCapitalization: TextCapitalization.characters,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')),
        LengthLimitingTextInputFormatter(4),
      ],
      decoration: InputDecoration(
        hintText: '#',
        hintStyle: AppTextStyles.skaterNumber.copyWith(
          color: Colors.white24,
          fontSize: 28,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.white24),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.blue, width: 2),
        ),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.05),
      ),
      onSubmitted: (_) => _submitFromField(),
    );
  }

  Widget _buildGrid() {
    final onTrack = widget.onTrackNumbers();
    final numbers = [...widget.knownNumbers()]..sort();

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        ...numbers.map(
          (n) => _NumberChip(
            number: n,
            onTrack: onTrack.contains(n),
            onTap: () => _submitNumber(n),
          ),
        ),
        // Keyboard chip = type a number manually
        GestureDetector(
          onTap: () => setState(() => _keyboardMode = true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              border: Border.all(color: Colors.white24),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.keyboard, size: 26, color: Colors.white38),
          ),
        ),
      ],
    );
  }
}

class _NumberChip extends StatelessWidget {
  final String number;

  /// Known to be on the track; otherwise dimmed like the keyboard chip.
  final bool onTrack;
  final VoidCallback onTap;

  const _NumberChip({
    required this.number,
    required this.onTrack,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (background, border, text) = onTrack
        ? (
            Colors.blue.withValues(alpha: 0.12),
            Colors.blue.shade700,
            Colors.white.withValues(alpha: 0.85),
          )
        : (
            Colors.white.withValues(alpha: 0.06),
            Colors.white24,
            Colors.white38,
          );
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          '#$number',
          style: AppTextStyles.skaterNumber.copyWith(fontSize: 22, color: text),
        ),
      ),
    );
  }
}
