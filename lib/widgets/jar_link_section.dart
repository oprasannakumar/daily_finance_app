import 'package:flutter/material.dart';
import '../models/jar_model.dart';
import '../models/transaction_model.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import 'calculator_keyboard_sheet.dart';
import 'other_input_dialog.dart';
import 'popup_select_field.dart';
import 'swipe_to_delete_wrapper.dart';
import 'top_island_toast.dart';

/// Displays linked Jars on any transaction log and lets the user
/// link, modify, or delink jar allocations directly.
class JarLinkSection extends StatefulWidget {
  final FinanceTransaction transaction;
  final ValueChanged<FinanceTransaction>? onUpdated;

  const JarLinkSection({
    super.key,
    required this.transaction,
    this.onUpdated,
  });

  @override
  State<JarLinkSection> createState() => _JarLinkSectionState();
}

class _JarLinkSectionState extends State<JarLinkSection> {
  late FinanceTransaction _tx;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _tx = widget.transaction;
  }

  @override
  void didUpdateWidget(covariant JarLinkSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transaction != widget.transaction) {
      _tx = widget.transaction;
    }
  }

  Future<void> _saveUpdatedAllocations(List<JarAllocation> next) async {
    setState(() => _isSaving = true);
    final updated = FinanceTransaction(
      id: _tx.id,
      date: _tx.date,
      referenceId: _tx.referenceId,
      narration: _tx.narration,
      flow: _tx.flow,
      invoice: _tx.invoice,
      purpose: _tx.purpose,
      spentFor: _tx.spentFor,
      breakdowns: _tx.breakdowns,
      totalAmount: _tx.totalAmount,
      splitRecipients: _tx.splitRecipients,
      isSplitMode: _tx.isSplitMode,
      isSelfTransfer: _tx.isSelfTransfer,
      toBreakdowns: _tx.toBreakdowns,
      jarAllocations: next,
      settledReferenceId: _tx.settledReferenceId,
      settledByReferenceId: _tx.settledByReferenceId,
    );
    await StorageService.instance.saveTransaction(updated);
    if (!mounted) return;
    setState(() {
      _tx = updated;
      _isSaving = false;
    });
    widget.onUpdated?.call(updated);
    TopIslandToast.showSnack(
      context,
      SnackBar(
        content: Text(next.isEmpty ? 'Jars delinked from log' : 'Jar allocations updated'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openEditorSheet() async {
    var jars = await StorageService.instance.getJars();
    if (!mounted) return;
    final working = List<JarAllocation>.from(_tx.jarAllocations);
    if (working.isEmpty && jars.isNotEmpty) {
      working.add(
        JarAllocation(
          jarId: jars.first.id,
          jarName: jars.first.name,
          amount: _tx.totalAmount > 0 ? _tx.totalAmount : 0.0,
        ),
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final colors = AppThemeColors.of(ctx);
        const emerald = Color(0xFF10B981);

        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final allocatedSum = working.fold(0.0, (s, j) => s + j.amount);
            final remaining = (_tx.totalAmount - allocatedSum).clamp(0.0, double.infinity);

            return Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
              padding: EdgeInsets.fromLTRB(16, 14, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF151932) : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.savings_rounded, color: emerald, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Link / Modify Jars', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            Text(
                              'Allocated: ₹${IndianCurrency.formatSmart(allocatedSum)}${_tx.totalAmount > 0 ? ' / ₹${IndianCurrency.formatSmart(_tx.totalAmount)}' : ''}',
                              style: TextStyle(fontSize: 11, color: colors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final name = await showOtherInputDialog(
                            sheetCtx,
                            title: 'New Jar Name',
                            hint: 'e.g. Apartment Maintenance',
                          );
                          if (name == null || name.trim().isEmpty) return;
                          final jar = JarDefinition(name: name.trim());
                          await StorageService.instance.saveJar(jar);
                          jars = await StorageService.instance.getJars();
                          setSheetState(() {
                            working.add(JarAllocation(jarId: jar.id, jarName: jar.name, amount: remaining));
                          });
                        },
                        icon: const Icon(Icons.create_new_folder_outlined, size: 15, color: emerald),
                        label: const Text('New Jar', style: TextStyle(fontSize: 11.5, color: emerald)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (jars.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          'No jars created yet. Tap "New Jar" above.',
                          style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: working.length,
                        itemBuilder: (_, idx) {
                          final alloc = working[idx];
                          return SwipeToDeleteWrapper(
                            key: ValueKey('dlg_jar_${idx}_${alloc.jarId}'),
                            borderRadius: BorderRadius.circular(12),
                            margin: const EdgeInsets.only(bottom: 8),
                            onDelete: () => setSheetState(() => working.removeAt(idx)),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 6,
                                  child: SizedBox(
                                    height: 46,
                                    child: PopupSelectField(
                                      key: ValueKey('dlg_jar_pick_${idx}_${alloc.jarId}'),
                                      label: 'Jar',
                                      placeholder: 'Select Jar',
                                      items: jars.map((j) => j.name).toList(),
                                      selectedValue: alloc.jarName.isNotEmpty ? alloc.jarName : null,
                                      onSelected: (name) {
                                        final match = jars.firstWhere(
                                          (j) => j.name == name,
                                          orElse: () => jars.first,
                                        );
                                        setSheetState(() {
                                          working[idx] = JarAllocation(
                                            jarId: match.id,
                                            jarName: match.name,
                                            amount: alloc.amount,
                                          );
                                        });
                                      },
                                      onCleared: () {
                                        setSheetState(() {
                                          working[idx] = JarAllocation(jarId: '', jarName: '', amount: alloc.amount);
                                        });
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 4,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () {
                                      final ctrl = TextEditingController(
                                        text: alloc.amount > 0 ? alloc.amount.toStringAsFixed(2) : '',
                                      );
                                      CalculatorKeyboardSheet.openForController(
                                        sheetCtx,
                                        ctrl,
                                        onApplied: () {
                                          final parsed = double.tryParse(ctrl.text.trim()) ?? 0.0;
                                          setSheetState(() {
                                            working[idx] = JarAllocation(
                                              jarId: alloc.jarId,
                                              jarName: alloc.jarName,
                                              amount: parsed,
                                            );
                                          });
                                        },
                                      );
                                    },
                                    child: Container(
                                      height: 46,
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: colors.cardBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: colors.inputBorder),
                                      ),
                                      child: Row(
                                        children: [
                                          Text('₹', style: TextStyle(fontSize: 13, color: colors.textSecondary)),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              alloc.amount > 0 ? IndianCurrency.formatSmart(alloc.amount) : '0',
                                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: colors.textPrimary),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  if (jars.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () {
                            final used = working.map((e) => e.jarId).toSet();
                            final cand = jars.firstWhere((j) => !used.contains(j.id), orElse: () => jars.first);
                            setSheetState(() {
                              working.add(JarAllocation(jarId: cand.id, jarName: cand.name, amount: remaining));
                            });
                          },
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text('Split Jar', style: TextStyle(fontSize: 12)),
                        ),
                        const Spacer(),
                        if (working.isNotEmpty)
                          TextButton(
                            onPressed: () async {
                              Navigator.of(ctx).pop();
                              await _saveUpdatedAllocations(const []);
                            },
                            child: const Text('Delink All', style: TextStyle(color: Color(0xFFEF4444), fontSize: 12)),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: emerald,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () async {
                      final cleaned = working.where((j) => j.jarName.isNotEmpty && j.amount > 0).toList();
                      final sum = cleaned.fold(0.0, (s, j) => s + j.amount);
                      if (_tx.totalAmount > 0 && sum > _tx.totalAmount + 0.01) {
                        TopIslandToast.showSnack(
                          sheetCtx,
                          const SnackBar(
                            content: Text('Jar allocations cannot exceed transaction total'),
                            backgroundColor: Colors.red,
                          ),
                        );
                        return;
                      }
                      Navigator.of(ctx).pop();
                      await _saveUpdatedAllocations(cleaned);
                    },
                    child: const Text('Save Jar Links', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTransfer = _tx.isSelfTransfer || _tx.flow == 'Transfer';
    if (isTransfer) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    const emerald = Color(0xFF10B981);
    final hasJars = _tx.jarAllocations.isNotEmpty;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: emerald.withValues(alpha: isDark ? 0.12 : 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: emerald.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.savings_rounded, size: 16, color: emerald),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Linked Jars',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: emerald),
                ),
              ),
              if (_isSaving)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: emerald),
                )
              else
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _openEditorSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      hasJars ? 'Modify / Delink' : '+ Link Jar',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: emerald),
                    ),
                  ),
                ),
            ],
          ),
          if (hasJars) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: _tx.jarAllocations
                  .map(
                    (j) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: emerald.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        '${j.jarName}: ₹${IndianCurrency.formatSmart(j.amount)}',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ] else ...[
            const SizedBox(height: 4),
            Text(
              'No jars linked to this transaction',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
            ),
          ],
        ],
      ),
    );
  }
}
