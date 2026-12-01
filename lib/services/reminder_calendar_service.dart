import 'dart:io';
import 'package:flutter/services.dart';
import '../services/storage_service.dart';
import '../utils/currency_formatter.dart';

class ReminderCalendarService {
  ReminderCalendarService._();
  static final ReminderCalendarService instance = ReminderCalendarService._();

  static const MethodChannel _channel = MethodChannel('daily_finance_app/calendar');

  Future<bool> addEventToAndroidCalendar({
    required String title,
    required String description,
    required DateTime date,
  }) async {
    if (Platform.environment.containsKey('FLUTTER_TEST') || !Platform.isAndroid) {
      return false;
    }
    try {
      final start = DateTime(date.year, date.month, date.day, 9, 0);
      final end = start.add(const Duration(hours: 1));
      final res = await _channel.invokeMethod<bool>('addToCalendar', {
        'title': title,
        'description': description,
        'beginMillis': start.millisecondsSinceEpoch,
        'endMillis': end.millisecondsSinceEpoch,
        'allDay': true,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Schedules Android notifications for upcoming Credit Card bills, EMIs, and Recurring rules.
  Future<int> syncUpcomingReminders() async {
    if (Platform.environment.containsKey('FLUTTER_TEST') || !Platform.isAndroid) {
      return 0;
    }
    int scheduled = 0;
    final now = DateTime.now();

    try {
      final summary = await StorageService.instance.getLiveAccountBalances();
      for (int i = 0; i < summary.dueBills.length; i++) {
        final bill = summary.dueBills[i];
        final trigger = DateTime(bill.dueDate.year, bill.dueDate.month, bill.dueDate.day, 9, 0);
        final fireAt = trigger.isAfter(now) ? trigger : now.add(const Duration(seconds: 15));
        await _channel.invokeMethod('scheduleReminder', {
          'id': 2000 + i,
          'title': '💳 Card Bill Due: ${bill.cardName}',
          'body': 'Remaining due: ₹${IndianCurrency.formatSmart(bill.remainingDue)}',
          'triggerAtMillis': fireAt.millisecondsSinceEpoch,
        });
        scheduled++;
      }

      final recurrings = await StorageService.instance.getRecurringTransactions();
      int recIdx = 0;
      for (final r in recurrings) {
        if (r.isPaused) continue;
        final trigger = DateTime(r.nextDueDate.year, r.nextDueDate.month, r.nextDueDate.day, 9, 0);
        final fireAt = trigger.isAfter(now) ? trigger : now.add(const Duration(seconds: 20));
        await _channel.invokeMethod('scheduleReminder', {
          'id': 3000 + recIdx,
          'title': '⏰ Recurring Due: ${r.narration.isNotEmpty ? r.narration : r.purpose}',
          'body': 'Amount: ₹${IndianCurrency.formatSmart(r.totalAmount)} (${r.frequency})',
          'triggerAtMillis': fireAt.millisecondsSinceEpoch,
        });
        recIdx++;
        scheduled++;
      }

      final emis = await StorageService.instance.getCachedEmiPlans();
      int emiIdx = 0;
      for (final plan in emis) {
        if (plan.status.toUpperCase() != 'ACTIVE') continue;
        final pending = plan.installments.where((inst) => !inst.isPaid).toList();
        if (pending.isEmpty) continue;
        final nextInst = pending.first;
        final trigger = DateTime(nextInst.billingDate.year, nextInst.billingDate.month, nextInst.billingDate.day, 9, 0);
        if (trigger.isAfter(now)) {
          await _channel.invokeMethod('scheduleReminder', {
            'id': 4000 + emiIdx,
            'title': '📆 EMI Due: ${plan.title}',
            'body': 'Installment #${nextInst.installmentNumber}: ₹${IndianCurrency.formatSmart(nextInst.totalDueWithTax)}',
            'triggerAtMillis': trigger.millisecondsSinceEpoch,
          });
          scheduled++;
        }
        emiIdx++;
      }
    } catch (_) {}

    return scheduled;
  }
}
