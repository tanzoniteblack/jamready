import 'package:flutter/material.dart';
import '../../styles/text_styles.dart';
import 'shared_helpers.dart';

/// Team color picker dialog — a palette of common jersey colors.
class TeamColorPickerDialog extends StatelessWidget {
  final Color currentColor;

  /// Goes back to the scoreboard's color. Null hides the button.
  final VoidCallback? onUseScoreboardColor;

  const TeamColorPickerDialog({
    super.key,
    required this.currentColor,
    this.onUseScoreboardColor,
  });

  static final _palette = [
    Colors.black,
    Colors.white,
    Colors.grey,
    const Color(0xFF7B1E3A), // maroon
    Colors.red.shade400,
    Colors.deepOrange.shade400,
    Colors.amber.shade400,
    Colors.yellow,
    Colors.lime.shade400,
    Colors.green.shade400,
    const Color(0xFF1B5E20), // forest green
    Colors.teal.shade400,
    Colors.cyan.shade400,
    Colors.blue.shade400,
    const Color(0xFF1E4FD8), // royal blue
    const Color(0xFF14275A), // navy
    Colors.indigo.shade400,
    Colors.deepPurple.shade400,
    Colors.purple.shade400,
    Colors.pink.shade400,
  ];

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF1A1C21),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TEAM COLOR',
              style: AppTextStyles.clockLabel.copyWith(
                color: Colors.white54,
                fontSize: 13,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: _palette.map((color) {
                final isSelected = color == currentColor;
                return GestureDetector(
                  onTap: () => Navigator.of(context).pop(color),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: colorSwatchDecoration(
                      color,
                      selected: isSelected,
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            if (onUseScoreboardColor case final useScoreboardColor?)
              TextButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  useScoreboardColor();
                },
                icon: const Icon(Icons.undo),
                label: const Text('Use scoreboard color'),
              ),
          ],
        ),
      ),
    );
  }
}
