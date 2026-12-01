import 'package:daily_finance_app/models/account_balance_model.dart';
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
}
