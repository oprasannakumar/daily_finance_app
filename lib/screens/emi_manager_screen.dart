import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/emi_plan_model.dart';
import '../models/transaction_model.dart';
import '../services/google_sheets_service.dart';
import '../services/quick_nav_controller.dart';
import '../services/reminder_calendar_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/emi_conversion_sheet.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/glass_surface.dart';
import '../widgets/swipe_to_delete_wrapper.dart';
import 'transaction_history_screen.dart';
import '../widgets/top_island_toast.dart';

class EmiManagerScreen extends StatefulWidget {
  final String? initialPlanId;
  final int initialTabIndex;

  const EmiManagerScreen({
    super.key,
    this.initialPlanId,
    this.initialTabIndex = 0,
  });

  @override
  State<EmiManagerScreen> createState() => _EmiManagerScreenState();
}

class _EmiManagerScreenState extends State<EmiManagerScreen> with SingleTickerProviderStateMixin {
  final StorageService _storage = StorageService.instance;
  final GoogleSheetsService _sheets = GoogleSheetsService.instance;

  late TabController _tabController;
  bool _isLoading = true;
  bool _isRefreshing = false;
  String _filter = 'ACTIVE'; // 'ACTIVE', 'COMPLETED', 'ALL'
  List<EmiPlan> _plans = [];
  List<RecurringTransaction> _recurrings = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
      vsync: this,
    )..addListener(() {
        if (mounted) setState(() {});
      });
    _loadPlans();
    _loadRecurrings();
    _storage.emiPlansNotifier.addListener(_onPlansChanged);
    _storage.recurringNotifier.addListener(_loadRecurrings);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _storage.emiPlansNotifier.removeListener(_onPlansChanged);
    _storage.recurringNotifier.removeListener(_loadRecurrings);
    super.dispose();
  }

  Future<void> _loadRecurrings() async {
    final list = await _storage.getRecurringTransactions();
    if (mounted) {
      setState(() => _recurrings = list);
    }
  }

  void _onPlansChanged() {
    if (mounted) {
      _loadPlans(fromLocalOnly: true);
    }
  }

  Future<void> _loadPlans({bool forceRefresh = false, bool fromLocalOnly = false}) async {
    if (fromLocalOnly) {
      final local = await _storage.getCachedEmiPlans();
      if (mounted) {
        setState(() {
          _plans = local;
          _isLoading = false;
        });
      }
      return;
    }

    setState(() {
      if (_plans.isEmpty) _isLoading = true;
      if (forceRefresh) _isRefreshing = true;
    });

    try {
      var fetched = await _sheets.fetchEmiPlans(forceRefresh: forceRefresh);
      final posted = await _storage.processDueEmiInstallments();
      if (posted.isNotEmpty) {
        fetched = await _storage.getCachedEmiPlans();
      }
      if (mounted) {
        setState(() {
          _plans = fetched;
        });
      }
    } catch (e) {
      debugPrint('Error loading EMI plans: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _openConversionSheet([EmiPlan? existingPlan]) async {
    final updated = await EmiConversionSheet.show(context, existingPlan: existingPlan);
    if (updated != null) {
      _loadPlans(fromLocalOnly: true);
    }
  }

  Future<void> _toggleInstallmentPaid(EmiPlan plan, int installmentNumber, bool currentStatus) async {
    final newStatus = !currentStatus;
    final inst = plan.installments.firstWhere(
      (it) => it.installmentNumber == installmentNumber,
      orElse: () => plan.installments.first,
    );

    String? newPaymentRef = inst.paymentReference;
    bool clearRef = false;

    if (newStatus == true) {
      final shouldPost = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Pay Installment #$installmentNumber?'),
          content: Text(
            'Mark Installment #$installmentNumber as paid (MRA: ₹${IndianCurrency.format(inst.totalDueWithTax)}) to release ₹${IndianCurrency.format(inst.principal)} of blocked principal on ${plan.account}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'mark_only'),
              child: const Text('Mark Paid Only'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF5C38)),
              onPressed: () => Navigator.pop(ctx, 'record_payment'),
              child: const Text('Pay & Release Limit'),
            ),
          ],
        ),
      );

      if (shouldPost == null || shouldPost == 'cancel') return;

      if (shouldPost == 'record_payment') {
        final refId = FinanceTransaction.generateReferenceId(inst.billingDate);
        final narration = 'EMI Installment #$installmentNumber Payment: ${plan.title} (Releasing Prin: ₹${IndianCurrency.format(inst.principal)})';
        final instTx = FinanceTransaction(
          date: inst.billingDate,
          referenceId: refId,
          narration: narration,
          flow: 'Deposit', // Credit/payment to card releases the blocked principal limit
          invoice: '',
          purpose: 'Credit Card EMI Payment',
          spentFor: 'Self',
          breakdowns: [
            PaymentBreakdown(
              paymentType: 'Credit',
              account: plan.account,
              amount: inst.totalDueWithTax,
            ),
          ],
          totalAmount: inst.totalDueWithTax,
        );
        await _storage.saveTransaction(instTx);
        newPaymentRef = refId;
      }
    } else {
      if (inst.paymentReference != null && inst.paymentReference!.isNotEmpty) {
        await _storage.deleteTransaction(inst.paymentReference!, referenceId: inst.paymentReference!);
        clearRef = true;
        newPaymentRef = null;
      }
    }

    await _sheets.updateEmiInstallmentPaid(
      plan.id,
      installmentNumber,
      newStatus,
      paidDate: newStatus ? DateTime.now() : null,
      paymentReference: newPaymentRef,
      clearPaymentReference: clearRef,
    );
    _loadPlans(fromLocalOnly: true);
  }

  Future<void> _openTagTransactionDialog(EmiPlan plan) async {
    final txs = await _storage.getTransactions();
    if (!mounted) return;
    final candidates = txs
        .where((t) =>
            t.referenceId.isNotEmpty &&
            (t.breakdowns.any((b) => b.account == plan.account) ||
                t.flow == 'Withdraw' ||
                t.purpose.toLowerCase().contains('emi') ||
                t.purpose.toLowerCase().contains('fee') ||
                t.purpose.toLowerCase().contains('interest')))
        .take(40)
        .toList();

    if (candidates.isEmpty) {
      TopIslandToast.showSnack(context, 
        const SnackBar(content: Text('No matching transactions found to tag', textAlign: TextAlign.center)),
      );
      return;
    }

    String selectedTag = 'Processing Fee + GST';
    const tags = [
      'Main Swiped Amount',
      'Processing Fee + GST',
      'Interest + GST',
      'Conversion Reversal',
      'EMI Installment',
      'Other EMI Charge',
    ];

    final chosen = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Tag Related EMI Transaction', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedTag,
                  decoration: const InputDecoration(labelText: 'Component Tag'),
                  items: tags.map((t) => DropdownMenuItem(value: t, child: Text(t, style: const TextStyle(fontSize: 13)))).toList(),
                  onChanged: (v) {
                    if (v != null) setDlgState(() => selectedTag = v);
                  },
                ),
                const SizedBox(height: 12),
                const Text('Tap a transaction to link:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: candidates.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final tx = candidates[idx];
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        title: Text(
                          tx.narration.isNotEmpty ? tx.narration : tx.purpose,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${FinanceTransaction.formatDate(tx.date)} • ${tx.referenceId}',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                        trailing: Text(
                          '₹${IndianCurrency.formatSmart(tx.totalAmount)}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        onTap: () => Navigator.of(ctx).pop({
                          'ref': tx.referenceId,
                          'tag': selectedTag,
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ],
        ),
      ),
    );

    if (chosen != null) {
      final updatedTags = Map<String, String>.from(plan.taggedTransactions);
      updatedTags[chosen['ref']!] = chosen['tag']!;
      final updatedPlan = plan.copyWith(taggedTransactions: updatedTags);
      await _sheets.saveEmiPlan(updatedPlan);
      await _loadPlans(fromLocalOnly: true);
    }
  }

  Future<void> _removeManualTag(EmiPlan plan, String refId) async {
    final updatedTags = Map<String, String>.from(plan.taggedTransactions)..remove(refId);
    final updatedPlan = plan.copyWith(taggedTransactions: updatedTags);
    await _sheets.saveEmiPlan(updatedPlan);
    await _loadPlans(fromLocalOnly: true);
  }

  Widget _buildTaggedComponentsSection(
    EmiPlan plan,
    bool isDark,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
    Color coral,
  ) {
    final interestAndGst = plan.installments.fold<double>(0.0, (s, it) => s + it.interest + it.applicableTaxes);
    final feeAndGst = plan.processingFee + plan.processingFeeGst;
    final tagged = plan.effectiveTaggedTransactions;

    Widget chip(String label, String value, Color color) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Text(
          '$label: $value',
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color),
        ),
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '🏷️ Tagged EMI Components',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: textPrimary),
              ),
              InkWell(
                onTap: () => _openTagTransactionDialog(plan),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    '+ Tag Tx',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: coral),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              chip('Main Swiped', '₹${IndianCurrency.formatSmart(plan.totalTransactionAmount)}', const Color(0xFF6366F1)),
              chip('EMI Principal', '₹${IndianCurrency.formatSmart(plan.bookingPrincipal)}', const Color(0xFF0EA5E9)),
              chip('Interest + GST', '₹${IndianCurrency.formatSmart(interestAndGst)}', const Color(0xFFF59E0B)),
              chip('Proc. Fee + GST', '₹${IndianCurrency.formatSmart(feeAndGst)}', const Color(0xFFEC4899)),
            ],
          ),
          if (tagged.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: tagged.entries.map((entry) {
                final isManual = plan.taggedTransactions.containsKey(entry.key);
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E2448) : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${entry.value} • ${entry.key}',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textSecondary),
                      ),
                      if (isManual) ...[
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () => _removeManualTag(plan, entry.key),
                          child: const Icon(Icons.close_rounded, size: 13, color: Color(0xFFEF4444)),
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmDeletePlan(EmiPlan plan) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E2240) : Colors.white,
        title: const Text('Delete EMI Plan?'),
        content: Text('Are you sure you want to remove "${plan.title}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      // 1. Delete linked reversal and fee transactions from history / ledger to restore CC balance
      if (plan.reversalTransactionRef != null && plan.reversalTransactionRef!.isNotEmpty) {
        await _storage.deleteTransaction(plan.reversalTransactionRef!, referenceId: plan.reversalTransactionRef!);
      }
      if (plan.feeTransactionRef != null && plan.feeTransactionRef!.isNotEmpty) {
        await _storage.deleteTransaction(plan.feeTransactionRef!, referenceId: plan.feeTransactionRef!);
      }

      // 2. Delete EMI plan from local storage & Google Sheets
      await _sheets.deleteEmiPlan(plan.id);
      if (mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(content: Text('EMI Plan "${plan.title}" deleted (Ledger reversal removed)', textAlign: TextAlign.center)),
        );
      }
      _loadPlans(fromLocalOnly: true);
    }
  }

  List<EmiPlan> get _filteredPlans {
    if (_filter == 'ACTIVE') {
      return _plans.where((p) => p.status.toUpperCase() == 'ACTIVE').toList();
    }
    if (_filter == 'COMPLETED') {
      return _plans.where((p) => p.status.toUpperCase() == 'COMPLETED' || p.status.toUpperCase() == 'PRECLOSED').toList();
    }
    return _plans;
  }

  double get _totalMonthlyCommitment {
    double sum = 0.0;
    for (final p in _plans.where((p) => p.status.toUpperCase() == 'ACTIVE')) {
      final next = p.nextDueInstallment;
      if (next != null) {
        sum += next.totalDueWithTax;
      }
    }
    return sum;
  }

  double get _totalOutstandingPrincipal {
    return _plans
        .where((p) => p.status.toUpperCase() == 'ACTIVE')
        .fold(0.0, (sum, p) => sum + p.remainingPrincipal);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final cardBg = colors.cardBg;
    final borderColor = colors.inputBorder;
    final textPrimary = colors.textPrimary;
    final textSecondary = colors.textSecondary;
    final coral = colors.primaryGradStart;
    final teal = colors.secondaryGradStart;

    final activeCount = _plans.where((p) => p.status.toUpperCase() == 'ACTIVE').length;

    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: buildGlassAppBarFlexibleSpace(context),
          leading: const Padding(
            padding: EdgeInsets.only(left: 12),
            child: Center(child: ProfileAvatarButton()),
          ),
          title: const Text('EMIs & Recurring', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          centerTitle: false,
          actions: [
            IconButton(
              icon: _isRefreshing
                  ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: coral))
                  : const Icon(Icons.sync),
              tooltip: 'Sync with Google Sheets',
              onPressed: () {
                _loadPlans(forceRefresh: true);
                _loadRecurrings();
              },
            ),
            IconButton(
              icon: Icon(Icons.add_circle, color: coral, size: 28),
              tooltip: _tabController.index == 1 ? 'Add Recurring Rule' : 'New EMI Plan',
              onPressed: () {
                if (_tabController.index == 1) {
                  QuickNavController.instance.openEntryWithDraft(
                    const EntryDraft(enableRecurring: true),
                  );
                } else {
                  _openConversionSheet();
                }
              },
            ),
            const SizedBox(width: 8),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(50),
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
                ),
              ),
              child: TabBar(
                controller: _tabController,
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [colors.primaryGradStart, colors.secondaryGradStart],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                labelColor: Colors.white,
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                unselectedLabelColor: textSecondary,
                tabs: [
                  Tab(height: 34, text: 'EMIs (${_plans.length})'),
                  Tab(height: 34, text: 'Recurring (${_recurrings.length})'),
                ],
              ),
            ),
          ),
        ),
        body: _isLoading
            ? Center(child: CircularProgressIndicator(color: coral))
            : TabBarView(
                controller: _tabController,
                children: [
                  RefreshIndicator(
                    color: coral,
                    onRefresh: () => _loadPlans(forceRefresh: true),
                    child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    // KPI Banner
                    GlassContainer(
                      padding: const EdgeInsets.all(16),
                      borderRadius: BorderRadius.circular(20),
                      blurSigma: 18,
                      borderColor: colors.primaryGradStart.withValues(alpha: 0.25),
                      gradientColors: isDark
                          ? [
                              colors.heroGradStart.withValues(alpha: 0.45),
                              colors.glassSurfaceBottom,
                            ]
                          : [
                              const Color(0xEBFFF0EB),
                              const Color(0xE0E6FCF8),
                            ],
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Monthly Commitment', style: TextStyle(fontSize: 12, color: textSecondary)),
                                  const SizedBox(height: 2),
                                  Text(
                                    '₹${IndianCurrency.formatSmart(_totalMonthlyCommitment)}',
                                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: coral),
                                  ),
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  gradient: colors.primaryGradient,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color: coral.withValues(alpha: 0.28),
                                      blurRadius: 8,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.credit_card, size: 14, color: Colors.white),
                                    const SizedBox(width: 4),
                                    Text(
                                      '$activeCount Active',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Outstanding Principal: ₹${IndianCurrency.formatSmart(_totalOutstandingPrincipal)}',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary),
                              ),
                              Text(
                                '${_plans.length} Total Plans',
                                style: TextStyle(fontSize: 12, color: textSecondary),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Filter Chips Row
                    Row(
                      children: [
                        _buildFilterChip('Active ($activeCount)', 'ACTIVE', isDark),
                        const SizedBox(width: 8),
                        _buildFilterChip('Completed', 'COMPLETED', isDark),
                        const SizedBox(width: 8),
                        _buildFilterChip('All (${_plans.length})', 'ALL', isDark),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // List of Plans
                    if (_filteredPlans.isEmpty)
                      _buildEmptyState(isDark, textPrimary, textSecondary, coral)
                    else
                      ..._filteredPlans.map((plan) => _buildPlanCard(plan, isDark, cardBg, borderColor, textPrimary, textSecondary, coral, teal)),
                  ],
                ),
              ),
                  _buildRecurringTab(isDark, cardBg, borderColor, textPrimary, textSecondary, coral),
                ],
              ),
      ),
    );
  }

  Widget _buildRecurringTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
    Color coral,
  ) {
    if (_recurrings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.autorenew_rounded, size: 48, color: coral.withValues(alpha: 0.7)),
              const SizedBox(height: 12),
              Text('No Recurring Rules Yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textPrimary)),
              const SizedBox(height: 6),
              Text(
                'Tap + above to create a recurring transaction.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: textSecondary),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => QuickNavController.instance.openEntryWithDraft(
                  const EntryDraft(enableRecurring: true),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Recurring Transaction'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: coral,
      onRefresh: _loadRecurrings,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        itemCount: _recurrings.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, idx) {
          final r = _recurrings[idx];
          return SwipeToDeleteWrapper(
            key: ValueKey('rec_${r.id}'),
            borderRadius: BorderRadius.circular(16),
            rightLabel: 'EDIT',
            onSwipeRight: () {
              QuickNavController.instance.pendingRecurring.value = (recurring: r, isForEdit: true);
              QuickNavController.instance.navigateTo('Entry');
            },
            onDelete: () async {
              await _storage.deleteRecurringTransaction(r.id);
              await _loadRecurrings();
            },
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                QuickNavController.instance.pendingRecurring.value = (recurring: r, isForEdit: false);
                QuickNavController.instance.navigateTo('Entry');
              },
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: (r.isPaused ? Colors.grey : const Color(0xFF10B981)).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        r.isPaused ? Icons.pause_circle_outline_rounded : Icons.autorenew_rounded,
                        color: r.isPaused ? Colors.grey : const Color(0xFF10B981),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.narration.isNotEmpty ? r.narration : r.purpose,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${r.frequency} · Next: ${DateFormat('dd MMM yyyy').format(r.nextDueDate)}${r.isPaused ? ' · Paused' : ''}',
                            style: TextStyle(fontSize: 11.5, color: textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '₹${IndianCurrency.formatSmart(r.totalAmount)}',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: coral),
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_vert_rounded, size: 19, color: textSecondary),
                      onSelected: (action) async {
                        if (action == 'load') {
                          QuickNavController.instance.pendingRecurring.value = (recurring: r, isForEdit: false);
                          QuickNavController.instance.navigateTo('Entry');
                        } else if (action == 'edit') {
                          QuickNavController.instance.pendingRecurring.value = (recurring: r, isForEdit: true);
                          QuickNavController.instance.navigateTo('Entry');
                        } else if (action == 'pause') {
                          await _storage.saveRecurringTransaction(r.copyWith(isPaused: !r.isPaused));
                          await _loadRecurrings();
                        } else if (action == 'calendar') {
                          await ReminderCalendarService.instance.addEventToAndroidCalendar(
                            title: 'Recurring: ${r.narration.isNotEmpty ? r.narration : r.purpose} (₹${IndianCurrency.formatSmart(r.totalAmount)})',
                            description: 'Frequency: ${r.frequency} · Purpose: ${r.purpose}',
                            date: r.nextDueDate,
                          );
                        } else if (action == 'delete') {
                          await _storage.deleteRecurringTransaction(r.id);
                          await _loadRecurrings();
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'load', child: Text('Load into Form')),
                        const PopupMenuItem(value: 'edit', child: Text('Edit Rule')),
                        const PopupMenuItem(value: 'calendar', child: Text('Add to Calendar')),
                        PopupMenuItem(value: 'pause', child: Text(r.isPaused ? 'Resume Rule' : 'Pause Rule')),
                        const PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: Colors.red))),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFilterChip(String label, String value, bool isDark) {
    final isSelected = _filter == value;
    const coral = Color(0xFFFF5C38);
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      selectedColor: coral,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        color: isSelected ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
      ),
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  Widget _buildEmptyState(bool isDark, Color textPrimary, Color textSecondary, Color coral) {
    return Container(
      padding: const EdgeInsets.all(32),
      alignment: Alignment.center,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: coral.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.credit_score, size: 48, color: Color(0xFFFF5C38)),
          ),
          const SizedBox(height: 16),
          Text(
            _filter == 'ACTIVE' ? 'No active credit card EMIs' : 'No EMI plans found',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            'Convert credit card swipes with optional down payment, or create a custom plan with bank amortization details.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: textSecondary),
          ),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: coral,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: const Icon(Icons.add, color: Colors.white),
            label: const Text('Convert / Add New EMI', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            onPressed: () => _openConversionSheet(),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanCard(
    EmiPlan plan,
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color textPrimary,
    Color textSecondary,
    Color coral,
    Color teal,
  ) {
    final nextDue = plan.nextDueInstallment;
    final isCompleted = plan.status.toUpperCase() == 'COMPLETED';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: glassTileDecoration(
        context,
        borderRadius: BorderRadius.circular(18),
        borderColor: borderColor,
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: widget.initialPlanId == plan.id,
          tilePadding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          showTrailingIcon: false,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  plan.title,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isCompleted ? Colors.grey.withValues(alpha: 0.2) : teal.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  plan.status,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isCompleted ? textSecondary : teal,
                  ),
                ),
              ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: coral.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.credit_card, size: 12, color: coral),
                        const SizedBox(width: 4),
                        Text(
                          plan.account,
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: coral),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('${plan.tenureMonths} Mo @ ${plan.annualInterestRate}% p.a.',
                      style: TextStyle(fontSize: 11.5, color: textSecondary)),
                ],
              ),
              if (plan.linkedTransactionRef != null) ...[
                const SizedBox(height: 5),
                InkWell(
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        settings: const RouteSettings(name: 'History'),
                        builder: (_) => TransactionHistoryScreen(
                          initialSearchQuery: plan.linkedTransactionRef,
                        ),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: teal.withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: teal.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.link_rounded, size: 13, color: teal),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Linked Swipe: ${plan.linkedTransactionRef}',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: teal),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Swipe: ₹${IndianCurrency.formatSmart(plan.totalTransactionAmount)}',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: textSecondary),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.open_in_new_rounded, size: 11, color: teal),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),

              // Progress Bar
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: plan.progressFraction,
                  minHeight: 6,
                  backgroundColor: isDark ? Colors.white10 : Colors.black12,
                  valueColor: AlwaysStoppedAnimation<Color>(isCompleted ? teal : coral),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${plan.paidInstallmentsCount} of ${plan.tenureMonths} Paid (${(plan.progressFraction * 100).toInt()}%)',
                    style: TextStyle(fontSize: 11, color: textSecondary),
                  ),
                  Text(
                    'Bal Principal: ₹${IndianCurrency.formatSmart(plan.remainingPrincipal)}',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: textPrimary),
                  ),
                ],
              ),

              // Partial conversion badge
              if (plan.isPartialConversion) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1.5),
                        child: Icon(Icons.pie_chart_outline, size: 13, color: Colors.amber),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: 'Financed: ',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.amber),
                            children: [
                              TextSpan(
                                text: '₹${IndianCurrency.formatSmart(plan.bookingPrincipal)} of ₹${IndianCurrency.formatSmart(plan.totalTransactionAmount)}',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const TextSpan(
                                text: '  •  Down Payment: ',
                                style: TextStyle(color: Colors.amber),
                              ),
                              TextSpan(
                                text: '₹${IndianCurrency.formatSmart(plan.nonEmiBalance)}',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                          style: const TextStyle(fontSize: 11, color: Colors.amber),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Next Due Installment Banner
              if (!isCompleted && nextDue != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: coral.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: coral.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Next Due (#${nextDue.installmentNumber})',
                              style: TextStyle(fontSize: 10, color: textSecondary)),
                          Text(
                            DateFormat('dd MMM yyyy').format(nextDue.billingDate),
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: textPrimary),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('MRA Due (inc. GST)', style: TextStyle(fontSize: 10, color: textSecondary)),
                          Text(
                            '₹${IndianCurrency.formatSmart(nextDue.totalDueWithTax)}',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: coral),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.event_available_rounded, size: 18, color: Color(0xFF6366F1)),
                        tooltip: 'Add Due Date to Calendar',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          ReminderCalendarService.instance.addEventToAndroidCalendar(
                            title: 'EMI #${nextDue.installmentNumber}: ${plan.title} (₹${IndianCurrency.formatSmart(nextDue.totalDueWithTax)})',
                            description: 'Account: ${plan.account} · Installment ${nextDue.installmentNumber}/${plan.tenureMonths}',
                            date: nextDue.billingDate,
                          );
                        },
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: coral,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _toggleInstallmentPaid(plan, nextDue.installmentNumber, false),
                        child: const Text('Pay', style: TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          children: [
            const Divider(height: 12),

            _buildTaggedComponentsSection(plan, isDark, borderColor, textPrimary, textSecondary, coral),

            // Amortization Schedule Table
            Container(
              decoration: BoxDecoration(
                color: isDark ? Colors.black.withValues(alpha: 0.15) : Colors.grey.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                children: [
                  // Table Header
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.black.withValues(alpha: 0.04),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                    ),
                    child: const Row(
                      children: [
                        SizedBox(width: 20, child: Text('#', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold))),
                        Expanded(flex: 3, child: Text('Due Date', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold))),
                        Expanded(flex: 3, child: Text('MRA (₹)', textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold))),
                        Expanded(flex: 2, child: Text('Tax (₹)', textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold))),
                        Expanded(flex: 3, child: Text('Balance', textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold))),
                        SizedBox(width: 38, child: Text('Status', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold))),
                      ],
                    ),
                  ),

                  // Installment Rows
                  ...plan.installments.map((it) {
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: borderColor.withValues(alpha: 0.4))),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 20,
                            child: Text('${it.installmentNumber}',
                                style: TextStyle(fontSize: 11, color: textSecondary, fontWeight: FontWeight.bold)),
                          ),
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(DateFormat('dd/MM/yy').format(it.billingDate),
                                    style: TextStyle(fontSize: 11.5, color: textPrimary)),
                                if (it.paymentReference != null && it.paymentReference!.isNotEmpty)
                                  Text(
                                    'Billed',
                                    style: TextStyle(fontSize: 9, color: teal, fontWeight: FontWeight.bold),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text('₹${IndianCurrency.formatSmart(it.emiAmount)}',
                                textAlign: TextAlign.right,
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: coral)),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text('₹${IndianCurrency.formatSmart(it.applicableTaxes)}',
                                textAlign: TextAlign.right,
                                style: TextStyle(fontSize: 10.5, color: textSecondary)),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text('₹${IndianCurrency.formatSmart(it.balancePrincipal)}',
                                textAlign: TextAlign.right,
                                style: TextStyle(fontSize: 11, color: textSecondary)),
                          ),
                          SizedBox(
                            width: 38,
                            child: IconButton(
                              icon: Icon(
                                it.isPaid ? Icons.check_circle : Icons.radio_button_unchecked,
                                size: 18,
                                color: it.isPaid ? teal : Colors.grey,
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              onPressed: () => _toggleInstallmentPaid(plan, it.installmentNumber, it.isPaid),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Plan Options Row
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit Plan', style: TextStyle(fontSize: 12)),
                  onPressed: () => _openConversionSheet(plan),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                  label: const Text('Delete', style: TextStyle(fontSize: 12, color: Colors.red)),
                  onPressed: () => _confirmDeletePlan(plan),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
