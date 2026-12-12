import 'emi_plan_model.dart';
import 'transaction_model.dart';

class CreditCardLimit {
  final double totalLimit;
  final double initialUsedAmount;
  final String? sharedGroupName; // e.g. 'Axis Bank Cards', null/empty if standalone
  final double? groupTotalLimit; // Limit of the shared group
  final int? billDay; // 1 to 31: day of month when bill is generated
  final int? dueDay; // 1 to 31: day of month when bill is due
  final double? statementBilledAmount; // Active statement billed amount
  final String? manualPaidCycle; // e.g. '2026-11' when manually marked as paid
  final double? milestoneTargetAmount; // e.g. 150000 for annual fee waiver
  final String? milestonePeriod; // 'annual' or 'quarterly'
  final String? milestoneTitle; // e.g. 'Annual Fee Waiver'
  final int? milestoneResetMonth; // 1 to 12
  final int? milestoneResetDay; // 1 to 31
  final double? milestoneInitialSpend; // Prior spend already done in active cycle

  const CreditCardLimit({
    required this.totalLimit,
    this.initialUsedAmount = 0.0,
    this.sharedGroupName,
    this.groupTotalLimit,
    this.billDay,
    this.dueDay,
    this.statementBilledAmount,
    this.manualPaidCycle,
    this.milestoneTargetAmount,
    this.milestonePeriod,
    this.milestoneTitle,
    this.milestoneResetMonth,
    this.milestoneResetDay,
    this.milestoneInitialSpend,
  });

  bool get isShared => sharedGroupName != null && sharedGroupName!.trim().isNotEmpty;

  bool get hasMilestone => milestoneTargetAmount != null && milestoneTargetAmount! > 0;

  double get effectiveTotalLimit => isShared ? (groupTotalLimit ?? totalLimit) : totalLimit;

  double get initialAvailableLimit => (effectiveTotalLimit - initialUsedAmount).clamp(0.0, double.infinity);

  Map<String, dynamic> toJson() => {
        'totalLimit': totalLimit,
        'initialUsedAmount': initialUsedAmount,
        'sharedGroupName': sharedGroupName,
        'groupTotalLimit': groupTotalLimit,
        'billDay': billDay,
        'dueDay': dueDay,
        'statementBilledAmount': statementBilledAmount,
        'manualPaidCycle': manualPaidCycle,
        'milestoneTargetAmount': milestoneTargetAmount,
        'milestonePeriod': milestonePeriod,
        'milestoneTitle': milestoneTitle,
        'milestoneResetMonth': milestoneResetMonth,
        'milestoneResetDay': milestoneResetDay,
        'milestoneInitialSpend': milestoneInitialSpend,
      };

  factory CreditCardLimit.fromJson(Map<String, dynamic> json) => CreditCardLimit(
        totalLimit: (json['totalLimit'] as num?)?.toDouble() ?? 0.0,
        initialUsedAmount: (json['initialUsedAmount'] as num?)?.toDouble() ?? 0.0,
        sharedGroupName: json['sharedGroupName'] as String?,
        groupTotalLimit: (json['groupTotalLimit'] as num?)?.toDouble(),
        billDay: (json['billDay'] as num?)?.toInt(),
        dueDay: (json['dueDay'] as num?)?.toInt(),
        statementBilledAmount: (json['statementBilledAmount'] as num?)?.toDouble(),
        manualPaidCycle: json['manualPaidCycle'] as String?,
        milestoneTargetAmount: (json['milestoneTargetAmount'] as num?)?.toDouble(),
        milestonePeriod: json['milestonePeriod'] as String?,
        milestoneTitle: json['milestoneTitle'] as String?,
        milestoneResetMonth: (json['milestoneResetMonth'] as num?)?.toInt(),
        milestoneResetDay: (json['milestoneResetDay'] as num?)?.toInt(),
        milestoneInitialSpend: (json['milestoneInitialSpend'] as num?)?.toDouble(),
      );

  CreditCardLimit copyWith({
    double? totalLimit,
    double? initialUsedAmount,
    String? sharedGroupName,
    double? groupTotalLimit,
    int? billDay,
    int? dueDay,
    double? statementBilledAmount,
    String? manualPaidCycle,
    bool clearManualPaidCycle = false,
    double? milestoneTargetAmount,
    String? milestonePeriod,
    String? milestoneTitle,
    int? milestoneResetMonth,
    int? milestoneResetDay,
    double? milestoneInitialSpend,
  }) {
    return CreditCardLimit(
      totalLimit: totalLimit ?? this.totalLimit,
      initialUsedAmount: initialUsedAmount ?? this.initialUsedAmount,
      sharedGroupName: sharedGroupName ?? this.sharedGroupName,
      groupTotalLimit: groupTotalLimit ?? this.groupTotalLimit,
      billDay: billDay ?? this.billDay,
      dueDay: dueDay ?? this.dueDay,
      statementBilledAmount: statementBilledAmount ?? this.statementBilledAmount,
      manualPaidCycle: clearManualPaidCycle ? null : (manualPaidCycle ?? this.manualPaidCycle),
      milestoneTargetAmount: milestoneTargetAmount ?? this.milestoneTargetAmount,
      milestonePeriod: milestonePeriod ?? this.milestonePeriod,
      milestoneTitle: milestoneTitle ?? this.milestoneTitle,
      milestoneResetMonth: milestoneResetMonth ?? this.milestoneResetMonth,
      milestoneResetDay: milestoneResetDay ?? this.milestoneResetDay,
      milestoneInitialSpend: milestoneInitialSpend ?? this.milestoneInitialSpend,
    );
  }
}

class CreditCardDueBill {
  final String cardName;
  final String? sharedGroupName;
  final DateTime billDate;
  final DateTime dueDate;
  final double billedAmount;
  final double paidAmount;
  final double remainingDue;
  final String cycleKey; // e.g. '2026-11'
  final bool isOverdue;
  final bool isDueToday;
  final int daysUntilDue;

  CreditCardDueBill({
    required this.cardName,
    this.sharedGroupName,
    required this.billDate,
    required this.dueDate,
    required this.billedAmount,
    required this.paidAmount,
    required this.remainingDue,
    required this.cycleKey,
    required this.isOverdue,
    required this.isDueToday,
    required this.daysUntilDue,
  });
}

class AccountBalanceConfig {
  final Map<String, double> bankOpeningBalances;
  final Map<String, CreditCardLimit> creditCardLimits;
  final Map<int, int> cashOpeningDenominations; // 500, 200, 100, 50, 20, 10, 5, 2, 1
  final Map<String, double> walletOpeningBalances;
  final Map<String, double> rewardOpeningBalances;
  final DateTime setupDate;
  final bool isConfigured;

  AccountBalanceConfig({
    Map<String, double>? bankOpeningBalances,
    Map<String, CreditCardLimit>? creditCardLimits,
    Map<int, int>? cashOpeningDenominations,
    Map<String, double>? walletOpeningBalances,
    Map<String, double>? rewardOpeningBalances,
    DateTime? setupDate,
    this.isConfigured = false,
  })  : bankOpeningBalances = bankOpeningBalances ?? {},
        creditCardLimits = creditCardLimits ?? {},
        walletOpeningBalances = walletOpeningBalances ?? {},
        rewardOpeningBalances = rewardOpeningBalances ?? {},
        cashOpeningDenominations = cashOpeningDenominations ??
            {
              500: 0,
              200: 0,
              100: 0,
              50: 0,
              20: 0,
              10: 0,
              5: 0,
              2: 0,
              1: 0,
            },
        setupDate = setupDate ?? DateTime.now();

  double get totalCashInHand {
    double sum = 0.0;
    cashOpeningDenominations.forEach((denom, count) {
      sum += denom * count;
    });
    return sum;
  }

  double get totalWalletOpeningBalance => walletOpeningBalances.values.fold(0.0, (sum, b) => sum + b);
  double get totalRewardOpeningBalance => rewardOpeningBalances.values.fold(0.0, (sum, b) => sum + b);

  Map<String, dynamic> toJson() => {
        'bankOpeningBalances': bankOpeningBalances,
        'creditCardLimits': creditCardLimits.map((k, v) => MapEntry(k, v.toJson())),
        'cashOpeningDenominations': cashOpeningDenominations.map((k, v) => MapEntry(k.toString(), v)),
        'walletOpeningBalances': walletOpeningBalances,
        'rewardOpeningBalances': rewardOpeningBalances,
        'setupDate': setupDate.toIso8601String(),
        'isConfigured': isConfigured,
      };

  factory AccountBalanceConfig.fromJson(Map<String, dynamic> json) {
    final rawBank = json['bankOpeningBalances'] as Map<String, dynamic>? ?? {};
    final Map<String, double> banks = {};
    rawBank.forEach((k, v) {
      banks[k] = (v as num).toDouble();
    });

    final rawCC = json['creditCardLimits'] as Map<String, dynamic>? ?? {};
    final Map<String, CreditCardLimit> ccs = {};
    rawCC.forEach((k, v) {
      if (v is Map<String, dynamic>) {
        ccs[k] = CreditCardLimit.fromJson(v);
      }
    });

    final rawCash = json['cashOpeningDenominations'] as Map<String, dynamic>? ?? {};
    final Map<int, int> cash = {
      500: 0,
      200: 0,
      100: 0,
      50: 0,
      20: 0,
      10: 0,
      5: 0,
      2: 0,
      1: 0,
    };
    rawCash.forEach((k, v) {
      final parsedKey = int.tryParse(k);
      if (parsedKey != null) {
        cash[parsedKey] = (v as num).toInt();
      }
    });

    final rawWallet = json['walletOpeningBalances'] as Map<String, dynamic>? ?? {};
    final Map<String, double> wallets = {};
    rawWallet.forEach((k, v) {
      wallets[k] = (v as num).toDouble();
    });

    final rawReward = json['rewardOpeningBalances'] as Map<String, dynamic>? ?? {};
    final Map<String, double> rewards = {};
    rawReward.forEach((k, v) {
      rewards[k] = (v as num).toDouble();
    });

    return AccountBalanceConfig(
      bankOpeningBalances: banks,
      creditCardLimits: ccs,
      cashOpeningDenominations: cash,
      walletOpeningBalances: wallets,
      rewardOpeningBalances: rewards,
      setupDate: json['setupDate'] != null ? DateTime.tryParse(json['setupDate'] as String) ?? DateTime.now() : DateTime.now(),
      isConfigured: json['isConfigured'] as bool? ?? false,
    );
  }

  AccountBalanceConfig copyWith({
    Map<String, double>? bankOpeningBalances,
    Map<String, CreditCardLimit>? creditCardLimits,
    Map<int, int>? cashOpeningDenominations,
    Map<String, double>? walletOpeningBalances,
    Map<String, double>? rewardOpeningBalances,
    DateTime? setupDate,
    bool? isConfigured,
  }) {
    return AccountBalanceConfig(
      bankOpeningBalances: bankOpeningBalances ?? Map<String, double>.from(this.bankOpeningBalances),
      creditCardLimits: creditCardLimits ?? Map<String, CreditCardLimit>.from(this.creditCardLimits),
      cashOpeningDenominations: cashOpeningDenominations ?? Map<int, int>.from(this.cashOpeningDenominations),
      walletOpeningBalances: walletOpeningBalances ?? Map<String, double>.from(this.walletOpeningBalances),
      rewardOpeningBalances: rewardOpeningBalances ?? Map<String, double>.from(this.rewardOpeningBalances),
      setupDate: setupDate ?? this.setupDate,
      isConfigured: isConfigured ?? this.isConfigured,
    );
  }
}

class LiveCreditCardSummary {
  final String cardName;
  final double totalLimit;
  final double usedLimit;
  final double availableLimit;
  final bool isShared;
  final String? sharedGroupName;
  final double? groupTotalLimit;
  final double? groupTotalUsed;
  final int? billDay;
  final int? dueDay;
  final DateTime? nextBillDate;
  final DateTime? nextDueDate;
  final CreditCardDueBill? dueBill;
  final double unbilledEmiPrincipal;
  final int activeEmiPlansCount;
  final DateTime? nextEmiDueDate;
  final double? nextEmiAmount;
  final bool isManuallyPaid;
  final double? milestoneTargetAmount;
  final String? milestonePeriod;
  final String? milestoneTitle;
  final DateTime? milestonePeriodStart;
  final DateTime? milestonePeriodEnd;
  final double milestoneCurrentSpend;

  LiveCreditCardSummary({
    this.cardName = '',
    required this.totalLimit,
    required this.usedLimit,
    required this.availableLimit,
    this.isShared = false,
    this.sharedGroupName,
    this.groupTotalLimit,
    this.groupTotalUsed,
    this.billDay,
    this.dueDay,
    this.nextBillDate,
    this.nextDueDate,
    this.dueBill,
    this.unbilledEmiPrincipal = 0.0,
    this.activeEmiPlansCount = 0,
    this.nextEmiDueDate,
    this.nextEmiAmount,
    this.isManuallyPaid = false,
    this.milestoneTargetAmount,
    this.milestonePeriod,
    this.milestoneTitle,
    this.milestonePeriodStart,
    this.milestonePeriodEnd,
    this.milestoneCurrentSpend = 0.0,
  });

  bool get hasMilestone => milestoneTargetAmount != null && milestoneTargetAmount! > 0;
  double get milestoneRemaining =>
      hasMilestone ? (milestoneTargetAmount! - milestoneCurrentSpend).clamp(0.0, double.infinity) : 0.0;
  double get milestoneProgress =>
      hasMilestone ? (milestoneCurrentSpend / milestoneTargetAmount!).clamp(0.0, 1.0) : 0.0;
  bool get isMilestoneAchieved => hasMilestone && milestoneCurrentSpend >= milestoneTargetAmount!;
  int? get milestoneDaysRemaining {
    if (milestonePeriodEnd == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return milestonePeriodEnd!.difference(today).inDays.clamp(0, 366);
  }

  double get billedDueAmount => dueBill?.remainingDue ?? 0.0;
  double get blockedEmiPrincipal => unbilledEmiPrincipal;
  double get unbilledSpendAmount =>
      (usedLimit - billedDueAmount - blockedEmiPrincipal).clamp(0.0, double.infinity);

  /// Estimated interest-free credit days for a purchase made today.
  int? get interestFreeDays {
    if (nextBillDate == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final bill = DateTime(nextBillDate!.year, nextBillDate!.month, nextBillDate!.day);

    DateTime dueForNextBill;
    if (dueDay != null && billDay != null) {
      final targetMonth = dueDay! > billDay! ? bill.month : bill.month + 1;
      final daysInTargetMonth = DateTime(bill.year, targetMonth + 1, 0).day;
      dueForNextBill = DateTime(bill.year, targetMonth, dueDay!.clamp(1, daysInTargetMonth));
    } else {
      dueForNextBill = bill.add(const Duration(days: 20));
    }

    return dueForNextBill.difference(today).inDays.clamp(0, 62);
  }
}

class LiveAccountBalanceSummary {
  final Map<String, double> bankBalances;
  final Map<String, LiveCreditCardSummary> creditCardSummaries;
  final Map<int, int> cashDenominations;
  final double totalCashInHand;
  final Map<String, double> walletBalances;
  final Map<String, double> rewardBalances;
  /// Maps each transaction ID to a map of {AccountName: RunningBalance} after that transaction
  final Map<String, Map<String, double>> txRunningBalances;
  final List<CreditCardDueBill> dueBills;

  LiveAccountBalanceSummary({
    required this.bankBalances,
    required this.creditCardSummaries,
    required this.cashDenominations,
    required this.totalCashInHand,
    required this.txRunningBalances,
    this.walletBalances = const {},
    this.rewardBalances = const {},
    this.dueBills = const [],
  });

  int get totalDueBillsCount => dueBills.length;
  double get totalBankBalance => bankBalances.values.fold(0.0, (sum, b) => sum + b);
  double get totalCashBalance => totalCashInHand;
  double get totalWalletBalance => walletBalances.values.fold(0.0, (sum, b) => sum + b);
  double get totalRewardBalance => rewardBalances.values.fold(0.0, (sum, b) => sum + b);
  double get totalCreditCardUsed => creditCardSummaries.values.fold(0.0, (sum, c) => sum + c.usedLimit);
  double get totalCreditCardLimit {
    final Set<String> countedGroups = {};
    double total = 0.0;
    for (final c in creditCardSummaries.values) {
      if (c.isShared && c.sharedGroupName != null && c.sharedGroupName!.trim().isNotEmpty) {
        final key = c.sharedGroupName!.trim().toLowerCase();
        if (countedGroups.add(key)) {
          total += c.groupTotalLimit ?? c.totalLimit;
        }
      } else {
        total += c.totalLimit;
      }
    }
    return total;
  }
  double get totalDueBills => dueBills.fold(0.0, (sum, b) => sum + b.remainingDue);
  double get totalUnbilledEmiPrincipal =>
      creditCardSummaries.values.fold(0.0, (sum, c) => sum + c.unbilledEmiPrincipal);

  static LiveAccountBalanceSummary calculate({
    required AccountBalanceConfig config,
    required List<FinanceTransaction> transactions,
    required Map<String, List<String>> categories,
    List<EmiPlan>? emiPlans,
    DateTime? referenceDate,
  }) {
    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final ccList = categories['Credit Cards'] ?? [];
    final walletList = categories['Wallets'] ?? [];
    final rewardList = categories['Rewards'] ?? [];

    bool hasExplicitCategoryType(String? paymentType) {
      final ptLower = (paymentType ?? '').trim().toLowerCase();
      return ptLower.contains('wallet') ||
          ptLower.contains('reward') ||
          ptLower.contains('credit') ||
          ptLower == 'cc' ||
          ptLower == 'net' ||
          ptLower.contains('debit') ||
          ptLower == 'bank';
    }

    bool isCreditCard(String accountName, [String? paymentType]) {
      final ptLower = (paymentType ?? '').trim().toLowerCase();
      if (ptLower.contains('credit') || ptLower == 'cc') return true;
      if (hasExplicitCategoryType(paymentType)) return false;
      final accLower = accountName.trim().toLowerCase();
      if (config.creditCardLimits.containsKey(accountName)) return true;
      if (ccList.any((c) => c.trim().toLowerCase() == accLower)) return true;
      return false;
    }

    bool isCash(String? paymentType) {
      if (paymentType == null) return false;
      return paymentType.trim().toLowerCase() == 'cash';
    }

    bool isWallet(String accountName, [String? paymentType]) {
      final ptLower = (paymentType ?? '').trim().toLowerCase();
      if (ptLower.contains('wallet')) return true;
      if (hasExplicitCategoryType(paymentType)) return false;
      final accLower = accountName.trim().toLowerCase();
      if (config.walletOpeningBalances.containsKey(accountName)) return true;
      if (walletList.any((w) => w.trim().toLowerCase() == accLower)) return true;
      return false;
    }

    bool isReward(String accountName, [String? paymentType]) {
      final ptLower = (paymentType ?? '').trim().toLowerCase();
      if (ptLower.contains('reward')) return true;
      if (hasExplicitCategoryType(paymentType)) return false;
      final accLower = accountName.trim().toLowerCase();
      if (config.rewardOpeningBalances.containsKey(accountName)) return true;
      if (rewardList.any((r) => r.trim().toLowerCase() == accLower)) return true;
      return false;
    }

    bool isCharges(String? paymentType) {
      return (paymentType ?? '').trim().toLowerCase().contains('charge');
    }

    // Initialize running balances with opening configuration
    final Map<String, double> currentBankBalances = Map<String, double>.from(config.bankOpeningBalances);
    final Map<String, double> currentWalletBalances = Map<String, double>.from(config.walletOpeningBalances);
    final Map<String, double> currentRewardBalances = Map<String, double>.from(config.rewardOpeningBalances);
    final Map<String, double> currentCCUsed = {};
    for (final entry in config.creditCardLimits.entries) {
      currentCCUsed[entry.key] = entry.value.initialUsedAmount;
    }

    final Map<int, int> currentCashDenoms = Map<int, int>.from(config.cashOpeningDenominations);
    double currentCashTotal = config.totalCashInHand;

    final Map<String, Map<String, double>> runningMap = {};

    // Sort transactions chronologically: oldest first
    final chronologicalTx = List<FinanceTransaction>.from(transactions)
      ..sort((a, b) {
        final cmp = a.date.compareTo(b.date);
        if (cmp != 0) return cmp;
        return a.referenceId.compareTo(b.referenceId);
      });

    final setupStartOfDay = DateTime(config.setupDate.year, config.setupDate.month, config.setupDate.day);

    final Map<String, List<MapEntry<DateTime, double>>> ccSpendEntries = {};

    for (final tx in chronologicalTx) {
      final txDay = DateTime(tx.date.year, tx.date.month, tx.date.day);
      if (tx.flow == 'Withdraw') {
        for (final b in tx.breakdowns) {
          final acc = b.effectiveAccount;
          final pt = b.paymentType ?? '';
          if (isCreditCard(acc, pt)) {
            ccSpendEntries.putIfAbsent(acc, () => []).add(MapEntry(txDay, b.amount));
          }
        }
      }
      if (txDay.isBefore(setupStartOfDay)) continue;

      final Map<String, double> accountsTouched = {};

      if (tx.isSelfTransfer || tx.flow == 'Transfer') {
        // Outflow from breakdowns
        for (final b in tx.breakdowns) {
          final acc = b.effectiveAccount;
          final pt = b.paymentType ?? '';
          final amt = b.amount;

          if (isCharges(pt)) {
            continue;
          } else if (isCash(pt)) {
            currentCashTotal -= amt;
            b.denominations.forEach((denom, count) {
              final prev = currentCashDenoms[denom] ?? 0;
              currentCashDenoms[denom] = prev - (count as num).toInt();
            });
          } else if (isCreditCard(acc, pt)) {
            currentCCUsed[acc] = (currentCCUsed[acc] ?? 0.0) + amt;
          } else if (isWallet(acc, pt)) {
            currentWalletBalances[acc] = (currentWalletBalances[acc] ?? 0.0) - amt;
            accountsTouched[acc] = currentWalletBalances[acc]!;
          } else if (isReward(acc, pt)) {
            currentRewardBalances[acc] = (currentRewardBalances[acc] ?? 0.0) - amt;
            accountsTouched[acc] = currentRewardBalances[acc]!;
          } else {
            currentBankBalances[acc] = (currentBankBalances[acc] ?? 0.0) - amt;
            accountsTouched[acc] = currentBankBalances[acc]!;
          }
        }

        // Inflow to toBreakdowns
        for (final to in (tx.toBreakdowns ?? [])) {
          final acc = to.effectiveAccount;
          final pt = to.paymentType ?? '';
          final amt = to.amount;

          if (isCharges(pt)) {
            continue;
          } else if (isCash(pt)) {
            currentCashTotal += amt;
            to.denominations.forEach((denom, count) {
              final prev = currentCashDenoms[denom] ?? 0;
              currentCashDenoms[denom] = prev + (count as num).toInt();
            });
          } else if (isCreditCard(acc, pt)) {
            currentCCUsed[acc] = (currentCCUsed[acc] ?? 0.0) - amt;
          } else if (isWallet(acc, pt)) {
            currentWalletBalances[acc] = (currentWalletBalances[acc] ?? 0.0) + amt;
            accountsTouched[acc] = currentWalletBalances[acc]!;
          } else if (isReward(acc, pt)) {
            currentRewardBalances[acc] = (currentRewardBalances[acc] ?? 0.0) + amt;
            accountsTouched[acc] = currentRewardBalances[acc]!;
          } else {
            currentBankBalances[acc] = (currentBankBalances[acc] ?? 0.0) + amt;
            accountsTouched[acc] = currentBankBalances[acc]!;
          }
        }
      } else if (tx.flow == 'Withdraw') {
        for (final b in tx.breakdowns) {
          final acc = b.effectiveAccount;
          final pt = b.paymentType ?? '';
          final amt = b.amount;

          if (isCharges(pt)) {
            continue;
          } else if (isCash(pt)) {
            currentCashTotal -= amt;
            b.denominations.forEach((denom, count) {
              final prev = currentCashDenoms[denom] ?? 0;
              currentCashDenoms[denom] = prev - (count as num).toInt();
            });
          } else if (isCreditCard(acc, pt)) {
            currentCCUsed[acc] = (currentCCUsed[acc] ?? 0.0) + amt;
          } else if (isWallet(acc, pt)) {
            currentWalletBalances[acc] = (currentWalletBalances[acc] ?? 0.0) - amt;
            accountsTouched[acc] = currentWalletBalances[acc]!;
          } else if (isReward(acc, pt)) {
            currentRewardBalances[acc] = (currentRewardBalances[acc] ?? 0.0) - amt;
            accountsTouched[acc] = currentRewardBalances[acc]!;
          } else {
            currentBankBalances[acc] = (currentBankBalances[acc] ?? 0.0) - amt;
            accountsTouched[acc] = currentBankBalances[acc]!;
          }
        }
      } else if (tx.flow == 'Deposit') {
        for (final b in tx.breakdowns) {
          final acc = b.effectiveAccount;
          final pt = b.paymentType ?? '';
          final amt = b.amount;

          if (isCharges(pt)) {
            continue;
          } else if (isCash(pt)) {
            currentCashTotal += amt;
            b.denominations.forEach((denom, count) {
              final prev = currentCashDenoms[denom] ?? 0;
              currentCashDenoms[denom] = prev + (count as num).toInt();
            });
          } else if (isCreditCard(acc, pt)) {
            currentCCUsed[acc] = (currentCCUsed[acc] ?? 0.0) - amt;
          } else if (isWallet(acc, pt)) {
            currentWalletBalances[acc] = (currentWalletBalances[acc] ?? 0.0) + amt;
            accountsTouched[acc] = currentWalletBalances[acc]!;
          } else if (isReward(acc, pt)) {
            currentRewardBalances[acc] = (currentRewardBalances[acc] ?? 0.0) + amt;
            accountsTouched[acc] = currentRewardBalances[acc]!;
          } else {
            currentBankBalances[acc] = (currentBankBalances[acc] ?? 0.0) + amt;
            accountsTouched[acc] = currentBankBalances[acc]!;
          }
        }
      }

      if (accountsTouched.isNotEmpty) {
        runningMap[tx.id] = Map<String, double>.from(accountsTouched);
      }
    }

    // ==========================================
    // SHARED LIMIT GROUP CALCULATIONS
    // ==========================================
    final Map<String, double> groupTotalLimits = {};
    final Map<String, double> groupTotalUsed = {};

    for (final entry in config.creditCardLimits.entries) {
      final card = entry.value;
      if (card.isShared) {
        final gName = card.sharedGroupName!.trim().toLowerCase();
        final gLimit = card.groupTotalLimit ?? card.totalLimit;
        if (!groupTotalLimits.containsKey(gName) || gLimit > (groupTotalLimits[gName] ?? 0.0)) {
          groupTotalLimits[gName] = gLimit;
        }
        final used = currentCCUsed[entry.key] ?? card.initialUsedAmount;
        groupTotalUsed[gName] = (groupTotalUsed[gName] ?? 0.0) + used;
      }
    }

    // ==========================================
    // BILLING DATES & DUE BILLS CALCULATION
    // ==========================================
    final List<CreditCardDueBill> dueBills = [];
    final Map<String, LiveCreditCardSummary> ccSummaries = {};

    for (final entry in config.creditCardLimits.entries) {
      final cardName = entry.key;
      final card = entry.value;
      final cardUsed = currentCCUsed[cardName] ?? card.initialUsedAmount;

      double cardTotal;
      double cardAvailable;

      if (card.isShared) {
        final gName = card.sharedGroupName!.trim().toLowerCase();
        cardTotal = groupTotalLimits[gName] ?? card.totalLimit;
        final totalUsedInGroup = groupTotalUsed[gName] ?? cardUsed;
        cardAvailable = (cardTotal - totalUsedInGroup).clamp(0.0, double.infinity);
      } else {
        cardTotal = card.totalLimit;
        cardAvailable = (cardTotal - cardUsed).clamp(0.0, double.infinity);
      }

      // Compute cycle dates if billDay and dueDay exist
      DateTime? nextBillDate;
      DateTime? nextDueDate;
      CreditCardDueBill? cardDueBill;
      bool cardIsManuallyPaid = false;

      if (card.billDay != null && card.dueDay != null) {
        final bDay = card.billDay!.clamp(1, 31);
        final dDay = card.dueDay!.clamp(1, 31);

        DateTime activeBillDate;
        DateTime activeDueDate;
        String cycleKey;

        if (bDay <= dDay) {
          // Bill and Due in the same calendar month (e.g. Bill 5th, Due 25th)
          if (today.day >= bDay) {
            activeBillDate = DateTime(today.year, today.month, bDay);
            activeDueDate = DateTime(today.year, today.month, dDay);
            cycleKey = '${today.year}-${today.month.toString().padLeft(2, '0')}';
            nextBillDate = DateTime(today.month == 12 ? today.year + 1 : today.year, today.month == 12 ? 1 : today.month + 1, bDay);
            nextDueDate = DateTime(today.month == 12 ? today.year + 1 : today.year, today.month == 12 ? 1 : today.month + 1, dDay);
          } else {
            final prevMonth = today.month == 1 ? 12 : today.month - 1;
            final prevYear = today.month == 1 ? today.year - 1 : today.year;
            activeBillDate = DateTime(prevYear, prevMonth, bDay);
            activeDueDate = DateTime(prevYear, prevMonth, dDay);
            cycleKey = '$prevYear-${prevMonth.toString().padLeft(2, '0')}';
            nextBillDate = DateTime(today.year, today.month, bDay);
            nextDueDate = DateTime(today.year, today.month, dDay);
          }
        } else {
          // Bill in one month, Due in next month (e.g. Bill 15th, Due 2nd next month)
          if (today.day >= bDay) {
            activeBillDate = DateTime(today.year, today.month, bDay);
            final nextMonth = today.month == 12 ? 1 : today.month + 1;
            final nextYear = today.month == 12 ? today.year + 1 : today.year;
            activeDueDate = DateTime(nextYear, nextMonth, dDay);
            cycleKey = '${today.year}-${today.month.toString().padLeft(2, '0')}';
            nextBillDate = DateTime(nextYear, nextMonth, bDay);
            final afterNextMonth = nextMonth == 12 ? 1 : nextMonth + 1;
            final afterNextYear = nextMonth == 12 ? nextYear + 1 : nextYear;
            nextDueDate = DateTime(afterNextYear, afterNextMonth, dDay);
          } else {
            final prevMonth = today.month == 1 ? 12 : today.month - 1;
            final prevYear = today.month == 1 ? today.year - 1 : today.year;
            activeBillDate = DateTime(prevYear, prevMonth, bDay);
            activeDueDate = DateTime(today.year, today.month, dDay);
            cycleKey = '$prevYear-${prevMonth.toString().padLeft(2, '0')}';
            nextBillDate = DateTime(today.year, today.month, bDay);
            final nextMonth = today.month == 12 ? 1 : today.month + 1;
            final nextYear = today.month == 12 ? today.year + 1 : today.year;
            nextDueDate = DateTime(nextYear, nextMonth, dDay);
          }
        }

        // Sum payments to this card AND unbilled spends since activeBillDate
        double paidInCycle = 0.0;
        double unbilledSpendsSinceBillDate = 0.0;
        final cardNameLower = cardName.trim().toLowerCase();
        for (final tx in transactions) {
          final txDay = DateTime(tx.date.year, tx.date.month, tx.date.day);
          if (!txDay.isBefore(activeBillDate)) {
            if (tx.isSelfTransfer || tx.flow == 'Transfer') {
              for (final to in (tx.toBreakdowns ?? [])) {
                if (to.effectiveAccount.trim().toLowerCase() == cardNameLower &&
                    isCreditCard(to.effectiveAccount, to.paymentType)) {
                  paidInCycle += to.amount;
                }
              }
              for (final from in tx.breakdowns) {
                if (from.effectiveAccount.trim().toLowerCase() == cardNameLower &&
                    isCreditCard(from.effectiveAccount, from.paymentType)) {
                  unbilledSpendsSinceBillDate += from.amount;
                }
              }
            } else if (tx.flow == 'Withdraw') {
              for (final b in tx.breakdowns) {
                if (b.effectiveAccount.trim().toLowerCase() == cardNameLower &&
                    isCreditCard(b.effectiveAccount, b.paymentType)) {
                  unbilledSpendsSinceBillDate += b.amount;
                }
              }
            } else if (tx.flow == 'Deposit') {
              for (final b in tx.breakdowns) {
                if (b.effectiveAccount.trim().toLowerCase() == cardNameLower &&
                    isCreditCard(b.effectiveAccount, b.paymentType)) {
                  paidInCycle += b.amount;
                }
              }
            }
          }
        }

        // Determine Billed Amount & Remaining Due (never count spends on/after activeBillDate as billed due)
        final bool hasExplicitStatement =
            card.statementBilledAmount != null && card.statementBilledAmount! > 0;
        final double billedAmt = hasExplicitStatement
            ? card.statementBilledAmount!
            : (cardUsed - unbilledSpendsSinceBillDate + paidInCycle).clamp(0.0, double.infinity);

        final double remaining = hasExplicitStatement
            ? (billedAmt - paidInCycle).clamp(0.0, double.infinity)
            : (cardUsed - unbilledSpendsSinceBillDate).clamp(0.0, double.infinity);
        final isManuallyPaid = card.manualPaidCycle == cycleKey;
        cardIsManuallyPaid = isManuallyPaid;

        // If remaining > 0, bill is active and not manually marked paid
        if (billedAmt > 0 && remaining > 0.01 && !isManuallyPaid) {
          final daysDiff = activeDueDate.difference(today).inDays;
          final isOverdue = today.isAfter(activeDueDate);
          final isDueToday = today.year == activeDueDate.year &&
              today.month == activeDueDate.month &&
              today.day == activeDueDate.day;

          cardDueBill = CreditCardDueBill(
            cardName: cardName,
            sharedGroupName: card.sharedGroupName,
            billDate: activeBillDate,
            dueDate: activeDueDate,
            billedAmount: billedAmt,
            paidAmount: paidInCycle,
            remainingDue: remaining,
            cycleKey: cycleKey,
            isOverdue: isOverdue,
            isDueToday: isDueToday,
            daysUntilDue: daysDiff,
          );
          dueBills.add(cardDueBill);
        }
      }

      // Active EMI calculation for this card
      final cardActiveEmis = (emiPlans ?? []).where((p) {
        if (p.status.toUpperCase() != 'ACTIVE') return false;
        final planAcc = p.account.trim().toLowerCase();
        final cName = cardName.trim().toLowerCase();
        return planAcc == cName || planAcc.contains(cName) || cName.contains(planAcc);
      }).toList();

      final unbilledEmiPrincipal = cardActiveEmis.fold(0.0, (sum, p) => sum + p.remainingPrincipal);
      final activeEmiPlansCount = cardActiveEmis.length;

      DateTime? nextEmiDueDate;
      double? nextEmiAmount;
      for (final plan in cardActiveEmis) {
        final nextInst = plan.nextDueInstallment;
        if (nextInst != null) {
          if (nextEmiDueDate == null || nextInst.billingDate.isBefore(nextEmiDueDate)) {
            nextEmiDueDate = nextInst.billingDate;
            nextEmiAmount = nextInst.totalDueWithTax;
          }
        }
      }

      // Milestone & Fee-Waiver calculation
      DateTime? milestoneStart;
      DateTime? milestoneEnd;
      double milestoneSpend = 0.0;
      if (card.hasMilestone) {
        final period = (card.milestonePeriod ?? 'annual').toLowerCase();
        final rMonth = (card.milestoneResetMonth ?? 1).clamp(1, 12);
        final rDay = (card.milestoneResetDay ?? 1).clamp(1, 31);

        DateTime clampDate(int y, int m, int d) {
          final maxDay = DateTime(y, m + 1, 0).day;
          return DateTime(y, m, d.clamp(1, maxDay));
        }

        if (period == 'quarterly') {
          DateTime cursor = clampDate(today.year - 1, rMonth, rDay);
          while (true) {
            final nextMonthTotal = cursor.month + 3;
            final nextYear = cursor.year + ((nextMonthTotal - 1) ~/ 12);
            final nextMonth = ((nextMonthTotal - 1) % 12) + 1;
            final nextStart = clampDate(nextYear, nextMonth, rDay);
            if (nextStart.isAfter(today)) {
              milestoneStart = cursor;
              milestoneEnd = nextStart.subtract(const Duration(days: 1));
              break;
            }
            cursor = nextStart;
          }
        } else {
          final candidate = clampDate(today.year, rMonth, rDay);
          milestoneStart = candidate.isAfter(today)
              ? clampDate(today.year - 1, rMonth, rDay)
              : candidate;
          milestoneEnd = clampDate(milestoneStart.year + 1, milestoneStart.month, rDay)
              .subtract(const Duration(days: 1));
        }

        milestoneSpend = card.milestoneInitialSpend ?? 0.0;
        for (final spend in (ccSpendEntries[cardName] ?? const [])) {
          if (!spend.key.isBefore(milestoneStart) && !spend.key.isAfter(milestoneEnd)) {
            milestoneSpend += spend.value;
          }
        }
      }

      ccSummaries[cardName] = LiveCreditCardSummary(
        cardName: cardName,
        totalLimit: cardTotal,
        usedLimit: cardUsed,
        availableLimit: cardAvailable,
        isShared: card.isShared,
        sharedGroupName: card.sharedGroupName,
        groupTotalLimit: card.isShared ? (groupTotalLimits[card.sharedGroupName!.trim().toLowerCase()]) : null,
        groupTotalUsed: card.isShared ? (groupTotalUsed[card.sharedGroupName!.trim().toLowerCase()]) : null,
        billDay: card.billDay,
        dueDay: card.dueDay,
        nextBillDate: nextBillDate,
        nextDueDate: nextDueDate,
        dueBill: cardDueBill,
        unbilledEmiPrincipal: unbilledEmiPrincipal,
        activeEmiPlansCount: activeEmiPlansCount,
        nextEmiDueDate: nextEmiDueDate,
        nextEmiAmount: nextEmiAmount,
        isManuallyPaid: cardIsManuallyPaid,
        milestoneTargetAmount: card.milestoneTargetAmount,
        milestonePeriod: card.milestonePeriod,
        milestoneTitle: card.milestoneTitle,
        milestonePeriodStart: milestoneStart,
        milestonePeriodEnd: milestoneEnd,
        milestoneCurrentSpend: milestoneSpend,
      );
    }

    final activeBankKeys = <String>{
      ...(categories['Bank Accounts'] ?? const <String>[]),
      ...config.bankOpeningBalances.keys,
    };
    final filteredBankBalances = activeBankKeys.isEmpty
        ? currentBankBalances
        : Map<String, double>.fromEntries(
            currentBankBalances.entries.where((e) => activeBankKeys.contains(e.key)),
          );

    return LiveAccountBalanceSummary(
      bankBalances: filteredBankBalances,
      creditCardSummaries: ccSummaries,
      cashDenominations: currentCashDenoms,
      totalCashInHand: currentCashTotal,
      walletBalances: currentWalletBalances,
      rewardBalances: currentRewardBalances,
      txRunningBalances: runningMap,
      dueBills: dueBills,
    );
  }
}

/// Snapshot of a physical vs. expected cash-denomination audit.
class CashAuditRecord {
  final String id;
  final DateTime timestamp;
  final double expectedTotal;
  final double physicalTotal;
  final Map<int, int> expectedDenominations;
  final Map<int, int> physicalDenominations;
  final String note;

  const CashAuditRecord({
    required this.id,
    required this.timestamp,
    required this.expectedTotal,
    required this.physicalTotal,
    required this.expectedDenominations,
    required this.physicalDenominations,
    this.note = '',
  });

  double get variance => physicalTotal - expectedTotal;
  bool get isMatched => variance.abs() < 0.01;
  bool get isShortage => variance < -0.01;
  bool get isExcess => variance > 0.01;

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'expectedTotal': expectedTotal,
        'physicalTotal': physicalTotal,
        'expectedDenominations': expectedDenominations.map((k, v) => MapEntry(k.toString(), v)),
        'physicalDenominations': physicalDenominations.map((k, v) => MapEntry(k.toString(), v)),
        'note': note,
      };

  factory CashAuditRecord.fromJson(Map<String, dynamic> json) {
    Map<int, int> parseDenoms(dynamic raw) {
      final out = <int, int>{};
      if (raw is Map) {
        raw.forEach((k, v) {
          final dk = int.tryParse(k.toString());
          if (dk != null) out[dk] = (v as num).toInt();
        });
      }
      return out;
    }

    return CashAuditRecord(
      id: json['id']?.toString() ?? '',
      timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
      expectedTotal: (json['expectedTotal'] as num?)?.toDouble() ?? 0.0,
      physicalTotal: (json['physicalTotal'] as num?)?.toDouble() ?? 0.0,
      expectedDenominations: parseDenoms(json['expectedDenominations']),
      physicalDenominations: parseDenoms(json['physicalDenominations']),
      note: json['note']?.toString() ?? '',
    );
  }
}
