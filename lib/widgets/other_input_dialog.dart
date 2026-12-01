import 'package:flutter/material.dart';

/// Modal popup dialog used whenever "Other" is selected in Purpose, Spent For,
/// Split Borrowers, or Payment Accounts (Item #4).
Future<String?> showOtherInputDialog(
  BuildContext context, {
  required String title,
  String? initialValue,
  String hint = 'Enter custom name',
}) async {
  final ctrl = TextEditingController(text: initialValue ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          hintText: hint,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          isDense: true,
        ),
        onSubmitted: (val) {
          final trimmed = val.trim();
          Navigator.of(ctx).pop(trimmed.isEmpty ? null : trimmed);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final trimmed = ctrl.text.trim();
            Navigator.of(ctx).pop(trimmed.isEmpty ? null : trimmed);
          },
          child: const Text('Apply'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  return result;
}
