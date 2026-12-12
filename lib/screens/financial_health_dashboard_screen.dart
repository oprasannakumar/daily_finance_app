import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/account_balance_model.dart';
import '../models/emi_plan_model.dart';
import '../models/financial_health_model.dart';
import '../models/jar_model.dart';
import '../models/transaction_model.dart';
import '../services/google_auth_service.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/calculator_keyboard_sheet.dart';
import '../widgets/glass_surface.dart';
import '../widgets/statement_export_dialog.dart';
import 'transaction_history_screen.dart';

class FinancialHealthDashboardScreen extends StatefulWidget {
  const FinancialHealthDashboardScreen({super.key});

  @override
  State<FinancialHealthDashboardScreen> createState() => _FinancialHealthDashboardScreenState();
}

class _FinancialHealthDashboardScreenState extends State<FinancialHealthDashboardScreen> {
  bool _isLoading = true;
  bool _isFabExpanded = false;
  FinancialHealthSummary? _healthSummary;
  FinancialHealthSummary? _fullHealthSummary;
  LiveAccountBalanceSummary? _balanceSummary;
  List<FinanceTransaction> _transactions = [];
  List<FinanceTransaction> _monthlyTransactions = [];
  bool _useMonthlySheet = false;
  Map<String, double> _budgets = {};
  List<String> _purposes = [];
  List<EmiPlan> _emiPlans = [];
  List<RecurringTransaction> _recurrings = [];
  List<JarDefinition> _jars = [];
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  bool _isYearlyTrend = false;
  int _trendPageOffset = 0;
  double _trendDragAccumulator = 0.0;
  bool _trendDraggedStep = false;
  int? _selectedTrendIndex;

  @override
  void initState() {
    super.initState();
    StorageService.instance.transactionsNotifier.addListener(_onExternalDataChanged);
    StorageService.instance.balanceConfigNotifier.addListener(_onExternalDataChanged);
    StorageService.instance.emiPlansNotifier.addListener(_onExternalDataChanged);
    StorageService.instance.recurringNotifier.addListener(_onExternalDataChanged);
    GoogleAuthService.instance.currentUserNotifier.addListener(_onExternalDataChanged);
    _loadHealthData();
  }

  @override
  void dispose() {
    StorageService.instance.transactionsNotifier.removeListener(_onExternalDataChanged);
    StorageService.instance.balanceConfigNotifier.removeListener(_onExternalDataChanged);
    StorageService.instance.emiPlansNotifier.removeListener(_onExternalDataChanged);
    StorageService.instance.recurringNotifier.removeListener(_onExternalDataChanged);
    GoogleAuthService.instance.currentUserNotifier.removeListener(_onExternalDataChanged);
    super.dispose();
  }

  void _onExternalDataChanged() {
    if (mounted) _loadHealthData();
  }

  Future<void> _loadHealthData() async {
    setState(() => _isLoading = true);
    final storage = StorageService.instance;
    final balanceSummary = await storage.getLiveAccountBalances();
    final txs = await storage.getTransactions();
    final monthlyTxs = await storage.getMonthlyTransactions();
    final budgets = await storage.getMonthlyBudgets();
    final purposes = await storage.getPurposes();
    final emiPlans = await storage.getCachedEmiPlans();
    final recurrings = await storage.getRecurringTransactions();
    final jars = await storage.getJars(includeArchived: true);

    final fullHealth = FinancialHealthSummary.calculate(
      balanceSummary: balanceSummary,
      transactions: txs,
      jars: jars,
      selectedMonth: _selectedMonth,
    );
    final activeTxs = _useMonthlySheet ? monthlyTxs : txs;
    final health = FinancialHealthSummary.calculate(
      balanceSummary: balanceSummary,
      transactions: activeTxs,
      jars: jars,
      selectedMonth: _selectedMonth,
    );

    if (mounted) {
      setState(() {
        _balanceSummary = balanceSummary;
        _fullHealthSummary = fullHealth;
        _healthSummary = health;
        _transactions = txs;
        _monthlyTransactions = monthlyTxs;
        _budgets = budgets;
        _purposes = purposes;
        _emiPlans = emiPlans;
        _recurrings = recurrings;
        _jars = jars;
        _isLoading = false;
      });
    }
  }

  void _recalculateActiveHealth() {
    if (_balanceSummary == null) return;
    _fullHealthSummary = FinancialHealthSummary.calculate(
      balanceSummary: _balanceSummary!,
      transactions: _transactions,
      jars: _jars,
      selectedMonth: _selectedMonth,
    );
    final activeTxs = _useMonthlySheet ? _monthlyTransactions : _transactions;
    _healthSummary = FinancialHealthSummary.calculate(
      balanceSummary: _balanceSummary!,
      transactions: activeTxs,
      jars: _jars,
      selectedMonth: _selectedMonth,
    );
  }

  void _changeMonth(DateTime targetMonth) {
    final normalized = DateTime(targetMonth.year, targetMonth.month, 1);
    final nowMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
    if (normalized.isAfter(nowMonth)) return;

    setState(() {
      _selectedMonth = normalized;
      _recalculateActiveHealth();
    });
  }

  Future<void> _pickMonthDialog(bool isDark) async {
    final now = DateTime.now();
    int year = _selectedMonth.year;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (dlgCtx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF151932) : Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: () => setDlgState(() => year--),
                  ),
                  Text('$year', style: const TextStyle(fontWeight: FontWeight.bold)),
                  IconButton(
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: year >= now.year ? null : () => setDlgState(() => year++),
                  ),
                ],
              ),
              content: SizedBox(
                width: 280,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(12, (idx) {
                    final m = idx + 1;
                    final candidate = DateTime(year, m, 1);
                    final isFuture = year > now.year || (year == now.year && m > now.month);
                    final isSel = year == _selectedMonth.year && m == _selectedMonth.month;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: isFuture ? null : () => Navigator.of(dlgCtx).pop(candidate),
                      child: Container(
                        width: 62,
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isSel
                              ? const Color(0xFF6366F1)
                              : (isDark ? const Color(0xFF1E2448) : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          DateFormat('MMM').format(candidate),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: isFuture
                                ? Colors.grey.withValues(alpha: 0.4)
                                : (isSel ? Colors.white : null),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            );
          },
        );
      },
    );
    if (picked != null) {
      _changeMonth(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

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
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Financial Health & Liquidity',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              Text(
                'Net worth, credit utilization & cash flow',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
          actions: const [
            AppNavActions(showFormButton: false, showBellButton: true),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Stack(
                children: [
                  Column(
                    children: [
                      // 0. Pinned Net Liquidity & Liquid Asset Allocation Hero Card (Items #18, #23)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                        child: _buildMergedLiquidityCard(isDark),
                      ),
                      // Data Source Switcher: Full Statement vs Monthly Transaction Sheet
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                        child: _buildSheetSourceSwitcher(isDark),
                      ),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: _loadHealthData,
                          child: SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // 1. Dual Radial Savings & Credit Telemetry Gauges (with Month Switcher - Item #30)
                                _buildRadialTelemetryCard(isDark),
                                const SizedBox(height: 16),

                                // 2. Month Cash Flow & Velocity Grid (with MoM deltas)
                                _buildCashFlowGrid(isDark),
                                const SizedBox(height: 16),

                                // 3. Swipeable Month/Year Line Graph Cash Flow Trend (Items #16, #17)
                                _buildMonthlyTrendCard(isDark),
                                const SizedBox(height: 16),

                                // 4. Selected Month Top Spending Categories, Budgets & Payment Modes
                                _buildTopSpendingPurposesCard(isDark),
                                const SizedBox(height: 16),
                                _buildMonthlyBudgetsCard(isDark),
                                const SizedBox(height: 16),
                                _buildMonthlyPaymentModesCard(isDark),
                                const SizedBox(height: 16),

                                // 5. 30-Day Upcoming Obligations Timeline
                                _buildUpcomingObligationsCard(isDark),
                                const SizedBox(height: 16),

                                // 6. Credit Cards & Dues Status Matrix
                                _buildCreditCardsStatusCard(isDark),
                                const SizedBox(height: 24),

                                // 7. Statement Export Action Bar
                                _buildExportBanner(isDark),
                                const SizedBox(height: 24),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_isFabExpanded)
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () => setState(() => _isFabExpanded = false),
                        child: Container(color: Colors.black.withValues(alpha: 0.35)),
                      ),
                    ),
                ],
              ),
        floatingActionButton: _buildDashboardSpeedDialFab(isDark),
      ),
    );
  }

  void _launchFormFromFab(EntryDraft draft) {
    setState(() => _isFabExpanded = false);
    QuickNavController.instance.openEntryWithDraft(draft);
  }

  int get _dueAlertCount {
    final dueBills = _balanceSummary?.totalDueBillsCount ?? 0;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueRecs = _recurrings.where((r) => !r.isPaused && !r.nextDueDate.isAfter(today)).length;
    return dueBills + dueRecs;
  }

  Widget _buildNotificationBellButton(bool isDark) {
    final count = _dueAlertCount;
    return IconButton(
      tooltip: 'Alerts & Due Reminders',
      onPressed: () => _showDashboardNotificationsSheet(isDark),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.notifications_none_rounded, size: 22),
          if (count > 0)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showDashboardNotificationsSheet(bool isDark) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueBills = _balanceSummary?.dueBills ?? [];
    final dueRecs = _recurrings.where((r) => !r.isPaused && !r.nextDueDate.isAfter(today)).toList();

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF151932) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_active_rounded, color: Color(0xFF6366F1)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Alerts & Due Reminders',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (dueBills.isEmpty && dueRecs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: Text('All caught up! No pending due bills or recurring alerts.')),
                )
              else ...[
                ...dueBills.map((b) => ListTile(
                      dense: true,
                      leading: const Icon(Icons.credit_card_rounded, color: Color(0xFFEF4444)),
                      title: Text('${b.cardName} Bill Due', style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('Due ${DateFormat('dd MMM').format(b.dueDate)}'),
                      trailing: Text('₹${IndianCurrency.formatSmart(b.remainingDue)}',
                          style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFEF4444))),
                    )),
                ...dueRecs.map((r) => ListTile(
                      dense: true,
                      leading: const Icon(Icons.autorenew_rounded, color: Color(0xFF10B981)),
                      title: Text(r.narration.isNotEmpty ? r.narration : r.purpose,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('Recurring (${r.frequency}) · Due ${DateFormat('dd MMM').format(r.nextDueDate)}'),
                      trailing: Text('₹${IndianCurrency.formatSmart(r.totalAmount)}',
                          style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF10B981))),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        QuickNavController.instance.openEntryWithDraft(
                          EntryDraft(
                            flow: r.flow,
                            purpose: r.purpose,
                            spentFor: r.spentFor,
                            narration: r.narration,
                            amount: r.totalAmount,
                            enableRecurring: false,
                          ),
                        );
                      },
                    )),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildDashboardSpeedDialFab(bool isDark) {
    final colors = AppThemeColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_isFabExpanded) ...[
          _SpeedDialItem(
            label: 'Direct Form',
            icon: Icons.receipt_long_rounded,
            color: colors.primaryGradStart,
            isDark: isDark,
            onTap: () => _launchFormFromFab(const EntryDraft()),
          ),
          const SizedBox(height: 10),
          _SpeedDialItem(
            label: 'Split Mode',
            icon: Icons.call_split_rounded,
            color: const Color(0xFF8B5CF6),
            isDark: isDark,
            onTap: () => _launchFormFromFab(const EntryDraft(enableSplit: true)),
          ),
          const SizedBox(height: 10),
          _SpeedDialItem(
            label: 'Self Transfer',
            icon: Icons.swap_horiz_rounded,
            color: const Color(0xFF3B82F6),
            isDark: isDark,
            onTap: () => _launchFormFromFab(const EntryDraft(isSelfTransfer: true)),
          ),
          const SizedBox(height: 10),
          _SpeedDialItem(
            label: 'Invoice',
            icon: Icons.document_scanner_rounded,
            color: const Color(0xFFEC4899),
            isDark: isDark,
            onTap: () {
              setState(() => _isFabExpanded = false);
              QuickNavController.instance.navigateTo('Invoices');
            },
          ),
          const SizedBox(height: 10),
          _SpeedDialItem(
            label: 'Recurring',
            icon: Icons.autorenew_rounded,
            color: const Color(0xFF10B981),
            isDark: isDark,
            onTap: () => _launchFormFromFab(const EntryDraft(enableRecurring: true)),
          ),
          const SizedBox(height: 12),
        ],
        FloatingActionButton(
          heroTag: 'dashboard_speed_dial_fab',
          onPressed: () => setState(() => _isFabExpanded = !_isFabExpanded),
          backgroundColor: colors.primaryGradStart,
          foregroundColor: Colors.white,
          child: AnimatedRotation(
            turns: _isFabExpanded ? 0.125 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: const Icon(Icons.add_rounded, size: 28),
          ),
        ),
      ],
    );
  }

  Widget _buildSheetSourceSwitcher(bool isDark) {
    final colors = AppThemeColors.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.inputBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.inputBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (_useMonthlySheet) {
                  setState(() {
                    _useMonthlySheet = false;
                    _recalculateActiveHealth();
                  });
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: !_useMonthlySheet ? colors.purpleAccent : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Full Statement',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: !_useMonthlySheet ? Colors.white : colors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () {
                if (!_useMonthlySheet) {
                  setState(() {
                    _useMonthlySheet = true;
                    _recalculateActiveHealth();
                  });
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: _useMonthlySheet ? colors.purpleAccent : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Monthly Sheet',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _useMonthlySheet ? Colors.white : colors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 1. MERGED NET LIQUIDITY + LIQUID ASSET ALLOCATION CARD (Items #18, #23)
  // =========================================================================
  Widget _buildMergedLiquidityCard(bool isDark) {
    final h = _fullHealthSummary ?? _healthSummary!;
    final isPositive = h.netLiquidity >= 0;
    final total = h.totalLiquidAssets;
    final bankPct = total > 0 ? (h.totalBankBalance / total) : 0.0;
    final cashPct = total > 0 ? (h.totalCashInHand / total) : 0.0;
    final walletPct = total > 0 ? (h.totalWalletBalance / total) : 0.0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isPositive
              ? [const Color(0xFF1E3A8A), const Color(0xFF3B82F6)]
              : [const Color(0xFF831843), const Color(0xFFE11D48)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: (isPositive ? const Color(0xFF3B82F6) : const Color(0xFFE11D48)).withValues(alpha: 0.28),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'NET LIQUIDITY & ALLOCATION',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  isPositive ? 'HEALTHY' : 'DEFICIT',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '₹${IndianCurrency.format(h.netLiquidity)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Assets: ₹${IndianCurrency.format(h.totalLiquidAssets)}  ·  Liabilities: ₹${IndianCurrency.format(h.totalCreditCardLiabilities)}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11),
          ),
          const SizedBox(height: 14),
          // Liquid Asset Allocation Segmented Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  if (bankPct > 0)
                    Expanded(
                      flex: (bankPct * 100).round().clamp(1, 100),
                      child: Container(color: const Color(0xFF60A5FA)),
                    ),
                  if (cashPct > 0)
                    Expanded(
                      flex: (cashPct * 100).round().clamp(1, 100),
                      child: Container(color: const Color(0xFF34D399)),
                    ),
                  if (walletPct > 0)
                    Expanded(
                      flex: (walletPct * 100).round().clamp(1, 100),
                      child: Container(color: const Color(0xFFC084FC)),
                    ),
                  if (total <= 0)
                    Expanded(
                      child: Container(color: Colors.white24),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _buildHeroSubStat(
                      '🏦 Banks (${(bankPct * 100).toStringAsFixed(1)}%)',
                      '₹${IndianCurrency.format(h.totalBankBalance)}',
                    ),
                  ),
                ),
                Container(height: 20, width: 1, margin: const EdgeInsets.symmetric(horizontal: 6), color: Colors.white24),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _buildHeroSubStat(
                      '💵 Cash (${(cashPct * 100).toStringAsFixed(1)}%)',
                      '₹${IndianCurrency.format(h.totalCashInHand)}',
                    ),
                  ),
                ),
                Container(height: 20, width: 1, margin: const EdgeInsets.symmetric(horizontal: 6), color: Colors.white24),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _buildHeroSubStat(
                      '📱 Wallets (${(walletPct * 100).toStringAsFixed(1)}%)',
                      '₹${IndianCurrency.format(h.totalWalletBalance)}',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroSubStat(String label, String value) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  // =========================================================================
  // 2. CREDIT HEALTH & UTILIZATION CARD
  // =========================================================================
  Widget _buildCreditUtilizationCard(bool isDark) {
    final h = _healthSummary!;
    final util = h.creditUtilizationPercent;

    Color statusColor;
    String statusTitle;
    String statusAdvice;

    switch (h.creditHealthStatus) {
      case CreditHealthStatus.excellent:
        statusColor = const Color(0xFF10B981); // Green
        statusTitle = 'Optimal Utilization (<30%)';
        statusAdvice = 'Great! Your credit utilization is in the ideal zone for high credit health.';
        break;
      case CreditHealthStatus.moderate:
        statusColor = const Color(0xFFF59E0B); // Amber
        statusTitle = 'Moderate Utilization (30% - 50%)';
        statusAdvice = 'Fair usage. Consider clearing bills to bring usage below 30% for best rating.';
        break;
      case CreditHealthStatus.highRisk:
        statusColor = const Color(0xFFEF4444); // Red
        statusTitle = 'High Utilization (>50%)';
        statusAdvice = 'High credit line usage. Prioritize paying down balances to avoid heavy interest.';
        break;
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: glassTileDecoration(
        context,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.credit_card_rounded, color: Color(0xFF4F46E5), size: 20),
                  SizedBox(width: 8),
                  Text(
                    'Credit Card Utilization',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${util.toStringAsFixed(1)}%',
                  style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Utilization Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: (util / 100).clamp(0.0, 1.0),
              minHeight: 10,
              backgroundColor: Colors.grey.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),
          const SizedBox(height: 10),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Used: ₹${IndianCurrency.format(h.totalCreditUsed)}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
              Text(
                'Total Limit: ₹${IndianCurrency.format(h.totalCreditLimit)}',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Status Badge and Advice
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: statusColor.withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: statusColor, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        statusTitle,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: statusColor),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        statusAdvice,
                        style: TextStyle(fontSize: 10, color: isDark ? Colors.white70 : Colors.black87),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 0. MONTH SWITCHER BAR
  // =========================================================================
  Widget _buildMonthSwitcherBar(bool isDark) {
    final nowMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
    final isCurrent = _selectedMonth.year == nowMonth.year && _selectedMonth.month == nowMonth.month;
    final prevMonth = DateTime(_selectedMonth.year, _selectedMonth.month - 1, 1);
    final nextMonth = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 1);
    final h = _healthSummary!;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () => _changeMonth(prevMonth),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _pickMonthDialog(isDark),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.calendar_month_rounded, size: 16, color: Color(0xFF6366F1)),
                        const SizedBox(width: 6),
                        Text(
                          DateFormat('MMMM yyyy').format(_selectedMonth),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: Colors.grey),
                      ],
                    ),
                    Text(
                      '${h.selectedMonthTxCount} transactions',
                      style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!isCurrent)
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => _changeMonth(nowMonth),
              child: const Text(
                'Today',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: isCurrent ? null : () => _changeMonth(nextMonth),
          ),
        ],
      ),
    );
  }

  String? _momDeltaText(double current, double previous) {
    if (previous.abs() < 0.01) return null;
    final pct = ((current - previous) / previous.abs()) * 100;
    final sign = pct >= 0 ? '▲' : '▼';
    return '$sign ${pct.abs().toStringAsFixed(0)}% vs prev';
  }

  Color _momDeltaColor(double current, double previous, {bool invertGood = false}) {
    final isUp = current >= previous;
    final isGood = invertGood ? !isUp : isUp;
    return isGood ? const Color(0xFF10B981) : const Color(0xFFEF4444);
  }

  // =========================================================================
  // 3. CASH FLOW & BURN RATE GRID
  // =========================================================================
  Widget _buildCashFlowGrid(bool isDark) {
    final h = _healthSummary!;
    final monthName = DateFormat('MMMM yyyy').format(h.selectedMonth);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$monthName Cash Flow & Velocity',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildMetricTile(
                isDark: isDark,
                icon: Icons.arrow_downward_rounded,
                iconColor: const Color(0xFF10B981),
                title: 'MONTH INFLOW',
                amount: '₹${IndianCurrency.format(h.currentMonthInflow)}',
                subtitle: 'Total Deposits',
                deltaText: _momDeltaText(h.currentMonthInflow, h.prevMonthInflow),
                deltaColor: _momDeltaColor(h.currentMonthInflow, h.prevMonthInflow),
                onTap: () => _openMonthlyHistoryFiltered(flow: 'Deposit'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricTile(
                isDark: isDark,
                icon: Icons.arrow_upward_rounded,
                iconColor: const Color(0xFFEF4444),
                title: 'MONTH OUTFLOW',
                amount: '₹${IndianCurrency.format(h.currentMonthOutflow)}',
                subtitle: 'Total Expenses',
                deltaText: _momDeltaText(h.currentMonthOutflow, h.prevMonthOutflow),
                deltaColor: _momDeltaColor(h.currentMonthOutflow, h.prevMonthOutflow, invertGood: true),
                onTap: () => _openMonthlyHistoryFiltered(flow: 'Withdraw'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _buildMetricTile(
                  isDark: isDark,
                  icon: Icons.savings_outlined,
                  iconColor: const Color(0xFF6366F1),
                  title: 'NET SAVINGS',
                  amount: '₹${IndianCurrency.format(h.netMonthlySavings)}',
                  subtitle: '${h.monthlySavingsRatePercent.toStringAsFixed(1)}% savings rate',
                  deltaText: _momDeltaText(h.netMonthlySavings, h.prevMonthSavings),
                  deltaColor: _momDeltaColor(h.netMonthlySavings, h.prevMonthSavings),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricTile(
                  isDark: isDark,
                  icon: Icons.speed_rounded,
                  iconColor: const Color(0xFFF59E0B),
                  title: 'DAILY BURN RATE',
                  amount: '₹${IndianCurrency.format(h.averageDailySpend)}/day',
                  subtitle: h.isCurrentMonth
                      ? 'Proj: ₹${IndianCurrency.format(h.projectedMonthlySpend)}'
                      : 'Actual: ₹${IndianCurrency.format(h.currentMonthOutflow)}',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<({String label, DateTime? monthDate, double inflow, double outflow})> _computeTrendSeries() {
    final now = DateTime.now();
    final sourceTxs = _useMonthlySheet && _monthlyTransactions.isNotEmpty
        ? _monthlyTransactions
        : _transactions;
    if (_isYearlyTrend) {
      final endYear = now.year - (_trendPageOffset * 5);
      final years = List.generate(5, (i) => endYear - (4 - i));
      final Map<int, double> yIn = {};
      final Map<int, double> yOut = {};
      for (final tx in sourceTxs) {
        final isTransfer = tx.isSelfTransfer || tx.flow.toLowerCase().contains('transfer');
        if (isTransfer) continue;
        final f = tx.flow.toLowerCase();
        if (f == 'deposit' || f == 'inflow') {
          yIn[tx.date.year] = (yIn[tx.date.year] ?? 0.0) + tx.totalAmount;
        } else if (f == 'withdraw' || f == 'outflow') {
          yOut[tx.date.year] = (yOut[tx.date.year] ?? 0.0) + tx.totalAmount;
        }
      }
      for (final jar in _jars) {
        for (final occ in jar.autoContributionDates(now)) {
          yOut[occ.year] = (yOut[occ.year] ?? 0.0) + jar.monthlyContribution;
        }
        for (final c in jar.contributions) {
          if (c.amount > 0) {
            yOut[c.date.year] = (yOut[c.date.year] ?? 0.0) + c.amount;
          }
        }
      }
      return years
          .map((y) => (
                label: '$y',
                monthDate: null,
                inflow: yIn[y] ?? 0.0,
                outflow: yOut[y] ?? 0.0,
              ))
          .toList();
    } else {
      final endMonth = DateTime(now.year, now.month - _trendPageOffset, 1);
      final months = List.generate(6, (i) {
        final d = DateTime(endMonth.year, endMonth.month - (5 - i), 1);
        return DateTime(d.year, d.month, 1);
      });
      final Map<String, double> mIn = {};
      final Map<String, double> mOut = {};
      for (final tx in sourceTxs) {
        final isTransfer = tx.isSelfTransfer || tx.flow.toLowerCase().contains('transfer');
        if (isTransfer) continue;
        final k = '${tx.date.year}-${tx.date.month}';
        final f = tx.flow.toLowerCase();
        if (f == 'deposit' || f == 'inflow') {
          mIn[k] = (mIn[k] ?? 0.0) + tx.totalAmount;
        } else if (f == 'withdraw' || f == 'outflow') {
          mOut[k] = (mOut[k] ?? 0.0) + tx.totalAmount;
        }
      }
      for (final jar in _jars) {
        for (final occ in jar.autoContributionDates(now)) {
          final k = '${occ.year}-${occ.month}';
          mOut[k] = (mOut[k] ?? 0.0) + jar.monthlyContribution;
        }
        for (final c in jar.contributions) {
          if (c.amount > 0) {
            final k = '${c.date.year}-${c.date.month}';
            mOut[k] = (mOut[k] ?? 0.0) + c.amount;
          }
        }
      }
      return months
          .map((m) {
            final k = '${m.year}-${m.month}';
            return (
              label: DateFormat("MMM ''yy").format(m),
              monthDate: m as DateTime?,
              inflow: mIn[k] ?? 0.0,
              outflow: mOut[k] ?? 0.0,
            );
          })
          .toList();
    }
  }

  Widget _buildMonthlyTrendCard(bool isDark) {
    final h = _healthSummary!;
    final points = _computeTrendSeries();
    double maxVal = 1.0;
    for (final pt in points) {
      if (pt.inflow > maxVal) maxVal = pt.inflow;
      if (pt.outflow > maxVal) maxVal = pt.outflow;
    }

    return GestureDetector(
      onHorizontalDragStart: (_) {
        _trendDragAccumulator = 0.0;
        _trendDraggedStep = false;
      },
      onHorizontalDragUpdate: (details) {
        _trendDragAccumulator += details.delta.dx;
        const stepPx = 44.0;
        if (_trendDragAccumulator >= stepPx) {
          final steps = (_trendDragAccumulator / stepPx).floor();
          _trendDragAccumulator -= steps * stepPx;
          _trendDraggedStep = true;
          setState(() {
            _trendPageOffset += steps;
            _selectedTrendIndex = null;
          });
        } else if (_trendDragAccumulator <= -stepPx && _trendPageOffset > 0) {
          final steps = (-_trendDragAccumulator / stepPx).floor();
          _trendDragAccumulator += steps * stepPx;
          _trendDraggedStep = true;
          setState(() {
            _trendPageOffset = (_trendPageOffset - steps).clamp(0, 9999);
            _selectedTrendIndex = null;
          });
        }
      },
      onHorizontalDragEnd: (details) {
        if (_trendDraggedStep) return;
        final v = details.primaryVelocity ?? 0;
        if (v > 200) {
          setState(() {
            _trendPageOffset++;
            _selectedTrendIndex = null;
          });
        } else if (v < -200 && _trendPageOffset > 0) {
          setState(() {
            _trendPageOffset--;
            _selectedTrendIndex = null;
          });
        }
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.withValues(alpha: 0.12)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  _isYearlyTrend ? 'Yearly Cash Flow Trend' : '6-Month Cash Flow Trend',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() {
                          _isYearlyTrend = false;
                          _trendPageOffset = 0;
                          _selectedTrendIndex = null;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: !_isYearlyTrend ? const Color(0xFF6366F1) : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Month',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: !_isYearlyTrend ? Colors.white : Colors.grey,
                            ),
                          ),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() {
                          _isYearlyTrend = true;
                          _trendPageOffset = 0;
                          _selectedTrendIndex = null;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: _isYearlyTrend ? const Color(0xFF6366F1) : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Year',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: _isYearlyTrend ? Colors.white : Colors.grey,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
                const Text('Inflow', style: TextStyle(fontSize: 10, color: Colors.grey)),
                const SizedBox(width: 10),
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: Color(0xFFEF4444), shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
                const Text('Outflow', style: TextStyle(fontSize: 10, color: Colors.grey)),
                const Spacer(),
                Text(
                  _trendPageOffset > 0 ? 'Swipe ◀ ▶' : 'Swipe ▶ for older',
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_selectedTrendIndex != null && _selectedTrendIndex! < points.length) ...[
              Builder(
                builder: (_) {
                  final sel = points[_selectedTrendIndex!];
                  final net = sel.inflow - sel.outflow;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : const Color(0xFF6366F1)).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          sel.label,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF6366F1),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 2,
                            alignment: WrapAlignment.end,
                            children: [
                              Text(
                                '+₹${IndianCurrency.formatSmart(sel.inflow)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF10B981),
                                ),
                              ),
                              Text(
                                '-₹${IndianCurrency.formatSmart(sel.outflow)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFEF4444),
                                ),
                              ),
                              Text(
                                'Net ${net >= 0 ? '+' : '-'}₹${IndianCurrency.formatSmart(net.abs())}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: net >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            SizedBox(
              height: 120,
              width: double.infinity,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      if (points.isEmpty || constraints.maxWidth <= 0) return;
                      final stepX = constraints.maxWidth / points.length;
                      final tappedIdx = (details.localPosition.dx / stepX)
                          .floor()
                          .clamp(0, points.length - 1);
                      setState(() {
                        _selectedTrendIndex =
                            _selectedTrendIndex == tappedIdx ? null : tappedIdx;
                      });
                    },
                    child: CustomPaint(
                      painter: _CashFlowLineChartPainter(
                        inflows: points.map((p) => p.inflow).toList(),
                        outflows: points.map((p) => p.outflow).toList(),
                        maxVal: maxVal,
                        isDark: isDark,
                        selectedIndex: _selectedTrendIndex,
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: points.map((pt) {
                final isSelected = pt.monthDate != null &&
                    pt.monthDate!.year == h.selectedMonth.year &&
                    pt.monthDate!.month == h.selectedMonth.month;
                return Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: pt.monthDate != null ? () => _changeMonth(pt.monthDate!) : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        pt.label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                          color: isSelected ? const Color(0xFF6366F1) : Colors.grey,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _openFilteredHistory({String? purpose, String? paymentType}) {
    final monthStart = DateTime(_selectedMonth.year, _selectedMonth.month, 1);
    final monthEnd = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0);
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'History'),
        builder: (_) => TransactionHistoryScreen(
          initialPurposeFilter: purpose,
          initialPaymentTypeFilter: paymentType,
          initialStartDate: monthStart,
          initialEndDate: monthEnd,
        ),
      ),
    );
  }

  void _openCardBillPay(String cardName, double amount) {
    QuickNavController.instance.openEntryWithDraft(
      EntryDraft(
        isSelfTransfer: true,
        toAccount: cardName,
        toPaymentType: 'Credit',
        amount: amount,
        narration: 'Cleared Card Bill',
      ),
    );
  }

  Widget _buildMonthlyPaymentModesCard(bool isDark) {
    final h = _healthSummary!;
    if (h.monthlyPaymentModes.isEmpty) return const SizedBox.shrink();
    final total = h.monthlyPaymentModes.values.fold(0.0, (s, v) => s + v);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Payment Modes (${DateFormat('MMM yyyy').format(h.selectedMonth)})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Tap to filter',
                style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: h.monthlyPaymentModes.entries.map((e) {
              final pct = total > 0 ? ((e.value / total) * 100).toStringAsFixed(0) : '0';
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _openFilteredHistory(paymentType: e.key),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF151932) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.withValues(alpha: 0.18)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${e.key} ($pct%)',
                        style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '₹${IndianCurrency.format(e.value)}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Future<void> _openBudgetEditorDialog(bool isDark) async {
    bool isExcludedBudgetPurpose(String p) {
      final l = p.toLowerCase();
      return l.contains('salary') ||
          l.contains('income') ||
          l.contains('repayment') ||
          l.contains('refund') ||
          l.contains('cashback') ||
          l.contains('interest') ||
          l.contains('loan given') ||
          l.contains('loan received') ||
          l.contains('loan settlement') ||
          l.contains('hospital') ||
          l.contains('medical') ||
          l.contains('self transfer');
    }

    final allPurposes = <String>{
      ..._purposes,
      ..._budgets.keys,
      ...(_healthSummary?.topExpensePurposes.keys ?? const <String>[]),
    }.where((p) => p.trim().isNotEmpty && !isExcludedBudgetPurpose(p)).toList()
      ..sort();

    final controllers = <String, TextEditingController>{
      for (final p in allPurposes)
        p: TextEditingController(
          text: (_budgets[p] != null && _budgets[p]! > 0) ? _budgets[p]!.toStringAsFixed(0) : '',
        ),
    };

    final saved = await showDialog<Map<String, double>>(
      context: context,
      builder: (dlgCtx) {
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF151932) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Monthly Category Budgets', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 320,
            height: 340,
            child: ListView.separated(
              itemCount: allPurposes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final p = allPurposes[idx];
                return Row(
                  children: [
                    Expanded(
                      child: Text(p, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                    SizedBox(
                      width: 120,
                      child: TextField(
                        controller: controllers[p],
                        readOnly: true,
                        onTap: () => CalculatorKeyboardSheet.openForController(
                          dlgCtx,
                          controllers[p]!,
                        ),
                        decoration: const InputDecoration(
                          prefixText: '₹ ',
                          hintText: 'No cap',
                          suffixIcon: Icon(Icons.calculate_outlined, size: 16),
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dlgCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final next = <String, double>{};
                controllers.forEach((k, ctrl) {
                  final val = double.tryParse(ctrl.text.trim()) ?? 0.0;
                  if (val > 0) next[k] = val;
                });
                Navigator.of(dlgCtx).pop(next);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    for (final c in controllers.values) {
      c.dispose();
    }
    if (saved != null) {
      await StorageService.instance.saveMonthlyBudgets(saved);
      if (mounted) {
        setState(() => _budgets = saved);
      }
    }
  }

  Widget _buildMonthlyBudgetsCard(bool isDark) {
    final h = _healthSummary!;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Monthly Category Budgets',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _openBudgetEditorDialog(isDark),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: Text(_budgets.isEmpty ? 'Set Budgets' : 'Edit', style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (_budgets.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Tap "Set Budgets" to cap monthly spend per category with 80% / 100% alerts.',
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
              ),
            )
          else ...[
            const SizedBox(height: 10),
            ..._budgets.entries.map((b) {
              final spent = h.topExpensePurposes[b.key] ?? 0.0;
              final ratio = b.value > 0 ? (spent / b.value) : 0.0;
              final barColor = ratio >= 1.0
                  ? const Color(0xFFEF4444)
                  : (ratio >= 0.8 ? const Color(0xFFF59E0B) : const Color(0xFF10B981));
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openFilteredHistory(purpose: b.key),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(b.key, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          Text(
                            '₹${IndianCurrency.format(spent)} / ₹${IndianCurrency.format(b.value)} (${(ratio * 100).toStringAsFixed(0)}%)',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: barColor),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: ratio.clamp(0.0, 1.0),
                          minHeight: 6,
                          backgroundColor: Colors.grey.withValues(alpha: 0.14),
                          valueColor: AlwaysStoppedAnimation<Color>(barColor),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildUpcomingObligationsCard(bool isDark) {
    final h = _healthSummary!;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final horizon = today.add(const Duration(days: 30));

    final items = <({
      DateTime date,
      String title,
      String subtitle,
      double amount,
      Color color,
      String? payCard,
    })>[];

    for (final bill in h.dueBills) {
      if (!bill.dueDate.isAfter(horizon)) {
        items.add((
          date: bill.dueDate,
          title: '${bill.cardName} Bill Due',
          subtitle: bill.isOverdue
              ? 'Overdue'
              : (bill.isDueToday ? 'Due Today' : 'Due in ${bill.daysUntilDue}d'),
          amount: bill.remainingDue,
          color: const Color(0xFFEF4444),
          payCard: bill.cardName,
        ));
      }
    }

    for (final plan in _emiPlans) {
      if (plan.status.toUpperCase() != 'ACTIVE') continue;
      final nextInst = plan.nextDueInstallment;
      if (nextInst != null && !nextInst.billingDate.isAfter(horizon)) {
        final days = nextInst.billingDate.difference(today).inDays;
        items.add((
          date: nextInst.billingDate,
          title: 'EMI #${nextInst.installmentNumber}: ${plan.title}',
          subtitle: '${plan.account} · ${days <= 0 ? 'Due Today' : 'in ${days}d'}',
          amount: nextInst.totalDueWithTax,
          color: const Color(0xFF6366F1),
          payCard: null,
        ));
      }
    }

    for (final rec in _recurrings) {
      if (rec.isPaused) continue;
      if (!rec.nextDueDate.isAfter(horizon)) {
        final days = rec.nextDueDate.difference(today).inDays;
        items.add((
          date: rec.nextDueDate,
          title: rec.narration.trim().isNotEmpty ? rec.narration.trim() : rec.purpose,
          subtitle: 'Recurring (${rec.frequency}) · ${days <= 0 ? 'Due Today' : 'in ${days}d'}',
          amount: rec.totalAmount,
          color: const Color(0xFFF59E0B),
          payCard: null,
        ));
      }
    }

    items.sort((a, b) => a.date.compareTo(b.date));
    final totalObligations = items.fold(0.0, (s, it) => s + it.amount);
    final buffer = h.totalLiquidAssets - totalObligations;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Next 30 Days Obligations',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              Text(
                '₹${IndianCurrency.format(totalObligations)}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'After paying all due items: ${buffer >= 0 ? '₹${IndianCurrency.format(buffer)} left' : '-₹${IndianCurrency.format(buffer.abs())} shortfall'}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: buffer >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
            ),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            Text(
              'No card bills, EMIs, or recurring obligations due in the next 30 days.',
              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
            )
          else
            ...items.take(8).map((it) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: it.color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            it.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${DateFormat('dd MMM').format(it.date)} · ${it.subtitle}',
                            style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '₹${IndianCurrency.format(it.amount)}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: it.color),
                    ),
                    if (it.payCard != null) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _openCardBillPay(it.payCard!, it.amount),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6366F1).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Pay',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  void _openMonthlyHistoryFiltered({required String flow}) {
    final start = DateTime(_selectedMonth.year, _selectedMonth.month, 1);
    final end = DateTime(_selectedMonth.year, _selectedMonth.month + 1, 0);
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'History'),
        builder: (_) => TransactionHistoryScreen(
          initialTabIndex: 1,
          initialFlowFilter: flow,
          initialStartDate: start,
          initialEndDate: end,
        ),
      ),
    );
  }

  Widget _buildMetricTile({
    required bool isDark,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String amount,
    required String subtitle,
    String? deltaText,
    Color? deltaColor,
    VoidCallback? onTap,
  }) {
    final tile = Container(
      padding: const EdgeInsets.all(14),
      decoration: glassTileDecoration(
        context,
        borderRadius: BorderRadius.circular(18),
        borderColor: iconColor.withValues(alpha: 0.25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: iconColor, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            amount,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
          ),
          if (deltaText != null) ...[
            const SizedBox(height: 4),
            Text(
              deltaText,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: deltaColor ?? Colors.grey,
              ),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return tile;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: tile,
    );
  }

  // =========================================================================
  // 4. ASSET ALLOCATION BREAKDOWN
  // =========================================================================
  Widget _buildAssetAllocationCard(bool isDark) {
    final h = _healthSummary!;
    final total = h.totalLiquidAssets;

    final bankPct = total > 0 ? (h.totalBankBalance / total) : 0.0;
    final cashPct = total > 0 ? (h.totalCashInHand / total) : 0.0;
    final walletPct = total > 0 ? (h.totalWalletBalance / total) : 0.0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: glassTileDecoration(
        context,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Liquid Asset Allocation',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),

          // Stacked Segmented Allocation Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 14,
              child: Row(
                children: [
                  if (bankPct > 0)
                    Expanded(
                      flex: (bankPct * 100).round().clamp(1, 100),
                      child: Container(color: const Color(0xFF3B82F6)),
                    ),
                  if (cashPct > 0)
                    Expanded(
                      flex: (cashPct * 100).round().clamp(1, 100),
                      child: Container(color: const Color(0xFF10B981)),
                    ),
                  if (walletPct > 0)
                    Expanded(
                      flex: (walletPct * 100).round().clamp(1, 100),
                      child: Container(color: const Color(0xFF8B5CF6)),
                    ),
                  if (total <= 0)
                    Expanded(
                      child: Container(color: Colors.grey.withValues(alpha: 0.2)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Legend
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildAllocationLegend(
                color: const Color(0xFF3B82F6),
                title: 'Banks',
                pct: '${(bankPct * 100).toStringAsFixed(1)}%',
                amount: '₹${IndianCurrency.format(h.totalBankBalance)}',
              ),
              _buildAllocationLegend(
                color: const Color(0xFF10B981),
                title: 'Cash',
                pct: '${(cashPct * 100).toStringAsFixed(1)}%',
                amount: '₹${IndianCurrency.format(h.totalCashInHand)}',
              ),
              _buildAllocationLegend(
                color: const Color(0xFF8B5CF6),
                title: 'Wallets',
                pct: '${(walletPct * 100).toStringAsFixed(1)}%',
                amount: '₹${IndianCurrency.format(h.totalWalletBalance)}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAllocationLegend({
    required Color color,
    required String title,
    required String pct,
    required String amount,
  }) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$title ($pct)', style: const TextStyle(fontSize: 10, color: Colors.grey)),
            Text(amount, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          ],
        ),
      ],
    );
  }

  // =========================================================================
  // 5. MONTHLY TOP SPENDING PURPOSES
  // =========================================================================
  Widget _buildTopSpendingPurposesCard(bool isDark) {
    final h = _healthSummary!;
    final totalOutflow = h.currentMonthOutflow;
    final top5 = h.topExpensePurposes.entries.take(5).toList();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: glassTileDecoration(
        context,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Top Spending Categories (${DateFormat('MMM yyyy').format(h.selectedMonth)})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '₹${IndianCurrency.format(totalOutflow)}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.red),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (top5.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text('No expense transactions recorded this month.', style: TextStyle(fontSize: 12, color: Colors.grey)),
              ),
            )
          else
            ...top5.map((entry) {
              final pct = totalOutflow > 0 ? (entry.value / totalOutflow) : 0.0;
              return InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openFilteredHistory(purpose: entry.key),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(entry.key, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          Text(
                            '₹${IndianCurrency.format(entry.value)} (${(pct * 100).toStringAsFixed(1)}%)',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct.clamp(0.0, 1.0),
                          minHeight: 6,
                          backgroundColor: Colors.grey.withValues(alpha: 0.12),
                          valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF6366F1)),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  // =========================================================================
  // 6. CREDIT CARDS & DUES STATUS MATRIX
  // =========================================================================
  Widget _buildCreditCardsStatusCard(bool isDark) {
    final h = _healthSummary!;
    final cards = h.creditCardSummaries;

    if (cards.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: glassTileDecoration(
        context,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Credit Cards & Outstanding Dues',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              if (h.totalCreditCardDues > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Due: ₹${IndianCurrency.format(h.totalCreditCardDues)}',
                    style: const TextStyle(color: Colors.red, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...cards.map((c) {
            final dueBill = h.dueBills.where((b) => b.cardName == c.cardName).toList();
            final hasDue = dueBill.isNotEmpty && dueBill.first.remainingDue > 0;

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF252636) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: hasDue ? Colors.red.withValues(alpha: 0.3) : Colors.grey.withValues(alpha: 0.1)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4F46E5).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.credit_card_rounded, color: Color(0xFF4F46E5), size: 18),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(c.cardName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            if (c.isShared) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.indigo.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  c.sharedGroupName ?? 'Shared',
                                  style: const TextStyle(fontSize: 9, color: Colors.indigo, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${c.isShared ? 'Available: ₹${IndianCurrency.format(c.availableLimit)} of ₹${IndianCurrency.format(c.totalLimit)} • Card Used: ₹${IndianCurrency.format(c.usedLimit)}' : 'Available: ₹${IndianCurrency.format(c.availableLimit)} of ₹${IndianCurrency.format(c.totalLimit)}'}${c.interestFreeDays != null ? ' • ${c.interestFreeDays}d free' : ''}',
                          style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ),
                  if (hasDue)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '₹${IndianCurrency.format(dueBill.first.remainingDue)}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.red),
                            ),
                            Text(
                              'Due ${DateFormat('dd MMM').format(dueBill.first.dueDate)}',
                              style: TextStyle(fontSize: 9, color: Colors.red.shade400, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _openCardBillPay(c.cardName, dueBill.first.remainingDue),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6366F1).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'Pay',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6366F1)),
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    const Text(
                      'No Due',
                      style: TextStyle(fontSize: 11, color: Colors.green, fontWeight: FontWeight.bold),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // =========================================================================
  // 7. STATEMENT EXPORT ACTION BANNER
  // =========================================================================
  Widget _buildExportBanner(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF2A2B3D), const Color(0xFF1E1E2E)]
              : [const Color(0xFFEEF2FF), const Color(0xFFE0E7FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF4F46E5).withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF4F46E5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.file_download_rounded, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Download Financial Statement',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Export detailed PDF report or Excel/CSV spreadsheet for accounting and records.',
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade700),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              elevation: 0,
            ),
            onPressed: () {
              StatementExportDialog.show(
                context,
                prefilteredTransactions: _transactions,
              );
            },
            child: const Text('Export', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildRadialTelemetryCard(bool isDark) {
    final h = _healthSummary!;
    final savingsRate = h.monthlySavingsRatePercent;
    final savingsProgress = (savingsRate / 100.0).clamp(0.0, 1.0);
    final creditUtil = h.creditUtilizationPercent;
    final creditProgress = (creditUtil / 100.0).clamp(0.0, 1.0);
    final creditColor = creditUtil < 30
        ? const Color(0xFF10B981)
        : (creditUtil <= 50 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
    final savingsColor = savingsRate >= 20
        ? const Color(0xFF10B981)
        : (savingsRate > 0 ? const Color(0xFF6366F1) : const Color(0xFFEF4444));

    final totalFlow = h.currentMonthInflow + h.currentMonthOutflow;
    final inflowShare = totalFlow > 0 ? (h.currentMonthInflow / totalFlow).clamp(0.0, 1.0) : 0.5;

    return GlassContainer(
      borderRadius: BorderRadius.circular(22),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.radar_rounded, size: 16, color: Color(0xFF0F766E)),
              const SizedBox(width: 6),
              Text(
                'TELEMETRY PULSE',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: isDark ? Colors.white70 : const Color(0xFF0F766E),
                ),
              ),
              const Spacer(),
              _buildCompactMonthSelector(isDark),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildRadialGaugeTile(
                  isDark: isDark,
                  label: 'Savings Rate',
                  centerText: '${savingsRate.toStringAsFixed(0)}%',
                  subText: '₹${IndianCurrency.format(h.netMonthlySavings)} net',
                  progress: savingsProgress,
                  ringColor: savingsColor,
                ),
              ),
              Container(
                width: 1,
                height: 68,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
              ),
              Expanded(
                child: _buildRadialGaugeTile(
                  isDark: isDark,
                  label: 'Credit Usage',
                  centerText: '${creditUtil.toStringAsFixed(0)}%',
                  subText: creditUtil < 30 ? 'Healthy (<30%)' : 'Target <30%',
                  progress: creditProgress,
                  ringColor: creditColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 7,
              child: Row(
                children: [
                  Expanded(
                    flex: math.max(1, (inflowShare * 100).round()),
                    child: Container(color: const Color(0xFF10B981)),
                  ),
                  Expanded(
                    flex: math.max(1, ((1.0 - inflowShare) * 100).round()),
                    child: Container(color: const Color(0xFFEF4444)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Inflow: ₹${IndianCurrency.format(h.currentMonthInflow)}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white70 : Colors.grey.shade700,
                ),
              ),
              Text(
                'Outflow: ₹${IndianCurrency.format(h.currentMonthOutflow)}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white70 : Colors.grey.shade700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCompactMonthSelector(bool isDark) {
    final nowMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
    final isCurrent = _selectedMonth.year == nowMonth.year && _selectedMonth.month == nowMonth.month;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF6366F1).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _changeMonth(DateTime(_selectedMonth.year, _selectedMonth.month - 1, 1)),
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(Icons.chevron_left_rounded, size: 16, color: Color(0xFF6366F1)),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _pickMonthDialog(isDark),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                DateFormat('MMM yyyy').format(_selectedMonth),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF312E81),
                ),
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: isCurrent
                ? null
                : () => _changeMonth(DateTime(_selectedMonth.year, _selectedMonth.month + 1, 1)),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: isCurrent ? Colors.grey.withValues(alpha: 0.4) : const Color(0xFF6366F1),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRadialGaugeTile({
    required bool isDark,
    required String label,
    required String centerText,
    required String subText,
    required double progress,
    required Color ringColor,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 60,
          height: 60,
          child: CustomPaint(
            painter: _RadialRingPainter(
              progress: progress,
              color: ringColor,
              trackColor: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
            ),
            child: Center(
              child: Text(
                centerText,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: ringColor,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  color: isDark ? Colors.white60 : Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RadialRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color trackColor;

  _RadialRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 6.5;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);
    final sweepAngle = 2 * math.pi * progress.clamp(0.0, 1.0);
    if (sweepAngle > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweepAngle,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadialRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor;
  }
}

class _SpeedDialItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool isDark;
  final VoidCallback onTap;

  const _SpeedDialItem({
    required this.label,
    required this.icon,
    required this.color,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white : const Color(0xFF1E293B),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        FloatingActionButton.small(
          heroTag: 'fab_item_$label',
          onPressed: onTap,
          backgroundColor: color,
          foregroundColor: Colors.white,
          child: Icon(icon, size: 20),
        ),
      ],
    );
  }
}

class _CashFlowLineChartPainter extends CustomPainter {
  final List<double> inflows;
  final List<double> outflows;
  final double maxVal;
  final bool isDark;
  final int? selectedIndex;

  _CashFlowLineChartPainter({
    required this.inflows,
    required this.outflows,
    required this.maxVal,
    required this.isDark,
    this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final count = inflows.length;
    if (count < 2) return;

    final gridPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (int i = 1; i <= 3; i++) {
      final y = size.height * (i / 4);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    const padTop = 10.0;
    const padBottom = 8.0;
    final usableH = size.height - padTop - padBottom;
    final stepX = size.width / count;

    if (selectedIndex != null && selectedIndex! >= 0 && selectedIndex! < count) {
      final selX = stepX * selectedIndex! + stepX / 2;
      final guidePaint = Paint()
        ..color = const Color(0xFF6366F1).withValues(alpha: 0.35)
        ..strokeWidth = 1.4;
      canvas.drawLine(Offset(selX, 0), Offset(selX, size.height), guidePaint);
    }

    List<Offset> toOffsets(List<double> values) {
      return List.generate(count, (i) {
        final x = stepX * i + stepX / 2;
        final frac = maxVal > 0 ? (values[i] / maxVal).clamp(0.0, 1.0) : 0.0;
        final y = padTop + usableH * (1.0 - frac);
        return Offset(x, y);
      });
    }

    void drawSeries(List<double> values, Color color) {
      final pts = toOffsets(values);
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 0; i < pts.length - 1; i++) {
        final midX = (pts[i].dx + pts[i + 1].dx) / 2;
        path.cubicTo(midX, pts[i].dy, midX, pts[i + 1].dy, pts[i + 1].dx, pts[i + 1].dy);
      }

      final linePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, linePaint);

      final dotPaint = Paint()..color = color;
      final dotInner = Paint()..color = isDark ? const Color(0xFF1E1E2E) : Colors.white;
      for (int i = 0; i < pts.length; i++) {
        final p = pts[i];
        final isSel = selectedIndex == i;
        if (isSel) {
          canvas.drawCircle(p, 8.0, Paint()..color = color.withValues(alpha: 0.22));
          canvas.drawCircle(p, 5.4, dotPaint);
          canvas.drawCircle(p, 2.2, dotInner);
        } else {
          canvas.drawCircle(p, 4.2, dotPaint);
          canvas.drawCircle(p, 1.8, dotInner);
        }
      }
    }

    drawSeries(inflows, const Color(0xFF10B981));
    drawSeries(outflows, const Color(0xFFEF4444));
  }

  @override
  bool shouldRepaint(covariant _CashFlowLineChartPainter oldDelegate) {
    return oldDelegate.inflows != inflows ||
        oldDelegate.outflows != outflows ||
        oldDelegate.maxVal != maxVal ||
        oldDelegate.isDark != isDark ||
        oldDelegate.selectedIndex != selectedIndex;
  }
}
