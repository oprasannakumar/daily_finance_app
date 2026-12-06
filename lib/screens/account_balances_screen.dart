import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/account_balance_model.dart';
import '../models/transaction_model.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/calculator_keyboard_sheet.dart';
import '../widgets/glass_surface.dart';
import 'emi_manager_screen.dart';
import 'financial_health_dashboard_screen.dart';
import 'transaction_history_screen.dart';
import '../widgets/top_island_toast.dart';

class AccountBalancesScreen extends StatefulWidget {
  final bool isInitialSetup;
  final double bottomContentPadding;
  final int initialTabIndex;

  const AccountBalancesScreen({
    super.key,
    this.isInitialSetup = false,
    this.bottomContentPadding = 0.0,
    this.initialTabIndex = 0,
  });

  @override
  State<AccountBalancesScreen> createState() => _AccountBalancesScreenState();
}

class _AccountBalancesScreenState extends State<AccountBalancesScreen> with SingleTickerProviderStateMixin {
  final StorageService _storage = StorageService.instance;
  late TabController _tabController;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isEditing = false;

  late AccountBalanceConfig _config;
  LiveAccountBalanceSummary? _liveSummary;
  Map<String, List<String>> _categories = {};

  final Map<String, TextEditingController> _bankControllers = {};
  final Map<String, TextEditingController> _ccTotalControllers = {};
  final Map<String, TextEditingController> _ccUsedControllers = {};
  final Map<String, TextEditingController> _ccGroupControllers = {};
  final Map<String, bool> _ccIsShared = {};
  final Map<String, TextEditingController> _ccBillDayControllers = {};
  final Map<String, TextEditingController> _ccDueDayControllers = {};
  final Map<String, TextEditingController> _ccBilledAmountControllers = {};
  final Map<String, TextEditingController> _ccMilestoneTargetControllers = {};
  final Map<String, TextEditingController> _ccMilestoneTitleControllers = {};
  final Map<String, TextEditingController> _ccMilestoneInitialSpendControllers = {};
  final Map<String, TextEditingController> _ccMilestoneResetMonthControllers = {};
  final Map<String, TextEditingController> _ccMilestoneResetDayControllers = {};
  final Map<String, String> _ccMilestonePeriod = {};
  final Map<int, TextEditingController> _cashControllers = {};
  final Map<String, TextEditingController> _walletControllers = {};
  final Map<String, TextEditingController> _rewardControllers = {};
  List<CashAuditRecord> _cashAudits = [];
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  int _activeTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _activeTabIndex = widget.initialTabIndex.clamp(0, 4);
    _tabController = TabController(
      length: 5,
      vsync: this,
      initialIndex: _activeTabIndex,
    );
    _tabController.addListener(_onTabChanged);
    _tabController.animation?.addListener(_onTabAnimationChanged);
    QuickNavController.instance.pendingBalancesTabIndex.addListener(_onPendingTabIndex);
    _storage.emiPlansNotifier.addListener(_onEmiPlansChanged);
    _loadInitialData();
  }

  void _onPendingTabIndex() {
    final target = QuickNavController.instance.pendingBalancesTabIndex.value;
    if (target != null && mounted) {
      QuickNavController.instance.pendingBalancesTabIndex.value = null;
      final clamped = target.clamp(0, 4);
      if (_tabController.index != clamped) {
        _tabController.animateTo(clamped);
      }
      if (_activeTabIndex != clamped) {
        setState(() => _activeTabIndex = clamped);
      }
    }
  }

  void _onTabAnimationChanged() {
    final animVal = _tabController.animation?.value;
    if (animVal == null || !mounted) return;
    final target = animVal.round().clamp(0, 4);
    if (target != _activeTabIndex) {
      setState(() => _activeTabIndex = target);
    }
  }

  void _onTabChanged() {
    if (_tabController.index != _activeTabIndex && mounted) {
      setState(() => _activeTabIndex = _tabController.index);
    }
  }

  void _onEmiPlansChanged() {
    if (mounted) {
      _loadInitialData(preserveEdits: _isEditing);
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.animation?.removeListener(_onTabAnimationChanged);
    QuickNavController.instance.pendingBalancesTabIndex.removeListener(_onPendingTabIndex);
    _searchController.dispose();
    _storage.emiPlansNotifier.removeListener(_onEmiPlansChanged);
    _tabController.dispose();
    for (final c in _bankControllers.values) {
      c.dispose();
    }
    for (final c in _ccTotalControllers.values) {
      c.dispose();
    }
    for (final c in _ccUsedControllers.values) {
      c.dispose();
    }
    for (final c in _ccGroupControllers.values) {
      c.dispose();
    }
    for (final c in _ccBillDayControllers.values) {
      c.dispose();
    }
    for (final c in _ccDueDayControllers.values) {
      c.dispose();
    }
    for (final c in _ccBilledAmountControllers.values) {
      c.dispose();
    }
    for (final c in _ccMilestoneTargetControllers.values) {
      c.dispose();
    }
    for (final c in _ccMilestoneTitleControllers.values) {
      c.dispose();
    }
    for (final c in _ccMilestoneInitialSpendControllers.values) {
      c.dispose();
    }
    for (final c in _ccMilestoneResetMonthControllers.values) {
      c.dispose();
    }
    for (final c in _ccMilestoneResetDayControllers.values) {
      c.dispose();
    }
    for (final c in _cashControllers.values) {
      c.dispose();
    }
    for (final c in _walletControllers.values) {
      c.dispose();
    }
    for (final c in _rewardControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInitialData({bool preserveEdits = false}) async {
    if (!preserveEdits) {
      setState(() => _isLoading = true);
    }

    final config = await _storage.getAccountBalanceConfig();
    final categories = await _storage.getCategoryAccounts();
    final live = await _storage.getLiveAccountBalances();
    final audits = await _storage.getCashAuditRecords();

    _config = config;
    _categories = categories;
    _liveSummary = live;
    _cashAudits = audits;

    _populateControllers(preserveExisting: preserveEdits);

    if (mounted) {
      setState(() {
        _isLoading = false;
        if (!preserveEdits) {
          // Only open directly in edit mode if it's the very first time setup and not configured yet
          _isEditing = widget.isInitialSetup && !_config.isConfigured;
        }
      });
    }
  }

  void _pruneControllers(Map<String, TextEditingController> map, List<String> activeKeys) {
    final stale = map.keys.where((k) => !activeKeys.contains(k)).toList();
    for (final k in stale) {
      map.remove(k)?.dispose();
    }
  }

  void _syncController<K>(
    Map<K, TextEditingController> map,
    K key,
    String text,
    bool preserveExisting,
  ) {
    if (map.containsKey(key)) {
      if (!preserveExisting) {
        map[key]!.text = text;
      }
    } else {
      map[key] = TextEditingController(text: text);
    }
  }

  void _populateControllers({bool preserveExisting = false}) {
    // Clear stale controllers for deleted accounts
    final bankList = List<String>.from(_categories['Bank Accounts'] ?? []);
    for (final k in _config.bankOpeningBalances.keys) {
      if (!bankList.contains(k)) bankList.add(k);
    }
    _pruneControllers(_bankControllers, bankList);
    for (final acc in bankList) {
      final val = _config.bankOpeningBalances[acc];
      final text = val != null && val > 0 ? val.toStringAsFixed(2) : '';
      _syncController(_bankControllers, acc, text, preserveExisting);
    }

    // Initialize Credit Card Controllers
    final ccList = List<String>.from(_categories['Credit Cards'] ?? []);
    for (final k in _config.creditCardLimits.keys) {
      if (!ccList.contains(k)) ccList.add(k);
    }
    _pruneControllers(_ccTotalControllers, ccList);
    _pruneControllers(_ccUsedControllers, ccList);
    _pruneControllers(_ccGroupControllers, ccList);
    _pruneControllers(_ccBillDayControllers, ccList);
    _pruneControllers(_ccDueDayControllers, ccList);
    _pruneControllers(_ccBilledAmountControllers, ccList);
    _pruneControllers(_ccMilestoneTargetControllers, ccList);
    _pruneControllers(_ccMilestoneTitleControllers, ccList);
    _pruneControllers(_ccMilestoneInitialSpendControllers, ccList);
    _pruneControllers(_ccMilestoneResetMonthControllers, ccList);
    _pruneControllers(_ccMilestoneResetDayControllers, ccList);
    _ccIsShared.removeWhere((k, _) => !ccList.contains(k));
    _ccMilestonePeriod.removeWhere((k, _) => !ccList.contains(k));
    for (final card in ccList) {
      final ccLimit = _config.creditCardLimits[card];
      final totalText = ccLimit != null && ccLimit.totalLimit > 0 ? ccLimit.totalLimit.toStringAsFixed(2) : '';
      final usedText = ccLimit != null && ccLimit.initialUsedAmount > 0 ? ccLimit.initialUsedAmount.toStringAsFixed(2) : '';
      final groupText = ccLimit?.sharedGroupName ?? '';
      final billDayText = ccLimit?.billDay != null ? ccLimit!.billDay.toString() : '';
      final dueDayText = ccLimit?.dueDay != null ? ccLimit!.dueDay.toString() : '';
      final billedText = ccLimit?.statementBilledAmount != null && ccLimit!.statementBilledAmount! > 0
          ? ccLimit.statementBilledAmount!.toStringAsFixed(2)
          : '';
      final mTargetText = ccLimit?.milestoneTargetAmount != null && ccLimit!.milestoneTargetAmount! > 0
          ? ccLimit.milestoneTargetAmount!.toStringAsFixed(0)
          : '';
      final mTitleText = ccLimit?.milestoneTitle ?? '';
      final mInitText = ccLimit?.milestoneInitialSpend != null && ccLimit!.milestoneInitialSpend! > 0
          ? ccLimit.milestoneInitialSpend!.toStringAsFixed(0)
          : '';
      final mMonthText = ccLimit?.milestoneResetMonth != null ? ccLimit!.milestoneResetMonth.toString() : '1';
      final mDayText = ccLimit?.milestoneResetDay != null ? ccLimit!.milestoneResetDay.toString() : '1';

      if (!preserveExisting || !_ccIsShared.containsKey(card)) {
        _ccIsShared[card] = ccLimit?.isShared ?? false;
      }
      if (!preserveExisting || !_ccMilestonePeriod.containsKey(card)) {
        _ccMilestonePeriod[card] = ccLimit?.hasMilestone == true
            ? (ccLimit!.milestonePeriod ?? 'annual')
            : 'none';
      }

      _syncController(_ccTotalControllers, card, totalText, preserveExisting);
      _syncController(_ccUsedControllers, card, usedText, preserveExisting);
      _syncController(_ccGroupControllers, card, groupText, preserveExisting);
      _syncController(_ccBillDayControllers, card, billDayText, preserveExisting);
      _syncController(_ccDueDayControllers, card, dueDayText, preserveExisting);
      _syncController(_ccBilledAmountControllers, card, billedText, preserveExisting);
      _syncController(_ccMilestoneTargetControllers, card, mTargetText, preserveExisting);
      _syncController(_ccMilestoneTitleControllers, card, mTitleText, preserveExisting);
      _syncController(_ccMilestoneInitialSpendControllers, card, mInitText, preserveExisting);
      _syncController(_ccMilestoneResetMonthControllers, card, mMonthText, preserveExisting);
      _syncController(_ccMilestoneResetDayControllers, card, mDayText, preserveExisting);
    }

    // Initialize Cash Controllers (500, 200, 100, 50, 20, 10, 5, 2, 1)
    for (final denom in PaymentBreakdown.supportedDenominations) {
      final count = _config.cashOpeningDenominations[denom] ?? 0;
      final text = count > 0 ? count.toString() : '';
      _syncController(_cashControllers, denom, text, preserveExisting);
    }

    // Initialize Wallet Controllers
    final walletList = List<String>.from(_categories['Wallets'] ?? []);
    for (final k in _config.walletOpeningBalances.keys) {
      if (!walletList.contains(k)) walletList.add(k);
    }
    _pruneControllers(_walletControllers, walletList);
    for (final w in walletList) {
      final val = _config.walletOpeningBalances[w];
      final text = val != null && val > 0 ? val.toStringAsFixed(2) : '';
      _syncController(_walletControllers, w, text, preserveExisting);
    }

    // Initialize Reward Controllers
    final rewardList = List<String>.from(_categories['Rewards'] ?? []);
    for (final k in _config.rewardOpeningBalances.keys) {
      if (!rewardList.contains(k)) rewardList.add(k);
    }
    _pruneControllers(_rewardControllers, rewardList);
    for (final r in rewardList) {
      final val = _config.rewardOpeningBalances[r];
      final text = val != null && val > 0 ? val.toStringAsFixed(2) : '';
      _syncController(_rewardControllers, r, text, preserveExisting);
    }
  }

  void _cancelEdit() {
    HapticFeedback.lightImpact();
    _populateControllers();
    setState(() => _isEditing = false);
  }

  double _calculateCurrentEnteredCashTotal() {
    double sum = 0.0;
    for (final denom in PaymentBreakdown.supportedDenominations) {
      final count = int.tryParse(_cashControllers[denom]?.text.trim() ?? '') ?? 0;
      sum += denom * count;
    }
    return sum;
  }

  Future<void> _saveBalances() async {
    HapticFeedback.mediumImpact();
    setState(() => _isSaving = true);

    final Map<String, double> bankOpening = {};
    for (final entry in _bankControllers.entries) {
      final amt = double.tryParse(entry.value.text.trim()) ?? 0.0;
      bankOpening[entry.key] = amt;
    }

    final Map<String, CreditCardLimit> ccLimits = {};
    for (final card in _ccTotalControllers.keys) {
      final total = double.tryParse(_ccTotalControllers[card]?.text.trim() ?? '') ?? 0.0;
      final used = double.tryParse(_ccUsedControllers[card]?.text.trim() ?? '') ?? 0.0;
      final isShared = _ccIsShared[card] ?? false;
      final groupName = isShared ? _ccGroupControllers[card]?.text.trim() : null;
      final billDayRaw = int.tryParse(_ccBillDayControllers[card]?.text.trim() ?? '');
      final dueDayRaw = int.tryParse(_ccDueDayControllers[card]?.text.trim() ?? '');
      final billDay = billDayRaw != null ? billDayRaw.clamp(1, 31) : null;
      final dueDay = dueDayRaw != null ? dueDayRaw.clamp(1, 31) : null;
      final billedAmt = double.tryParse(_ccBilledAmountControllers[card]?.text.trim() ?? '');
      final mPeriod = _ccMilestonePeriod[card] ?? 'none';
      final hasMilestone = mPeriod != 'none';
      final mTarget = hasMilestone
          ? double.tryParse(_ccMilestoneTargetControllers[card]?.text.trim() ?? '')
          : null;
      final mTitle = hasMilestone ? _ccMilestoneTitleControllers[card]?.text.trim() : null;
      final mInitSpend = hasMilestone
          ? double.tryParse(_ccMilestoneInitialSpendControllers[card]?.text.trim() ?? '')
          : null;
      final mResetMonthRaw = int.tryParse(_ccMilestoneResetMonthControllers[card]?.text.trim() ?? '');
      final mResetDayRaw = int.tryParse(_ccMilestoneResetDayControllers[card]?.text.trim() ?? '');

      final prev = _config.creditCardLimits[card];

      ccLimits[card] = CreditCardLimit(
        totalLimit: total,
        initialUsedAmount: used,
        sharedGroupName: groupName,
        groupTotalLimit: isShared ? total : null,
        billDay: billDay,
        dueDay: dueDay,
        statementBilledAmount: billedAmt,
        manualPaidCycle: prev?.manualPaidCycle,
        milestoneTargetAmount: (mTarget != null && mTarget > 0) ? mTarget : null,
        milestonePeriod: (mTarget != null && mTarget > 0) ? mPeriod : null,
        milestoneTitle: (mTitle != null && mTitle.isNotEmpty) ? mTitle : null,
        milestoneResetMonth: hasMilestone ? (mResetMonthRaw ?? 1).clamp(1, 12) : null,
        milestoneResetDay: hasMilestone
            ? (mResetDayRaw ?? 1).clamp(1, _maxDaysForMonth((mResetMonthRaw ?? 1).clamp(1, 12)))
            : null,
        milestoneInitialSpend: (mInitSpend != null && mInitSpend > 0) ? mInitSpend : null,
      );
    }

    // If shared group total was edited on any card, sync groupTotalLimit across all cards in that group
    final Map<String, double> groupLimits = {};
    for (final card in ccLimits.values) {
      if (card.isShared && card.sharedGroupName != null) {
        final gKey = card.sharedGroupName!.trim().toLowerCase();
        if (card.totalLimit > 0) {
          groupLimits[gKey] = card.totalLimit;
        }
      }
    }
    for (final key in ccLimits.keys.toList()) {
      final c = ccLimits[key]!;
      if (c.isShared && c.sharedGroupName != null) {
        final gKey = c.sharedGroupName!.trim().toLowerCase();
        if (groupLimits.containsKey(gKey)) {
          ccLimits[key] = c.copyWith(
            totalLimit: groupLimits[gKey]!,
            groupTotalLimit: groupLimits[gKey]!,
          );
        }
      }
    }

    final Map<int, int> cashOpening = {};
    for (final denom in PaymentBreakdown.supportedDenominations) {
      final count = int.tryParse(_cashControllers[denom]?.text.trim() ?? '') ?? 0;
      cashOpening[denom] = count;
    }

    final Map<String, double> walletOpening = {};
    for (final entry in _walletControllers.entries) {
      final text = entry.value.text.trim();
      final val = double.tryParse(text) ?? 0.0;
      walletOpening[entry.key] = val;
    }

    final Map<String, double> rewardOpening = {};
    for (final entry in _rewardControllers.entries) {
      final text = entry.value.text.trim();
      final val = double.tryParse(text) ?? 0.0;
      rewardOpening[entry.key] = val;
    }

    final updatedConfig = _config.copyWith(
      bankOpeningBalances: bankOpening,
      creditCardLimits: ccLimits,
      cashOpeningDenominations: cashOpening,
      walletOpeningBalances: walletOpening,
      rewardOpeningBalances: rewardOpening,
      setupDate: _config.isConfigured ? _config.setupDate : DateTime.now(),
      isConfigured: true,
    );

    await _storage.saveAccountBalanceConfig(updatedConfig);
    final freshLive = await _storage.getLiveAccountBalances();

    if (mounted) {
      setState(() {
        _isSaving = false;
        _config = updatedConfig;
        _liveSummary = freshLive;
        _isEditing = false;
      });

      TopIslandToast.showSnack(context, 
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              SizedBox(width: 8),
              Expanded(child: Text('Balances & limits saved successfully!')),
            ],
          ),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );

      if (widget.isInitialSetup) {
        Navigator.of(context).pop();
      }
    }
  }

  Future<void> _removeAccountDialog(String category, String accountName) async {
    String typeLabel = 'Account';
    if (category == 'Credit Cards') typeLabel = 'Card';
    if (category == 'Wallets') typeLabel = 'Wallet';
    if (category == 'Rewards') typeLabel = 'Reward Account';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Remove $typeLabel?'),
        content: Text(
          'Are you sure you want to remove "$accountName" from your balances and master list?\n\nThis will also remove it from the "Account Balances" sheet in your Google Drive on the next sync.',
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _storage.removeAccountFromBalances(category, accountName);
      if (mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text('Removed "$accountName" successfully', textAlign: TextAlign.center),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
        await _loadInitialData(preserveEdits: _isEditing);
      }
    }
  }

  Future<void> _addNewAccountDialog(String category) async {
    final textController = TextEditingController();
    String typeLabel = 'Bank Account';
    String hint = 'e.g. Axis Salary A/c';
    if (category == 'Credit Cards') {
      typeLabel = 'Credit Card';
      hint = 'e.g. ICICI Coral Card';
    } else if (category == 'Wallets') {
      typeLabel = 'Wallet';
      hint = 'e.g. Paytm Wallet / PhonePe';
    } else if (category == 'Rewards') {
      typeLabel = 'Reward / Points Account';
      hint = 'e.g. SuperCoins / NeuCoins';
    }

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Add New $typeLabel'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: InputDecoration(
            labelText: '$typeLabel Name',
            hintText: hint,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final name = textController.text.trim();
              if (name.isNotEmpty) {
                await _storage.addAccountToCategory(category, name);
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadInitialData(preserveEdits: _isEditing);
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  Future<void> _renameAccountDialog(String category, String oldName) async {
    final textController = TextEditingController(text: oldName);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Edit ${_labelForCategory(category)}'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Account Name',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final newName = textController.text.trim();
              if (newName.isNotEmpty && newName != oldName) {
                final accounts = await _storage.getCategoryAccounts();
                final list = List<String>.from(accounts[category] ?? []);
                final idx = list.indexOf(oldName);
                if (idx != -1) {
                  list[idx] = newName;
                  accounts[category] = list;
                  await _storage.saveCategoryAccounts(accounts);
                }
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _loadInitialData(preserveEdits: _isEditing);
              } else {
                if (ctx.mounted) Navigator.of(ctx).pop();
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  String _labelForCategory(String category) {
    if (category == 'Credit Cards') return 'Credit Card';
    if (category == 'Wallets') return 'Wallet';
    if (category == 'Rewards') return 'Reward Account';
    return 'Bank Account';
  }

  void _showCardBillFilterSheet(
    String card, {
    required bool isBilled,
    int? billDay,
  }) {
    final now = DateTime.now();
    DateTime? startDate;
    DateTime? endDate;
    if (billDay != null && billDay >= 1 && billDay <= 31) {
      final clampedThisMonth = billDay.clamp(1, DateUtils.getDaysInMonth(now.year, now.month));
      final candidate = DateTime(now.year, now.month, clampedThisMonth);
      final cycleBoundary = candidate.isAfter(now)
          ? DateTime(now.year, now.month - 1, billDay.clamp(1, DateUtils.getDaysInMonth(now.year, now.month - 1)))
          : candidate;
      if (isBilled) {
        final prevMonth = DateTime(cycleBoundary.year, cycleBoundary.month - 1, 1);
        startDate = DateTime(
          prevMonth.year,
          prevMonth.month,
          billDay.clamp(1, DateUtils.getDaysInMonth(prevMonth.year, prevMonth.month)),
        ).add(const Duration(days: 1));
        endDate = cycleBoundary;
      } else {
        startDate = cycleBoundary.add(const Duration(days: 1));
        endDate = DateTime(now.year, now.month, now.day);
      }
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'History'),
        builder: (_) => TransactionHistoryScreen(
          initialAccountFilter: card,
          initialPaymentTypeFilter: 'Credit',
          initialStartDate: startDate,
          initialEndDate: endDate,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final primaryColor = isDark ? colors.purpleAccent : colors.heroGradStart;
    final cardBg = colors.cardBg;
    final textPrimary = colors.textPrimary;
    final textSecondary = colors.textSecondary;
    final borderColor = colors.inputBorder;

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
          title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isEditing
                  ? (widget.isInitialSetup ? 'Initial Balances Setup' : 'Edit Balances & Limits')
                  : 'Balances & Limits',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            Text(
              _isEditing
                  ? 'Set baseline opening balances & limits'
                  : 'Available balances & limits overview',
              style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : Colors.black54),
            ),
          ],
        ),
        actions: [
          if (_isEditing) ...[
            if (_config.isConfigured)
              TextButton(
                onPressed: _cancelEdit,
                child: Text('Cancel', style: TextStyle(color: textSecondary, fontWeight: FontWeight.w600)),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: TextButton.icon(
                onPressed: _isSaving ? null : _saveBalances,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Save', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ] else ...[
            IconButton(
              icon: Icon(Icons.insights_rounded, color: primaryColor),
              tooltip: 'Financial Health & Liquidity',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const FinancialHealthDashboardScreen()),
                );
              },
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: TextButton.icon(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  setState(() => _isEditing = true);
                },
                icon: Icon(Icons.edit_rounded, size: 18, color: primaryColor),
                label: Text('Edit', style: TextStyle(fontWeight: FontWeight.bold, color: primaryColor)),
              ),
            ),
          ],
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: primaryColor,
          unselectedLabelColor: textSecondary,
          indicatorColor: primaryColor,
          indicatorWeight: 3,
          tabs: const [
            Tab(icon: Icon(Icons.account_balance_rounded, size: 20), text: 'Bank Accounts'),
            Tab(icon: Icon(Icons.credit_card_rounded, size: 20), text: 'Credit Cards'),
            Tab(icon: Icon(Icons.payments_rounded, size: 20), text: 'Cash In Hand'),
            Tab(icon: Icon(Icons.account_balance_wallet_rounded, size: 20), text: 'Wallets'),
            Tab(icon: Icon(Icons.stars_rounded, size: 20), text: 'Rewards'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (widget.isInitialSetup && _isEditing)
                  Container(
                    margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline_rounded, color: primaryColor, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Enter your opening bank balances, credit card limits, cash in hand, wallet balances, and rewards to enable live balance and running balance calculations.',
                            style: TextStyle(fontSize: 12.5, color: textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_activeTabIndex != 2)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                    child: TextField(
                      controller: _searchController,
                      onChanged: (val) => setState(() => _searchQuery = val),
                      decoration: InputDecoration(
                        hintText: 'Search accounts...',
                        prefixIcon: Icon(Icons.search_rounded, size: 20, color: textSecondary),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: Icon(Icons.close_rounded, size: 18, color: textSecondary),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.white.withValues(alpha: 0.78),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: borderColor),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: borderColor),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: primaryColor, width: 1.4),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _isEditing
                          ? _buildBankEditTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor)
                          : _buildBankViewTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor),
                      _isEditing
                          ? _buildCreditCardEditTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor)
                          : _buildCreditCardViewTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor),
                      _isEditing
                          ? _buildCashEditTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor)
                          : _buildCashViewTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor),
                      _isEditing
                          ? _buildWalletsEditTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor)
                          : _buildWalletsViewTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor),
                      _isEditing
                          ? _buildRewardsEditTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor)
                          : _buildRewardsViewTab(cardBg, textPrimary, textSecondary, borderColor, isDark, primaryColor),
                    ],
                  ),
                ),
                if (MediaQuery.of(context).viewInsets.bottom <= 80)
                  _buildBottomBar(primaryColor, isDark),
              ],
            ),
      ),
    );
  }

  List<String> _filterAccounts(List<String> items) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items.where((name) => name.toLowerCase().contains(q)).toList();
  }

  Widget _buildNoSearchResultsCard(Color cardBg, Color borderColor, Color textSecondary) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Center(
        child: Text(
          'No accounts matching "$_searchQuery"',
          style: TextStyle(color: textSecondary, fontSize: 13),
        ),
      ),
    );
  }

  // ==========================================
  // TAB 1: BANK ACCOUNTS - VIEW MODE
  // ==========================================
  void _openAccountHistory(String accountName) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'History'),
        builder: (_) => TransactionHistoryScreen(initialAccountFilter: accountName),
      ),
    );
  }

  Widget _buildBankViewTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final bankList = _bankControllers.keys.toList();

    double totalAvailable = 0.0;
    double totalOpening = 0.0;
    for (final acc in bankList) {
      final live = _liveSummary?.bankBalances[acc] ?? (_config.bankOpeningBalances[acc] ?? 0.0);
      final opening = _config.bankOpeningBalances[acc] ?? 0.0;
      totalAvailable += live;
      totalOpening += opening;
    }
    final totalDiff = totalAvailable - totalOpening;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: glassTileDecoration(
              context,
              borderRadius: BorderRadius.circular(18),
              borderColor: isDark
                  ? const Color(0xFF059669).withValues(alpha: 0.45)
                  : const Color(0xFF10B981).withValues(alpha: 0.35),
              gradientColors: isDark
                  ? [
                      const Color(0xCC064E3B),
                      const Color(0xBF0F172A),
                    ]
                  : [
                      const Color(0xEAECFDF5),
                      const Color(0xE0E0F2FE),
                    ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.account_balance_rounded, color: Color(0xFF059669), size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TOTAL AVAILABLE IN BANKS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                          color: isDark ? const Color(0xFF34D399) : const Color(0xFF065F46),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '₹${IndianCurrency.format(totalAvailable)}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            '${bankList.length} accounts • Opening: ₹${IndianCurrency.format(totalOpening)}',
                            style: TextStyle(fontSize: 11.5, color: textSecondary),
                          ),
                          if (totalDiff != 0) ...[
                            const SizedBox(width: 6),
                            Icon(
                              totalDiff > 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                              size: 14,
                              color: totalDiff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${totalDiff > 0 ? "+" : "-"}₹${IndianCurrency.format(totalDiff.abs())}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: totalDiff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadInitialData,
            child: ListView(
              padding: EdgeInsets.fromLTRB(14, 14, 14, 24 + widget.bottomContentPadding),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Bank Accounts (${bankList.length})',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
              ),
              Text(
                'Pull to refresh ⟳',
                style: TextStyle(fontSize: 11.5, color: textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (bankList.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.account_balance_outlined, size: 36, color: textSecondary),
                    const SizedBox(height: 8),
                    Text('No bank accounts configured yet', style: TextStyle(color: textSecondary)),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _isEditing = true),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Add Accounts in Edit Mode'),
                    ),
                  ],
                ),
              ),
            )
          else if (_filterAccounts(bankList).isEmpty)
            _buildNoSearchResultsCard(cardBg, borderColor, textSecondary)
          else
            ..._filterAccounts(bankList).map((acc) {
              final liveBal = _liveSummary?.bankBalances[acc] ?? (_config.bankOpeningBalances[acc] ?? 0.0);
              final openingBal = _config.bankOpeningBalances[acc] ?? 0.0;
              final diff = liveBal - openingBal;

              return GestureDetector(
                onTap: () => _openAccountHistory(acc),
                child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor, width: 1.1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.03),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.account_balance_rounded, color: Color(0xFF059669), size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            acc,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: textPrimary),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Text(
                                'Opening: ₹${IndianCurrency.format(openingBal)}',
                                style: TextStyle(fontSize: 12, color: textSecondary),
                              ),
                              if (diff != 0) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '(${diff > 0 ? "+" : "-"}₹${IndianCurrency.format(diff.abs())})',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: diff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '₹${IndianCurrency.format(liveBal)}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: liveBal >= 0
                                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF047857))
                                : const Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                      tooltip: 'Remove $acc',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeAccountDialog('Bank Accounts', acc),
                    ),
                  ],
                ),
                ),
              );
            }),
        ],
      ),
    ),
    ),
    ],
    );
  }

  // ==========================================
  // TAB 1: BANK ACCOUNTS - EDIT MODE
  // ==========================================
  Widget _buildBankEditTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final bankList = _bankControllers.keys.toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(14, 12, 14, 24 + widget.bottomContentPadding),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Savings & Current Accounts (${bankList.length})',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
            ),
            TextButton.icon(
              onPressed: () => _addNewAccountDialog('Bank Accounts'),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Account', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (bankList.isNotEmpty && _filterAccounts(bankList).isEmpty)
          _buildNoSearchResultsCard(cardBg, borderColor, textSecondary)
        else
          ..._filterAccounts(bankList).map((acc) {
            final liveBal = _liveSummary?.bankBalances[acc];
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor, width: 1.1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.account_balance_rounded, color: Color(0xFF059669), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        acc,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
                      ),
                    ),
                    if (liveBal != null && _config.isConfigured)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          '₹${IndianCurrency.format(liveBal)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19, color: Color(0xFF3B82F6)),
                      tooltip: 'Edit Account',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _renameAccountDialog('Bank Accounts', acc),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                      tooltip: 'Remove Account',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeAccountDialog('Bank Accounts', acc),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: TextField(
                          controller: _bankControllers[acc],
                          readOnly: true,
                          onTap: () => CalculatorKeyboardSheet.openForController(
                            context,
                            _bankControllers[acc]!,
                            onApplied: () => setState(() {}),
                          ),
                          decoration: InputDecoration(
                            labelText: 'Opening Balance (₹)',
                            hintText: '0.00',
                            prefixIcon: const Icon(Icons.currency_rupee_rounded, size: 18),
                            suffixIcon: const Icon(Icons.calculate_outlined, size: 18),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // ==========================================
  // TAB 2: CREDIT CARDS - VIEW MODE
  // ==========================================
  Widget _buildCreditCardViewTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final ccList = _ccTotalControllers.keys.toList();

    // Deduplicate shared group totals to compute accurate overall credit metrics
    final Set<String> countedGroups = {};
    double totalCreditLimit = 0.0;
    double totalUsedLimit = 0.0;
    double totalAvailableLimit = 0.0;

    for (final card in ccList) {
      final summary = _liveSummary?.creditCardSummaries[card];
      final limitConfig = _config.creditCardLimits[card];

      if (summary != null) {
        if (summary.isShared && summary.sharedGroupName != null && summary.sharedGroupName!.trim().isNotEmpty) {
          final groupKey = summary.sharedGroupName!.trim().toLowerCase();
          if (!countedGroups.contains(groupKey)) {
            countedGroups.add(groupKey);
            totalCreditLimit += summary.groupTotalLimit ?? summary.totalLimit;
            totalUsedLimit += summary.groupTotalUsed ?? summary.usedLimit;
            totalAvailableLimit += summary.availableLimit;
          }
        } else {
          totalCreditLimit += summary.totalLimit;
          totalUsedLimit += summary.usedLimit;
          totalAvailableLimit += summary.availableLimit;
        }
      } else if (limitConfig != null) {
        if (limitConfig.isShared && limitConfig.sharedGroupName != null && limitConfig.sharedGroupName!.trim().isNotEmpty) {
          final groupKey = limitConfig.sharedGroupName!.trim().toLowerCase();
          if (!countedGroups.contains(groupKey)) {
            countedGroups.add(groupKey);
            final gLimit = limitConfig.groupTotalLimit ?? limitConfig.totalLimit;
            totalCreditLimit += gLimit;
            totalUsedLimit += limitConfig.initialUsedAmount;
            totalAvailableLimit += (gLimit - limitConfig.initialUsedAmount).clamp(0.0, double.infinity);
          }
        } else {
          totalCreditLimit += limitConfig.totalLimit;
          totalUsedLimit += limitConfig.initialUsedAmount;
          totalAvailableLimit += (limitConfig.totalLimit - limitConfig.initialUsedAmount).clamp(0.0, double.infinity);
        }
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: GlassContainer(
            padding: const EdgeInsets.all(16),
            borderRadius: BorderRadius.circular(20),
            borderColor: isDark ? const Color(0xFF4F46E5).withValues(alpha: 0.45) : const Color(0xFFC7D2FE),
            gradientColors: isDark
                ? [const Color(0xFF312E81).withValues(alpha: 0.55), const Color(0xFF1E1B4B).withValues(alpha: 0.4)]
                : [const Color(0xFFEEF2FF), const Color(0xFFE0E7FF).withValues(alpha: 0.7)],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.credit_card_rounded, color: Color(0xFF4F46E5), size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TOTAL CREDIT CARDS LIMIT',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5,
                              color: isDark ? const Color(0xFFA5B4FC) : const Color(0xFF3730A3),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '₹${IndianCurrency.format(totalCreditLimit)}',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : const Color(0xFF1E1B4B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: (totalCreditLimit > 0 && (totalUsedLimit / totalCreditLimit) > 0.5
                                ? const Color(0xFFEF4444)
                                : const Color(0xFF4F46E5))
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        totalCreditLimit > 0
                            ? '${((totalUsedLimit / totalCreditLimit) * 100).toStringAsFixed(0)}% Used'
                            : '0% Used',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: totalCreditLimit > 0 && (totalUsedLimit / totalCreditLimit) > 0.5
                              ? const Color(0xFFEF4444)
                              : (isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    value: totalCreditLimit > 0
                        ? (totalUsedLimit / totalCreditLimit).clamp(0.0, 1.0)
                        : 0.0,
                    backgroundColor: (isDark ? Colors.white : const Color(0xFF4F46E5)).withValues(alpha: 0.12),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      totalCreditLimit > 0 && (totalUsedLimit / totalCreditLimit) > 0.5
                          ? const Color(0xFFEF4444)
                          : (totalCreditLimit > 0 && (totalUsedLimit / totalCreditLimit) > 0.3
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF10B981)),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'AVAILABLE LIMIT',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '₹${IndianCurrency.format(totalAvailableLimit)}',
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF059669),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'USED / OUTSTANDING',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '₹${IndianCurrency.format(totalUsedLimit)}',
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if ((_liveSummary?.totalUnbilledEmiPrincipal ?? 0.0) > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF5C38).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFF5C38).withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.pie_chart_outline_rounded, size: 15, color: Color(0xFFFF5C38)),
                            SizedBox(width: 7),
                            Text(
                              'Unbilled Active EMIs',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFFFF5C38)),
                            ),
                          ],
                        ),
                        Text(
                          '₹${IndianCurrency.format(_liveSummary!.totalUnbilledEmiPrincipal)}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFFFF5C38)),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadInitialData,
            child: ListView(
              padding: EdgeInsets.fromLTRB(14, 14, 14, 24 + widget.bottomContentPadding),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Credit Cards (${ccList.length})',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
              ),
              Text(
                'Pull to refresh ⟳',
                style: TextStyle(fontSize: 11.5, color: textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Best Card to Use Today Optimizer Banner
          if (_liveSummary != null && ccList.isNotEmpty)
            () {
              final candidates = ccList
                  .map((c) => _liveSummary!.creditCardSummaries[c])
                  .whereType<LiveCreditCardSummary>()
                  .where((s) => s.interestFreeDays != null && s.availableLimit > 0)
                  .toList();
              if (candidates.isEmpty) return const SizedBox.shrink();
              candidates.sort((a, b) {
                final aLowUtil = a.totalLimit > 0 ? (a.usedLimit / a.totalLimit) < 0.5 : true;
                final bLowUtil = b.totalLimit > 0 ? (b.usedLimit / b.totalLimit) < 0.5 : true;
                if (aLowUtil != bLowUtil) return aLowUtil ? -1 : 1;
                return (b.interestFreeDays ?? 0).compareTo(a.interestFreeDays ?? 0);
              });
              final best = candidates.first;
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark
                        ? [const Color(0xFF1E1B4B), const Color(0xFF312E81)]
                        : [const Color(0xFFEEF2FF), const Color(0xFFE0E7FF)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF6366F1), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'BEST CARD TO SWIPE TODAY',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4338CA),
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${best.cardName} · ${best.interestFreeDays}d interest-free',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: textPrimary,
                            ),
                          ),
                          Text(
                            'Avail: ₹${IndianCurrency.format(best.availableLimit)} · Bill Day ${best.billDay}',
                            style: TextStyle(fontSize: 11, color: textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }(),

          if (ccList.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.credit_card_off_rounded, size: 36, color: textSecondary),
                    const SizedBox(height: 8),
                    Text('No credit cards configured yet', style: TextStyle(color: textSecondary)),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _isEditing = true),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Add Cards in Edit Mode'),
                    ),
                  ],
                ),
              ),
            )
          else if (_filterAccounts(ccList).isEmpty)
            _buildNoSearchResultsCard(cardBg, borderColor, textSecondary)
          else
            ..._filterAccounts(ccList).map((card) {
              final liveSummary = _liveSummary?.creditCardSummaries[card];
              final configLimit = _config.creditCardLimits[card];

              final isShared = liveSummary?.isShared ?? (configLimit?.isShared ?? false);
              final sharedGroup = liveSummary?.sharedGroupName ?? configLimit?.sharedGroupName;

              final totalLimit = isShared
                  ? (liveSummary?.groupTotalLimit ?? configLimit?.groupTotalLimit ?? configLimit?.totalLimit ?? 0.0)
                  : (liveSummary?.totalLimit ?? configLimit?.totalLimit ?? 0.0);

              final usedLimit = isShared
                  ? (liveSummary?.groupTotalUsed ?? configLimit?.initialUsedAmount ?? 0.0)
                  : (liveSummary?.usedLimit ?? configLimit?.initialUsedAmount ?? 0.0);
              final individualUsedLimit = liveSummary?.usedLimit ?? configLimit?.initialUsedAmount ?? 0.0;

              final available = liveSummary?.availableLimit ?? (totalLimit - usedLimit).clamp(0.0, double.infinity);
              final utilization = totalLimit > 0 ? (usedLimit / totalLimit).clamp(0.0, 1.0) : 0.0;

              final billDay = liveSummary?.billDay ?? configLimit?.billDay;
              final dueDay = liveSummary?.dueDay ?? configLimit?.dueDay;
              final nextDue = liveSummary?.nextDueDate;
              final dueBill = liveSummary?.dueBill;

              return GestureDetector(
                onTap: () => _openAccountHistory(card),
                child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor, width: 1.1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.03),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Row: Card Title & Available Badge
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.credit_card_rounded, color: Color(0xFF4F46E5), size: 18),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            card,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: textPrimary),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text(
                                'AVAILABLE',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF059669),
                                ),
                              ),
                              Text(
                                '₹${IndianCurrency.format(available)}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF059669),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                          tooltip: 'Remove $card',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _removeAccountDialog('Credit Cards', card),
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // Utilization Progress Bar
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: utilization,
                        minHeight: 6,
                        backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          utilization > 0.8
                              ? const Color(0xFFEF4444)
                              : (utilization > 0.4 ? const Color(0xFFF59E0B) : const Color(0xFF10B981)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Limits row: Total Limit & Used Limit
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${isShared ? "Group Limit: " : "Limit: "}₹${IndianCurrency.format(totalLimit)}',
                          style: TextStyle(fontSize: 12, color: textSecondary, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${isShared ? "Group Used: " : "Used: "}₹${IndianCurrency.format(usedLimit)} (${(utilization * 100).toStringAsFixed(1)}%)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: utilization > 0.8
                                ? const Color(0xFFEF4444)
                                : (isDark ? Colors.white70 : const Color(0xFF475569)),
                          ),
                        ),
                      ],
                    ),
                    if (isShared) ...[
                      const SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'This Card Used',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            '₹${IndianCurrency.format(individualUsedLimit)}${totalLimit > 0 ? ' (${((individualUsedLimit / totalLimit) * 100).clamp(0.0, 100.0).toStringAsFixed(1)}%)' : ''}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF6366F1),
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Billed vs Unbilled vs Blocked EMI Split & Interest-Free Days
                    if (liveSummary != null &&
                        (individualUsedLimit > 0.01 || liveSummary.interestFreeDays != null)) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (liveSummary.billedDueAmount > 0.01)
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _showCardBillFilterSheet(card, isBilled: true, billDay: billDay),
                              child: _buildCardSplitPill(
                                'Billed: ₹${IndianCurrency.format(liveSummary.billedDueAmount)}',
                                const Color(0xFFEF4444),
                              ),
                            ),
                          if (liveSummary.unbilledSpendAmount > 0.01)
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _showCardBillFilterSheet(card, isBilled: false, billDay: billDay),
                              child: _buildCardSplitPill(
                                'Unbilled: ₹${IndianCurrency.format(liveSummary.unbilledSpendAmount)}',
                                const Color(0xFFF59E0B),
                              ),
                            ),
                          if (liveSummary.blockedEmiPrincipal > 0.01)
                            _buildCardSplitPill(
                              'EMI: ₹${IndianCurrency.format(liveSummary.blockedEmiPrincipal)}',
                              const Color(0xFF6366F1),
                            ),
                          if (liveSummary.interestFreeDays != null)
                            _buildCardSplitPill(
                              '${liveSummary.interestFreeDays}d interest-free',
                              const Color(0xFF10B981),
                            ),
                        ],
                      ),
                    ],

                    // Billing & Due Cycle Info
                    if (billDay != null || dueDay != null || nextDue != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A).withValues(alpha: 0.6) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.calendar_month_rounded, size: 14, color: textSecondary),
                            const SizedBox(width: 6),
                            if (billDay != null)
                              Text('Bill: ${billDay}th  •  ', style: TextStyle(fontSize: 11.5, color: textSecondary)),
                            if (dueDay != null)
                              Text('Due: ${dueDay}th', style: TextStyle(fontSize: 11.5, color: textSecondary)),
                            const Spacer(),
                            if (nextDue != null)
                              Text(
                                'Next Due: ${DateFormat('dd MMM').format(nextDue)}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: primaryColor,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (dueBill != null) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Bill Due: ₹${IndianCurrency.format(dueBill.remainingDue)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFEF4444),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () async {
                                  await _storage.markCreditCardBillPaid(card, dueBill.cycleKey);
                                  await _loadInitialData(preserveEdits: _isEditing);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Mark Paid',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF059669),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  QuickNavController.instance.openEntryWithDraft(
                                    EntryDraft(
                                      isSelfTransfer: true,
                                      toAccount: card,
                                      toPaymentType: 'Credit',
                                      amount: dueBill.remainingDue,
                                      narration: 'Cleared Card Bill',
                                      returnToScreen: 'Balances',
                                      returnToTabIndex: 1,
                                    ),
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: primaryColor.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Pay Bill →',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: primaryColor,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ] else if (liveSummary?.isManuallyPaid == true) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Bill Marked Paid',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF059669),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () async {
                              await _storage.markCreditCardBillUnpaid(card);
                              await _loadInitialData(preserveEdits: _isEditing);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'Mark Unpaid',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFD97706),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Active Due Bill Notification Alert
                    if (dueBill != null && dueBill.remainingDue > 0.01) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: (dueBill.isOverdue || dueBill.isDueToday)
                              ? const Color(0xFFEF4444).withValues(alpha: 0.12)
                              : const Color(0xFFF59E0B).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: (dueBill.isOverdue || dueBill.isDueToday)
                                ? const Color(0xFFEF4444).withValues(alpha: 0.4)
                                : const Color(0xFFF59E0B).withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              (dueBill.isOverdue || dueBill.isDueToday)
                                  ? Icons.warning_amber_rounded
                                  : Icons.notifications_active_rounded,
                              size: 16,
                              color: (dueBill.isOverdue || dueBill.isDueToday)
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFFD97706),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        dueBill.isOverdue
                                            ? 'BILL OVERDUE'
                                            : (dueBill.isDueToday ? 'BILL DUE TODAY' : 'BILL DUE SOON'),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: (dueBill.isOverdue || dueBill.isDueToday)
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFFD97706),
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        'Due: ₹${IndianCurrency.format(dueBill.remainingDue)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: (dueBill.isOverdue || dueBill.isDueToday)
                                              ? const Color(0xFFDC2626)
                                              : const Color(0xFFD97706),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Billed: ₹${IndianCurrency.format(dueBill.billedAmount)} | Paid: ₹${IndianCurrency.format(dueBill.paidAmount)}',
                                    style: TextStyle(fontSize: 11, color: textSecondary),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Milestone & Fee-Waiver Tracker
                    if (liveSummary != null && liveSummary.hasMilestone) ...[
                      const SizedBox(height: 8),
                      _buildMilestoneTrackerBanner(liveSummary, isDark, textPrimary, textSecondary),
                    ],

                    // Active EMIs Info Banner on Individual Card
                    if (liveSummary != null && liveSummary.unbilledEmiPrincipal > 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF5C38).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFFFF5C38).withValues(alpha: 0.3),
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF5C38).withValues(alpha: 0.15),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.pie_chart_rounded, size: 14, color: Color(0xFFFF5C38)),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        'ACTIVE EMIs (${liveSummary.activeEmiPlansCount})',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFFF5C38),
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        'Unbilled: ₹${IndianCurrency.format(liveSummary.unbilledEmiPrincipal)}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFFF5C38),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (liveSummary.nextEmiDueDate != null && liveSummary.nextEmiAmount != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'Next EMI: ₹${IndianCurrency.format(liveSummary.nextEmiAmount!)} due ${DateFormat('dd MMM').format(liveSummary.nextEmiDueDate!)}',
                                      style: TextStyle(fontSize: 11, color: textSecondary),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const EmiManagerScreen()),
                                );
                              },
                              borderRadius: BorderRadius.circular(6),
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(Icons.arrow_forward_ios_rounded, size: 12, color: Color(0xFFFF5C38)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                ),
              );
            }),
        ],
      ),
    ),
    ),
    ],
    );
  }

  // ==========================================
  // TAB 2: CREDIT CARDS - EDIT MODE
  // ==========================================
  Widget _buildCreditCardEditTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final ccList = _ccTotalControllers.keys.toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(14, 12, 14, 24 + widget.bottomContentPadding),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Credit Cards (${ccList.length})',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
            ),
            TextButton.icon(
              onPressed: () => _addNewAccountDialog('Credit Cards'),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Card', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (ccList.isNotEmpty && _filterAccounts(ccList).isEmpty)
          _buildNoSearchResultsCard(cardBg, borderColor, textSecondary)
        else
          ..._filterAccounts(ccList).map((card) {
            final liveSummary = _liveSummary?.creditCardSummaries[card];
          final isShared = _ccIsShared[card] ?? false;
          final currentTotal = double.tryParse(_ccTotalControllers[card]?.text.trim() ?? '') ?? 0.0;
          final currentUsed = double.tryParse(_ccUsedControllers[card]?.text.trim() ?? '') ?? 0.0;
          final available = liveSummary?.availableLimit ?? (currentTotal - currentUsed).clamp(0.0, double.infinity);

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor, width: 1.1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Card Header Row
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.credit_card_rounded, color: Color(0xFF4F46E5), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        card,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                      ),
                      child: Text(
                        'Available: ₹${IndianCurrency.format(available)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19, color: Color(0xFF3B82F6)),
                      tooltip: 'Edit Card',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _renameAccountDialog('Credit Cards', card),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                      tooltip: 'Remove Card',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeAccountDialog('Credit Cards', card),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Limit Mode Selector: Compact Segmented Pill (Standalone / Shared - Item #6)
                Row(
                  children: [
                    Text('Limit Mode:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: textSecondary)),
                    const SizedBox(width: 8),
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
                            onTap: () => setState(() => _ccIsShared[card] = false),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: !isShared ? const Color(0xFF6366F1) : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Standalone',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: !isShared ? Colors.white : textSecondary,
                                ),
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              setState(() {
                                _ccIsShared[card] = true;
                                if (_ccGroupControllers[card]?.text.isEmpty ?? true) {
                                  final parts = card.split(' ');
                                  _ccGroupControllers[card]?.text =
                                      parts.isNotEmpty ? '${parts.first} Bank Cards' : 'Shared Cards';
                                }
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isShared ? const Color(0xFF6366F1) : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Shared',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: isShared ? Colors.white : textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                if (isShared) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 44,
                    child: TextField(
                      controller: _ccGroupControllers[card],
                      decoration: InputDecoration(
                        labelText: 'Shared Group Name',
                        hintText: 'e.g. Axis Bank Cards',
                        prefixIcon: const Icon(Icons.group_work_rounded, size: 18),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],

                const SizedBox(height: 10),

                // Total Limit and Used Limit Inputs
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: TextField(
                          controller: _ccTotalControllers[card],
                          readOnly: true,
                          onTap: () => CalculatorKeyboardSheet.openForController(
                            context,
                            _ccTotalControllers[card]!,
                            onApplied: () => setState(() {}),
                          ),
                          decoration: InputDecoration(
                            labelText: isShared ? 'Group Total Limit (₹)' : 'Total Limit (₹)',
                            hintText: 'e.g. 150000',
                            prefixIcon: const Icon(Icons.credit_score_rounded, size: 18),
                            suffixIcon: const Icon(Icons.calculate_outlined, size: 18),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: TextField(
                          controller: _ccUsedControllers[card],
                          readOnly: true,
                          onTap: () => CalculatorKeyboardSheet.openForController(
                            context,
                            _ccUsedControllers[card]!,
                            onApplied: () => setState(() {}),
                          ),
                          decoration: InputDecoration(
                            labelText: 'Initial Used (₹)',
                            hintText: 'e.g. 15000',
                            prefixIcon: const Icon(Icons.money_off_rounded, size: 18),
                            suffixIcon: const Icon(Icons.calculate_outlined, size: 18),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Bill Day & Due Day Inputs (1-31 validated - Item #1)
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: TextField(
                          controller: _ccBillDayControllers[card],
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            _DayOfMonthInputFormatter(),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Bill Day (1-31)',
                            hintText: 'e.g. 15',
                            prefixIcon: const Icon(Icons.calendar_month_rounded, size: 17),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: TextField(
                          controller: _ccDueDayControllers[card],
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            _DayOfMonthInputFormatter(),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Due Day (1-31)',
                            hintText: 'e.g. 2',
                            prefixIcon: const Icon(Icons.event_available_rounded, size: 17),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // Due Cycle Info preview if configured
                if (liveSummary?.nextDueDate != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.schedule_rounded, size: 13, color: textSecondary),
                      const SizedBox(width: 4),
                      Text(
                        'Next Due: ${DateFormat('dd MMM yyyy').format(liveSummary!.nextDueDate!)}'
                        '${liveSummary.dueBill?.isDueToday == true ? " • DUE TODAY ⚠️" : ""}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: liveSummary.dueBill?.isDueToday == true ? const Color(0xFFEF4444) : textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 12),
                _buildMilestoneEditSection(card, isDark, textPrimary, textSecondary),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildMilestoneTrackerBanner(
    LiveCreditCardSummary summary,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final achieved = summary.isMilestoneAchieved;
    final accent = achieved ? const Color(0xFF10B981) : const Color(0xFF6366F1);
    final title = (summary.milestoneTitle != null && summary.milestoneTitle!.trim().isNotEmpty)
        ? summary.milestoneTitle!.trim()
        : (summary.milestonePeriod == 'quarterly' ? 'Quarterly Milestone' : 'Annual Fee Waiver');
    final daysLeft = summary.milestoneDaysRemaining;
    final pct = (summary.milestoneProgress * 100).toStringAsFixed(0);
    final periodLabel = summary.milestonePeriodStart != null && summary.milestonePeriodEnd != null
        ? '${DateFormat('dd MMM yy').format(summary.milestonePeriodStart!)} – ${DateFormat('dd MMM yy').format(summary.milestonePeriodEnd!)}'
        : '';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                achieved ? Icons.verified_rounded : Icons.emoji_events_rounded,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  achieved
                      ? 'UNLOCKED'
                      : (daysLeft != null ? '${daysLeft}d left' : '$pct%'),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: summary.milestoneProgress,
              minHeight: 6,
              backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(accent),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Spent: ₹${IndianCurrency.formatSmart(summary.milestoneCurrentSpend)} / ₹${IndianCurrency.formatSmart(summary.milestoneTargetAmount ?? 0)} ($pct%)',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textPrimary),
              ),
              Text(
                achieved
                    ? 'Target Met!'
                    : 'Need ₹${IndianCurrency.formatSmart(summary.milestoneRemaining)}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
          if (periodLabel.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Cycle: $periodLabel',
              style: TextStyle(fontSize: 10, color: textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMilestoneEditSection(
    String card,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final period = _ccMilestonePeriod[card] ?? 'none';
    final isEnabled = period != 'none';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_rounded, size: 16, color: Color(0xFF6366F1)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Milestone & Fee-Waiver Tracker',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                for (final opt in const [
                  ('none', 'Off'),
                  ('annual', 'Annual'),
                  ('quarterly', 'Quarterly'),
                ])
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _ccMilestonePeriod[card] = opt.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: period == opt.$1 ? const Color(0xFF6366F1) : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: period == opt.$1 ? Colors.white : textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (isEnabled) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 44,
              child: TextField(
                controller: _ccMilestoneTitleControllers[card],
                decoration: InputDecoration(
                  labelText: 'Milestone Name',
                  hintText: period == 'quarterly' ? 'e.g. Quarterly Bonus' : 'e.g. Annual Fee Waiver',
                  prefixIcon: const Icon(Icons.label_outline_rounded, size: 17),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: TextField(
                      controller: _ccMilestoneTargetControllers[card],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Target Spend (₹)',
                        hintText: 'e.g. 150000',
                        prefixIcon: const Icon(Icons.flag_rounded, size: 17),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        isDense: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: TextField(
                      controller: _ccMilestoneInitialSpendControllers[card],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Prior Spend (₹)',
                        hintText: '0',
                        prefixIcon: const Icon(Icons.history_rounded, size: 17),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        isDense: true,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: TextField(
                      controller: _ccMilestoneResetMonthControllers[card],
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        _MonthInputFormatter(),
                      ],
                      onChanged: (val) {
                        final month = int.tryParse(val.trim());
                        if (month == null) return;
                        final maxDay = _maxDaysForMonth(month);
                        final dayCtrl = _ccMilestoneResetDayControllers[card];
                        final currentDay = int.tryParse(dayCtrl?.text.trim() ?? '');
                        if (dayCtrl != null && currentDay != null && currentDay > maxDay) {
                          dayCtrl.text = maxDay.toString();
                          dayCtrl.selection = TextSelection.fromPosition(
                            TextPosition(offset: dayCtrl.text.length),
                          );
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Reset Month (1-12)',
                        hintText: '1',
                        prefixIcon: const Icon(Icons.date_range_rounded, size: 17),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        isDense: true,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: TextField(
                      controller: _ccMilestoneResetDayControllers[card],
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        _DayOfMonthInputFormatter(
                          maxDayProvider: () {
                            final month = int.tryParse(
                              _ccMilestoneResetMonthControllers[card]?.text.trim() ?? '',
                            );
                            return _maxDaysForMonth(month ?? 1);
                          },
                        ),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Reset Day (1-31)',
                        hintText: '1',
                        prefixIcon: const Icon(Icons.today_rounded, size: 17),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        isDense: true,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // TAB 3: CASH IN HAND - VIEW MODE
  // ==========================================
  Widget _buildCashViewTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final liveCash = _liveSummary?.totalCashInHand ?? _config.totalCashInHand;
    final openingCash = _config.totalCashInHand;
    final diff = liveCash - openingCash;

    return RefreshIndicator(
      onRefresh: _loadInitialData,
      child: ListView(
        padding: EdgeInsets.fromLTRB(14, 12, 14, 24 + widget.bottomContentPadding),
        children: [
          // Total Cash Header Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF064E3B).withValues(alpha: 0.3) : const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? const Color(0xFF059669).withValues(alpha: 0.4) : const Color(0xFFA7F3D0),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.payments_rounded, color: Color(0xFF059669), size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TOTAL CASH IN HAND',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                          color: isDark ? const Color(0xFF34D399) : const Color(0xFF065F46),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '₹${IndianCurrency.format(liveCash)}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            'Opening: ₹${IndianCurrency.format(openingCash)}',
                            style: TextStyle(fontSize: 11.5, color: textSecondary),
                          ),
                          if (diff != 0) ...[
                            const SizedBox(width: 6),
                            Icon(
                              diff > 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                              size: 14,
                              color: diff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${diff > 0 ? "+" : "-"}₹${IndianCurrency.format(diff.abs())}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: diff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Cash Denominations (3 × 3 Grid)',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: textSecondary),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Pull to refresh ⟳',
                style: TextStyle(fontSize: 11.5, color: textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),

          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 1.7,
            ),
            itemCount: PaymentBreakdown.supportedDenominations.length,
            itemBuilder: (context, idx) {
              final denom = PaymentBreakdown.supportedDenominations[idx];
              final count = _liveSummary?.cashDenominations[denom] ?? (_config.cashOpeningDenominations[denom] ?? 0);
              final subtotal = denom * count;
              final hasValue = count > 0;

              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: isDark
                      ? (hasValue ? const Color(0xFF1E284A) : const Color(0xFF1B2042))
                      : (hasValue ? const Color(0xFFF0FDF4) : Colors.white),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: hasValue
                        ? (isDark ? const Color(0xFF00D2B4) : const Color(0xFF10B981))
                        : (isDark ? const Color(0xFF282F5A) : const Color(0xFFE2E8F0)),
                    width: hasValue ? 1.4 : 0.9,
                  ),
                  boxShadow: hasValue
                      ? [
                          BoxShadow(
                            color: (isDark ? const Color(0xFF00D2B4) : const Color(0xFF10B981))
                                .withValues(alpha: isDark ? 0.20 : 0.10),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: hasValue
                                ? (isDark
                                    ? const Color(0xFF00D2B4).withValues(alpha: 0.2)
                                    : const Color(0xFF10B981).withValues(alpha: 0.12))
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.06)
                                    : const Color(0xFFF1F5F9)),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '₹$denom',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: hasValue
                                  ? (isDark ? const Color(0xFF00D2B4) : const Color(0xFF059669))
                                  : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '× $count',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: hasValue
                                      ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                      : textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '₹${IndianCurrency.format(subtotal)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: hasValue
                                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
                                : textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _openCashAuditSheet,
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text('Run Cash-Denomination Audit', style: TextStyle(fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
          if (_cashAudits.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Cash Audit & Shortage Logs (${_cashAudits.length})',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: textSecondary),
            ),
            const SizedBox(height: 8),
            ..._cashAudits.take(10).map((audit) {
              final badgeColor = audit.isMatched
                  ? const Color(0xFF10B981)
                  : (audit.isShortage ? const Color(0xFFEF4444) : const Color(0xFFF59E0B));
              final badgeText = audit.isMatched
                  ? 'Matched'
                  : (audit.isShortage
                      ? 'Shortage -₹${IndianCurrency.formatSmart(audit.variance.abs())}'
                      : 'Excess +₹${IndianCurrency.formatSmart(audit.variance.abs())}');
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E2240) : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
                ),
                child: ListTile(
                  dense: true,
                  onTap: () => _openAuditDetailDialog(audit),
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor: badgeColor.withValues(alpha: 0.14),
                    child: Icon(
                      audit.isMatched
                          ? Icons.verified_rounded
                          : (audit.isShortage ? Icons.trending_down_rounded : Icons.trending_up_rounded),
                      size: 16,
                      color: badgeColor,
                    ),
                  ),
                  title: Text(
                    DateFormat('dd MMM yyyy · hh:mm a').format(audit.timestamp),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'Expected ₹${IndianCurrency.formatSmart(audit.expectedTotal)} · Physical ₹${IndianCurrency.formatSmart(audit.physicalTotal)}${audit.note.isNotEmpty ? '\n${audit.note}' : ''}',
                    style: TextStyle(fontSize: 11, color: textSecondary),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: badgeColor),
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // TAB 3: CASH IN HAND - EDIT MODE
  // ==========================================
  Widget _buildCashEditTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final enteredTotal = _calculateCurrentEnteredCashTotal();
    final liveCash = _liveSummary?.totalCashInHand;

    return ListView(
      padding: EdgeInsets.fromLTRB(14, 12, 14, 24 + widget.bottomContentPadding),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF10B981).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3), width: 1.2),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'OPENING CASH IN HAND',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '₹${IndianCurrency.format(enteredTotal)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF047857),
                    ),
                  ),
                ],
              ),
              if (liveCash != null && _config.isConfigured)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      'CURRENT LIVE CASH',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '₹${IndianCurrency.format(liveCash)}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF059669),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Cash Denomination Counts (3 × 3 Matrix)',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: textSecondary),
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.65,
          ),
          itemCount: PaymentBreakdown.supportedDenominations.length,
          itemBuilder: (context, idx) {
            final denom = PaymentBreakdown.supportedDenominations[idx];
            final controller = _cashControllers[denom];
            final count = int.tryParse(controller?.text.trim() ?? '') ?? 0;
            final hasValue = count > 0;

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              decoration: BoxDecoration(
                color: isDark
                    ? (hasValue ? const Color(0xFF1E284A) : const Color(0xFF1B2042))
                    : (hasValue ? const Color(0xFFF0FDF4) : Colors.white),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: hasValue
                        ? (isDark ? const Color(0xFF00D2B4) : const Color(0xFF10B981))
                        : (isDark ? const Color(0xFF282F5A) : const Color(0xFFE2E8F0)),
                  width: hasValue ? 1.3 : 0.9,
                ),
                boxShadow: hasValue
                    ? [
                        BoxShadow(
                          color: (isDark ? const Color(0xFF00D2B4) : const Color(0xFF10B981))
                              .withValues(alpha: isDark ? 0.20 : 0.10),
                          blurRadius: 3,
                          offset: const Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: hasValue
                          ? (isDark
                              ? const Color(0xFF00D2B4).withValues(alpha: 0.2)
                              : const Color(0xFF10B981).withValues(alpha: 0.12))
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFF1F5F9)),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '₹$denom',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: hasValue
                            ? (isDark ? const Color(0xFF00D2B4) : const Color(0xFF059669))
                            : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  SizedBox(
                    height: 22,
                    child: TextField(
                      controller: controller,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
                      ),
                      decoration: InputDecoration(
                        hintText: '0',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (val) {
                        setState(() {});
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

// ==========================================
  // TAB 4: WALLETS - VIEW MODE
  // ==========================================
  Widget _buildWalletsViewTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final walletList = _walletControllers.keys.toList();

    double totalAvailable = 0.0;
    double totalOpening = 0.0;
    for (final acc in walletList) {
      final live = _liveSummary?.walletBalances[acc] ?? (_config.walletOpeningBalances[acc] ?? 0.0);
      final opening = _config.walletOpeningBalances[acc] ?? 0.0;
      totalAvailable += live;
      totalOpening += opening;
    }
    final totalDiff = totalAvailable - totalOpening;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F766E).withValues(alpha: 0.3) : const Color(0xFFF0FDFA),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? const Color(0xFF14B8A6).withValues(alpha: 0.4) : const Color(0xFF99F6E4),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF0D9488), size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TOTAL AVAILABLE IN WALLETS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                          color: isDark ? const Color(0xFF2DD4BF) : const Color(0xFF115E59),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '₹${IndianCurrency.format(totalAvailable)}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            '${walletList.length} wallets • Opening: ₹${IndianCurrency.format(totalOpening)}',
                            style: TextStyle(fontSize: 11.5, color: textSecondary),
                          ),
                          if (totalDiff != 0) ...[
                            const SizedBox(width: 6),
                            Icon(
                              totalDiff > 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                              size: 14,
                              color: totalDiff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${totalDiff > 0 ? "+" : "-"}₹${IndianCurrency.format(totalDiff.abs())}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: totalDiff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadInitialData,
            child: ListView(
              padding: EdgeInsets.fromLTRB(14, 14, 14, 24 + widget.bottomContentPadding),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Digital Wallets (${walletList.length})',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
              ),
              Text(
                'Pull to refresh ⟳',
                style: TextStyle(fontSize: 11.5, color: textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (walletList.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined, size: 36, color: textSecondary),
                    const SizedBox(height: 8),
                    Text('No wallets configured yet', style: TextStyle(color: textSecondary)),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _isEditing = true),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Add Wallets in Edit Mode'),
                    ),
                  ],
                ),
              ),
            )
          else if (_filterAccounts(walletList).isEmpty)
            _buildNoSearchResultsCard(cardBg, borderColor, textSecondary)
          else
            ..._filterAccounts(walletList).map((acc) {
              final liveBal = _liveSummary?.walletBalances[acc] ?? (_config.walletOpeningBalances[acc] ?? 0.0);
              final openingBal = _config.walletOpeningBalances[acc] ?? 0.0;
              final diff = liveBal - openingBal;

              return GestureDetector(
                onTap: () => _openAccountHistory(acc),
                child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor, width: 1.1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.03),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF0D9488), size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            acc,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: textPrimary),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Text(
                                'Opening: ₹${IndianCurrency.format(openingBal)}',
                                style: TextStyle(fontSize: 12, color: textSecondary),
                              ),
                              if (diff != 0) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '(${diff > 0 ? "+" : "-"}₹${IndianCurrency.format(diff.abs())})',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: diff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '₹${IndianCurrency.format(liveBal)}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: liveBal >= 0
                                ? (isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E))
                                : const Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                      tooltip: 'Remove $acc',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeAccountDialog('Wallets', acc),
                    ),
                  ],
                ),
                ),
              );
            }),
        ],
      ),
    ),
    ),
    ],
    );
  }

  // ==========================================
  // TAB 4: WALLETS - EDIT MODE
  // ==========================================
  Widget _buildWalletsEditTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final walletList = _walletControllers.keys.toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(14, 12, 14, 24 + widget.bottomContentPadding),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Digital Wallets (${walletList.length})',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
            ),
            TextButton.icon(
              onPressed: () => _addNewAccountDialog('Wallets'),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Wallet', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (walletList.isNotEmpty && _filterAccounts(walletList).isEmpty)
          _buildNoSearchResultsCard(cardBg, borderColor, textSecondary)
        else
          ..._filterAccounts(walletList).map((acc) {
            final liveBal = _liveSummary?.walletBalances[acc];
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor, width: 1.1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF0D9488), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        acc,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
                      ),
                    ),
                    if (liveBal != null && _config.isConfigured)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          '₹${IndianCurrency.format(liveBal)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0D9488),
                          ),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19, color: Color(0xFF3B82F6)),
                      tooltip: 'Edit Wallet',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _renameAccountDialog('Wallets', acc),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                      tooltip: 'Remove Account',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeAccountDialog('Wallets', acc),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: TextField(
                          controller: _walletControllers[acc],
                          readOnly: true,
                          onTap: () => CalculatorKeyboardSheet.openForController(
                            context,
                            _walletControllers[acc]!,
                            onApplied: () => setState(() {}),
                          ),
                          decoration: InputDecoration(
                            labelText: 'Opening Balance (₹)',
                            hintText: '0.00',
                            prefixIcon: const Icon(Icons.currency_rupee_rounded, size: 18),
                            suffixIcon: const Icon(Icons.calculate_outlined, size: 18),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

// ==========================================
  // TAB 5: REWARDS - VIEW MODE
  // ==========================================
  Widget _buildRewardsViewTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final rewardList = _rewardControllers.keys.toList();

    double totalAvailable = 0.0;
    double totalOpening = 0.0;
    for (final acc in rewardList) {
      final live = _liveSummary?.rewardBalances[acc] ?? (_config.rewardOpeningBalances[acc] ?? 0.0);
      final opening = _config.rewardOpeningBalances[acc] ?? 0.0;
      totalAvailable += live;
      totalOpening += opening;
    }
    final totalDiff = totalAvailable - totalOpening;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF78350F).withValues(alpha: 0.3) : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.4) : const Color(0xFFFDE68A),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.stars_rounded, color: Color(0xFFD97706), size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TOTAL REWARD POINTS / BALANCE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                          color: isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${IndianCurrency.format(totalAvailable)} pts',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            '${rewardList.length} accounts • Opening: ${IndianCurrency.format(totalOpening)} pts',
                            style: TextStyle(fontSize: 11.5, color: textSecondary),
                          ),
                          if (totalDiff != 0) ...[
                            const SizedBox(width: 6),
                            Icon(
                              totalDiff > 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                              size: 14,
                              color: totalDiff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${totalDiff > 0 ? "+" : "-"}${IndianCurrency.format(totalDiff.abs())}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: totalDiff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadInitialData,
            child: ListView(
              padding: EdgeInsets.fromLTRB(14, 14, 14, 24 + widget.bottomContentPadding),
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Rewards & Loyalty Programs (${rewardList.length})',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
              ),
              Text(
                'Pull to refresh ⟳',
                style: TextStyle(fontSize: 11.5, color: textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (rewardList.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.stars_outlined, size: 36, color: textSecondary),
                    const SizedBox(height: 8),
                    Text('No rewards configured yet', style: TextStyle(color: textSecondary)),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _isEditing = true),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Add Rewards in Edit Mode'),
                    ),
                  ],
                ),
              ),
            )
          else if (_filterAccounts(rewardList).isEmpty)
            _buildNoSearchResultsCard(cardBg, borderColor, textSecondary)
          else
            ..._filterAccounts(rewardList).map((acc) {
              final liveBal = _liveSummary?.rewardBalances[acc] ?? (_config.rewardOpeningBalances[acc] ?? 0.0);
              final openingBal = _config.rewardOpeningBalances[acc] ?? 0.0;
              final diff = liveBal - openingBal;

              return GestureDetector(
                onTap: () => _openAccountHistory(acc),
                child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor, width: 1.1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.03),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.stars_rounded, color: Color(0xFFD97706), size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            acc,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: textPrimary),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Text(
                                'Opening: ${IndianCurrency.format(openingBal)} pts',
                                style: TextStyle(fontSize: 12, color: textSecondary),
                              ),
                              if (diff != 0) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '(${diff > 0 ? "+" : "-"}₹${IndianCurrency.format(diff.abs())})',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: diff > 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${IndianCurrency.format(liveBal)} pts',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: liveBal >= 0
                                ? (isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309))
                                : const Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                      tooltip: 'Remove $acc',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeAccountDialog('Rewards', acc),
                    ),
                  ],
                ),
                ),
              );
            }),
        ],
      ),
    ),
    ),
    ],
    );
  }

  // ==========================================
  // TAB 5: REWARDS - EDIT MODE
  // ==========================================
  Widget _buildRewardsEditTab(Color cardBg, Color textPrimary, Color textSecondary, Color borderColor, bool isDark, Color primaryColor) {
    final rewardList = _rewardControllers.keys.toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(14, 12, 14, 24 + widget.bottomContentPadding),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Rewards & Loyalty Programs (${rewardList.length})',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
            ),
            TextButton.icon(
              onPressed: () => _addNewAccountDialog('Rewards'),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Reward', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (rewardList.isNotEmpty && _filterAccounts(rewardList).isEmpty)
          _buildNoSearchResultsCard(cardBg, borderColor, textSecondary)
        else
          ..._filterAccounts(rewardList).map((acc) {
            final liveBal = _liveSummary?.rewardBalances[acc];
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor, width: 1.1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.stars_rounded, color: Color(0xFFD97706), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        acc,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: textPrimary),
                      ),
                    ),
                    if (liveBal != null && _config.isConfigured)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
                        ),
                        child: Text(
                          '${IndianCurrency.format(liveBal)} pts',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19, color: Color(0xFF3B82F6)),
                      tooltip: 'Edit Reward Account',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _renameAccountDialog('Rewards', acc),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                      tooltip: 'Remove Account',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeAccountDialog('Rewards', acc),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 46,
                        child: TextField(
                          controller: _rewardControllers[acc],
                          readOnly: true,
                          onTap: () => CalculatorKeyboardSheet.openForController(
                            context,
                            _rewardControllers[acc]!,
                            onApplied: () => setState(() {}),
                          ),
                          decoration: InputDecoration(
                            labelText: 'Opening Points / Balance',
                            hintText: '0.00',
                            prefixIcon: const Icon(Icons.stars_rounded, size: 18),
                            suffixIcon: const Icon(Icons.calculate_outlined, size: 18),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            isDense: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

    // ==========================================
  // BOTTOM BAR (EDIT BUTTON OR SAVE BUTTON)
  // ==========================================
  Widget _buildBottomBar(Color primaryColor, bool isDark) {
    final colors = AppThemeColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        6,
        16,
        widget.bottomContentPadding > 0 ? widget.bottomContentPadding : 14,
      ),
      child: GlassContainer(
        padding: const EdgeInsets.all(8),
        borderRadius: BorderRadius.circular(20),
        blurSigma: 18,
        child: SizedBox(
          width: double.infinity,
          height: 46,
          child: _isEditing
              ? GlassGradientButton(
                  height: 46,
                  borderRadius: BorderRadius.circular(14),
                  colors: [colors.secondaryGradStart, colors.secondaryGradEnd],
                  onPressed: _isSaving ? null : _saveBalances,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isSaving)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      else
                        const Icon(Icons.check_circle_rounded, color: Colors.white, size: 19),
                      const SizedBox(width: 8),
                      Text(
                        _isSaving
                            ? 'Saving Balances...'
                            : (widget.isInitialSetup ? 'Save & Start Tracking' : 'Save Balances & Limits'),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ],
                  ),
                )
              : GlassGradientButton(
                  height: 46,
                  borderRadius: BorderRadius.circular(14),
                  colors: [colors.primaryGradStart, colors.primaryGradEnd],
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    setState(() => _isEditing = true);
                  },
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.edit_rounded, color: Colors.white, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'Edit Balances & Limits',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildCardSplitPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
  Future<void> _openCashAuditSheet({CashAuditRecord? existing}) async {
    final expectedDenoms = existing != null
        ? Map<int, int>.from(existing.expectedDenominations)
        : <int, int>{
            for (final d in PaymentBreakdown.supportedDenominations)
              d: _liveSummary?.cashDenominations[d] ?? (_config.cashOpeningDenominations[d] ?? 0),
          };
    final physicalDenoms = existing != null
        ? Map<int, int>.from(existing.physicalDenominations)
        : Map<int, int>.from(expectedDenoms);
    double expectedDenomTotal = 0.0;
    expectedDenoms.forEach((d, c) => expectedDenomTotal += d * c);
    final ledgerCashTotal = _liveSummary?.totalCashInHand ?? _config.totalCashInHand;
    final expectedTotal = expectedDenomTotal;
    final ledgerGap = existing == null ? (ledgerCashTotal - expectedDenomTotal) : 0.0;
    final noteCtrl = TextEditingController(text: existing?.note ?? '');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final colors = AppThemeColors.of(ctx);
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            double physicalTotal = 0.0;
            physicalDenoms.forEach((d, c) => physicalTotal += d * c);
            final variance = physicalTotal - expectedTotal;
            final isMatched = variance.abs() < 0.01;
            final isShortage = variance < -0.01;
            final vColor = isMatched
                ? const Color(0xFF10B981)
                : (isShortage ? const Color(0xFFEF4444) : const Color(0xFFF59E0B));

            return Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.86),
              padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).viewInsets.bottom + 18),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF151932) : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.fact_check_outlined, size: 22),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Cash-Denomination Audit',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: vColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: vColor.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Expected', style: TextStyle(fontSize: 11, color: colors.textSecondary)),
                            Text(
                              '₹${IndianCurrency.formatSmart(expectedTotal)}',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Physical', style: TextStyle(fontSize: 11, color: colors.textSecondary)),
                            Text(
                              '₹${IndianCurrency.formatSmart(physicalTotal)}',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Variance', style: TextStyle(fontSize: 11, color: vColor)),
                            Text(
                              isMatched
                                  ? 'Matched ✓'
                                  : '${isShortage ? 'Shortage -' : 'Excess +'}₹${IndianCurrency.formatSmart(variance.abs())}',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: vColor),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (ledgerGap.abs() >= 0.01) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Note: Ledger cash total (₹${IndianCurrency.formatSmart(ledgerCashTotal)}) differs from denomination sum (₹${IndianCurrency.formatSmart(expectedDenomTotal)}) by ₹${IndianCurrency.formatSmart(ledgerGap.abs())} due to cash log(s) without matching denominations.',
                      style: TextStyle(fontSize: 10.5, color: colors.textSecondary),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: PaymentBreakdown.supportedDenominations.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final denom = PaymentBreakdown.supportedDenominations[idx];
                        final exp = expectedDenoms[denom] ?? 0;
                        final phy = physicalDenoms[denom] ?? 0;
                        final diff = phy - exp;
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E2240) : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: colors.inputBorder),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 58,
                                child: Text(
                                  '₹$denom',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  'Exp: $exp${diff != 0 ? ' (${diff > 0 ? '+' : ''}$diff)' : ''}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: diff != 0 ? FontWeight.bold : FontWeight.normal,
                                    color: diff == 0
                                        ? colors.textSecondary
                                        : (diff < 0 ? const Color(0xFFEF4444) : const Color(0xFFF59E0B)),
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                                visualDensity: VisualDensity.compact,
                                onPressed: phy > 0
                                    ? () => setSheetState(() => physicalDenoms[denom] = phy - 1)
                                    : null,
                              ),
                              SizedBox(
                                width: 34,
                                child: Text(
                                  '$phy',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setSheetState(() => physicalDenoms[denom] = phy + 1),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: InputDecoration(
                      labelText: 'Audit Note / Reason for Shortage (optional)',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final record = CashAuditRecord(
                          id: existing?.id ?? 'audit_${DateTime.now().millisecondsSinceEpoch}',
                          timestamp: existing?.timestamp ?? DateTime.now(),
                          expectedTotal: expectedTotal,
                          physicalTotal: physicalTotal,
                          expectedDenominations: expectedDenoms,
                          physicalDenominations: Map<int, int>.from(physicalDenoms),
                          note: noteCtrl.text.trim(),
                        );
                        await _storage.saveCashAuditRecord(record);

                        // Update Cash In Hand opening denominations so live Cash In Hand reflects physical cash
                        final currentLiveDenoms = <int, int>{
                          for (final d in PaymentBreakdown.supportedDenominations)
                            d: _liveSummary?.cashDenominations[d] ?? (_config.cashOpeningDenominations[d] ?? 0),
                        };
                        final nextOpeningDenoms = Map<int, int>.from(_config.cashOpeningDenominations);
                        for (final d in PaymentBreakdown.supportedDenominations) {
                          final deltaFromOpening = (currentLiveDenoms[d] ?? 0) - (_config.cashOpeningDenominations[d] ?? 0);
                          nextOpeningDenoms[d] = (physicalDenoms[d] ?? 0) - deltaFromOpening;
                        }
                        final updatedConfig = _config.copyWith(
                          cashOpeningDenominations: nextOpeningDenoms,
                          isConfigured: true,
                        );
                        await _storage.saveAccountBalanceConfig(updatedConfig);
                        final freshLive = await _storage.getLiveAccountBalances();
                        final updated = await _storage.getCashAuditRecords();
                        if (mounted) {
                          setState(() {
                            _config = updatedConfig;
                            _liveSummary = freshLive;
                            _cashAudits = updated;
                          });
                        }
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        if (mounted) {
                          TopIslandToast.show(
                            context,
                            message: record.isMatched
                                ? 'Cash Audit ${existing != null ? 'updated' : 'saved'} & Cash In Hand updated!'
                                : 'Cash Audit ${existing != null ? 'updated' : 'saved'} & Cash In Hand updated to ₹${IndianCurrency.formatSmart(physicalTotal)}',
                            backgroundColor: vColor,
                            icon: Icons.fact_check_rounded,
                          );
                        }
                      },
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: Text(existing != null ? 'Update Audit Report' : 'Save Audit Report'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    noteCtrl.dispose();
  }

  void _openAuditDetailDialog(CashAuditRecord audit) {
    showDialog<void>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(DateFormat('dd MMM yyyy · hh:mm a').format(audit.timestamp)),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Expected: ₹${IndianCurrency.formatSmart(audit.expectedTotal)}\n'
                  'Physical: ₹${IndianCurrency.formatSmart(audit.physicalTotal)}\n'
                  'Variance: ${audit.isMatched ? 'Matched (₹0)' : '${audit.isShortage ? '-' : '+'}₹${IndianCurrency.formatSmart(audit.variance.abs())}'}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                if (audit.note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('Note: ${audit.note}', style: const TextStyle(fontSize: 12)),
                ],
                const Divider(height: 16),
                const Text('Denomination Closing Breakdown:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                const SizedBox(height: 6),
                ...PaymentBreakdown.supportedDenominations.map((d) {
                  final exp = audit.expectedDenominations[d] ?? 0;
                  final phy = audit.physicalDenominations[d] ?? 0;
                  if (exp == 0 && phy == 0) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('₹$d', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                        Text('Exp: $exp  |  Phy: $phy  (₹${IndianCurrency.format(d * phy)})', style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dlgCtx).pop();
              _openCashAuditSheet(existing: audit);
            },
            child: const Text('Edit'),
          ),
          TextButton(
            onPressed: () async {
              await _storage.deleteCashAuditRecord(audit.id);
              final updated = await _storage.getCashAuditRecords();
              if (mounted) setState(() => _cashAudits = updated);
              if (dlgCtx.mounted) Navigator.of(dlgCtx).pop();
            },
            child: const Text('Delete', style: TextStyle(color: Color(0xFFEF4444))),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

int _maxDaysForMonth(int month) {
  switch (month) {
    case 2:
      return 28;
    case 4:
    case 6:
    case 9:
    case 11:
      return 30;
    default:
      return 31;
  }
}

class _MonthInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    final parsed = int.tryParse(text);
    if (parsed == null || parsed < 1 || parsed > 12) {
      return oldValue;
    }
    return newValue;
  }
}

class _DayOfMonthInputFormatter extends TextInputFormatter {
  final int Function()? maxDayProvider;

  _DayOfMonthInputFormatter({this.maxDayProvider});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    final parsed = int.tryParse(text);
    final maxDay = maxDayProvider?.call() ?? 31;
    if (parsed == null || parsed < 1 || parsed > maxDay) {
      return oldValue;
    }
    return newValue;
  }
}
