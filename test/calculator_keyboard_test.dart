import 'package:daily_finance_app/widgets/calculator_keyboard_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CalculatorKeyboardSheet.evaluateExpression handles trailing operators safely', () {
    expect(CalculatorKeyboardSheet.evaluateExpression('2+'), 2.0);
    expect(CalculatorKeyboardSheet.evaluateExpression('15*'), 15.0);
    expect(CalculatorKeyboardSheet.evaluateExpression('100/2'), 50.0);
    expect(CalculatorKeyboardSheet.evaluateExpression('-5+8'), 3.0);
  });

  testWidgets('Consecutive operators replace previous operator (2 + - 3 -> 2 - 3)', (tester) async {
    double? appliedResult;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                appliedResult = await CalculatorKeyboardSheet.show(context, initialAmount: 0);
              },
              child: const Text('Open Calc'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Calc'));
    await tester.pumpAndSettle();

    // Tap 2, +, -, 3 -> should become 2-3 = -1
    await tester.tap(find.text('2'));
    await tester.pump();
    await tester.tap(find.text('+'));
    await tester.pump();
    await tester.tap(find.text('-'));
    await tester.pump();
    await tester.tap(find.text('3'));
    await tester.pump();

    expect(find.text('2-3'), findsOneWidget);
    expect(find.text('= ₹ -1'), findsOneWidget);

    await tester.tap(find.textContaining('Apply'));
    await tester.pumpAndSettle();
    expect(appliedResult, -1.0);
  });

  testWidgets('Duplicate decimal point in a single number is ignored', (tester) async {
    double? appliedResult;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                appliedResult = await CalculatorKeyboardSheet.show(context, initialAmount: 0);
              },
              child: const Text('Open Calc'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Calc'));
    await tester.pumpAndSettle();

    for (final k in ['1', '2', '.', '3', '.', '4']) {
      await tester.tap(find.text(k));
      await tester.pump();
    }

    expect(find.text('12.34'), findsOneWidget);
    await tester.tap(find.textContaining('Apply'));
    await tester.pumpAndSettle();
    expect(appliedResult, 12.34);
  });
}
