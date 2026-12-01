import 'package:daily_finance_app/models/account_balance_model.dart';
import 'package:daily_finance_app/models/auto_rule_model.dart';
import 'package:daily_finance_app/models/transaction_model.dart';
import 'package:daily_finance_app/services/auto_rule_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('CashAuditRecord calculates variance, shortage, excess and serializes cleanly', () {
    final now = DateTime(2026, 12, 1, 22, 0);
    final shortageAudit = CashAuditRecord(
      id: 'a1',
      timestamp: now,
      expectedTotal: 2500,
      physicalTotal: 2300,
      expectedDenominations: {500: 5},
      physicalDenominations: {500: 4, 200: 1, 100: 1},
      note: 'Missing 200 note',
    );
    expect(shortageAudit.variance, -200);
    expect(shortageAudit.isShortage, true);
    expect(shortageAudit.isMatched, false);

    final roundTrip = CashAuditRecord.fromJson(shortageAudit.toJson());
    expect(roundTrip.physicalTotal, 2300);
    expect(roundTrip.physicalDenominations[500], 4);
    expect(roundTrip.note, 'Missing 200 note');
  });

  test('AutoRuleEngine matches explicit rules first and falls back to recent patterns', () async {
    await AutoRuleEngine.instance.saveAllRules([
      const AutoClassificationRule(
        id: 'r1',
        name: 'Food Delivery',
        keyword: 'swiggy, zomato',
        matchType: 'contains',
        targetFlow: 'Withdraw',
        targetPurpose: 'Food',
        targetSpentFor: 'Self',
        targetPaymentType: 'UPI',
        targetAccount: 'HDFC Bank',
      ),
    ]);

    final explicit = await AutoRuleEngine.instance.evaluate(
      narration: 'Swiggy Dinner',
      amount: 450,
    );
    expect(explicit, isNotNull);
    expect(explicit!.ruleName, 'Food Delivery');
    expect(explicit.isFromPattern, false);
    expect(explicit.purpose, 'Food');
    expect(explicit.account, 'HDFC Bank');

    final pattern = await AutoRuleEngine.instance.evaluate(
      narration: 'Apollo Pharmacy',
      amount: 320,
      recentTransactions: [
        FinanceTransaction(
          date: DateTime.now(),
          referenceId: 'REF-1',
          narration: 'Apollo Pharmacy',
          flow: 'Withdraw',
          invoice: '',
          purpose: 'Medical',
          spentFor: 'Self',
          breakdowns: [PaymentBreakdown(paymentType: 'UPI', account: 'SBI', amount: 320)],
          totalAmount: 320,
        ),
      ],
    );
    expect(pattern, isNotNull);
    expect(pattern!.isFromPattern, true);
    expect(pattern.purpose, 'Medical');
    expect(pattern.account, 'SBI');
  });
}
