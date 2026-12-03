import 'dart:convert';

class AccountNumberMapping {
  final String id;
  final String accountName;
  final String? paymentType;
  final String matchType; // 'last_digits', 'contains', 'exact', 'starts_with'
  final String pattern;

  const AccountNumberMapping({
    required this.id,
    required this.accountName,
    this.paymentType,
    required this.matchType,
    required this.pattern,
  });

  static const List<String> supportedMatchTypes = [
    'last_digits',
    'contains',
    'exact',
    'starts_with',
  ];

  static String labelForMatchType(String type) {
    switch (type) {
      case 'last_digits':
        return 'Last Digits Match';
      case 'contains':
        return 'Contains';
      case 'exact':
        return 'Exact Match';
      case 'starts_with':
        return 'Starts With';
      default:
        return type;
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'accountName': accountName,
        if (paymentType != null && paymentType!.isNotEmpty) 'paymentType': paymentType,
        'matchType': matchType,
        'pattern': pattern,
      };

  factory AccountNumberMapping.fromJson(Map<String, dynamic> json) {
    return AccountNumberMapping(
      id: (json['id'] ?? '').toString(),
      accountName: (json['accountName'] ?? '').toString(),
      paymentType: json['paymentType']?.toString(),
      matchType: (json['matchType'] ?? 'last_digits').toString(),
      pattern: (json['pattern'] ?? '').toString(),
    );
  }

  static String encodeList(List<AccountNumberMapping> items) {
    return jsonEncode(items.map((e) => e.toJson()).toList());
  }

  static List<AccountNumberMapping> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => AccountNumberMapping.fromJson(Map<String, dynamic>.from(e as Map)))
            .where((m) => m.accountName.isNotEmpty && m.pattern.trim().isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  /// Checks whether [rawAccountOrSms] matches this rule.
  bool matches(String rawAccountOrSms) {
    final pat = pattern.trim();
    if (pat.isEmpty) return false;
    final raw = rawAccountOrSms.trim();
    if (raw.isEmpty) return false;

    final rawLower = raw.toLowerCase();
    final patLower = pat.toLowerCase();

    switch (matchType) {
      case 'exact':
        if (rawLower == patLower) return true;
        final rawDigits = raw.replaceAll(RegExp(r'[^0-9]'), '');
        final patDigits = pat.replaceAll(RegExp(r'[^0-9]'), '');
        return patDigits.isNotEmpty && rawDigits == patDigits;

      case 'last_digits':
        final patDigits = pat.replaceAll(RegExp(r'[^0-9a-zA-Z]'), '').toLowerCase();
        if (patDigits.isEmpty) return false;
        // Extract account-like tokens (e.g. XX4821, *4821, 1234564821) or digits
        final tokenMatches = RegExp(r'[xX*\d]{3,}').allMatches(raw);
        for (final m in tokenMatches) {
          final tok = m.group(0)!.replaceAll(RegExp(r'[xX*]'), '').toLowerCase();
          if (tok.isNotEmpty && tok.endsWith(patDigits)) return true;
        }
        final allDigits = raw.replaceAll(RegExp(r'[^0-9]'), '');
        return allDigits.isNotEmpty && allDigits.endsWith(patDigits);

      case 'starts_with':
        if (rawLower.startsWith(patLower)) return true;
        final tokenMatches = RegExp(r'[a-zA-Z0-9*]+').allMatches(raw);
        for (final m in tokenMatches) {
          final tok = m.group(0)!.replaceAll(RegExp(r'[xX*]'), '').toLowerCase();
          if (tok.isNotEmpty && tok.startsWith(patLower)) return true;
        }
        return false;

      case 'contains':
      default:
        return rawLower.contains(patLower);
    }
  }

  /// Resolves the best matching mapping rule by priority:
  /// exact -> last_digits -> starts_with -> contains.
  static AccountNumberMapping? resolve(
    String rawAccountOrSms,
    List<AccountNumberMapping> rules,
  ) {
    if (rawAccountOrSms.trim().isEmpty || rules.isEmpty) return null;
    for (final priorityType in const ['exact', 'last_digits', 'starts_with', 'contains']) {
      for (final rule in rules) {
        if (rule.matchType == priorityType && rule.matches(rawAccountOrSms)) {
          return rule;
        }
      }
    }
    return null;
  }
}
