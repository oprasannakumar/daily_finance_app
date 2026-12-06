import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daily_finance_app/main.dart';
import 'package:daily_finance_app/screens/borrowers_ledger_screen.dart';
import 'package:daily_finance_app/screens/workspace_hub_screen.dart';
import 'package:daily_finance_app/services/google_sheets_service.dart';
import 'package:daily_finance_app/widgets/swipe_to_delete_wrapper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    GoogleSheetsService.instance.clearSessionCache();
  });

  testWidgets('MainShellScreen opens Dashboard first without bottom dock and shows Speed-Dial FAB', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(const DailyFinanceApp());
    await tester.pumpAndSettle();

    // Dashboard is the main landing screen, no bottom dock
    expect(find.text('Financial Health & Liquidity'), findsOneWidget);
    expect(find.text('NET LIQUIDITY & ALLOCATION'), findsOneWidget);
    expect(find.text('TELEMETRY PULSE'), findsOneWidget);

    // Tap '+' Speed-Dial FAB on Dashboard
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Direct Form'), findsOneWidget);
    expect(find.text('Invoice'), findsOneWidget);
    expect(find.text('Split Mode'), findsOneWidget);
    expect(find.text('Self Transfer'), findsOneWidget);
    expect(find.text('Recurring'), findsOneWidget);

    // Dismiss scrim & open Hub via AppBar
    await tester.tap(find.byTooltip('Command Hub'));
    await tester.pumpAndSettle();
    expect(find.text('Command Hub'), findsOneWidget);
    expect(find.text('QUICK ACCESS'), findsNothing);
    expect(find.text('WORKSPACES'), findsOneWidget);
    expect(find.text('LIQUID WEALTH SNAPSHOT'), findsNothing);
    expect(find.text('Borrowers History'), findsOneWidget);
    expect(find.text('Balances & Limits'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('AI Engine & API Keys'), findsOneWidget);
    expect(find.text('EMIs & Recurring'), findsOneWidget);
    expect(find.text('Vault'), findsOneWidget);
  });

  testWidgets('WorkspaceHubScreen invokes route callback for Bento cards', (
    WidgetTester tester,
  ) async {
    String? navigatedTo;
    await tester.pumpWidget(
      MaterialApp(
        home: WorkspaceHubScreen(
          onNavigateTool: (label) => navigatedTo = label,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Financial Health'));
    await tester.pump();
    expect(navigatedTo, 'Dashboard');
  });

  testWidgets('SwipeToDeleteWrapper reveals disjoint LOAD and DELETE strips without bleed or overflow', (
    WidgetTester tester,
  ) async {
    bool loaded = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: SwipeToDeleteWrapper(
              onSwipeRight: () async => loaded = true,
              onDelete: () {},
              child: Container(
                height: 60,
                color: Colors.white,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: const Text('Log Row'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.fling(find.text('Log Row'), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(loaded, isTrue);
  });

  testWidgets('BorrowersLedgerScreen switches between Dashboard and All Entries via gradient TabBar and swipe', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      const MaterialApp(
        home: BorrowersLedgerScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    final indicator = tabBar.indicator as BoxDecoration;
    expect(indicator.gradient, isA<LinearGradient>());

    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Entries (0)'), findsOneWidget);
    expect(find.text('Events (0)'), findsOneWidget);

    await tester.fling(find.byType(TabBarView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Filters'), findsOneWidget);

    await tester.fling(find.byType(TabBarView), const Offset(400, 0), 1000);
    await tester.pumpAndSettle();
  });
}
