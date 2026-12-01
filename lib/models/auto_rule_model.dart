import 'dart:convert';

class RuleSplitTarget {
  final String name;
  final double percentage;

  const RuleSplitTarget({
    required this.name,
    required this.percentage,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'percentage': percentage,
      };

  factory RuleSplitTarget.fromJson(Map<String, dynamic> json) => RuleSplitTarget(
        name: json['name']?.toString() ?? '',
        percentage: (json['percentage'] as num?)?.toDouble() ?? 0.0,
      );
}

class AutoClassificationRule {
  final String id;
  final String name;
  final String keyword; // Comma-separated keywords or single phrase
  final String matchType; // 'contains', 'startsWith', 'exact'
  final double? minAmount;
  final double? maxAmount;
  final String? targetFlow;
  final String? targetPurpose;
  final String? targetSpentFor;
  final String? targetPaymentType;
  final String? targetAccount;
  final List<RuleSplitTarget> splitTargets;
  final bool isEnabled;
  final int priority;

  const AutoClassificationRule({
    required this.id,
    required this.name,
    required this.keyword,
    this.matchType = 'contains',
    this.minAmount,
    this.maxAmount,
    this.targetFlow,
    this.targetPurpose,
    this.targetSpentFor,
    this.targetPaymentType,
    this.targetAccount,
    this.splitTargets = const [],
    this.isEnabled = true,
    this.priority = 0,
  });

  bool matches(String narration, double amount) {
    if (!isEnabled) return false;
    final normNarr = narration.trim().toLowerCase();
    final kw = keyword.trim().toLowerCase();
    if (kw.isEmpty && minAmount == null && maxAmount == null) return false;

    if (kw.isNotEmpty) {
      final tokens = kw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      bool kwMatched = false;
      for (final token in tokens) {
        if (matchType == 'exact' && normNarr == token) {
          kwMatched = true;
          break;
        } else if (matchType == 'startsWith' && normNarr.startsWith(token)) {
          kwMatched = true;
          break;
        } else if (normNarr.contains(token)) {
          kwMatched = true;
          break;
        }
      }
      if (!kwMatched) return false;
    }

    if (minAmount != null && amount < minAmount!) return false;
    if (maxAmount != null && amount > maxAmount!) return false;
    return true;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'keyword': keyword,
        'matchType': matchType,
        'minAmount': minAmount,
        'maxAmount': maxAmount,
        'targetFlow': targetFlow,
        'targetPurpose': targetPurpose,
        'targetSpentFor': targetSpentFor,
        'targetPaymentType': targetPaymentType,
        'targetAccount': targetAccount,
        'splitTargets': splitTargets.map((s) => s.toJson()).toList(),
        'isEnabled': isEnabled,
        'priority': priority,
      };

  factory AutoClassificationRule.fromJson(Map<String, dynamic> json) => AutoClassificationRule(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Rule',
        keyword: json['keyword']?.toString() ?? '',
        matchType: json['matchType']?.toString() ?? 'contains',
        minAmount: (json['minAmount'] as num?)?.toDouble(),
        maxAmount: (json['maxAmount'] as num?)?.toDouble(),
        targetFlow: json['targetFlow']?.toString(),
        targetPurpose: json['targetPurpose']?.toString(),
        targetSpentFor: json['targetSpentFor']?.toString(),
        targetPaymentType: json['targetPaymentType']?.toString(),
        targetAccount: json['targetAccount']?.toString(),
        splitTargets: (json['splitTargets'] as List? ?? [])
            .map((e) => RuleSplitTarget.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        isEnabled: json['isEnabled'] as bool? ?? true,
        priority: (json['priority'] as num?)?.toInt() ?? 0,
      );

  static String encodeList(List<AutoClassificationRule> rules) =>
      jsonEncode(rules.map((r) => r.toJson()).toList());

  static List<AutoClassificationRule> decodeList(String raw) {
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => AutoClassificationRule.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }
}
