import 'package:flutter/material.dart';
import '../models/account_balance_model.dart';
import '../models/transaction_model.dart';
import '../services/quick_nav_controller.dart';
import '../services/reminder_calendar_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import 'swipe_to_delete_wrapper.dart';
import 'top_island_toast.dart';

/// Shared purple-pink gradient Bell Notification pill (Form & Hub)
/// showing Credit Card Bills Due + Due Recurring Transactions.
class DueNotificationsBellButton extends StatefulWidget {
  final ValueChanged<CreditCardDueBill>? onPayBill;
  final void Function(RecurringTransaction r, bool isEdit)? onLoadRecurring;

  const DueNotificationsBellButton({
    super.key,
    this.onPayBill,
    this.onLoadRecurring,
  });

  @override
  State<DueNotificationsBellButton> createState() => _DueNotificationsBellButtonState();
}

class _DueNotificationsBellButtonState extends State<DueNotificationsBellButton> {
  final StorageService _storage = StorageService.instance;
  LiveAccountBalanceSummary? _liveSummary;
  List<RecurringTransaction> _recurrings = [];

  @override
  void initState() {
    super.initState();
    _loadData();
    _storage.transactionsNotifier.addListener(_loadData);
    _storage.balanceConfigNotifier.addListener(_loadData);
    _storage.emiPlansNotifier.addListener(_loadData);
    _storage.recurringNotifier.addListener(_loadData);
  }

  @override
  void dispose() {
    _storage.transactionsNotifier.removeListener(_loadData);
    _storage.balanceConfigNotifier.removeListener(_loadData);
    _storage.emiPlansNotifier.removeListener(_loadData);
    _storage.recurringNotifier.removeListener(_loadData);
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final results = await Future.wait<dynamic>([
        _storage.getLiveAccountBalances(),
        _storage.getRecurringTransactions(),
      ]);
      if (!mounted) return;
      setState(() {
        _liveSummary = results[0] as LiveAccountBalanceSummary;
        _recurrings = results[1] as List<RecurringTransaction>;
      });
    } catch (_) {}
  }

  int get _dueRecurringCount {
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    return _recurrings.where((r) => !r.isPaused && !r.nextDueDate.isAfter(endOfToday)).length;
  }

  Future<void> _openSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF151932) : const Color(0xFFFFFBF8),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isDarkInner = Theme.of(ctx).brightness == Brightness.dark;
            final currentDue = _recurrings
                .where((r) => !r.isPaused && !r.nextDueDate.isAfter(endOfToday))
                .toList();
            final dueBills = _liveSummary?.dueBills ?? [];
            final totalCount = currentDue.length + dueBills.length;

            return ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.82,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              const Text('🔔', style: TextStyle(fontSize: 20)),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  dueBills.isNotEmpty && currentDue.isNotEmpty
                                      ? 'Due Notifications'
                                      : (dueBills.isNotEmpty ? 'Credit Card Bills' : 'Recurring Transactions'),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: isDarkInner ? Colors.white : const Color(0xFF1E293B),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (totalCount > 0) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEF4444),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '$totalCount',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.notifications_active_outlined, size: 20, color: Color(0xFF6366F1)),
                          tooltip: 'Sync Android Reminders',
                          onPressed: () async {
                            final count = await ReminderCalendarService.instance.syncUpcomingReminders();
                            if (!ctx.mounted) return;
                            TopIslandToast.show(
                              ctx,
                              message: 'Synced $count Android reminder(s)',
                              backgroundColor: const Color(0xFF6366F1),
                              icon: Icons.notifications_active_rounded,
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (totalCount == 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        child: Center(
                          child: Column(
                            children: [
                              const Text('🎉', style: TextStyle(fontSize: 32)),
                              const SizedBox(height: 8),
                              Text(
                                'All caught up!\nNo pending credit card bills or recurring transactions.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDarkInner ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (dueBills.isNotEmpty) ...[
                                Row(
                                  children: [
                                    const Text('💳', style: TextStyle(fontSize: 16)),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Credit Card Bills Due (${dueBills.length})',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: isDarkInner ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                ...dueBills.map((bill) {
                                  final isOverdue = bill.isOverdue;
                                  final isDueToday = bill.isDueToday;

                                  final statusBgColor = isOverdue
                                      ? const Color(0xFFEF4444).withValues(alpha: 0.15)
                                      : (isDueToday
                                          ? const Color(0xFFF59E0B).withValues(alpha: 0.15)
                                          : const Color(0xFF3B82F6).withValues(alpha: 0.12));

                                  final statusTextColor = isOverdue
                                      ? const Color(0xFFEF4444)
                                      : (isDueToday ? const Color(0xFFF59E0B) : const Color(0xFF3B82F6));

                                  final statusLabel = isOverdue
                                      ? 'Overdue'
                                      : (isDueToday ? 'Due Today' : 'Due in ${bill.daysUntilDue}d');

                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: isDarkInner ? const Color(0xFF1E2342) : Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: isOverdue
                                            ? const Color(0xFFEF4444).withValues(alpha: 0.6)
                                            : (isDarkInner ? const Color(0xFF2E365E) : const Color(0xFFE2E8F0)),
                                        width: isOverdue ? 1.5 : 1.0,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: isDarkInner ? 0.3 : 0.05),
                                          blurRadius: 6,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      bill.cardName,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 15,
                                                        fontWeight: FontWeight.bold,
                                                        color: isDarkInner ? Colors.white : const Color(0xFF1E293B),
                                                      ),
                                                    ),
                                                  ),
                                                  if (bill.sharedGroupName != null && bill.sharedGroupName!.isNotEmpty) ...[
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: isDarkInner ? const Color(0xFF312E81) : const Color(0xFFEEF2FF),
                                                        borderRadius: BorderRadius.circular(6),
                                                      ),
                                                      child: Text(
                                                        bill.sharedGroupName!,
                                                        style: const TextStyle(
                                                          fontSize: 10,
                                                          fontWeight: FontWeight.bold,
                                                          color: Color(0xFF6366F1),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: statusBgColor,
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                statusLabel,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: statusTextColor,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: isDarkInner ? const Color(0xFF151932) : const Color(0xFFF8FAFC),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Billed Amount',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color: isDarkInner ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    '₹${IndianCurrency.format(bill.billedAmount)}',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w600,
                                                      color: isDarkInner ? Colors.white70 : const Color(0xFF334155),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (bill.paidAmount > 0)
                                                Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'Paid So Far',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color: isDarkInner ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      '₹${IndianCurrency.format(bill.paidAmount)}',
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        fontWeight: FontWeight.w600,
                                                        color: Color(0xFF10B981),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              Column(
                                                crossAxisAlignment: CrossAxisAlignment.end,
                                                children: [
                                                  const Text(
                                                    'Remaining Due',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.bold,
                                                      color: Color(0xFFEF4444),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    '₹${IndianCurrency.format(bill.remainingDue)}',
                                                    style: const TextStyle(
                                                      fontSize: 14,
                                                      fontWeight: FontWeight.bold,
                                                      color: Color(0xFFEF4444),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Due Date: ${FinanceTransaction.formatDate(bill.dueDate)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isDarkInner ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.end,
                                          children: [
                                            IconButton(
                                              icon: const Icon(Icons.event_available_rounded, size: 18, color: Color(0xFF6366F1)),
                                              tooltip: 'Add to Android Calendar',
                                              visualDensity: VisualDensity.compact,
                                              onPressed: () async {
                                                await ReminderCalendarService.instance.addEventToAndroidCalendar(
                                                  title: 'Pay ${bill.cardName} Card Bill (₹${IndianCurrency.formatSmart(bill.remainingDue)})',
                                                  description: 'Billed: ₹${IndianCurrency.format(bill.billedAmount)}, Remaining Due: ₹${IndianCurrency.format(bill.remainingDue)}',
                                                  date: bill.dueDate,
                                                );
                                              },
                                            ),
                                            OutlinedButton.icon(
                                              style: OutlinedButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                visualDensity: VisualDensity.compact,
                                                side: BorderSide(
                                                  color: isDarkInner ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                                                ),
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                              ),
                                              icon: const Icon(Icons.check_circle_outline_rounded, size: 15, color: Color(0xFF10B981)),
                                              label: Text(
                                                'Mark Paid',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: isDarkInner ? Colors.white70 : const Color(0xFF334155),
                                                ),
                                              ),
                                              onPressed: () async {
                                                await _storage.markCreditCardBillPaid(bill.cardName, bill.cycleKey);
                                                await _loadData();
                                                setSheetState(() {});
                                                if (mounted) {
                                                  TopIslandToast.show(
                                                    context,
                                                    message: 'Marked ${bill.cardName} bill as paid',
                                                    backgroundColor: const Color(0xFF10B981),
                                                    icon: Icons.check_circle_outline_rounded,
                                                    duration: const Duration(seconds: 4),
                                                    actionLabel: 'Undo',
                                                    onAction: () async {
                                                      await _storage.markCreditCardBillUnpaid(bill.cardName);
                                                      await _loadData();
                                                    },
                                                  );
                                                }
                                                if ((_liveSummary?.totalDueBillsCount ?? 0) + currentDue.length == 0) {
                                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                                }
                                              },
                                            ),
                                            const SizedBox(width: 8),
                                            ElevatedButton.icon(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: const Color(0xFF0F766E),
                                                foregroundColor: Colors.white,
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                                visualDensity: VisualDensity.compact,
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                              ),
                                              icon: const Icon(Icons.flash_on_rounded, size: 15, color: Colors.amber),
                                              label: const Text(
                                                'Pay Bill',
                                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                              ),
                                              onPressed: () {
                                                Navigator.of(ctx).pop();
                                                if (widget.onPayBill != null) {
                                                  widget.onPayBill!(bill);
                                                } else {
                                                  QuickNavController.instance.openEntryWithDraft(
                                                    EntryDraft(
                                                      flow: 'Transfer',
                                                      purpose: 'Self Transfer',
                                                      narration: 'Cleared card bill',
                                                      amount: bill.remainingDue,
                                                      isSelfTransfer: true,
                                                      toPaymentType: 'Credit',
                                                      toAccount: bill.cardName,
                                                    ),
                                                  );
                                                }
                                              },
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                              if (currentDue.isNotEmpty) ...[
                                if (dueBills.isNotEmpty) const SizedBox(height: 12),
                                Row(
                                  children: [
                                    const Text('⏰', style: TextStyle(fontSize: 16)),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Recurring Transactions (${currentDue.length})',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: isDarkInner ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                ListView.separated(
                                  physics: const NeverScrollableScrollPhysics(),
                                  shrinkWrap: true,
                                  itemCount: currentDue.length,
                                  separatorBuilder: (_, _) => Divider(
                                    color: isDarkInner ? const Color(0xFF262C54) : const Color(0xFFF1E5DC),
                                  ),
                                  itemBuilder: (_, idx) {
                                    final r = currentDue[idx];
                                    final isDue = !r.nextDueDate.isAfter(endOfToday);
                                    final recBorder = Border.all(
                                      color: isDue
                                          ? (isDarkInner ? const Color(0xFFF59E0B) : const Color(0xFFFCD34D))
                                          : (isDarkInner ? const Color(0xFF2C3360) : const Color(0xFFE2E8F0)),
                                      width: isDue ? 1.5 : 1.0,
                                    );
                                    return SwipeToDeleteWrapper(
                                      key: ValueKey('recurring_${r.id}'),
                                      borderRadius: BorderRadius.circular(12),
                                      margin: const EdgeInsets.symmetric(vertical: 4),
                                      backgroundBorder: recBorder,
                                      rightLabel: 'EDIT',
                                      onSwipeRight: () {
                                        Navigator.of(ctx).pop();
                                        if (widget.onLoadRecurring != null) {
                                          widget.onLoadRecurring!(r, true);
                                        } else {
                                          QuickNavController.instance.pendingRecurring.value = (recurring: r, isForEdit: true);
                                          QuickNavController.instance.navigateTo('Entry');
                                        }
                                      },
                                      onDelete: () async {
                                        await _storage.deleteRecurringTransaction(r.id);
                                        await _loadData();
                                        setSheetState(() {});
                                        if (mounted) {
                                          TopIslandToast.show(
                                            context,
                                            message: 'Deleted recurrence: "${r.narration}"',
                                            backgroundColor: const Color(0xFFEF4444),
                                            icon: Icons.delete_outline_rounded,
                                          );
                                        }
                                      },
                                      child: InkWell(
                                        onTap: () {
                                          Navigator.of(ctx).pop();
                                          if (widget.onLoadRecurring != null) {
                                            widget.onLoadRecurring!(r, false);
                                          } else {
                                            QuickNavController.instance.pendingRecurring.value = (recurring: r, isForEdit: false);
                                            QuickNavController.instance.navigateTo('Entry');
                                          }
                                        },
                                        borderRadius: BorderRadius.circular(12),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                          decoration: BoxDecoration(
                                            color: isDarkInner
                                                ? (isDue ? const Color(0xFF262C54) : const Color(0xFF1E2442))
                                                : (isDue ? const Color(0xFFFEF3C7) : Colors.white),
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          child: Row(
                                            children: [
                                              CircleAvatar(
                                                radius: 16,
                                                backgroundColor: isDue
                                                    ? const Color(0xFFF59E0B).withValues(alpha: 0.15)
                                                    : const Color(0xFF64748B).withValues(alpha: 0.15),
                                                child: Text(
                                                  isDue ? '⏰' : '⏳',
                                                  style: const TextStyle(fontSize: 16),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      r.narration.isNotEmpty ? r.narration : 'Recurring Payment',
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontWeight: FontWeight.bold,
                                                        fontSize: 14,
                                                        color: isDarkInner ? Colors.white : const Color(0xFF1E293B),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Row(
                                                      children: [
                                                        Text(
                                                          FinanceTransaction.formatDate(r.nextDueDate),
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            fontWeight: FontWeight.w600,
                                                            color: isDue
                                                                ? (isDarkInner ? const Color(0xFFFCD34D) : const Color(0xFFB45309))
                                                                : (isDarkInner ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                                                          ),
                                                        ),
                                                        if (isDue) ...[
                                                          const SizedBox(width: 6),
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                            decoration: BoxDecoration(
                                                              color: const Color(0xFFEF4444),
                                                              borderRadius: BorderRadius.circular(4),
                                                            ),
                                                            child: const Text(
                                                              'DUE',
                                                              style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Text(
                                                '₹${IndianCurrency.formatSmart(r.totalAmount)}',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 15,
                                                  color: isDarkInner ? const Color(0xFF34D399) : const Color(0xFF059669),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalDueCount = (_liveSummary?.totalDueBillsCount ?? 0) + _dueRecurringCount;
    if (totalDueCount <= 0) return const SizedBox.shrink();

    final colors = AppThemeColors.of(context);
    return InkWell(
      onTap: _openSheet,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          gradient: colors.heroGradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: colors.heroGradStart.withValues(alpha: 0.30),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🔔', style: TextStyle(fontSize: 15)),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$totalDueCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
