import 'transaction_model.dart';

class JarDefinition {
  final String id;
  final String name;
  final double openingBalance;
  final double? targetAmount;
  final String note;
  final DateTime createdAt;
  final bool isArchived;

  JarDefinition({
    String? id,
    required this.name,
    this.openingBalance = 0.0,
    this.targetAmount,
    this.note = '',
    DateTime? createdAt,
    this.isArchived = false,
  })  : id = id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'openingBalance': openingBalance,
        'targetAmount': targetAmount,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
        'isArchived': isArchived,
      };

  factory JarDefinition.fromJson(Map<String, dynamic> json) => JarDefinition(
        id: json['id'] as String?,
        name: json['name'] as String? ?? 'Jar',
        openingBalance: (json['openingBalance'] as num?)?.toDouble() ?? 0.0,
        targetAmount: (json['targetAmount'] as num?)?.toDouble(),
        note: json['note'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
        isArchived: json['isArchived'] as bool? ?? false,
      );

  JarDefinition copyWith({
    String? name,
    double? openingBalance,
    double? targetAmount,
    bool clearTarget = false,
    String? note,
    bool? isArchived,
  }) {
    return JarDefinition(
      id: id,
      name: name ?? this.name,
      openingBalance: openingBalance ?? this.openingBalance,
      targetAmount: clearTarget ? null : (targetAmount ?? this.targetAmount),
      note: note ?? this.note,
      createdAt: createdAt,
      isArchived: isArchived ?? this.isArchived,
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
  final double currentBalance;
  final List<JarTransactionEntry> entries;

  const LiveJarSummary({
    required this.jar,
    required this.totalIn,
    required this.totalOut,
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
      return LiveJarSummary(
        jar: jar,
        totalIn: totalIn,
        totalOut: totalOut,
        currentBalance: jar.openingBalance + totalIn - totalOut,
        entries: entries,
      );
    }).toList();
  }
}
