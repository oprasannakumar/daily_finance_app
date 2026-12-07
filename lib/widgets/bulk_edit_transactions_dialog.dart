import 'package:flutter/material.dart';
import '../models/transaction_model.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import 'popup_select_field.dart';

class BulkEditValues {
  final String? flow;
  final String? purpose;
  final String? spentFor;
  final String? paymentType;
  final String? account;

  const BulkEditValues({
    this.flow,
    this.purpose,
    this.spentFor,
    this.paymentType,
    this.account,
  });

  bool get hasAnyChange =>
      flow != null ||
      purpose != null ||
      spentFor != null ||
      paymentType != null ||
      account != null;
}

/// Returns true when [tx] has more than one payment mode (including self-transfer destination modes).
bool transactionHasMultiplePaymentModes(FinanceTransaction tx) =>
    tx.breakdowns.length > 1 ||
    (tx.isSelfTransfer && (tx.toBreakdowns?.length ?? 0) > 1);

/// Applies [values] to an existing [FinanceTransaction] and returns an updated copy.
FinanceTransaction applyBulkEditToTransaction(
  FinanceTransaction tx,
  BulkEditValues values,
) {
  final hasMultiMode = transactionHasMultiplePaymentModes(tx);
  final updatedBreakdowns = hasMultiMode
      ? tx.breakdowns
      : tx.breakdowns.map((b) {
          final isChargeRow = b.paymentType?.toLowerCase() == 'charges' ||
              b.account?.toLowerCase() == 'charges';
          if (isChargeRow) return b;
          return PaymentBreakdown(
            paymentType: values.paymentType ?? b.paymentType,
            account: values.account ?? b.account,
            amount: b.amount,
          );
        }).toList();

  return FinanceTransaction(
    id: tx.id,
    date: tx.date,
    referenceId: tx.referenceId,
    narration: tx.narration,
    flow: values.flow ?? tx.flow,
    invoice: tx.invoice,
    purpose: values.purpose ?? tx.purpose,
    spentFor: values.spentFor ?? tx.spentFor,
    breakdowns: updatedBreakdowns,
    totalAmount: tx.totalAmount,
    splitRecipients: tx.splitRecipients,
    isSplitMode: tx.isSplitMode,
    isSelfTransfer: tx.isSelfTransfer,
    toBreakdowns: tx.toBreakdowns,
    jarAllocations: tx.jarAllocations,
    settledReferenceId: tx.settledReferenceId,
    settledByReferenceId: tx.settledByReferenceId,
  );
}

/// Reusable dialog allowing the user to bulk-edit Flow, Purpose, Spent For,
/// Payment Type, and Account across multiple logs or drafts at once.
class BulkEditTransactionsDialog extends StatefulWidget {
  final int itemCount;
  final String itemLabel;
  final bool hasMultiplePaymentModes;

  const BulkEditTransactionsDialog({
    super.key,
    required this.itemCount,
    this.itemLabel = 'logs',
    this.hasMultiplePaymentModes = false,
  });

  static Future<BulkEditValues?> show(
    BuildContext context, {
    required int itemCount,
    String itemLabel = 'logs',
    bool hasMultiplePaymentModes = false,
  }) {
    return showDialog<BulkEditValues>(
      context: context,
      builder: (ctx) => BulkEditTransactionsDialog(
        itemCount: itemCount,
        itemLabel: itemLabel,
        hasMultiplePaymentModes: hasMultiplePaymentModes,
      ),
    );
  }

  @override
  State<BulkEditTransactionsDialog> createState() => _BulkEditTransactionsDialogState();
}

class _BulkEditTransactionsDialogState extends State<BulkEditTransactionsDialog> {
  static const String _unchanged = '— Keep Unchanged —';

  bool _isLoading = true;
  List<String> _purposes = [];
  List<String> _spentFors = [];
  List<String> _paymentTypes = [];
  Map<String, List<String>> _categoryAccounts = {};

  String _flow = _unchanged;
  String _purpose = _unchanged;
  String _spentFor = _unchanged;
  String _paymentType = _unchanged;
  String _account = _unchanged;

  @override
  void initState() {
    super.initState();
    _loadMasters();
  }

  static const List<String> _formPaymentTypes = [
    'UPI',
    'Credit',
    'Debit Card',
    'Net',
    'Cash',
    'Wallets',
    'Rewards',
  ];

  Future<void> _loadMasters() async {
    final storage = StorageService.instance;
    final purposes = await storage.getPurposes();
    final spentFors = await storage.getSpentFors();
    final catAccounts = await storage.getCategoryAccounts();

    if (!mounted) return;
    setState(() {
      _purposes = purposes;
      _spentFors = spentFors;
      _paymentTypes = _formPaymentTypes;
      _categoryAccounts = catAccounts;
      _isLoading = false;
    });
  }

  List<String> get _availableAccounts {
    if (_paymentType != _unchanged) {
      if (_paymentType == 'Cash' || _paymentType == 'Charges') {
        return const [];
      }
      final catKey = (_paymentType == 'Credit' || _paymentType == 'Credit Card')
          ? 'Credit Cards'
          : (_paymentType == 'Wallets' || _paymentType == 'Wallet')
              ? 'Wallets'
              : (_paymentType == 'Rewards' || _paymentType == 'Reward')
                  ? 'Rewards'
                  : 'Bank Accounts';
      return (_categoryAccounts[catKey] ?? [])
          .where((a) => a != 'Other')
          .toList();
    }
    return _categoryAccounts.values
        .expand((e) => e)
        .where((a) => a != 'Other')
        .toSet()
        .toList()
      ..sort();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppThemeColors.of(context);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.tune_rounded, color: colors.purpleAccent, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Bulk Edit ${widget.itemCount} ${widget.itemLabel}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: _isLoading
          ? const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            )
          : SingleChildScrollView(
              child: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Only the fields you change will be updated.',
                      style: TextStyle(fontSize: 12, color: colors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    _buildField('Flow', _flow, [_unchanged, 'Withdraw', 'Deposit'], (val) {
                      setState(() => _flow = val);
                    }, colors),
                    const SizedBox(height: 10),
                    _buildField('Purpose', _purpose, [_unchanged, ..._purposes], (val) {
                      setState(() => _purpose = val);
                    }, colors),
                    const SizedBox(height: 10),
                    _buildField('Spent For', _spentFor, [_unchanged, ..._spentFors], (val) {
                      setState(() => _spentFor = val);
                    }, colors),
                    const SizedBox(height: 10),
                    if (widget.hasMultiplePaymentModes) ...[
                      Container(
                        key: const Key('bulk_edit_multi_mode_alert'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              size: 18,
                              color: Color(0xFFD97706),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Selected logs contain multiple payment modes. Payment Type and Account cannot be changed in bulk edit.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    IgnorePointer(
                      ignoring: widget.hasMultiplePaymentModes,
                      child: Opacity(
                        opacity: widget.hasMultiplePaymentModes ? 0.45 : 1.0,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildField('Payment Type', _paymentType, [_unchanged, ..._paymentTypes], (val) {
                              setState(() {
                                _paymentType = val;
                                if (_account != _unchanged && !_availableAccounts.contains(_account)) {
                                  _account = _unchanged;
                                }
                              });
                            }, colors),
                            if (_paymentType != 'Cash' && _paymentType != 'Charges') ...[
                              const SizedBox(height: 10),
                              _buildField('Account', _account, [_unchanged, ..._availableAccounts], (val) {
                                setState(() => _account = val);
                              }, colors),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.purpleAccent,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Apply'),
          onPressed: _isLoading
              ? null
              : () {
                  final values = BulkEditValues(
                    flow: _flow == _unchanged ? null : _flow,
                    purpose: _purpose == _unchanged ? null : _purpose,
                    spentFor: _spentFor == _unchanged ? null : _spentFor,
                    paymentType: (widget.hasMultiplePaymentModes || _paymentType == _unchanged)
                        ? null
                        : _paymentType,
                    account: (widget.hasMultiplePaymentModes || _account == _unchanged)
                        ? null
                        : _account,
                  );
                  Navigator.of(context).pop(values.hasAnyChange ? values : null);
                },
        ),
      ],
    );
  }

  Widget _buildField(
    String label,
    String value,
    List<String> items,
    ValueChanged<String> onSelected,
    AppThemeColors colors,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: colors.textSecondary),
        ),
        const SizedBox(height: 4),
        PopupSelectField(
          key: ValueKey('bulk_${label}_${value}_${items.length}'),
          label: label,
          placeholder: _unchanged,
          items: items,
          selectedValue: value,
          enableSearch: items.length > 6,
          onSelected: onSelected,
        ),
      ],
    );
  }
}
