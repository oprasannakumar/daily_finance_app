import 'transaction_model.dart';

class JarContributionEntry {
  final String id;
  final DateTime date;
  final double amount;
  final String note;

  JarContributionEntry({
    String? id,
    required this.date,
    required this.amount,
    this.note = '',
  }) : id = id ?? DateTime.now().microsecondsSinceEpoch.toString();

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'amount': amount,
        if (note.trim().isNotEmpty) 'note': note.trim(),
      };

  factory JarContributionEntry.fromJson(Map<String, dynamic> json) =>
      JarContributionEntry(
        id: json['id'] as String?,
        date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
        amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
        note: json['note'] as String? ?? '',
      );
}

class JarDefinition {
  final String id;
  final String name;
  final double openingBalance;
  final double? targetAmount;
  final String note;
  final DateTime createdAt;
  final bool isArchived;
  final double monthlyContribution;
  final DateTime? contributionStartDate;
  final List<JarContributionEntry> contributions;

  JarDefinition({
    String? id,
    required this.name,
    this.openingBalance = 0.0,
    this.targetAmount,
    this.note = '',
    DateTime? createdAt,
    this.isArchived = false,
    this.monthlyContribution = 0.0,
    this.contributionStartDate,
    this.contributions = const [],
  })  : id = id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        createdAt = createdAt ?? DateTime.now();

  List<DateTime> autoContributionDates([DateTime? asOf]) {
    if (monthlyContribution <= 0 || contributionStartDate == null) return const [];
    final ref = asOf ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final start = DateTime(
      contributionStartDate!.year,
      contributionStartDate!.month,
      contributionStartDate!.day,
    );
    if (start.isAfter(today)) return const [];

    final List<DateTime> dates = [];
    int year = start.year;
    int month = start.month;
    for (int i = 0; i < 600; i++) {
      final daysInMonth = DateTime(year, month + 1, 0).day;
      final day = start.day > daysInMonth ? daysInMonth : start.day;
      final occ = DateTime(year, month, day);
      if (occ.isAfter(today)) break;
      dates.add(occ);
      month++;
      if (month > 12) {
        month = 1;
        year++;
      }
    }
    return dates;
  }

  double autoContributionAmountInMonth(int year, int month, [DateTime? asOf]) {
    if (monthlyContribution <= 0 || contributionStartDate == null) return 0.0;
    for (final d in autoContributionDates(asOf)) {
      if (d.year == year && d.month == month) {
        return monthlyContribution;
      }
    }
    return 0.0;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'openingBalance': openingBalance,
        'targetAmount': targetAmount,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
        'isArchived': isArchived,
        if (monthlyContribution > 0) 'monthlyContribution': monthlyContribution,
        if (contributionStartDate != null)
          'contributionStartDate': contributionStartDate!.toIso8601String(),
        if (contributions.isNotEmpty)
          'contributions': contributions.map((c) => c.toJson()).toList(),
      };

  factory JarDefinition.fromJson(Map<String, dynamic> json) {
    final rawContribs = (json['contributions'] as List<dynamic>?) ?? const [];
    return JarDefinition(
        id: json['id'] as String?,
        name: json['name'] as String? ?? 'Jar',
        openingBalance: (json['openingBalance'] as num?)?.toDouble() ?? 0.0,
        targetAmount: (json['targetAmount'] as num?)?.toDouble(),
        note: json['note'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
        isArchived: json['isArchived'] as bool? ?? false,
        monthlyContribution: (json['monthlyContribution'] as num?)?.toDouble() ?? 0.0,
        contributionStartDate: json['contributionStartDate'] != null
            ? DateTime.tryParse(json['contributionStartDate'] as String)
            : null,
        contributions: rawContribs
            .map((e) => JarContributionEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
  }

  JarDefinition copyWith({
    String? name,
    double? openingBalance,
    double? targetAmount,
    bool clearTarget = false,
    String? note,
    bool? isArchived,
    double? monthlyContribution,
    DateTime? contributionStartDate,
    bool clearContributionStartDate = false,
    List<JarContributionEntry>? contributions,
  }) {
    return JarDefinition(
      id: id,
      name: name ?? this.name,
      openingBalance: openingBalance ?? this.openingBalance,
      targetAmount: clearTarget ? null : (targetAmount ?? this.targetAmount),
      note: note ?? this.note,
      createdAt: createdAt,
      isArchived: isArchived ?? this.isArchived,
      monthlyContribution: monthlyContribution ?? this.monthlyContribution,
      contributionStartDate: clearContributionStartDate
          ? null
          : (contributionStartDate ?? this.contributionStartDate),
      contributions: contributions ?? this.contributions,
    );
  }
}

class JarTransactionEntry {
  final FinanceTransaction transaction;
  final double amount;
  final bool isDeposit;

  const JarTransactionEntry({
    required this.transaction,
    required this.amount,
    required this.isDeposit,
  });
}

class LiveJarSummary {
  final JarDefinition jar;
  final double totalIn;
  final double totalOut;
  final int autoContributionMonths;
  final double autoContributionTotal;
  final double manualContributionTotal;
  final double currentBalance;
  final List<JarTransactionEntry> entries;

  const LiveJarSummary({
    required this.jar,
    required this.totalIn,
    required this.totalOut,
    this.autoContributionMonths = 0,
    this.autoContributionTotal = 0.0,
    this.manualContributionTotal = 0.0,
    required this.currentBalance,
    required this.entries,
  });

  double? get progress =>
      (jar.targetAmount != null && jar.targetAmount! > 0)
          ? (currentBalance / jar.targetAmount!).clamp(0.0, 1.0)
          : null;

  static List<LiveJarSummary> calculateAll({
    required List<JarDefinition> jars,
    required List<FinanceTransaction> transactions,
  }) {
    final Map<String, double> inTotals = {};
    final Map<String, double> outTotals = {};
    final Map<String, List<JarTransactionEntry>> entriesMap = {};

    final sorted = List<FinanceTransaction>.from(transactions)
      ..sort((a, b) => b.date.compareTo(a.date));

    for (final tx in sorted) {
      if (tx.jarAllocations.isEmpty) continue;
      if (tx.isSelfTransfer || tx.flow == 'Transfer') continue;
      final isDeposit = tx.flow.trim().toLowerCase() == 'deposit';
      for (final alloc in tx.jarAllocations) {
        if (alloc.amount <= 0) continue;
        final key = alloc.jarId.isNotEmpty ? alloc.jarId : alloc.jarName.trim().toLowerCase();
        if (isDeposit) {
          inTotals[key] = (inTotals[key] ?? 0.0) + alloc.amount;
        } else {
          outTotals[key] = (outTotals[key] ?? 0.0) + alloc.amount;
        }
        entriesMap.putIfAbsent(key, () => []).add(
          JarTransactionEntry(
            transaction: tx,
            amount: alloc.amount,
            isDeposit: isDeposit,
          ),
        );
      }
    }

    return jars.map((jar) {
      final keyById = jar.id;
      final keyByName = jar.name.trim().toLowerCase();
      final totalIn = (inTotals[keyById] ?? 0.0) +
          (keyById != keyByName ? (inTotals[keyByName] ?? 0.0) : 0.0);
      final totalOut = (outTotals[keyById] ?? 0.0) +
          (keyById != keyByName ? (outTotals[keyByName] ?? 0.0) : 0.0);
      final entries = <JarTransactionEntry>[
        ...(entriesMap[keyById] ?? const []),
        if (keyById != keyByName) ...(entriesMap[keyByName] ?? const []),
      ];
      final autoMonths = jar.autoContributionDates().length;
      final autoTotal = autoMonths * jar.monthlyContribution;
      final manualTotal = jar.contributions.fold<double>(0.0, (sum, c) => sum + c.amount);
      return LiveJarSummary(
        jar: jar,
        totalIn: totalIn,
        totalOut: totalOut,
        autoContributionMonths: autoMonths,
        autoContributionTotal: autoTotal,
        manualContributionTotal: manualTotal,
        currentBalance: jar.openingBalance + totalIn + autoTotal + manualTotal - totalOut,
        entries: entries,
      );
    }).toList();
  }
}
