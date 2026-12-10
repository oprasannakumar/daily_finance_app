import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/emi_plan_model.dart';
import '../models/transaction_model.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../utils/currency_formatter.dart';
import 'emi_conversion_sheet.dart';
import 'invoice_details_dialog.dart';
import 'jar_link_section.dart';
import 'top_island_toast.dart';

/// Unified modal bottom sheet displaying full Transaction Details across
/// History, Borrowers Ledger, and Jars.
class TransactionDetailsDialog extends StatefulWidget {
  final FinanceTransaction tx;
  final EmiPlan? linkedPlan;
  final Set<String>? knownCreditCards;
  final VoidCallback? onUpdated;
  final VoidCallback? onEdit;

  const TransactionDetailsDialog({
    super.key,
    required this.tx,
    this.linkedPlan,
    this.knownCreditCards,
    this.onUpdated,
    this.onEdit,
  });

  static Future<void> show(
    BuildContext context,
    FinanceTransaction tx, {
    EmiPlan? linkedPlan,
    Set<String>? knownCreditCards,
    VoidCallback? onUpdated,
    VoidCallback? onEdit,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TransactionDetailsDialog(
        tx: tx,
        linkedPlan: linkedPlan,
        knownCreditCards: knownCreditCards,
        onUpdated: onUpdated,
        onEdit: onEdit,
      ),
    );
  }

  @override
  State<TransactionDetailsDialog> createState() => _TransactionDetailsDialogState();
}

class _TransactionDetailsDialogState extends State<TransactionDetailsDialog> {
  final StorageService _storage = StorageService.instance;
  EmiPlan? _linkedPlan;
  Set<String> _knownCreditCards = {};

  @override
  void initState() {
    super.initState();
    _linkedPlan = widget.linkedPlan;
    _knownCreditCards = widget.knownCreditCards ?? {};
    if (_linkedPlan == null || widget.knownCreditCards == null) {
      _loadMetadata();
    }
  }

  Future<void> _loadMetadata() async {
    final plans = await _storage.getCachedEmiPlans();
    final categories = await _storage.getCategoryAccounts();
    final ccFromCats = categories['Credit Cards'] ?? [];
    final balanceConfig = await _storage.getAccountBalanceConfig();
    final ccFromConfig = balanceConfig.creditCardLimits.keys.toList();
    final cc = <String>{
      ...ccFromCats.map((c) => c.trim()).where((c) => c.isNotEmpty && c != 'Other'),
      ...ccFromConfig.map((c) => c.trim()).where((c) => c.isNotEmpty),
    };
    EmiPlan? found;
    for (final p in plans) {
      if (p.linkedTransactionId == widget.tx.id || p.linkedTransactionRef == widget.tx.referenceId) {
        found = p;
        break;
      }
    }
    if (mounted) {
      setState(() {
        _linkedPlan ??= found;
        if (widget.knownCreditCards == null) {
          _knownCreditCards = cc;
        }
      });
    }
  }

  Widget _buildDetailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: Colors.grey.shade600),
          const SizedBox(width: 6),
          SizedBox(
            width: 75,
            child: Text(label, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownRow(PaymentBreakdown b) {
    final isCash = (b.paymentType ?? '').toLowerCase() == 'cash';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  [
                    if ((b.paymentType ?? '').trim().isNotEmpty) b.paymentType!.trim(),
                    if ((b.paymentType ?? '').trim().toUpperCase() == 'UPI' &&
                        (b.upiApp ?? '').trim().isNotEmpty)
                      b.upiApp!.trim(),
                    if (b.effectiveAccount.trim().isNotEmpty) b.effectiveAccount.trim(),
                  ].join(' • '),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                b.amount < 0
                    ? '-₹ ${IndianCurrency.format(b.amount.abs())}'
                    : '₹ ${IndianCurrency.format(b.amount)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: b.amount < 0 ? const Color(0xFFEF4444) : null,
                ),
              ),
            ],
          ),
          if (isCash) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 2,
              children: b.denominations.entries
                  .where((e) => e.value != 0)
                  .map((e) => Chip(
                        visualDensity: VisualDensity.compact,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                        label: Text(
                          '₹${e.key} × ${e.value}',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ))
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.tx;
    final isTransfer = tx.isSelfTransfer || tx.flow == 'Transfer';
    final isWithdraw = tx.flow == 'Withdraw';

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      maxChildSize: 0.9,
      minChildSize: 0.4,
      expand: false,
      builder: (_, scrollController) => ListView(
        controller: scrollController,
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tx.referenceId,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    Text(
                      DateFormat('dd/MMM/yyyy').format(tx.date),
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isTransfer
                      ? const Color(0xFF6366F1).withValues(alpha: 0.15)
                      : (isWithdraw ? const Color(0xFFEF4444) : const Color(0xFF10B981)).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isTransfer ? 'SELF TRANSFER' : tx.flow.toUpperCase(),
                  style: TextStyle(
                    color: isTransfer
                        ? const Color(0xFF4F46E5)
                        : (isWithdraw ? const Color(0xFFDC2626) : const Color(0xFF059669)),
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 20),

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isTransfer
                  ? const Color(0xFFEEF2FF)
                  : (isWithdraw ? const Color(0xFFFFF1F2) : const Color(0xFFF0FDF4)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isTransfer
                    ? const Color(0xFFC7D2FE)
                    : (isWithdraw ? const Color(0xFFFDA4AF) : const Color(0xFF86EFAC)),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(isTransfer ? 'Transfer Amount' : 'Total Amount', style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  '${tx.totalAmount < 0 ? "-₹" : "₹"} ${IndianCurrency.format(tx.totalAmount.abs())}',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: isTransfer
                        ? const Color(0xFF4F46E5)
                        : (isWithdraw ? const Color(0xFFBE123C) : const Color(0xFF15803D)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          _buildDetailRow(Icons.notes, 'Description', tx.narration),
          if (tx.invoice.isNotEmpty)
            InvoiceDetailsDialog.hasValidInvoice(tx.invoice)
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(Icons.receipt, size: 18, color: Colors.grey.shade500),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 95,
                          child: Text(
                            'Invoice',
                            style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                          ),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: InvoiceBadgePill(
                              invoiceText: tx.invoice,
                              transactionDate: tx.date,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : _buildDetailRow(Icons.receipt, 'Invoice', tx.invoice),
          if (!isTransfer) ...[
            _buildDetailRow(Icons.category, 'Purpose', tx.purpose),
            _buildDetailRow(Icons.person, 'Spent For', tx.spentFor),
          ],

          if (isTransfer) ...[
            const SizedBox(height: 14),
            const Row(
              children: [
                Icon(Icons.arrow_circle_up_rounded, size: 16, color: Color(0xFFE11D48)),
                SizedBox(width: 6),
                Text('From (Source)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFFE11D48))),
              ],
            ),
            const SizedBox(height: 6),
            ...tx.breakdowns.map(_buildBreakdownRow),
            const SizedBox(height: 12),
            const Row(
              children: [
                Icon(Icons.arrow_circle_down_rounded, size: 16, color: Color(0xFF0F766E)),
                SizedBox(width: 6),
                Text('To (Destination)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F766E))),
              ],
            ),
            const SizedBox(height: 6),
            ...(tx.toBreakdowns ?? []).map(_buildBreakdownRow),
          ] else ...[
            if (tx.isSplitMode || (tx.splitRecipients != null && tx.splitRecipients!.isNotEmpty)) ...[
              () {
                final visibleRecipients = (tx.splitRecipients ?? [])
                    .where((r) => !((r.isPersonal || r.name.trim().toLowerCase() == 'personal share') && r.amount <= 0))
                    .toList();
                if (visibleRecipients.isEmpty) return const SizedBox.shrink();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Icon(Icons.call_split_rounded, size: 18, color: Color(0xFF0F766E)),
                        const SizedBox(width: 6),
                        const Text(
                          'Split Allocations',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF0F766E)),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F766E).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            visibleRecipients.length <= 1 && tx.spentFor != 'Split'
                                ? '100% Single Person'
                                : '${visibleRecipients.length} Members',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ...visibleRecipients.map((r) {
                      return Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: r.isPersonal ? const Color(0xFFF1F5F9) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: r.isPersonal ? const Color(0xFFCBD5E1) : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  r.isPersonal ? Icons.person : Icons.group_outlined,
                                  size: 16,
                                  color: r.isPersonal ? const Color(0xFF0F766E) : const Color(0xFF64748B),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  r.name,
                                  style: TextStyle(
                                    fontWeight: r.isPersonal ? FontWeight.bold : FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '(${r.percentage.toStringAsFixed(1)}%)',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                            Text(
                              '₹ ${IndianCurrency.format(r.amount)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: Color(0xFF0F766E),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                );
              }(),
            ],
            const SizedBox(height: 12),
            const Text(
              'Payment Breakdowns',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 6),
            ...tx.breakdowns.map(_buildBreakdownRow),
          ],

          const SizedBox(height: 10),
          JarLinkSection(
            transaction: tx,
            onUpdated: (_) => widget.onUpdated?.call(),
          ),
          const SizedBox(height: 8),
          () {
            final linkedPlan = _linkedPlan;
            if (linkedPlan != null) {
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF5C38).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFF5C38).withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.credit_card_rounded, size: 16, color: Color(0xFFFF5C38)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'EMI Plan: ${linkedPlan.title}',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFFFF5C38)),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF5C38).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            linkedPlan.status,
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFFF5C38)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Converted Principal: ₹${IndianCurrency.format(linkedPlan.bookingPrincipal)} (${linkedPlan.tenureMonths} Mo @ ${linkedPlan.annualInterestRate}%)',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    if (linkedPlan.isPartialConversion) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Down Payment: ₹${IndianCurrency.format(linkedPlan.nonEmiBalance)}',
                        style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                      ),
                    ],
                    if (linkedPlan.reversalTransactionRef != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Credit Reversal: ${linkedPlan.reversalTransactionRef}',
                        style: const TextStyle(fontSize: 10.5, color: Color(0xFF00B074), fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFF5C38),
                          side: const BorderSide(color: Color(0xFFFF5C38)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: const Text('Edit EMI Plan / Schedule', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.pop(context);
                          EmiConversionSheet.show(context, existingPlan: linkedPlan);
                        },
                      ),
                    ),
                  ],
                ),
              );
            }

            if (!tx.isEligibleForEmiConversion(knownCreditCards: _knownCreditCards)) {
              return const SizedBox.shrink();
            }

            return SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFF5C38),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.credit_card_outlined, size: 20),
                label: const Text('Convert to Card EMI',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                onPressed: () {
                  Navigator.pop(context);
                  EmiConversionSheet.show(context, transaction: tx);
                },
              ),
            );
          }(),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: const BorderSide(color: Color(0xFFEF4444), width: 1.4),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Delete', style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        title: const Text('Delete Transaction'),
                        content: Text('Are you sure you want to delete transaction "${tx.referenceId}"?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      await _storage.deleteTransaction(tx.id, referenceId: tx.referenceId);
                      if (!context.mounted) return;
                      Navigator.pop(context);
                      widget.onUpdated?.call();
                      TopIslandToast.showSnack(
                        context,
                        SnackBar(
                          content: Text('Deleted ${tx.referenceId}', textAlign: TextAlign.center),
                          backgroundColor: const Color(0xFFEF4444),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.edit_note_rounded, size: 20),
                  label: const Text('Edit', style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () {
                    Navigator.pop(context);
                    if (widget.onEdit != null) {
                      widget.onEdit!();
                    } else {
                      if (Navigator.of(context).canPop()) {
                        Navigator.of(context).popUntil((route) => route.isFirst);
                      }
                      QuickNavController.instance.requestEditTransactions([tx]);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
