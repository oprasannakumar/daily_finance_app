import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

/// Modal popup dialog used whenever "Other" is selected in Purpose, Spent For,
/// Split Borrowers, or Payment Accounts.
/// Supports live-filtered historical unique value [suggestions] and an optional
/// native [showContactPicker] button for recipient fields.
Future<String?> showOtherInputDialog(
  BuildContext context, {
  required String title,
  String? initialValue,
  String hint = 'Enter custom name',
  List<String> suggestions = const [],
  bool showContactPicker = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => _OtherInputDialog(
      title: title,
      initialValue: initialValue,
      hint: hint,
      suggestions: suggestions,
      showContactPicker: showContactPicker,
    ),
  );
}

class _OtherInputDialog extends StatefulWidget {
  final String title;
  final String? initialValue;
  final String hint;
  final List<String> suggestions;
  final bool showContactPicker;

  const _OtherInputDialog({
    required this.title,
    this.initialValue,
    required this.hint,
    required this.suggestions,
    required this.showContactPicker,
  });

  @override
  State<_OtherInputDialog> createState() => _OtherInputDialogState();
}

class _OtherInputDialogState extends State<_OtherInputDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _ctrl.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? widget.suggestions
        : widget.suggestions
            .where((s) => s.toLowerCase().contains(query))
            .toList();

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: widget.hint,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                suffixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 38),
                suffixIcon: widget.showContactPicker
                    ? Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.contacts_rounded, size: 18, color: Color(0xFF6366F1)),
                          tooltip: 'Pick from Contacts',
                        onPressed: () async {
                          try {
                            final contact = await FlutterContacts.native.showPicker();
                            final name = contact?.displayName;
                            if (name != null && name.trim().isNotEmpty && mounted) {
                              _ctrl.text = name.trim();
                              _ctrl.selection = TextSelection.fromPosition(
                                TextPosition(offset: _ctrl.text.length),
                              );
                              setState(() {});
                            }
                          } catch (_) {}
                        },
                        ),
                      )
                    : null,
              ),
              onSubmitted: (val) {
                final trimmed = val.trim();
                Navigator.of(context).pop(trimmed.isEmpty ? null : trimmed);
              },
            ),
            if (filtered.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Previous values (${filtered.length})',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.grey),
              ),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.withValues(alpha: 0.25)),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      color: Colors.grey.withValues(alpha: 0.15),
                    ),
                    itemBuilder: (_, idx) {
                      final item = filtered[idx];
                      return ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        leading: const Icon(Icons.history_rounded, size: 16, color: Color(0xFF6366F1)),
                        title: Text(item, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        onTap: () => Navigator.of(context).pop(item),
                      );
                    },
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final trimmed = _ctrl.text.trim();
            Navigator.of(context).pop(trimmed.isEmpty ? null : trimmed);
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
