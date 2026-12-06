import 'package:daily_finance_app/models/account_balance_model.dart';
import 'package:daily_finance_app/models/account_mapping_model.dart';
import 'package:daily_finance_app/models/purpose_mapping_model.dart';
import 'package:daily_finance_app/models/jar_model.dart';
import 'package:daily_finance_app/models/transaction_model.dart';
import 'package:daily_finance_app/screens/account_balances_screen.dart';
import 'package:daily_finance_app/screens/borrower_detail_screen.dart';
import 'package:daily_finance_app/screens/emi_manager_screen.dart';
import 'package:daily_finance_app/screens/jars_screen.dart';
import 'package:daily_finance_app/screens/manage_details_screen.dart';
import 'package:daily_finance_app/screens/transaction_form_screen.dart';
import 'package:daily_finance_app/screens/vault_screen.dart';
import 'package:daily_finance_app/screens/workspace_hub_screen.dart';
import 'package:daily_finance_app/services/ai_transaction_service.dart';
import 'package:daily_finance_app/services/clipboard_transaction_parser.dart';
import 'package:daily_finance_app/services/google_sheets_service.dart';
import 'package:daily_finance_app/services/quick_nav_controller.dart';
import 'package:daily_finance_app/services/storage_service.dart';
import 'package:daily_finance_app/services/upi_image_extractor_service.dart';
import 'package:daily_finance_app/widgets/other_input_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('LiveJarSummary calculates deposits, withdrawals, and multi-jar splits accurately', () {
    final jarA = JarDefinition(
      id: 'jar-maint',
      name: 'Apartment Maintenance',
      openingBalance: 1000,
      targetAmount: 10000,
    );
    final jarB = JarDefinition(
      id: 'jar-water',
      name: 'Water Tank Fund',
      openingBalance: 0,
    );

    final txs = [
      FinanceTransaction(
        date: DateTime(2026, 12, 1),
        referenceId: 'TX-1',
        narration: 'Flat 101 & 102 Maintenance',
        flow: 'Deposit',
        invoice: '',
        purpose: 'Maintenance',
        spentFor: 'Self',
        breakdowns: [PaymentBreakdown(paymentType: 'UPI', account: 'HDFC Bank', amount: 5000)],
        totalAmount: 5000,
        jarAllocations: [
          JarAllocation(jarId: 'jar-maint', jarName: 'Apartment Maintenance', amount: 3500),
          JarAllocation(jarId: 'jar-water', jarName: 'Water Tank Fund', amount: 1500),
        ],
      ),
      FinanceTransaction(
        date: DateTime(2026, 12, 2),
        referenceId: 'TX-2',
        narration: 'Lift servicing',
        flow: 'Withdraw',
        invoice: '',
        purpose: 'Maintenance',
        spentFor: 'Self',
        breakdowns: [PaymentBreakdown(paymentType: 'UPI', account: 'HDFC Bank', amount: 1200)],
        totalAmount: 1200,
        jarAllocations: [
          JarAllocation(jarId: 'jar-maint', jarName: 'Apartment Maintenance', amount: 1200),
        ],
      ),
    ];

    final summaries = LiveJarSummary.calculateAll(jars: [jarA, jarB], transactions: txs);
    expect(summaries.length, 2);

    final maint = summaries[0];
    expect(maint.totalIn, 3500);
    expect(maint.totalOut, 1200);
    expect(maint.currentBalance, 3300); // 1000 + 3500 - 1200
    expect(maint.entries.length, 2);

    final water = summaries[1];
    expect(water.totalIn, 1500);
    expect(water.totalOut, 0);
    expect(water.currentBalance, 1500);
  });

  test('FinanceTransaction serializes settledReferenceId and settledByReferenceId without polluting invoice', () {
    final tx = FinanceTransaction(
      date: DateTime(2026, 12, 2),
      referenceId: 'REF-NEW',
      narration: 'Settled Dinner',
      flow: 'Deposit',
      invoice: 'INV-999',
      purpose: 'Self-Settled',
      spentFor: 'Split',
      breakdowns: const [],
      totalAmount: 0,
      settledReferenceId: 'REF-ORIG',
      settledByReferenceId: null,
    );

    final roundTrip = FinanceTransaction.fromJson(tx.toJson());
    expect(roundTrip.invoice, 'INV-999');
    expect(roundTrip.settledReferenceId, 'REF-ORIG');
    expect(roundTrip.settledByReferenceId, isNull);
  });

  testWidgets('showOtherInputDialog filters historical suggestions and shows contact picker when enabled',
      (WidgetTester tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showOtherInputDialog(
                    ctx,
                    title: 'Custom Spent For',
                    suggestions: const ['Alice', 'Bob', 'Apartment Guard'],
                    showContactPicker: true,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Pick from Contacts'), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'guard');
    await tester.pump();
    expect(find.text('Apartment Guard'), findsOneWidget);
    expect(find.text('Alice'), findsNothing);

    await tester.tap(find.text('Apartment Guard'));
    await tester.pumpAndSettle();
    expect(result, 'Apartment Guard');
  });

  testWidgets('JarsScreen renders jars and opens detail screen', (WidgetTester tester) async {
    await StorageService.instance.saveJar(
      JarDefinition(id: 'j1', name: 'Apartment Maintenance', openingBalance: 2500),
    );

    await tester.pumpWidget(const MaterialApp(home: JarsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Apartment Maintenance'), findsOneWidget);
    expect(find.text('₹2,500'), findsWidgets);

    await tester.tap(find.text('Apartment Maintenance'));
    await tester.pumpAndSettle();
    expect(find.text('Current Jar Balance'), findsOneWidget);
  });

  test('Full Statement row formats and parses Jars JSON in Column K after Reference ID', () {
    final tx = FinanceTransaction(
      date: DateTime(2026, 12, 2),
      referenceId: 'REF-JAR-1',
      narration: 'Maintenance Fee',
      flow: 'Deposit',
      invoice: '',
      purpose: 'Maintenance',
      spentFor: 'Self',
      breakdowns: [PaymentBreakdown(paymentType: 'UPI', account: 'HDFC Bank', amount: 3000)],
      totalAmount: 3000,
      jarAllocations: const [
        JarAllocation(jarId: 'j1', jarName: 'Apartment', amount: 2000),
        JarAllocation(jarId: 'j2', jarName: 'Water', amount: 1000),
      ],
    );

    final row = GoogleSheetsService.instance.formatTransactionRow(tx);
    expect(row.length, 12);
    expect(row[9], 'REF-JAR-1'); // Col J: Reference
    expect(row[10], contains('Apartment')); // Col K: Jars JSON

    final parsed = GoogleSheetsService.instance.parseRowToTransaction(row);
    expect(parsed, isNotNull);
    expect(parsed!.jarAllocations.length, 2);
    expect(parsed.jarAllocations[0].jarName, 'Apartment');
    expect(parsed.jarAllocations[0].amount, 2000);
    expect(parsed.jarAllocations[1].jarName, 'Water');
    expect(parsed.jarAllocations[1].amount, 1000);
  });

  test('StorageService persists Jar definitions and Vault JSON payloads', () async {
    await StorageService.instance.saveAllJars([
      JarDefinition(id: 'j-sync', name: 'Corpus Fund', openingBalance: 5000),
    ], triggerBackup: false);
    await StorageService.instance.saveVaultTemplatesJson([
      {'id': 'vt1', 'title': 'Bank Logins', 'fields': []},
    ], triggerBackup: false);
    await StorageService.instance.saveVaultRecordsJson([
      {'id': 'vr1', 'templateId': 'vt1', 'values': {'f1': 'HDFC'}, 'createdAt': '2026-12-02T15:00:00.000'},
    ], triggerBackup: false);

    final jars = await StorageService.instance.getJars();
    final vt = await StorageService.instance.getVaultTemplatesJson();
    final vr = await StorageService.instance.getVaultRecordsJson();

    expect(jars.length, 1);
    expect(jars.first.name, 'Corpus Fund');
    expect(vt.first['title'], 'Bank Logins');
    expect(vr.first['templateId'], 'vt1');
  });

  test('LiveAccountBalanceSummary.totalCreditCardLimit deduplicates shared limit groups', () {
    final config = AccountBalanceConfig(
      isConfigured: true,
      creditCardLimits: {
        'Axis Flipkart': const CreditCardLimit(
          totalLimit: 150000,
          sharedGroupName: 'Axis Cards',
          groupTotalLimit: 150000,
        ),
        'Axis Ace': const CreditCardLimit(
          totalLimit: 150000,
          sharedGroupName: 'axis cards ',
          groupTotalLimit: 150000,
        ),
        'Axis MyZone': const CreditCardLimit(
          totalLimit: 150000,
          sharedGroupName: 'Axis Cards',
          groupTotalLimit: 150000,
        ),
      },
    );

    final summary = LiveAccountBalanceSummary.calculate(
      config: config,
      transactions: const [],
      categories: const {
        'Bank Accounts': [],
        'Credit Cards': ['Axis Flipkart', 'Axis Ace', 'Axis MyZone'],
        'Wallets': [],
        'Rewards': [],
      },
    );

    expect(summary.totalCreditCardLimit, 150000);
  });

  testWidgets('Editing a jar-tagged transaction loads its jar allocation into TransactionFormScreen', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await StorageService.instance.saveAllJars([
      JarDefinition(id: 'jar-1', name: 'Vacation Jar', openingBalance: 0, targetAmount: 5000),
    ], triggerBackup: false);

    final tx = FinanceTransaction(
      date: DateTime(2026, 12, 2),
      narration: 'Flight booking',
      invoice: '',
      purpose: 'Travel',
      spentFor: 'Self',
      flow: 'Withdraw',
      totalAmount: 500,
      breakdowns: [
        PaymentBreakdown(paymentType: 'UPI', account: 'HDFC', amount: 500),
      ],
      referenceId: 'REF-JAR-EDIT-1',
      jarAllocations: [
        const JarAllocation(jarId: 'jar-1', jarName: 'Vacation Jar', amount: 500),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: TransactionFormScreen(),
      ),
    );
    await tester.pumpAndSettle();

    QuickNavController.instance.requestEditTransactions([tx]);
    await tester.pumpAndSettle();

    expect(find.text('Flight booking'), findsOneWidget);
    expect(find.textContaining('Allocated: ₹500'), findsOneWidget);
    expect(find.text('Vacation Jar'), findsOneWidget);
  });

  testWidgets('WorkspaceHubScreen hides QUICK ACCESS and orders all 10 workspaces in 2-column grid', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(
        home: WorkspaceHubScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('QUICK ACCESS'), findsNothing);
    expect(find.text('WORKSPACES'), findsOneWidget);

    final expectedOrder = [
      'Financial Health',
      'Balances & Limits',
      'History',
      'Borrowers History',
      'Invoice Studio',
      'EMIs & Recurring',
      'AI Engine & API Keys',
      'Parameters',
      'Jars & Funds',
      'Vault',
    ];
    for (final title in expectedOrder) {
      expect(find.text(title), findsOneWidget);
    }
    for (int i = 0; i < expectedOrder.length - 1; i++) {
      final a = tester.getCenter(find.text(expectedOrder[i]));
      final b = tester.getCenter(find.text(expectedOrder[i + 1]));
      expect((a.dy - b.dy).abs() < 20 ? a.dx < b.dx : a.dy < b.dy, isTrue,
          reason: '${expectedOrder[i]} should appear before ${expectedOrder[i + 1]}');
    }
  });

  testWidgets('EmiManagerScreen recurring tab shows top hints and pause/resume button instead of 3-dots', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await StorageService.instance.saveAllRecurringTransactions([
      RecurringTransaction(
        id: 'rec-ui-1',
        narration: 'Netflix Plan',
        purpose: 'Entertainment',
        spentFor: 'Self',
        flow: 'Withdraw',
        totalAmount: 649,
        frequency: 'Monthly',
        nextDueDate: DateTime(2026, 12, 10),
        breakdowns: [PaymentBreakdown(paymentType: 'Card', account: 'HDFC', amount: 649)],
      ),
    ]);

    await tester.pumpWidget(
      const MaterialApp(
        home: EmiManagerScreen(initialTabIndex: 1),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Netflix Plan'), findsOneWidget);
    expect(find.textContaining('Swipe left to delete'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert_rounded), findsNothing);
    expect(find.byIcon(Icons.pause_circle_filled_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.pause_circle_filled_rounded));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.play_circle_fill_rounded), findsOneWidget);
  });

  testWidgets('AccountBalancesScreen shows search bar except on Cash In Hand and filters accounts', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await StorageService.instance.saveCategoryAccounts({
      'Bank Accounts': ['HDFC Bank', 'SBI Savings'],
      'Credit Cards': ['Axis Ace'],
      'Wallets': ['Paytm'],
      'Rewards': ['Amazon Pay'],
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: AccountBalancesScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search accounts...'), findsOneWidget);
    expect(find.text('HDFC Bank'), findsOneWidget);
    expect(find.text('SBI Savings'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'HDFC');
    await tester.pumpAndSettle();
    expect(find.text('HDFC Bank'), findsOneWidget);
    expect(find.text('SBI Savings'), findsNothing);

    await tester.tap(find.text('Cash In Hand'));
    await tester.pumpAndSettle();
    expect(find.text('Search accounts...'), findsNothing);
  });

  testWidgets('VaultScreen new form uses Title / Label as placeholder instead of pre-filled text', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const MaterialApp(
        home: VaultScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pumpAndSettle();

    expect(find.text('Design Vault Form'), findsOneWidget);
    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    final firstFieldCtrl = fields[1].controller!;
    expect(firstFieldCtrl.text, isEmpty);
    expect(fields[1].decoration?.hintText, 'Title / Label');
  });

  test('Full Statement row formats and parses Settlement Link in Column L after Jars JSON', () {
    final tx = FinanceTransaction(
      date: DateTime(2026, 12, 3),
      referenceId: 'REF-SETTLE-1',
      narration: 'Split lunch',
      flow: 'Withdraw',
      invoice: '',
      purpose: 'Food',
      spentFor: 'Self',
      breakdowns: [PaymentBreakdown(paymentType: 'UPI', account: 'HDFC', amount: 500)],
      totalAmount: 500,
      settledByReferenceId: 'REF-SETTLE-2',
    );

    final row = GoogleSheetsService.instance.formatTransactionRow(tx);
    expect(row.length, 12);
    expect(row[11], contains('REF-SETTLE-2'));

    final parsed = GoogleSheetsService.instance.parseRowToTransaction(row);
    expect(parsed, isNotNull);
    expect(parsed!.settledByReferenceId, 'REF-SETTLE-2');
  });

  testWidgets('AccountBalancesScreen restricts milestone reset month (1-12) and day by month (Feb<=28)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await StorageService.instance.saveCategoryAccounts({
      'Bank Accounts': [],
      'Credit Cards': ['Axis Ace'],
      'Wallets': [],
      'Rewards': [],
    });
    await StorageService.instance.saveAccountBalanceConfig(
      AccountBalanceConfig(
        isConfigured: true,
        creditCardLimits: {
          'Axis Ace': const CreditCardLimit(
            totalLimit: 100000,
            milestoneTargetAmount: 50000,
            milestoneResetMonth: 1,
            milestoneResetDay: 31,
          ),
        },
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: AccountBalancesScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Credit Cards'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    final monthField = find.widgetWithText(TextField, 'Reset Month (1-12)');
    final dayField = find.widgetWithText(TextField, 'Reset Day (1-31)');
    await tester.ensureVisible(monthField);
    await tester.pumpAndSettle();

    await tester.enterText(monthField, '2');
    await tester.pumpAndSettle();
    final dayCtrl = tester.widget<TextField>(dayField).controller!;
    expect(dayCtrl.text, '28');

    await tester.enterText(dayField, '30');
    await tester.pumpAndSettle();
    expect(dayCtrl.text, '28');

    await tester.enterText(monthField, '13');
    await tester.pumpAndSettle();
    final monthCtrl = tester.widget<TextField>(monthField).controller!;
    expect(monthCtrl.text, '2');
  });

  testWidgets('BorrowerDetailScreen allows revoking a settled transaction', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    final origTx = FinanceTransaction(
      date: DateTime(2026, 12, 1),
      referenceId: 'REF-ORIG-1',
      narration: 'Dinner split',
      flow: 'Withdraw',
      invoice: '',
      purpose: 'Food',
      spentFor: 'Split',
      breakdowns: [PaymentBreakdown(paymentType: 'UPI', account: 'HDFC', amount: 1000)],
      totalAmount: 1000,
      isSplitMode: true,
      splitRecipients: [
        SplitRecipient(name: 'Rahul', amount: 500, percentage: 50, isPersonal: false),
      ],
      settledByReferenceId: 'REF-SET-1',
    );
    final settleTx = FinanceTransaction(
      date: DateTime(2026, 12, 2),
      referenceId: 'REF-SET-1',
      narration: 'Settled Dinner split',
      flow: 'Deposit',
      invoice: '',
      purpose: 'Self-Settled',
      spentFor: 'Split',
      breakdowns: const [],
      totalAmount: 0,
      isSplitMode: true,
      settledReferenceId: 'REF-ORIG-1',
      splitRecipients: [
        SplitRecipient(name: 'Rahul', amount: 500, percentage: 100, isPersonal: false),
      ],
    );
    await StorageService.instance.saveTransaction(origTx);
    await StorageService.instance.saveTransaction(settleTx);
    final entries = await StorageService.instance.getLoanEntries();

    await tester.pumpWidget(
      MaterialApp(
        home: BorrowerDetailScreen(
          borrowerName: 'Rahul',
          initialEntries: entries.where((e) => e.borrower == 'Rahul').toList(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Revoke'), findsNWidgets(2));
    await tester.tap(find.text('Revoke').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Revoke'));
    await tester.pumpAndSettle();

    expect(find.text('Revoke'), findsNothing);
    expect(find.text('Settle'), findsOneWidget);
  });

  test('ClipboardTransactionParser parses dd/MMM/yyyy date and detects structured vs raw SMS', () {
    const structured = '''
📅 Date: 03/Dec/2026
📱 App: PhonePe
👤 Name: BONU R KRISHNA DURGA PRASAD
🆔 ID: T2612030811192185748838
📝 Msg: null
💰 Amount: 1500
💸 Charges: 0
📊 Direction: IN
⇄ Type: UPI
🏢 Account: SBI
🏷️ Category: Transfer to Others
🔗 Ref: REF-20261203-NEQY
''';

    expect(ClipboardTransactionParser.isStructuredFormat(structured), isTrue);
    final drafts = ClipboardTransactionParser.parse(structured);
    expect(drafts.length, 1);
    expect(drafts.first.date, DateTime(2026, 12, 3));
    expect(drafts.first.flow, 'Deposit');
    expect(drafts.first.amount, 1500);
    expect(drafts.first.narration, 'Received from BONU R KRISHNA DURGA PRASAD');

    const rawSms = 'INR 1,500.00 debited from A/c XX4821 on 03/Dec/2026 to Amazon India. UTR 261203889911.';
    expect(ClipboardTransactionParser.isStructuredFormat(rawSms), isFalse);
  });

  test('AccountNumberMapping resolves last_digits, contains, exact, and starts_with + SMS extraction', () {
    final mappings = [
      const AccountNumberMapping(
        id: 'm1',
        accountName: 'HDFC Savings',
        paymentType: 'UPI',
        matchType: 'last_digits',
        pattern: '4821',
      ),
      const AccountNumberMapping(
        id: 'm2',
        accountName: 'Axis Ace',
        paymentType: 'Credit Card',
        matchType: 'contains',
        pattern: 'AXIS99',
      ),
    ];

    final m1 = AccountNumberMapping.resolve('A/c XX4821', mappings);
    expect(m1?.accountName, 'HDFC Savings');
    final m2 = AccountNumberMapping.resolve('Card ending AXIS9901', mappings);
    expect(m2?.accountName, 'Axis Ace');

    final parsedSms = AiTransactionService.instance.parseBankSmsLocally(
      smsText: 'Rs. 1,500.00 debited from A/c XX4821 on 03/Dec/2026 to Amazon India. Ref: 261203889911',
      availablePurposes: const ['Shopping', 'Food'],
      accountMappings: mappings,
    );
    expect(parsedSms.flow, 'Withdraw');
    expect(parsedSms.amount, 1500.0);
    expect(parsedSms.date, DateTime(2026, 12, 3));
    expect(parsedSms.account, 'HDFC Savings');
    expect(parsedSms.paymentType, 'UPI');
    expect(parsedSms.transactionId, '261203889911');
  });

  testWidgets('ManageDetailsScreen A/c Mappings tab allows adding an account mapping rule', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await StorageService.instance.saveCategoryAccounts({
      'Bank Accounts': ['HDFC Savings'],
      'Credit Cards': [],
      'Wallets': [],
      'Rewards': [],
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: ManageDetailsScreen(initialCategory: 'A/c Mappings'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No Account Number Mappings yet'), findsOneWidget);
    await tester.tap(find.text('Add Mapping Rule'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
      '4821',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('4821'), findsOneWidget);
    expect(find.text('HDFC Savings'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);

    // Tapping in View Mode does not open Edit dialog
    await tester.tap(find.text('4821'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Account Mapping'), findsNothing);

    // Switch to Edit Mode -> tapping opens Edit dialog
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4821'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Account Mapping'), findsOneWidget);
  });

  testWidgets('Tapping Auto-Fill clears existing form state first before parsing SMS', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await StorageService.instance.saveCategoryAccounts({
      'Bank Accounts': ['HDFC Savings'],
      'Credit Cards': [],
      'Wallets': [],
      'Rewards': [],
    });
    await StorageService.instance.saveAccountMapping(
      const AccountNumberMapping(
        id: 'm1',
        accountName: 'HDFC Savings',
        paymentType: 'UPI',
        matchType: 'last_digits',
        pattern: '4821',
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: TransactionFormScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Put raw SMS into Narration (which should be cleared first, then replaced by parsed SMS)
    final narrField = find.widgetWithText(TextField, 'Enter description');
    await tester.ensureVisible(narrField);
    await tester.enterText(
      narrField,
      'Rs. 1,500.00 debited from A/c XX4821 on 03/Dec/2026 to Amazon India. UTR 261203889911',
    );
    await tester.pump();

    await tester.ensureVisible(find.text('Auto-Fill'));
    await tester.tap(find.text('Auto-Fill'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Paid to Amazon India'), findsOneWidget);
    expect(find.text('HDFC Savings'), findsOneWidget);
  });

  test('Self Transfer Cash Entry assigns positive ATM withdrawal cash to To leg, preserving Debit Card / UPI / Net From type', () {
    for (final fromType in const ['Debit Card', 'UPI', 'Net']) {
      final assignToTo = GoogleSheetsService.shouldAssignCashEntryToDestination(
        isTo: false,
        isFrom: false,
        isOutflow: false,
        fromPaymentType: fromType,
        fromAccount: 'SBI',
        toPaymentType: 'Cash',
        toAccount: 'Cash',
        toDenomsAlreadySet: false,
      );
      expect(assignToTo, isTrue, reason: '$fromType -> Cash should attach cash denoms to To leg');
    }

    // Cash deposit into bank (Cash -> SBI): cash entry is outflow from Cash (From leg)
    final assignDepositToTo = GoogleSheetsService.shouldAssignCashEntryToDestination(
      isTo: false,
      isFrom: false,
      isOutflow: true,
      fromPaymentType: 'Cash',
      fromAccount: 'Cash',
      toPaymentType: 'Bank',
      toAccount: 'SBI',
      toDenomsAlreadySet: false,
    );
    expect(assignDepositToTo, isFalse);
  });

  testWidgets('Cash-Denomination Audit shows Matched when physical counts match Exp counts even if a cash log lacks denominations', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await StorageService.instance.saveCategoryAccounts({
      'Bank Accounts': [],
      'Credit Cards': [],
      'Wallets': [],
      'Rewards': [],
    });
    await StorageService.instance.saveAccountBalanceConfig(
      AccountBalanceConfig(
        isConfigured: true,
        cashOpeningDenominations: const {500: 10, 100: 5}, // ₹5,500
      ),
    );
    // Cash log of ₹140 without denominations (causes ledger total ₹5,360 vs denom sum ₹5,500)
    await StorageService.instance.saveTransaction(
      FinanceTransaction(
        date: DateTime.now(),
        referenceId: 'REF-CASH-NODENOM',
        narration: 'Auto-filled cash snack',
        flow: 'Withdraw',
        invoice: '',
        purpose: 'Food',
        spentFor: 'Self',
        breakdowns: [PaymentBreakdown(paymentType: 'Cash', account: 'Cash', amount: 140)],
        totalAmount: 140,
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: AccountBalancesScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cash In Hand'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Run Cash-Denomination Audit'));
    await tester.tap(find.text('Run Cash-Denomination Audit'));
    await tester.pumpAndSettle();

    expect(find.text('Matched ✓'), findsOneWidget);
    expect(find.textContaining('differs from denomination sum'), findsOneWidget);
  });

  test('UpiImageExtractorService parses PhonePe & GPay OCR text and resolves account mappings', () {
    final mappings = [
      AccountNumberMapping(
        id: 'm1',
        accountName: 'HDFC Savings',
        paymentType: 'UPI',
        matchType: 'last_digits',
        pattern: '4821',
      ),
    ];

    const phonePeOcr = '''
PhonePe
Transaction Successful
06 Dec 2026
Paid to
SWIGGY INDIA
swiggy@ybl
₹450
Debited from
XXXXXX4821 ₹450
UTR: 612345678901
''';
    final resOut = UpiImageExtractorService.parseRecognizedText(
      phonePeOcr,
      accountMappings: mappings,
      availablePurposes: const ['Food', 'Shopping', 'Others'],
    );
    expect(resOut.app, 'PhonePe');
    expect(resOut.flow, 'Withdraw');
    expect(resOut.amount, 450.0);
    expect(resOut.account, 'HDFC Savings');
    expect(resOut.paymentType, 'UPI');
    expect(resOut.transactionId, '612345678901');
    expect(resOut.purpose, 'Food');
    expect(resOut.date, DateTime(2026, 12, 6));

    const gpayOcr = '''
Google Pay
Received from
RAHUL SHARMA
rahul@okicici
₹1,200.00
05-12-2026
''';
    final resIn = UpiImageExtractorService.parseRecognizedText(
      gpayOcr,
      accountMappings: mappings,
      availablePurposes: const ['Food', 'Others'],
    );
    expect(resIn.app, 'Google Pay');
    expect(resIn.flow, 'Deposit');
    expect(resIn.amount, 1200.0);
    expect(resIn.name, 'RAHUL SHARMA');
    expect(resIn.buildNarration(), 'Received from RAHUL SHARMA');

    // Verify PhonePe bill extraction with itemized Bill Amount + Convenience Fee
    const billOcr = '''
Bill Payment Successful
06:21 PM on 03 Dec 2026
Electricity bill paid
Central Power Distribution Company Ltd. of Andhra Pradesh (APCPDCL)
Bill Amount +₹5, 864
Convenience fee(inclusive of GST)
+₹123.14
Total Amount ₹5, 987.14
PhonePe Transaction ID
NB26120318201454156968002
UTR:307197694930
''';
    final resBill = UpiImageExtractorService.parseRecognizedText(
      billOcr,
      accountMappings: mappings,
      availablePurposes: const ['Bills', 'Food', 'Others'],
    );
    expect(resBill.amount, 5864.0);
    expect(resBill.charges, 123.14);
    expect(resBill.purpose, 'Bills');
    expect(resBill.flow, 'Withdraw');
    expect(resBill.transactionId, '307197694930');
    expect(resBill.message, 'Electricity bill paid');
    expect(
      resBill.buildNarration(),
      'Paid to Central Power Distribution Company Ltd. of Andhra Pradesh (APCPDCL) - Electricity bill paid',
    );

    // Ensure amounts starting with 7 (like ₹734 and ₹763.70) are NEVER stripped
    const amt734 = '''
PhonePe
Paid to
LOCAL STORE
₹734
06 Dec 2026
''';
    final res734 = UpiImageExtractorService.parseRecognizedText(
      amt734,
      accountMappings: mappings,
      availablePurposes: const ['Shopping', 'Others'],
    );
    expect(res734.amount, 734.0);

    const amt763 = '''
Google Pay
Paid to
SUPER MARKET
₹763.70
06 Dec 2026
''';
    final res763 = UpiImageExtractorService.parseRecognizedText(
      amt763,
      accountMappings: mappings,
      availablePurposes: const ['Shopping', 'Others'],
    );
    expect(res763.amount, 763.70);

    // Ensure ₹50 misread as 750 on header reconciles to 50 when ₹50 appears on debited line
    const misread50 = '''
PhonePe
Paid to
LOCAL SHOP 750
Debited from
XXXXXX9989 ₹50
06 Dec 2026
''';
    final res50 = UpiImageExtractorService.parseRecognizedText(
      misread50,
      accountMappings: mappings,
      availablePurposes: const ['Shopping', 'Others'],
    );
    expect(res50.amount, 50.0);

    // Ensure itemized math reconciles ₹548 misread as 7548 when 548 + 11.46 == 559.46
    const misreadItemized = '''
PhonePe
Recharge successful
Mobile recharged
Airtel Prepaid
Recharge Amount 7548
Convenience fee ₹11.46
Total Amount ₹559.46
06 Dec 2026
''';
    final resItemized = UpiImageExtractorService.parseRecognizedText(
      misreadItemized,
      accountMappings: mappings,
      availablePurposes: const ['Bills', 'Others'],
    );
    expect(resItemized.amount, 548.0);
    expect(resItemized.charges, 11.46);

    // Ensure custom PurposeMapping overrides default category based on message
    final customPurposeMappings = [
      const PurposeMapping(
        id: 'pm_custom_pet',
        purpose: 'Pet Care',
        matchType: 'contains',
        pattern: 'pedigree, dog food, vet',
      ),
    ];
    const petOcr = '''
PhonePe
Paid to
PAWS STORE
Message
bought pedigree 3kg
₹650
06 Dec 2026
''';
    final resPet = UpiImageExtractorService.parseRecognizedText(
      petOcr,
      accountMappings: mappings,
      availablePurposes: const ['Pet Care', 'Shopping', 'Others'],
      purposeMappings: customPurposeMappings,
    );
    expect(resPet.purpose, 'Pet Care');
    expect(resPet.amount, 650.0);
  });

  testWidgets('ManageDetailsScreen Purpose Mappings tab allows adding a purpose mapping rule', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await StorageService.instance.savePurposes(['Food', 'Bills', 'Pet Care', 'Others']);

    await tester.pumpWidget(
      const MaterialApp(
        home: ManageDetailsScreen(initialCategory: 'Purpose Mappings'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Purpose Mappings'), findsOneWidget);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('Map Message to Purpose'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'pedigree, dog food');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final saved = await StorageService.instance.getPurposeMappings();
    expect(saved.any((m) => m.pattern.contains('pedigree')), isTrue);
  });
}
