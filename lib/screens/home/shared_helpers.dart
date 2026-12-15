import 'package:flutter/material.dart';
import '../../styles/text_styles.dart';

/// Builds a divider with centered text label.
Widget divider(String text) {
  return Row(
    children: [
      Expanded(child: Divider(color: Colors.white24)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          text,
          style: AppTextStyles.clockLabel.copyWith(
            color: Colors.white38,
            fontSize: 11,
          ),
        ),
      ),
      Expanded(child: Divider(color: Colors.white24)),
    ],
  );
}

/// Tells the user no scoreboard answered at [address]. Resolves to true for
/// Start Local, false (or null if dismissed) to go back and edit the address.
Future<bool?> showNoServerDialog(BuildContext context, String address) =>
    showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'No server found',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Could not reach a scoreboard at $address.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('BACK'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.orange),
            child: const Text('START LOCAL'),
          ),
        ],
      ),
    );
