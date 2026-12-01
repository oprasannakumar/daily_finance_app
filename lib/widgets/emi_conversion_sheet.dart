import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/emi_plan_model.dart';
import '../models/transaction_model.dart';
import '../services/google_sheets_service.dart';
import '../services/storage_service.dart';
import '../utils/currency_formatter.dart';
import 'calculator_keyboard_sheet.dart';
import 'top_island_toast.dart';

class EmiConversionSheet extends StatefulWidget {
  final FinanceTransaction? transaction;
  final EmiPlan? existingPlan;

  const EmiConversionSheet({
    super.key,
    this.transaction,
    this.existingPlan,
  });

  static Future<EmiPlan?> show(
    BuildContext context, {
    FinanceTransaction? transaction,
    EmiPlan? existingPlan,
  }) {
    return showModalBottomSheet<EmiPlan>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => EmiConversionSheet(
        transaction: transaction,
        existingPlan: existingPlan,
      ),
    );
  }

  @override
  State<EmiConversionSheet> createState() => _EmiConversionSheetState();
}

class _EmiConversionSheetState extends State<EmiConversionSheet> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _titleController;
  late TextEditingController _totalAmountController;
  late TextEditingController _downPaymentController;
  late TextEditingController _roiController;
  late TextEditingController _tenureController;
  late TextEditingController _processingFeeController;
  late TextEditingController _processingFeeGstController;
  late TextEditingController _notesController;

  late DateTime _transactionDate;
  late DateTime _firstEmiDate;
  bool _hasDownPayment = false;
  int? _selectedDownPaymentPct;
  bool _isSaving = false;

  String? _linkedTransactionId;
  String? _linkedTransactionRef;
  String? _linkedTransactionNarration;

  List<String> _creditCardOptions = [];
  String? _selectedCreditCard;

  List<EmiInstallment> _installments = [];

  final List<int> _commonTenures = [3, 6, 9, 12, 18, 24, 36];

  @override
  void initState() {
    super.initState();

    final tx = widget.transaction;
    final plan = widget.existingPlan;

    if (plan != null) {
      _titleController = TextEditingController(text: plan.title);
      _selectedCreditCard = plan.account;
      _totalAmountController = TextEditingController(text: plan.totalTransactionAmount.toStringAsFixed(2));
      _downPaymentController = TextEditingController(text: plan.nonEmiBalance.toStringAsFixed(2));
      _roiController = TextEditingController(text: plan.annualInterestRate.toStringAsFixed(2));
      _tenureController = TextEditingController(text: plan.tenureMonths.toString());
      _processingFeeController = TextEditingController(text: plan.processingFee.toStringAsFixed(2));
      _processingFeeGstController = TextEditingController(text: plan.processingFeeGst.toStringAsFixed(2));
      _notesController = TextEditingController(text: plan.notes ?? '');
      _transactionDate = plan.transactionDate;
      _firstEmiDate = plan.firstEmiDate;
      _hasDownPayment = plan.isPartialConversion;
      _linkedTransactionId = plan.linkedTransactionId;
      _linkedTransactionRef = plan.linkedTransactionRef;
      _installments = plan.installments.map((it) => it.copyWith()).toList();
    } else if (tx != null) {
      _titleController = TextEditingController(text: tx.narration.isNotEmpty ? tx.narration : 'Credit Card EMI');
      _totalAmountController = TextEditingController(text: tx.totalAmount.toStringAsFixed(2));
      _downPaymentController = TextEditingController(text: '0.00');
      _roiController = TextEditingController(text: '17.0');
      _tenureController = TextEditingController(text: '6');
      _processingFeeController = TextEditingController(text: '45.00');
      _processingFeeGstController = TextEditingController(text: '8.10');
      _notesController = TextEditingController(text: 'Converted from Tx: ${tx.referenceId}');
      _transactionDate = tx.date;
      _firstEmiDate = EmiPlan.addMonthsClamped(tx.date, 1);
      _hasDownPayment = false;
      _linkedTransactionId = tx.id;
      _linkedTransactionRef = tx.referenceId;
      _linkedTransactionNarration = tx.narration;
      _recalculateMathematicalSchedule();
    } else {
      _titleController = TextEditingController(text: 'Credit Card EMI');
      _totalAmountController = TextEditingController(text: '10000.00');
      _downPaymentController = TextEditingController(text: '0.00');
      _roiController = TextEditingController(text: '17.0');
      _tenureController = TextEditingController(text: '6');
      _processingFeeController = TextEditingController(text: '45.00');
      _processingFeeGstController = TextEditingController(text: '8.10');
      _notesController = TextEditingController();
      _transactionDate = DateTime.now();
      _firstEmiDate = EmiPlan.addMonthsClamped(DateTime.now(), 1);
      _hasDownPayment = false;
      _recalculateMathematicalSchedule();
    }

    _loadCreditCards();
  }

  Future<void> _loadCreditCards() async {
    final categories = await StorageService.instance.getCategoryAccounts();
    final ccFromCats = categories['Credit Cards'] ?? [];
    final balanceConfig = await StorageService.instance.getAccountBalanceConfig();
    final ccFromConfig = balanceConfig.creditCardLimits.keys.toList();

    final set = <String>{};
    for (final c in ccFromCats) {
      if (c.trim().isNotEmpty && c != 'Other') set.add(c.trim());
    }
    for (final c in ccFromConfig) {
      if (c.trim().isNotEmpty) set.add(c.trim());
    }
    if (set.isEmpty) {
      set.addAll(['Credit Card', 'HDFC Credit Card', 'SBI Credit Card', 'ICICI Credit Card', 'Axis Credit Card']);
    }

    // If widget.transaction had a card account, ensure it is added
    if (widget.transaction != null) {
      for (final b in widget.transaction!.breakdowns) {
        if (b.effectiveAccount.isNotEmpty) {
          set.add(b.effectiveAccount);
          _selectedCreditCard ??= b.effectiveAccount;
          break;
        }
      }
    }

    if (widget.existingPlan != null && widget.existingPlan!.account.isNotEmpty) {
      set.add(widget.existingPlan!.account);
      _selectedCreditCard = widget.existingPlan!.account;
    }

    if (mounted) {
      setState(() {
        _creditCardOptions = set.toList();
        _selectedCreditCard ??= _creditCardOptions.isNotEmpty ? _creditCardOptions.first : 'Credit Card';
      });
    }
  }

  void _applyTransaction(FinanceTransaction tx) {
    setState(() {
      _linkedTransactionId = tx.id;
      _linkedTransactionRef = tx.referenceId;
      _linkedTransactionNarration = tx.narration;

      if (_titleController.text.isEmpty || _titleController.text == 'Credit Card EMI') {
        _titleController.text = tx.narration.isNotEmpty ? tx.narration : 'Credit Card EMI';
      }

      // Detect card name from breakdowns
      String detectedCard = '';
      for (final b in tx.breakdowns) {
        if (b.effectiveAccount.isNotEmpty) {
          detectedCard = b.effectiveAccount;
          break;
        }
      }
      if (detectedCard.isNotEmpty) {
        if (!_creditCardOptions.contains(detectedCard)) {
          _creditCardOptions.insert(0, detectedCard);
        }
        _selectedCreditCard = detectedCard;
      }

      _transactionDate = tx.date;
      _firstEmiDate = EmiPlan.addMonthsClamped(tx.date, 1);
      _totalAmountController.text = tx.totalAmount.toStringAsFixed(2);
      if (_hasDownPayment && _selectedDownPaymentPct != null) {
        _downPaymentController.text = (tx.totalAmount * _selectedDownPaymentPct! / 100).toStringAsFixed(2);
      }
      _notesController.text = 'Converted from Tx: ${tx.referenceId}';
      _recalculateMathematicalSchedule();
    });
  }

  Future<void> _pickPastTransaction() async {
    final allTx = await StorageService.instance.getTransactions();
    if (!mounted) return;

    final categories = await StorageService.instance.getCategoryAccounts();
    final ccFromCats = categories['Credit Cards'] ?? [];
    final balanceConfig = await StorageService.instance.getAccountBalanceConfig();
    final ccFromConfig = balanceConfig.creditCardLimits.keys.toList();
    final knownCreditCards = <String>{
      ...ccFromCats.map((c) => c.trim()).where((c) => c.isNotEmpty && c != 'Other'),
      ...ccFromConfig.map((c) => c.trim()).where((c) => c.isNotEmpty),
    };

    final candidates = allTx.where((t) => t.isEligibleForEmiConversion(knownCreditCards: knownCreditCards)).toList();
    candidates.sort((a, b) => b.date.compareTo(a.date));

    if (!mounted) return;

    final picked = await showModalBottomSheet<FinanceTransaction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        String searchQuery = '';
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final bg = isDark ? const Color(0xFF13172E) : Colors.white;
            final cardBg = isDark ? const Color(0xFF1B203D) : const Color(0xFFF8FAFC);
            final borderColor = isDark ? const Color(0xFF2C3258) : const Color(0xFFE2E8F0);
            final textPrimary = isDark ? Colors.white : const Color(0xFF1E293B);
            final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
            const coral = Color(0xFFFF5C38);

            final filtered = candidates.where((t) {
              if (searchQuery.isEmpty) return true;
              final q = searchQuery.toLowerCase();
              return t.narration.toLowerCase().contains(q) ||
                  t.referenceId.toLowerCase().contains(q) ||
                  t.fromSummary.toLowerCase().contains(q) ||
                  t.totalAmount.toString().contains(q);
            }).toList();

            return Container(
              height: MediaQuery.of(ctx).size.height * 0.85,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Pick Card Swipe to Convert',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textPrimary)),
                          const SizedBox(height: 2),
                          Text('Only transactions paid via Credit Card or Debit Card are listed',
                              style: TextStyle(fontSize: 11, color: textSecondary)),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: InputDecoration(
                      hintText: 'Search by narration, card, ref...',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      isDense: true,
                    ),
                    onChanged: (val) {
                      setSheetState(() => searchQuery = val.trim());
                    },
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(child: Text('No credit or debit card swipe transactions found', style: TextStyle(color: textSecondary)))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (ctx, i) {
                              final t = filtered[i];
                              final cardName = t.fromSummary.isNotEmpty ? t.fromSummary : 'Account';
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  border: Border.all(color: borderColor),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: coral.withValues(alpha: 0.12),
                                    child: const Icon(Icons.credit_card, color: coral, size: 20),
                                  ),
                                  title: Text(
                                    t.narration.isNotEmpty ? t.narration : 'Transaction',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: textPrimary),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${DateFormat('dd MMM yyyy').format(t.date)} • $cardName\nRef: ${t.referenceId}',
                                    style: TextStyle(fontSize: 11, color: textSecondary),
                                  ),
                                  trailing: Text(
                                    '₹${IndianCurrency.formatSmart(t.totalAmount)}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: coral),
                                  ),
                                  onTap: () => Navigator.pop(ctx, t),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (picked != null) {
      _applyTransaction(picked);
    }
  }

  Future<void> _addNewCardDialog() async {
    final ctrl = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final newCard = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E2240) : Colors.white,
        title: const Text('Add Credit Card'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Card Name',
            hintText: 'e.g. HDFC Regalia, SBI SimplyClick',
            border: OutlineInputBorder(),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF5C38)),
            onPressed: () {
              final name = ctrl.text.trim();
              if (name.isNotEmpty) {
                Navigator.pop(ctx, name);
              }
            },
            child: const Text('Add', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (newCard != null && newCard.isNotEmpty) {
      setState(() {
        if (!_creditCardOptions.contains(newCard)) {
          _creditCardOptions.insert(0, newCard);
        }
        _selectedCreditCard = newCard;
      });
      await StorageService.instance.addAccountToCategory('Credit Cards', newCard);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _totalAmountController.dispose();
    _downPaymentController.dispose();
    _roiController.dispose();
    _tenureController.dispose();
    _processingFeeController.dispose();
    _processingFeeGstController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  double get _totalTxAmount => double.tryParse(_totalAmountController.text.trim()) ?? 0.0;
  double get _downPayment {
    if (!_hasDownPayment) return 0.0;
    return (double.tryParse(_downPaymentController.text.trim()) ?? 0.0).clamp(0.0, _totalTxAmount);
  }
  double get _bookingPrincipal => (_totalTxAmount - _downPayment).clamp(0.0, double.infinity);
  double get _nonEmiBalance => _downPayment;
  double get _roi => double.tryParse(_roiController.text.trim()) ?? 17.0;
  int get _tenure => int.tryParse(_tenureController.text.trim()) ?? 6;
  double get _processingFee => double.tryParse(_processingFeeController.text.trim()) ?? 0.0;
  double get _processingFeeGst => double.tryParse(_processingFeeGstController.text.trim()) ?? 0.0;

  void _recalculateMathematicalSchedule() {
    final principal = _bookingPrincipal;
    if (principal <= 0 || _tenure <= 0) {
      setState(() => _installments = []);
      return;
    }

    final newSchedule = EmiPlan.calculateSchedule(
      principal: principal,
      annualInterestRate: _roi,
      tenureMonths: _tenure,
      firstEmiDate: _firstEmiDate,
    );

    setState(() {
      _installments = newSchedule;
    });
  }

  void _onFeeChanged(String val) {
    final fee = double.tryParse(val.trim()) ?? 0.0;
    final gst = fee * 0.18;
    _processingFeeGstController.text = gst.toStringAsFixed(2);
    setState(() {});
  }

  Future<void> _pickDate({required bool isTxDate}) async {
    final initial = isTxDate ? _transactionDate : _firstEmiDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
    );
    if (picked != null) {
      setState(() {
        if (isTxDate) {
          _transactionDate = picked;
        } else {
          _firstEmiDate = picked;
          _recalculateMathematicalSchedule();
        }
      });
    }
  }

  void _editInstallment(int index) {
    final inst = _installments[index];
    final dateCtrl = TextEditingController(text: DateFormat('yyyy-MM-dd').format(inst.billingDate));
    final emiCtrl = TextEditingController(text: inst.emiAmount.toStringAsFixed(2));
    final principalCtrl = TextEditingController(text: inst.principal.toStringAsFixed(2));
    final interestCtrl = TextEditingController(text: inst.interest.toStringAsFixed(2));
    final taxCtrl = TextEditingController(text: inst.applicableTaxes.toStringAsFixed(2));

    DateTime editDate = inst.billingDate;

    showDialog(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E2240) : Colors.white,
              title: Text('Edit Installment #${inst.installmentNumber}',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black87)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Billing Date', style: TextStyle(fontSize: 13, color: Colors.grey)),
                      subtitle: Text(DateFormat('dd/MM/yyyy').format(editDate),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                      trailing: const Icon(Icons.calendar_month, color: Color(0xFFFF5C38)),
                      onTap: () async {
                        final p = await showDatePicker(
                          context: ctx,
                          initialDate: editDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2040),
                        );
                        if (p != null) {
                          setDlgState(() {
                            editDate = p;
                            dateCtrl.text = DateFormat('yyyy-MM-dd').format(p);
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: emiCtrl,
                      readOnly: true,
                      onTap: () => CalculatorKeyboardSheet.openForController(ctx, emiCtrl),
                      decoration: const InputDecoration(
                        labelText: 'EMI / MRA (₹)',
                        suffixIcon: Icon(Icons.calculate_outlined, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: principalCtrl,
                      readOnly: true,
                      onTap: () => CalculatorKeyboardSheet.openForController(ctx, principalCtrl),
                      decoration: const InputDecoration(
                        labelText: 'Principal Portion (₹)',
                        suffixIcon: Icon(Icons.calculate_outlined, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: interestCtrl,
                      readOnly: true,
                      onTap: () => CalculatorKeyboardSheet.openForController(
                        ctx,
                        interestCtrl,
                        onApplied: () {
                          final iVal = double.tryParse(interestCtrl.text) ?? 0.0;
                          taxCtrl.text = (iVal * 0.18).toStringAsFixed(2);
                        },
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Interest Portion (₹)',
                        suffixIcon: Icon(Icons.calculate_outlined, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: taxCtrl,
                      readOnly: true,
                      onTap: () => CalculatorKeyboardSheet.openForController(ctx, taxCtrl),
                      decoration: const InputDecoration(
                        labelText: 'Applicable Tax / GST (₹)',
                        suffixIcon: Icon(Icons.calculate_outlined, size: 18),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF5C38)),
                  onPressed: () {
                    final newEmi = double.tryParse(emiCtrl.text.trim()) ?? inst.emiAmount;
                    final newPrincipal = double.tryParse(principalCtrl.text.trim()) ?? inst.principal;
                    final newInterest = double.tryParse(interestCtrl.text.trim()) ?? inst.interest;
                    final newTax = double.tryParse(taxCtrl.text.trim()) ?? inst.applicableTaxes;

                    setState(() {
                      _installments[index] = inst.copyWith(
                        billingDate: editDate,
                        emiAmount: newEmi,
                        principal: newPrincipal,
                        interest: newInterest,
                        applicableTaxes: newTax,
                      );
                    });
                    Navigator.pop(ctx);
                  },
                  child: const Text('Apply', style: TextStyle(color: Colors.white)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _savePlan() async {
    if (!_formKey.currentState!.validate()) return;

    if (_installments.isEmpty) {
      TopIslandToast.showSnack(context, 
        const SnackBar(content: Text('Please generate or provide an EMI schedule before saving.', textAlign: TextAlign.center)),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final cardAccount = _selectedCreditCard ?? 'Credit Card';
      final planTitle = _titleController.text.trim();
      final totalFee = _processingFee + _processingFeeGst;

      // 1. In real banking, the card blocks the principal amount from the original swipe.
      // Do NOT deposit or add the principal back to the card upon conversion.
      // Clean up any legacy reversal transaction from storage if it existed on this plan.
      if (widget.existingPlan?.reversalTransactionRef != null &&
          widget.existingPlan!.reversalTransactionRef!.isNotEmpty) {
        await StorageService.instance.deleteTransaction(
          widget.existingPlan!.reversalTransactionRef!,
          referenceId: widget.existingPlan!.reversalTransactionRef!,
        );
      }

      // 2. Post Processing Fee transaction if applicable (Flow = 'Withdraw' / Bank Charge)
      final feeRef = totalFee > 0
          ? (widget.existingPlan?.feeTransactionRef ??
              FinanceTransaction.generateReferenceId(_transactionDate))
          : null;

      if (totalFee > 0 && feeRef != null) {
        final feeTx = FinanceTransaction(
          date: _transactionDate,
          referenceId: feeRef,
          narration: 'EMI Processing Fee & GST: $planTitle',
          flow: 'Withdraw',
          invoice: '',
          purpose: 'Bank Charges / Processing Fee',
          spentFor: 'Self',
          breakdowns: [
            PaymentBreakdown(
              paymentType: 'Credit',
              account: cardAccount,
              amount: totalFee,
            ),
          ],
          totalAmount: totalFee,
        );
        await StorageService.instance.saveTransaction(feeTx);
      } else if (widget.existingPlan?.feeTransactionRef != null && totalFee <= 0) {
        // If fee was removed on edit, clean up previous fee transaction
        await StorageService.instance.deleteTransaction(
          widget.existingPlan!.feeTransactionRef!,
          referenceId: widget.existingPlan!.feeTransactionRef!,
        );
      }

      final planId = widget.existingPlan?.id ?? 'EMI-${DateTime.now().millisecondsSinceEpoch}';
      final plan = EmiPlan(
        id: planId,
        title: planTitle,
        account: cardAccount,
        transactionDate: _transactionDate,
        totalTransactionAmount: _totalTxAmount,
        bookingPrincipal: _bookingPrincipal,
        annualInterestRate: _roi,
        tenureMonths: _tenure,
        processingFee: _processingFee,
        processingFeeGst: _processingFeeGst,
        firstEmiDate: _firstEmiDate,
        installments: _installments,
        status: widget.existingPlan?.status ?? 'ACTIVE',
        notes: _notesController.text.trim().isNotEmpty ? _notesController.text.trim() : null,
        linkedTransactionId: _linkedTransactionId,
        linkedTransactionRef: _linkedTransactionRef,
        reversalTransactionRef: null,
        feeTransactionRef: feeRef,
      );

      await GoogleSheetsService.instance.saveEmiPlan(plan);
      await StorageService.instance.processDueEmiInstallments();

      if (mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            backgroundColor: const Color(0xFF00B074),
            content: Text(
              'EMI plan "$planTitle" saved!\n'
              'Principal of ₹${IndianCurrency.format(_bookingPrincipal)} is blocked on $cardAccount (released on monthly EMI payments).',
              textAlign: TextAlign.center,
            ),
            duration: const Duration(seconds: 4),
          ),
        );
        Navigator.of(context).pop(plan);
      }
    } catch (e) {
      if (mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(content: Text('Error saving EMI plan: $e', textAlign: TextAlign.center)),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF13172E) : const Color(0xFFF8F9FA);
    final cardBg = isDark ? const Color(0xFF1B203D) : Colors.white;
    final borderColor = isDark ? const Color(0xFF2C3258) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF1E293B);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    const coral = Color(0xFFFF5C38);
    const teal = Color(0xFF00B074);

    final totalInterest = _installments.fold(0.0, (sum, it) => sum + it.interest);
    final totalGst = _installments.fold(0.0, (sum, it) => sum + it.applicableTaxes) + _processingFeeGst;
    final totalRepayable = _installments.fold(0.0, (sum, it) => sum + it.totalDueWithTax) + _processingFee + _processingFeeGst;

    return Container(
      height: MediaQuery.of(context).size.height * 0.94,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: isDark ? Colors.white24 : Colors.black12,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: coral.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.credit_card_outlined, color: coral, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.existingPlan != null ? 'Edit Credit Card EMI' : 'Credit Card EMI Conversion',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: textPrimary),
                      ),
                      Text(
                        'Amortization schedule & bank fee customization',
                        style: TextStyle(fontSize: 12, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Form Body
          Expanded(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  // Linked Transaction Card / Picker Banner
                  if (_linkedTransactionRef != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isDark
                              ? [const Color(0xFF231E3D), const Color(0xFF1B2A3D)]
                              : [const Color(0xFFFFF4F0), const Color(0xFFF0FDF4)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: coral.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: coral.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.link_rounded, color: coral, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text('Linked Swipe Transaction',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: coral)),
                                    const SizedBox(width: 6),
                                    Text('($_linkedTransactionRef)',
                                        style: TextStyle(fontSize: 11, color: textSecondary)),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _linkedTransactionNarration ?? _titleController.text,
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textPrimary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Swipe Total: ₹${IndianCurrency.formatSmart(_totalTxAmount)} • ${DateFormat('dd MMM yyyy').format(_transactionDate)}',
                                  style: TextStyle(fontSize: 11, color: textSecondary),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: _pickPastTransaction,
                            child: const Text('Change', style: TextStyle(fontSize: 12, color: coral)),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: cardBg,
                        border: Border.all(color: borderColor),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: InkWell(
                        onTap: _pickPastTransaction,
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: teal.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(Icons.receipt_long_rounded, color: teal, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Convert from Past Transaction',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
                                    Text('Tap to select a credit card swipe from your ledger',
                                        style: TextStyle(fontSize: 11, color: textSecondary)),
                                  ],
                                ),
                              ),
                              const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // Plan Title
                  TextFormField(
                    controller: _titleController,
                    style: TextStyle(color: textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      labelText: 'EMI Plan Title',
                      hintText: 'e.g. HP Victus Laptop',
                      prefixIcon: const Icon(Icons.title, size: 18),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      filled: true,
                      fillColor: cardBg,
                      isDense: true,
                    ),
                    validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),

                  // Credit Card Selector Dropdown
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    decoration: BoxDecoration(
                      color: cardBg,
                      border: Border.all(color: borderColor),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.credit_card, size: 20, color: coral),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              isExpanded: true,
                              value: _creditCardOptions.contains(_selectedCreditCard)
                                  ? _selectedCreditCard
                                  : (_creditCardOptions.isNotEmpty ? _creditCardOptions.first : null),
                              dropdownColor: cardBg,
                              hint: Text('Select Credit Card', style: TextStyle(color: textSecondary, fontSize: 13)),
                              items: [
                                ..._creditCardOptions.map((card) => DropdownMenuItem<String>(
                                      value: card,
                                      child: Text(
                                        card,
                                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: textPrimary),
                                      ),
                                    )),
                                const DropdownMenuItem<String>(
                                  value: '__ADD_NEW__',
                                  child: Row(
                                    children: [
                                      Icon(Icons.add, size: 16, color: coral),
                                      SizedBox(width: 6),
                                      Text('+ Add / Type Custom Card',
                                          style: TextStyle(fontSize: 13, color: coral, fontWeight: FontWeight.bold)),
                                    ],
                                  ),
                                ),
                              ],
                              onChanged: (val) {
                                if (val == '__ADD_NEW__') {
                                  _addNewCardDialog();
                                } else if (val != null) {
                                  setState(() => _selectedCreditCard = val);
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Dates Row
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _pickDate(isTxDate: true),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: cardBg,
                              border: Border.all(color: borderColor),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.event, size: 18, color: coral),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Swipe Date', style: TextStyle(fontSize: 10, color: textSecondary)),
                                    Text(DateFormat('dd/MM/yyyy').format(_transactionDate),
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textPrimary)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: InkWell(
                          onTap: () => _pickDate(isTxDate: false),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: cardBg,
                              border: Border.all(color: borderColor),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_today, size: 18, color: teal),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('First EMI Date', style: TextStyle(fontSize: 10, color: textSecondary)),
                                    Text(DateFormat('dd/MM/yyyy').format(_firstEmiDate),
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textPrimary)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Swipe Amount & Partial Conversion Toggle Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cardBg,
                      border: Border.all(color: borderColor),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _totalAmountController,
                                readOnly: true,
                                onTap: () => CalculatorKeyboardSheet.openForController(
                                  context,
                                  _totalAmountController,
                                  onApplied: () {
                                    if (_hasDownPayment && _selectedDownPaymentPct != null) {
                                      final tot = double.tryParse(_totalAmountController.text.trim()) ?? 0.0;
                                      _downPaymentController.text =
                                          (tot * _selectedDownPaymentPct! / 100).toStringAsFixed(2);
                                    }
                                    _recalculateMathematicalSchedule();
                                  },
                                ),
                                style: TextStyle(color: textPrimary, fontSize: 15, fontWeight: FontWeight.bold),
                                decoration: InputDecoration(
                                  labelText: 'Total Swipe Amount (₹)',
                                  prefixIcon: const Icon(Icons.currency_rupee, size: 18),
                                  suffixIcon: const Icon(Icons.calculate_outlined, size: 18),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                  isDense: true,
                                ),
                                validator: (v) {
                                  final num = double.tryParse(v?.trim() ?? '');
                                  if (num == null || num <= 0) return 'Enter valid amount';
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Switch for Down Payment
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Down Payment',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
                                Text('Pay a portion upfront and finance the rest',
                                    style: TextStyle(fontSize: 11, color: textSecondary)),
                              ],
                            ),
                            Switch(
                              value: _hasDownPayment,
                              activeThumbColor: coral,
                              onChanged: (val) {
                                setState(() {
                                  _hasDownPayment = val;
                                  if (!val) {
                                    _selectedDownPaymentPct = null;
                                    _downPaymentController.text = '0.00';
                                  } else if ((double.tryParse(_downPaymentController.text.trim()) ?? 0) <= 0) {
                                    _selectedDownPaymentPct = 20;
                                    _downPaymentController.text = (_totalTxAmount * 0.20).toStringAsFixed(2);
                                  }
                                  _recalculateMathematicalSchedule();
                                });
                              },
                            ),
                          ],
                        ),

                        if (_hasDownPayment) ...[
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [10, 20, 25, 50].map((pct) {
                                final isSel = _selectedDownPaymentPct == pct;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text('$pct%', style: const TextStyle(fontSize: 11.5)),
                                    selected: isSel,
                                    selectedColor: coral,
                                    labelStyle: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: isSel ? Colors.white : textPrimary,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) {
                                      setState(() {
                                        _selectedDownPaymentPct = pct;
                                        _downPaymentController.text =
                                            (_totalTxAmount * pct / 100).toStringAsFixed(2);
                                        _recalculateMathematicalSchedule();
                                      });
                                    },
                                  ),
                                );
                              }).toList()
                                ..add(
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: const Text('Custom', style: TextStyle(fontSize: 11.5)),
                                      selected: _selectedDownPaymentPct == null,
                                      selectedColor: coral,
                                      labelStyle: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: _selectedDownPaymentPct == null ? Colors.white : textPrimary,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) {
                                        setState(() => _selectedDownPaymentPct = null);
                                      },
                                    ),
                                  ),
                                ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _downPaymentController,
                            readOnly: true,
                            onTap: () => CalculatorKeyboardSheet.openForController(
                              context,
                              _downPaymentController,
                              onApplied: () {
                                setState(() => _selectedDownPaymentPct = null);
                                _recalculateMathematicalSchedule();
                              },
                            ),
                            style: TextStyle(color: textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                            decoration: InputDecoration(
                              labelText: 'Down Payment Amount (₹)',
                              prefixIcon: const Icon(Icons.payments_outlined, size: 18, color: coral),
                              suffixIcon: const Icon(Icons.calculate_outlined, size: 18),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                            ),
                            validator: (v) {
                              if (!_hasDownPayment) return null;
                              final val = double.tryParse(v?.trim() ?? '');
                              if (val == null || val < 0) return 'Enter valid down payment';
                              if (val >= _totalTxAmount) return 'Must be less than total amount';
                              return null;
                            },
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.amber.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.info_outline, size: 16, color: Colors.amber),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Financed EMI Principal: ₹${IndianCurrency.formatSmart(_bookingPrincipal)} (Down Payment: ₹${IndianCurrency.formatSmart(_nonEmiBalance)})',
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.amber),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Tenure Selector Chips + Custom Months Input (Item #3)
                  Row(
                    children: [
                      Text('Tenure (Months)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textSecondary)),
                      const Spacer(),
                      SizedBox(
                        width: 110,
                        height: 36,
                        child: TextFormField(
                          controller: _tenureController,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: textPrimary, fontSize: 12.5, fontWeight: FontWeight.bold),
                          decoration: InputDecoration(
                            hintText: 'Custom',
                            suffixText: 'M',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            filled: true,
                            fillColor: cardBg,
                          ),
                          onChanged: (_) => setState(() => _recalculateMathematicalSchedule()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _commonTenures.map((m) {
                        final isSel = _tenure == m;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text('$m M'),
                            selected: isSel,
                            selectedColor: coral,
                            labelStyle: TextStyle(
                              color: isSel ? Colors.white : textPrimary,
                              fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                              fontSize: 12,
                            ),
                            onSelected: (_) {
                              setState(() {
                                _tenureController.text = m.toString();
                                _recalculateMathematicalSchedule();
                              });
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // ROI & Processing Fee Row
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _roiController,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: TextStyle(color: textPrimary, fontSize: 13),
                          decoration: InputDecoration(
                            labelText: 'Interest Rate (% p.a.)',
                            suffixText: '%',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            filled: true,
                            fillColor: cardBg,
                            isDense: true,
                          ),
                          onChanged: (_) => _recalculateMathematicalSchedule(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _processingFeeController,
                          readOnly: true,
                          onTap: () => CalculatorKeyboardSheet.openForController(
                            context,
                            _processingFeeController,
                            onApplied: () => _onFeeChanged(_processingFeeController.text),
                          ),
                          style: TextStyle(color: textPrimary, fontSize: 13),
                          decoration: InputDecoration(
                            labelText: 'Proc. Fee (₹)',
                            suffixIcon: const Icon(Icons.calculate_outlined, size: 16),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            filled: true,
                            fillColor: cardBg,
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _processingFeeGstController,
                          readOnly: true,
                          onTap: () => CalculatorKeyboardSheet.openForController(
                            context,
                            _processingFeeGstController,
                            onApplied: () => setState(() {}),
                          ),
                          style: TextStyle(color: textPrimary, fontSize: 13),
                          decoration: InputDecoration(
                            labelText: 'Fee GST 18%',
                            suffixIcon: const Icon(Icons.calculate_outlined, size: 16),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            filled: true,
                            fillColor: cardBg,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Financial Summary KPI Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isDark
                            ? [const Color(0xFF261E38), const Color(0xFF1E2648)]
                            : [const Color(0xFFFFF5F2), const Color(0xFFF0FDF4)],
                      ),
                      border: Border.all(color: borderColor),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Booking Principal', style: TextStyle(fontSize: 11, color: textSecondary)),
                                Text('₹${IndianCurrency.formatSmart(_bookingPrincipal)}',
                                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary)),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('Total Repayable', style: TextStyle(fontSize: 11, color: textSecondary)),
                                Text('₹${IndianCurrency.formatSmart(totalRepayable)}',
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: coral)),
                              ],
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Total Interest: ₹${IndianCurrency.formatSmart(totalInterest)}',
                                style: TextStyle(fontSize: 11.5, color: textSecondary)),
                            Text('GST (18%): ₹${IndianCurrency.formatSmart(totalGst)}',
                                style: TextStyle(fontSize: 11.5, color: textSecondary)),
                            Text('Fee: ₹${IndianCurrency.formatSmart(_processingFee + _processingFeeGst)}',
                                style: TextStyle(fontSize: 11.5, color: textSecondary)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Amortization Schedule Header with Manual Edit Notice
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Amortization Schedule',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary)),
                          Text('Tap any row to edit bank-exact amounts or dates',
                              style: TextStyle(fontSize: 11, color: textSecondary)),
                        ],
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.refresh, size: 16, color: coral),
                        label: const Text('Reset', style: TextStyle(fontSize: 12, color: coral)),
                        onPressed: _recalculateMathematicalSchedule,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Schedule List
                  if (_installments.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(20),
                      alignment: Alignment.center,
                      child: Text('No schedule available. Enter valid amount and tenure.',
                          style: TextStyle(color: textSecondary, fontSize: 13)),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: cardBg,
                        border: Border.all(color: borderColor),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          // Table Header
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.03),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                            ),
                            child: const Row(
                              children: [
                                SizedBox(width: 24, child: Text('#', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                                Expanded(flex: 3, child: Text('Due Date', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                                Expanded(flex: 3, child: Text('MRA (₹)', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                                Expanded(flex: 3, child: Text('Principal', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                                Expanded(flex: 2, child: Text('Int+Tax', textAlign: TextAlign.right, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
                                SizedBox(width: 28),
                              ],
                            ),
                          ),
                          const Divider(height: 1),

                          // Table Rows
                          ..._installments.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final it = entry.value;
                            return InkWell(
                              onTap: () => _editInstallment(idx),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                decoration: BoxDecoration(
                                  border: idx < _installments.length - 1
                                      ? Border(bottom: BorderSide(color: borderColor.withValues(alpha: 0.6)))
                                      : null,
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 24,
                                      child: Text('${it.installmentNumber}',
                                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: textSecondary)),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: Text(DateFormat('dd/MM/yyyy').format(it.billingDate),
                                          style: TextStyle(fontSize: 12, color: textPrimary)),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: Text('₹${IndianCurrency.formatSmart(it.emiAmount)}',
                                          textAlign: TextAlign.right,
                                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: coral)),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: Text('₹${IndianCurrency.formatSmart(it.principal)}',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(fontSize: 11.5, color: textSecondary)),
                                    ),
                                    Expanded(
                                      flex: 2,
                                      child: Text('₹${IndianCurrency.formatSmart(it.interest + it.applicableTaxes)}',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(fontSize: 11, color: textSecondary)),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.edit_outlined, size: 16, color: Colors.grey),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),

                  // Notes
                  TextFormField(
                    controller: _notesController,
                    style: TextStyle(color: textPrimary, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: 'Notes / Reference',
                      hintText: 'e.g. HP Victus 6-month no-cost EMI / bank offer',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      filled: true,
                      fillColor: cardBg,
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: cardBg,
              border: Border(top: BorderSide(color: borderColor)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text('Cancel', style: TextStyle(color: textPrimary)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _isSaving ? null : _savePlan,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: coral,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: _isSaving
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(widget.existingPlan != null ? 'Update EMI Plan' : 'Save EMI Plan',
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
