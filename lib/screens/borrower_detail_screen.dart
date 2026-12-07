import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/transaction_model.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/borrower_export_dialog.dart';
import '../widgets/bulk_edit_transactions_dialog.dart';
import '../widgets/glass_surface.dart';
import '../widgets/top_island_toast.dart';
import '../widgets/transaction_details_dialog.dart';

class BorrowerDetailScreen extends StatefulWidget {
  final String borrowerName;
  final List<LoanEntry> initialEntries;

  const BorrowerDetailScreen({
    super.key,
    required this.borrowerName,
    required this.initialEntries,
  });

  @override
  State<BorrowerDetailScreen> createState() => _BorrowerDetailScreenState();
}

class _BorrowerDetailScreenState extends State<BorrowerDetailScreen> {
  static const String _linksKey = 'borrower_settlement_links_v1';
  late List<LoanEntry> _entries;
  Map<String, String> _settlementLinks = {};
  final Set<String> _selectedRefs = {};
  bool get _isSelectionActive => _selectedRefs.isNotEmpty;

  String _entryKey(LoanEntry e) => '${e.referenceId}_${e.date.millisecondsSinceEpoch}_${e.amount}_${e.isGiven}';

  void _toggleSelection(LoanEntry entry) {
    final k = _entryKey(entry);
    setState(() {
      if (_selectedRefs.contains(k)) {
        _selectedRefs.remove(k);
      } else {
        _selectedRefs.add(k);
      }
    });
  }

  void _clearSelection() {
    setState(() => _selectedRefs.clear());
  }

  void _selectAllEntries() {
    setState(() {
      _selectedRefs.addAll(_entries.map(_entryKey));
    });
  }

  Future<List<FinanceTransaction>> _resolveTransactionsForEntries(List<LoanEntry> entries) async {
    final allTxs = await StorageService.instance.getTransactions();
    final byRef = {for (final t in allTxs) t.referenceId: t};
    final result = <FinanceTransaction>[];
    final seenIds = <String>{};
    for (final entry in entries) {
      final tx = entry.parentTransaction ?? byRef[entry.referenceId];
      if (tx != null && seenIds.add(tx.id)) {
        result.add(tx);
      }
    }
    return result;
  }

  Future<void> _editBorrowerEntries(List<LoanEntry> entries) async {
    final txs = await _resolveTransactionsForEntries(entries);
    if (!mounted) return;
    if (txs.isEmpty) {
      TopIslandToast.showSnack(
        context,
        const SnackBar(
          content: Text('No editable transaction found for selected borrower log(s).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    _clearSelection();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    QuickNavController.instance.requestEditTransactions(txs);
  }

  Future<void> _bulkEditSelectedEntries() async {
    final selected = _entries.where((e) => _selectedRefs.contains(_entryKey(e))).toList();
    if (selected.isEmpty) return;
    final txs = await _resolveTransactionsForEntries(selected);
    if (!mounted) return;
    if (txs.isEmpty) {
      TopIslandToast.showSnack(
        context,
        const SnackBar(
          content: Text('No editable transactions found for selected logs.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final values = await BulkEditTransactionsDialog.show(
      context,
      itemCount: txs.length,
      itemLabel: txs.length == 1 ? 'log' : 'logs',
    );
    if (values == null || !values.hasAnyChange || !mounted) return;

    for (final tx in txs) {
      final updated = applyBulkEditToTransaction(tx, values);
      await StorageService.instance.saveTransaction(updated);
    }

    if (!mounted) return;
    _clearSelection();
    _reload();
    TopIslandToast.showSnack(
      context,
      SnackBar(
        content: Text('Updated ${txs.length} borrower log(s)!'),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _entries = _filterForBorrower(widget.initialEntries);
    _loadSettlementLinks();
    StorageService.instance.loansNotifier.addListener(_reload);
    StorageService.instance.transactionsNotifier.addListener(_reload);
  }

  Future<void> _loadSettlementLinks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_linksKey);
      final Map<String, String> merged = {};
      if (raw != null && raw.isNotEmpty) {
        merged.addAll(Map<String, String>.from(jsonDecode(raw) as Map));
      }
      final txs = await StorageService.instance.getTransactions();
      for (final tx in txs) {
        if (tx.settledReferenceId != null && tx.settledReferenceId!.isNotEmpty) {
          merged[tx.referenceId] = tx.settledReferenceId!;
          merged[tx.settledReferenceId!] = tx.referenceId;
        }
        if (tx.settledByReferenceId != null && tx.settledByReferenceId!.isNotEmpty) {
          merged[tx.referenceId] = tx.settledByReferenceId!;
          merged[tx.settledByReferenceId!] = tx.referenceId;
        }
      }
      if (mounted) setState(() => _settlementLinks = merged);
    } catch (_) {}
  }

  Future<void> _saveSettlementLink(String refA, String refB) async {
    if (refA.isEmpty || refB.isEmpty) return;
    _settlementLinks[refA] = refB;
    _settlementLinks[refB] = refA;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_linksKey, jsonEncode(_settlementLinks));
    } catch (_) {}
  }

  Future<void> _revokeSettlement(LoanEntry entry, String linkedRef) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Revoke Settlement?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: Text(
          'This will unlink ${entry.referenceId} ↔ $linkedRef and restore the pending balance.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    _settlementLinks.remove(entry.referenceId);
    _settlementLinks.remove(linkedRef);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_linksKey, jsonEncode(_settlementLinks));
    } catch (_) {}

    final allTxs = await StorageService.instance.getTransactions();
    for (final ref in [entry.referenceId, linkedRef]) {
      final idx = allTxs.indexWhere((t) => t.referenceId == ref);
      if (idx == -1) continue;
      final t = allTxs[idx];
      final isSyntheticSelfSettle = t.purpose == 'Self-Settled' && t.totalAmount == 0.0;
      if (isSyntheticSelfSettle) {
        await StorageService.instance.deleteTransaction(t.id, referenceId: t.referenceId);
      } else {
        await StorageService.instance.saveTransaction(
          FinanceTransaction(
            id: t.id,
            date: t.date,
            referenceId: t.referenceId,
            narration: t.narration,
            flow: t.flow,
            invoice: t.invoice,
            purpose: t.purpose,
            spentFor: t.spentFor,
            breakdowns: t.breakdowns,
            totalAmount: t.totalAmount,
            splitRecipients: t.splitRecipients,
            isSplitMode: t.isSplitMode,
            isSelfTransfer: t.isSelfTransfer,
            toBreakdowns: t.toBreakdowns,
            jarAllocations: t.jarAllocations,
            settledReferenceId: null,
            settledByReferenceId: null,
          ),
        );
      }
    }

    await _loadSettlementLinks();
    await _reload();
    if (!mounted) return;
    TopIslandToast.show(
      context,
      message: 'Settlement revoked (${entry.referenceId})',
      backgroundColor: const Color(0xFFF59E0B),
      icon: Icons.link_off_rounded,
    );
  }

  String? _getLinkedRef(LoanEntry entry) {
    final fromMap = _settlementLinks[entry.referenceId];
    if (fromMap != null && fromMap.isNotEmpty) return fromMap;
    final m = RegExp(r'\[(?:SettledBy|Settles):\s*([^\]]+)\]', caseSensitive: false)
        .firstMatch(entry.narration);
    return m?.group(1)?.trim();
  }

  @override
  void dispose() {
    StorageService.instance.loansNotifier.removeListener(_reload);
    StorageService.instance.transactionsNotifier.removeListener(_reload);
    super.dispose();
  }

  List<LoanEntry> _filterForBorrower(List<LoanEntry> source) {
    final target = widget.borrowerName.trim().toLowerCase();
    final list = source.where((e) => e.borrower.trim().toLowerCase() == target).toList();
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  Future<void> _reload() async {
    final all = await StorageService.instance.getLoanEntries();
    if (!mounted) return;
    setState(() {
      _entries = _filterForBorrower(all);
    });
  }

  Future<void> _openSettleOptionsSheet(double net, {LoanEntry? sourceEntry}) async {
    final isReceivable = net > 0;
    final settleAmt = net.abs();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final sourceLabel = sourceEntry != null
        ? (sourceEntry.narration.trim().isNotEmpty
            ? '${sourceEntry.narration.trim()} (${sourceEntry.referenceId})'
            : sourceEntry.referenceId)
        : widget.borrowerName;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? const Color(0xFF151932) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(sheetCtx).padding.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: colors.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Text(
                'Settle ₹${IndianCurrency.formatSmart(settleAmt)}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                sourceEntry != null
                    ? 'Settle entry: $sourceLabel'
                    : 'Choose how you want to settle this balance with ${widget.borrowerName}:',
                style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
              ),
              const SizedBox(height: 14),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colors.inputBorder),
                ),
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.14),
                  child: const Icon(Icons.payments_outlined, color: Color(0xFF10B981)),
                ),
                title: const Text('Record Payment Transaction', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  isReceivable
                      ? 'Log actual money received into your bank/cash/wallet'
                      : 'Log actual money paid from your bank/cash/wallet',
                  style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                ),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  QuickNavController.instance.openEntryWithDraft(
                    EntryDraft(
                      flow: isReceivable ? 'Deposit' : 'Withdraw',
                      purpose: isReceivable ? 'Loan Repayment Received' : 'Loan Settlement',
                      spentFor: 'Split',
                      amount: settleAmt,
                      narration: sourceEntry != null
                          ? 'Settlement for ${sourceEntry.referenceId}${sourceEntry.narration.trim().isNotEmpty ? ' (${sourceEntry.narration.trim()})' : ''}'
                          : (isReceivable
                              ? 'Settlement from ${widget.borrowerName}'
                              : 'Settlement to ${widget.borrowerName}'),
                      splitBorrower: widget.borrowerName,
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: const Color(0xFF8B5CF6).withValues(alpha: 0.45)),
                ),
                tileColor: const Color(0xFF8B5CF6).withValues(alpha: 0.06),
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFF8B5CF6).withValues(alpha: 0.16),
                  child: const Icon(Icons.done_all_rounded, color: Color(0xFF8B5CF6)),
                ),
                title: const Text("I'm Settling It (No Payment)", style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  'Clear this balance without affecting your bank, cash, or wallet balances',
                  style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                ),
                onTap: () async {
                  Navigator.of(sheetCtx).pop();
                  final now = DateTime.now();
                  final newRef = FinanceTransaction.generateReferenceId(now);
                  final baseNarration = sourceEntry != null
                      ? 'Settled ${sourceEntry.narration.trim().isNotEmpty ? sourceEntry.narration.trim() : sourceEntry.referenceId}'
                      : 'Self-settled without payment (${widget.borrowerName})';
                  final tx = FinanceTransaction(
                    date: now,
                    referenceId: newRef,
                    narration: baseNarration,
                    flow: isReceivable ? 'Deposit' : 'Withdraw',
                    invoice: '',
                    purpose: 'Self-Settled',
                    spentFor: 'Split',
                    breakdowns: const [],
                    totalAmount: 0.0,
                    isSplitMode: true,
                    settledReferenceId: sourceEntry?.referenceId,
                    splitRecipients: [
                      SplitRecipient(
                        name: widget.borrowerName,
                        amount: settleAmt,
                        percentage: 100.0,
                        isPersonal: false,
                      ),
                    ],
                  );
                  await StorageService.instance.saveTransaction(tx);
                  if (sourceEntry != null) {
                    await _saveSettlementLink(sourceEntry.referenceId, newRef);
                    final allTxs = await StorageService.instance.getTransactions();
                    final origIdx = allTxs.indexWhere((t) => t.referenceId == sourceEntry.referenceId);
                    if (origIdx != -1) {
                      final orig = allTxs[origIdx];
                      await StorageService.instance.saveTransaction(
                        FinanceTransaction(
                          id: orig.id,
                          date: orig.date,
                          referenceId: orig.referenceId,
                          narration: orig.narration,
                          flow: orig.flow,
                          invoice: orig.invoice,
                          purpose: orig.purpose,
                          spentFor: orig.spentFor,
                          breakdowns: orig.breakdowns,
                          totalAmount: orig.totalAmount,
                          splitRecipients: orig.splitRecipients,
                          isSplitMode: orig.isSplitMode,
                          isSelfTransfer: orig.isSelfTransfer,
                          toBreakdowns: orig.toBreakdowns,
                          jarAllocations: orig.jarAllocations,
                          settledReferenceId: orig.settledReferenceId,
                          settledByReferenceId: newRef,
                        ),
                      );
                    }
                  }
                  await _reload();
                  if (!mounted) return;
                  TopIslandToast.show(
                    context,
                    message: sourceEntry != null
                        ? 'Settled & tagged ${sourceEntry.referenceId} ↔ $newRef'
                        : 'Settled ₹${IndianCurrency.formatSmart(settleAmt)} without payment',
                    backgroundColor: const Color(0xFF8B5CF6),
                    icon: Icons.done_all_rounded,
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _copyStatementSummary(double given, double received, double net) {
    final buf = StringBuffer();
    buf.writeln('*${widget.borrowerName} — Balance Summary*');
    if (net > 0.01) {
      buf.writeln('Pending Receivable: ₹${IndianCurrency.format(net)}');
    } else if (net < -0.01) {
      buf.writeln('Pending Payable: ₹${IndianCurrency.format(net.abs())}');
    } else {
      buf.writeln('Status: Settled (₹0)');
    }
    buf.writeln('Total Given: ₹${IndianCurrency.format(given)}');
    buf.writeln('Total Received: ₹${IndianCurrency.format(received)}');
    buf.writeln('');
    buf.writeln('Recent Entries:');
    for (final e in _entries.take(10)) {
      final tag = e.isGiven ? 'Given' : 'Received';
      final narr = e.narration.trim().isNotEmpty ? ' (${e.narration.trim()})' : '';
      buf.writeln('• ${DateFormat('dd MMM yyyy').format(e.date)} — $tag ₹${IndianCurrency.format(e.amount)}$narr');
    }
    Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    HapticFeedback.lightImpact();
    TopIslandToast.showSnack(context, 
      const SnackBar(
        content: Text('Borrower summary copied to clipboard!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openTransactionByRef(String referenceId) async {
    final entryMatch = _entries.where((e) => e.referenceId == referenceId).toList();
    if (entryMatch.isNotEmpty) {
      await _openEntryDetails(entryMatch.first);
      return;
    }
    final allTxs = await StorageService.instance.getTransactions();
    final txMatch = allTxs.where((t) => t.referenceId == referenceId).toList();
    if (!mounted) return;
    if (txMatch.isNotEmpty) {
      await TransactionDetailsDialog.show(context, txMatch.first);
    } else {
      TopIslandToast.show(
        context,
        message: 'Referenced log $referenceId not found locally',
        backgroundColor: const Color(0xFFF59E0B),
        icon: Icons.info_outline_rounded,
      );
    }
  }

  Future<void> _openEntryDetails(LoanEntry entry) async {
    if (entry.parentTransaction != null) {
      await TransactionDetailsDialog.show(context, entry.parentTransaction!);
      return;
    }
    final allTxs = await StorageService.instance.getTransactions();
    final match = allTxs.where((t) => t.referenceId == entry.referenceId).toList();
    if (!mounted) return;
    if (match.isNotEmpty) {
      await TransactionDetailsDialog.show(context, match.first);
    } else {
      TopIslandToast.showSnack(context, 
        const SnackBar(
          content: Text('Full transaction details unavailable for this entry.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final borderColor = colors.inputBorder;
    final textPrimary = colors.textPrimary;
    final textSecondary = colors.textSecondary;
    const accent = Color(0xFF6366F1);

    double totalGiven = 0.0;
    double totalReceived = 0.0;
    final Map<String, ({DateTime month, double given, double received})> monthlyMap = {};
    final Map<String, ({double amount, int count})> typeMap = {};

    for (final e in _entries) {
      totalGiven += e.givenAmount;
      totalReceived += e.receivedAmount;

      final mKey = '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}';
      final prevM = monthlyMap[mKey];
      monthlyMap[mKey] = (
        month: DateTime(e.date.year, e.date.month, 1),
        given: (prevM?.given ?? 0.0) + e.givenAmount,
        received: (prevM?.received ?? 0.0) + e.receivedAmount,
      );

      final tKey = e.transactionType.trim().isEmpty ? 'General' : e.transactionType.trim();
      final prevT = typeMap[tKey];
      typeMap[tKey] = (
        amount: (prevT?.amount ?? 0.0) + e.amount,
        count: (prevT?.count ?? 0) + 1,
      );
    }

    final net = totalGiven - totalReceived;
    final recoveryPct = totalGiven > 0 ? ((totalReceived / totalGiven) * 100).clamp(0.0, 100.0) : 0.0;
    final lastDate = _entries.isNotEmpty ? _entries.first.date : null;
    final firstDate = _entries.isNotEmpty ? _entries.last.date : null;
    final daysSinceLast = lastDate != null ? DateTime.now().difference(lastDate).inDays : 0;

    final monthlyList = monthlyMap.values.toList()..sort((a, b) => b.month.compareTo(a.month));
    final typeList = typeMap.entries.toList()..sort((a, b) => b.value.amount.compareTo(a.value.amount));

    final netColor = net > 0.01
        ? const Color(0xFF10B981)
        : (net < -0.01 ? const Color(0xFFEF4444) : textSecondary);
    final netLabel = net > 0.01
        ? 'You will get'
        : (net < -0.01 ? 'You owe' : 'Settled');

    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: buildGlassAppBarFlexibleSpace(context),
          title: _isSelectionActive
              ? Text(
                  '${_selectedRefs.length} selected',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textPrimary),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.borrowerName,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: textPrimary),
                    ),
                    Text(
                      '${_entries.length} entries${lastDate != null ? ' · Last ${DateFormat('dd MMM yy').format(lastDate)}' : ''}',
                      style: TextStyle(fontSize: 11, color: textSecondary),
                    ),
                  ],
                ),
          actions: _isSelectionActive
              ? [
                  IconButton(
                    icon: const Icon(Icons.tune_rounded, color: Color(0xFF6366F1), size: 21),
                    tooltip: 'Bulk Edit Fields',
                    onPressed: _bulkEditSelectedEntries,
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_note_rounded, color: Color(0xFF0F766E), size: 22),
                    tooltip: 'Edit Selected',
                    onPressed: () {
                      final selected = _entries.where((e) => _selectedRefs.contains(_entryKey(e))).toList();
                      _editBorrowerEntries(selected);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.select_all_rounded, size: 21),
                    tooltip: 'Select All',
                    onPressed: _selectAllEntries,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 21),
                    tooltip: 'Cancel Selection',
                    onPressed: _clearSelection,
                  ),
                ]
              : [
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 20),
                    tooltip: 'Copy Reminder Summary',
                    onPressed: () => _copyStatementSummary(totalGiven, totalReceived, net),
                  ),
                  IconButton(
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 21),
                    tooltip: 'Export Borrower PDF',
                    onPressed: () {
                      BorrowerExportDialog.show(
                        context,
                        allEntries: _entries,
                        initialBorrower: widget.borrowerName,
                      );
                    },
                  ),
                ],
        ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Hero Summary Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [const Color(0xFF1E1B4B), const Color(0xFF312E81)]
                    : [const Color(0xFF4F46E5), const Color(0xFF6366F1)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      netLabel.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    if (net.abs() > 0.01 && daysSinceLast > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${daysSinceLast}d since last activity',
                          style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '₹${IndianCurrency.format(net.abs())}',
                  style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (recoveryPct / 100).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: Colors.white.withValues(alpha: 0.22),
                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF34D399)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Given: ₹${IndianCurrency.format(totalGiven)}',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      'Received: ₹${IndianCurrency.format(totalReceived)} (${recoveryPct.toStringAsFixed(0)}%)',
                      style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                if (firstDate != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Active since ${DateFormat('dd MMM yyyy').format(firstDate)}',
                    style: const TextStyle(color: Colors.white60, fontSize: 10.5),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 2. Quick Actions Row
          Row(
            children: [
              if (net.abs() > 0.01) ...[
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                    label: const Text('Settle Up'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => _openSettleOptionsSheet(net),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: const Text('Copy'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: accent.withValues(alpha: 0.45)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => _copyStatementSummary(totalGiven, totalReceived, net),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                  label: const Text('PDF'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    BorrowerExportDialog.show(
                      context,
                      allEntries: _entries,
                      initialBorrower: widget.borrowerName,
                    );
                  },
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // 3. Month-wise Breakdown
          if (monthlyList.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: glassTileDecoration(
                context,
                borderRadius: BorderRadius.circular(18),
                borderColor: borderColor,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Month-wise Breakdown',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary),
                  ),
                  const SizedBox(height: 10),
                  ...monthlyList.map((m) {
                    final mNet = m.given - m.received;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 78,
                            child: Text(
                              DateFormat('MMM yyyy').format(m.month),
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textPrimary),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'Given ₹${IndianCurrency.format(m.given)} · Rec ₹${IndianCurrency.format(m.received)}',
                              style: TextStyle(fontSize: 11.5, color: textSecondary),
                            ),
                          ),
                          Text(
                            '${mNet >= 0 ? '+' : '-'}₹${IndianCurrency.format(mNet.abs())}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: mNet >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 4. Category / Type Breakdown
          if (typeList.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: glassTileDecoration(
                context,
                borderRadius: BorderRadius.circular(18),
                borderColor: borderColor,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Activity Breakdown',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: typeList.map((t) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${t.key} (${t.value.count}): ₹${IndianCurrency.format(t.value.amount)}',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: textPrimary),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // 5. Itemized Timeline
          Text(
            'Itemized Timeline (${_entries.length})',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: textPrimary),
          ),
          const SizedBox(height: 10),
          ..._entries.map((entry) {
            final isGiven = entry.isGiven;
            final badgeColor = isGiven ? const Color(0xFFEF4444) : const Color(0xFF10B981);
            final linkedRef = _getLinkedRef(entry);
            final isAlreadySettled = linkedRef != null ||
                entry.narration.toLowerCase().contains('self-settled') ||
                entry.narration.toLowerCase().contains('settlement');
            final isSelected = _selectedRefs.contains(_entryKey(entry));
            return InkWell(
              borderRadius: BorderRadius.circular(12),
              onLongPress: () => _toggleSelection(entry),
              onTap: () => _isSelectionActive ? _toggleSelection(entry) : _openEntryDetails(entry),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: glassTileDecoration(
                  context,
                  borderRadius: BorderRadius.circular(14),
                  borderColor: isSelected
                      ? const Color(0xFF6366F1)
                      : (linkedRef != null
                          ? const Color(0xFF8B5CF6).withValues(alpha: 0.4)
                          : borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isGiven ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                            size: 16,
                            color: badgeColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.narration.trim().isNotEmpty
                                    ? entry.narration.trim()
                                    : (entry.transactionType.isNotEmpty ? entry.transactionType : 'Entry'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textPrimary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${DateFormat('dd MMM yyyy').format(entry.date)}${entry.account.isNotEmpty ? ' · ${entry.account}' : ''}',
                                style: TextStyle(fontSize: 11, color: textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${isGiven ? '-' : '+'}₹${IndianCurrency.format(entry.amount)}',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: isGiven ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                              ),
                            ),
                            Text(
                              isGiven ? 'Given' : 'Received',
                              style: TextStyle(fontSize: 10, color: textSecondary),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (entry.referenceId.isNotEmpty)
                            Text(
                              entry.referenceId,
                              style: TextStyle(fontSize: 10, color: textSecondary, fontFamily: 'monospace'),
                            ),
                          if (linkedRef != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _openTransactionByRef(linkedRef),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0xFF8B5CF6).withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.link_rounded, size: 12, color: Color(0xFF8B5CF6)),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Settled · $linkedRef',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF8B5CF6),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _revokeSettlement(entry, linkedRef),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0xFFEF4444).withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.link_off_rounded, size: 12, color: Color(0xFFEF4444)),
                                      SizedBox(width: 3),
                                      Text(
                                        'Revoke',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFEF4444),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          )
                        else if (!isAlreadySettled)
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _openSettleOptionsSheet(
                              isGiven ? entry.amount : -entry.amount,
                              sourceEntry: entry,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFF10B981).withValues(alpha: 0.4),
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.check_circle_outline_rounded, size: 12, color: Color(0xFF10B981)),
                                  SizedBox(width: 4),
                                  Text(
                                    'Settle',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF10B981),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(width: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _editBorrowerEntries([entry]),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFF6366F1).withValues(alpha: 0.35),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit_outlined, size: 12, color: Color(0xFF6366F1)),
                                SizedBox(width: 3),
                                Text(
                                  'Edit',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF6366F1),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
      ),
    );
  }
}
