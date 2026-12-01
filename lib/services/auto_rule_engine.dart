import 'package:shared_preferences/shared_preferences.dart';
import '../models/auto_rule_model.dart';
import '../models/transaction_model.dart';

class RuleMatchResult {
  final String ruleName;
  final bool isFromPattern;
  final String? flow;
  final String? purpose;
  final String? spentFor;
  final String? paymentType;
  final String? account;
  final List<RuleSplitTarget> splitTargets;

  const RuleMatchResult({
    required this.ruleName,
    this.isFromPattern = false,
    this.flow,
    this.purpose,
    this.spentFor,
    this.paymentType,
    this.account,
    this.splitTargets = const [],
  });
}

class AutoRuleEngine {
  AutoRuleEngine._();
  static final AutoRuleEngine instance = AutoRuleEngine._();

  static const String _rulesKey = 'auto_classification_rules_v1';
  List<AutoClassificationRule>? _cachedRules;

  Future<List<AutoClassificationRule>> getRules() async {
    if (_cachedRules != null) return List<AutoClassificationRule>.from(_cachedRules!);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_rulesKey);
    if (raw == null || raw.isEmpty) {
      _cachedRules = [];
      return [];
    }
    try {
      _cachedRules = AutoClassificationRule.decodeList(raw)
        ..sort((a, b) => a.priority.compareTo(b.priority));
    } catch (_) {
      _cachedRules = [];
    }
    return List<AutoClassificationRule>.from(_cachedRules!);
  }

  Future<void> saveAllRules(List<AutoClassificationRule> rules) async {
    _cachedRules = List<AutoClassificationRule>.from(rules);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_rulesKey, AutoClassificationRule.encodeList(_cachedRules!));
  }

  Future<void> saveRule(AutoClassificationRule rule) async {
    final rules = await getRules();
    final idx = rules.indexWhere((r) => r.id == rule.id);
    if (idx != -1) {
      rules[idx] = rule;
    } else {
      rules.add(rule);
    }
    await saveAllRules(rules);
  }

  Future<void> deleteRule(String id) async {
    final rules = await getRules();
    rules.removeWhere((r) => r.id == id);
    await saveAllRules(rules);
  }

  /// Evaluates explicit rules first, then falls back to recent transaction pattern matching.
  Future<RuleMatchResult?> evaluate({
    required String narration,
    required double amount,
    List<FinanceTransaction> recentTransactions = const [],
  }) async {
    final cleanNarr = narration.trim();
    final rules = await getRules();

    for (final rule in rules) {
      if (rule.matches(cleanNarr, amount)) {
        return RuleMatchResult(
          ruleName: rule.name,
          isFromPattern: false,
          flow: rule.targetFlow,
          purpose: rule.targetPurpose,
          spentFor: rule.targetSpentFor,
          paymentType: rule.targetPaymentType,
          account: rule.targetAccount,
          splitTargets: rule.splitTargets,
        );
      }
    }

    // Recent-pattern fallback when narration has >= 3 chars
    if (cleanNarr.length >= 3 && recentTransactions.isNotEmpty) {
      final lowerNarr = cleanNarr.toLowerCase();
      final matches = recentTransactions.where((t) {
        final tn = t.narration.trim().toLowerCase();
        return tn.isNotEmpty && (tn.contains(lowerNarr) || lowerNarr.contains(tn));
      }).take(5).toList();

      if (matches.isNotEmpty) {
        final first = matches.first;
        final pb = first.breakdowns.isNotEmpty ? first.breakdowns.first : null;
        return RuleMatchResult(
          ruleName: 'Recent Pattern',
          isFromPattern: true,
          flow: first.flow,
          purpose: first.purpose.isNotEmpty ? first.purpose : null,
          spentFor: first.spentFor.isNotEmpty ? first.spentFor : null,
          paymentType: pb?.paymentType,
          account: pb?.account,
        );
      }
    }

    return null;
  }
}
