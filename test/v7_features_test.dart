import 'package:daily_finance_app/models/account_balance_model.dart';
import 'package:daily_finance_app/models/transaction_model.dart';
import 'package:daily_finance_app/screens/account_balances_screen.dart';
import 'package:daily_finance_app/services/storage_service.dart';
import 'package:flutter/material.dart';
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

  test('AccountBalanceCalculator tracks credit card annual and quarterly milestones', () {
    final now = DateTime.now();
    final config = AccountBalanceConfig(
      setupDate: DateTime(now.year, now.month, now.day),
      isConfigured: true,
      creditCardLimits: {
        'HDFC Millennia': const CreditCardLimit(
          totalLimit: 100000,
          milestoneTargetAmount: 100000,
          milestonePeriod: 'annual',
          milestoneTitle: 'Annual Fee Waiver',
          milestoneResetMonth: 1,
          milestoneResetDay: 1,
          milestoneInitialSpend: 25000,
        ),
        'Axis Ace': const CreditCardLimit(
          totalLimit: 80000,
          milestoneTargetAmount: 50000,
          milestonePeriod: 'quarterly',
          milestoneTitle: 'Quarterly Bonus',
          milestoneResetMonth: 1,
          milestoneResetDay: 1,
        ),
      },
    );

    final txs = [
      FinanceTransaction(
        date: now,
        referenceId: 'TX-1',
        narration: 'Flight booking',
        flow: 'Withdraw',
        invoice: '',
        purpose: 'Travel',
        spentFor: 'Self',
        breakdowns: [
          PaymentBreakdown(paymentType: 'Credit', account: 'HDFC Millennia', amount: 30000),
          PaymentBreakdown(paymentType: 'Credit', account: 'Axis Ace', amount: 55000),
        ],
        totalAmount: 85000,
      ),
    ];

    final summary = LiveAccountBalanceSummary.calculate(
      config: config,
      transactions: txs,
      categories: {
        'Bank Accounts': [],
        'Credit Cards': ['HDFC Millennia', 'Axis Ace'],
        'Wallets': [],
        'Rewards': [],
      },
    );

    final hdfc = summary.creditCardSummaries['HDFC Millennia']!;
    expect(hdfc.hasMilestone, true);
    expect(hdfc.milestoneCurrentSpend, 55000);
    expect(hdfc.milestoneRemaining, 45000);
    expect(hdfc.isMilestoneAchieved, false);
    expect(hdfc.milestoneProgress, closeTo(0.55, 0.001));

    final axis = summary.creditCardSummaries['Axis Ace']!;
    expect(axis.hasMilestone, true);
    expect(axis.milestoneCurrentSpend, 55000);
    expect(axis.milestoneRemaining, 0);
    expect(axis.isMilestoneAchieved, true);
    expect(axis.milestoneProgress, 1.0);
  });

  testWidgets('Deleting an account in Edit Mode stays in Edit Mode and preserves unsaved balances',
      (WidgetTester tester) async {
    await StorageService.instance.saveCategoryAccounts({
      'Bank Accounts': ['HDFC Bank', 'SBI Bank'],
      'Credit Cards': [],
      'Wallets': [],
      'Rewards': [],
    });
    await StorageService.instance.saveAccountBalanceConfig(
      AccountBalanceConfig(
        bankOpeningBalances: {'HDFC Bank': 50000.0, 'SBI Bank': 25000.0},
        isConfigured: true,
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: AccountBalancesScreen()));
    await tester.pumpAndSettle();

    // Enter Edit Mode
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    // Update HDFC Bank balance without saving yet (simulates CalculatorKeyboardSheet)
    final hdfcField = find.widgetWithText(TextField, '50000.00');
    expect(hdfcField, findsOneWidget);
    tester.widget<TextField>(hdfcField).controller!.text = '77777.00';
    await tester.pump();

    // Delete SBI Bank while in Edit Mode
    await tester.tap(find.byTooltip('Remove Account').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    // Should still be in Edit Mode and keep 77777.00
    expect(find.text('Edit Balances & Limits'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.widgetWithText(TextField, '77777.00'), findsOneWidget);
    expect(find.text('SBI Bank'), findsNothing);
  });
}
