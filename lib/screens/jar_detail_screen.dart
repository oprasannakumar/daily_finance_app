import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/jar_model.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/glass_surface.dart';
import '../widgets/invoice_details_dialog.dart';
import '../widgets/transaction_details_dialog.dart';

class JarDetailScreen extends StatefulWidget {
  final LiveJarSummary initialSummary;

  const JarDetailScreen({super.key, required this.initialSummary});

  @override
  State<JarDetailScreen> createState() => _JarDetailScreenState();
}

class _JarDetailScreenState extends State<JarDetailScreen> {
  final StorageService _storage = StorageService.instance;
  late LiveJarSummary _summary;
  String _flowFilter = 'All'; // All, In, Out
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _summary = widget.initialSummary;
    _storage.transactionsNotifier.addListener(_reload);
    _storage.jarsNotifier.addListener(_reload);
  }

  @override
  void dispose() {
    _storage.transactionsNotifier.removeListener(_reload);
    _storage.jarsNotifier.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final all = await _storage.getLiveJarSummaries(includeArchived: false);
    final match = all.where((s) => s.jar.id == _summary.jar.id).toList();
    if (!mounted) return;
    if (match.isNotEmpty) {
      setState(() => _summary = match.first);
    }
  }

  Future<void> _editJar() async {
    final nameCtrl = TextEditingController(text: _summary.jar.name);
    final openingCtrl = TextEditingController(
      text: _summary.jar.openingBalance > 0 ? _summary.jar.openingBalance.toStringAsFixed(0) : '',
    );
    final targetCtrl = TextEditingController(
      text: _summary.jar.targetAmount != null && _summary.jar.targetAmount! > 0
          ? _summary.jar.targetAmount!.toStringAsFixed(0)
          : '',
    );
    final monthlyCtrl = TextEditingController(
      text: _summary.jar.monthlyContribution > 0
          ? _summary.jar.monthlyContribution.toStringAsFixed(0)
          : '',
    );
    DateTime startDate = _summary.jar.contributionStartDate ?? DateTime.now();
    final noteCtrl = TextEditingController(text: _summary.jar.note);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Container(
          padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF151932) : const Color(0xFFF8FAFC),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Edit Jar', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: 'Jar Name',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: openingCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Opening Balance (₹)',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: targetCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Target (Optional ₹)',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: monthlyCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Monthly Auto-Share (₹)',
                          hintText: '0',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: startDate,
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2035),
                          );
                          if (picked != null) {
                            setSheetState(() => startDate = picked);
                          }
                        },
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'Start Date',
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text(
                            DateFormat('dd MMM yy').format(startDate),
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: InputDecoration(
                    labelText: 'Note (Optional)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF6366F1),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      final openAmt = double.tryParse(openingCtrl.text.trim()) ?? 0.0;
                      final targetAmt = double.tryParse(targetCtrl.text.trim());
                      final monthlyAmt = double.tryParse(monthlyCtrl.text.trim()) ?? 0.0;
                      await _storage.saveJar(
                        _summary.jar.copyWith(
                          name: name,
                          openingBalance: openAmt,
                          targetAmount: (targetAmt != null && targetAmt > 0) ? targetAmt : null,
                          clearTarget: targetAmt == null || targetAmt <= 0,
                          note: noteCtrl.text.trim(),
                          monthlyContribution: monthlyAmt > 0 ? monthlyAmt : 0.0,
                          contributionStartDate: monthlyAmt > 0 ? startDate : null,
                          clearContributionStartDate: monthlyAmt <= 0,
                        ),
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      await _reload();
                    },
                    child: const Text('Save Changes', style: TextStyle(fontWeight: FontWeight.bold)),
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

  Future<void> _openContributeSheet({JarContributionEntry? existing}) async {
    final isEdit = existing != null;
    final amountCtrl = TextEditingController(
      text: isEdit
          ? (existing.amount == existing.amount.roundToDouble()
              ? existing.amount.toInt().toString()
              : existing.amount.toStringAsFixed(2))
          : '',
    );
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    DateTime contribDate = existing?.date ?? DateTime.now();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Container(
              padding: EdgeInsets.fromLTRB(18, 14, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF151932) : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.add_circle_outline_rounded, color: Color(0xFF10B981)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isEdit
                                ? 'Edit Contribution'
                                : 'Contribute to ${_summary.jar.name}',
                            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: amountCtrl,
                            autofocus: true,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: 'Amount (₹)',
                              hintText: '0',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: contribDate,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2035),
                              );
                              if (picked != null) {
                                setSheetState(() => contribDate = picked);
                              }
                            },
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Date',
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: Text(
                                DateFormat('dd MMM yy').format(contribDate),
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: 'Note',
                        hintText: 'e.g. My share for trip / event',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          final amt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                          if (amt <= 0) return;
                          final updatedEntry = JarContributionEntry(
                            id: existing?.id,
                            date: contribDate,
                            amount: amt,
                            note: noteCtrl.text.trim(),
                          );
                          final updatedList = isEdit
                              ? _summary.jar.contributions
                                  .map((c) => c.id == existing.id ? updatedEntry : c)
                                  .toList()
                              : [..._summary.jar.contributions, updatedEntry];
                          await _storage.saveJar(
                            _summary.jar.copyWith(contributions: updatedList),
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          await _reload();
                        },
                        child: Text(
                          isEdit ? 'Save Changes' : 'Add Contribution',
                          style: const TextStyle(fontWeight: FontWeight.bold),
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

  Future<void> _deleteContribution(String contribId) async {
    final updated = _summary.jar.contributions.where((c) => c.id != contribId).toList();
    await _storage.saveJar(_summary.jar.copyWith(contributions: updated));
    await _reload();
  }

  Future<void> _showContributionDetailSheet(JarContributionEntry c) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final colors = AppThemeColors.of(ctx);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF151932) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.volunteer_activism_rounded,
                      color: Color(0xFF10B981),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.note.trim().isNotEmpty ? c.note.trim() : 'Direct Contribution',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          '${_summary.jar.name} • Direct Contribution',
                          style: TextStyle(fontSize: 12, color: colors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '+₹${IndianCurrency.formatSmart(c.amount)}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Date', style: TextStyle(fontSize: 12.5, color: colors.textSecondary)),
                  Text(
                    DateFormat('dd MMM yyyy').format(c.date),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Expense Tracking', style: TextStyle(fontSize: 12.5, color: colors.textSecondary)),
                  Text(
                    'Included in Financial Health',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colors.textPrimary),
                  ),
                ],
              ),
              if (c.note.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Note', style: TextStyle(fontSize: 12.5, color: colors.textSecondary)),
                    const SizedBox(width: 16),
                    Flexible(
                      child: Text(
                        c.note.trim(),
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.textPrimary),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFEF4444),
                        side: const BorderSide(color: Color(0xFFEF4444), width: 1.4),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Delete', style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: ctx,
                          builder: (dlgCtx) => AlertDialog(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            title: const Text('Delete Contribution'),
                            content: const Text('Are you sure you want to remove this contribution from the jar?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dlgCtx, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
                                onPressed: () => Navigator.pop(dlgCtx, true),
                                child: const Text('Delete'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true) {
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _deleteContribution(c.id);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.edit_rounded, size: 18),
                      label: const Text('Edit', style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openContributeSheet(existing: c);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _deleteJar() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Jar?'),
        content: Text(
          'Delete "${_summary.jar.name}"? Existing transactions will remain in your history.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _storage.deleteJar(_summary.jar.id);
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final filtered = _summary.entries.where((e) {
      if (_flowFilter == 'In' && !e.isDeposit) return false;
      if (_flowFilter == 'Out' && e.isDeposit) return false;
      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final matchNar = e.transaction.narration.toLowerCase().contains(q);
        final matchRef = e.transaction.referenceId.toLowerCase().contains(q);
        final matchPur = e.transaction.purpose.toLowerCase().contains(q);
        if (!matchNar && !matchRef && !matchPur) return false;
      }
      return true;
    }).toList();

    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: buildGlassAppBarFlexibleSpace(context),
          title: Text(
            _summary.jar.name,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit Jar',
              onPressed: _editJar,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444)),
              tooltip: 'Delete Jar',
              onPressed: _deleteJar,
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: colors.inputBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Current Jar Balance',
                          style: TextStyle(fontSize: 12, color: colors.textSecondary, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '₹${IndianCurrency.formatSmart(_summary.currentBalance)}',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: _summary.currentBalance >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                          ),
                        ),
                        if (_summary.jar.note.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(_summary.jar.note, style: TextStyle(fontSize: 12, color: colors.textSecondary)),
                        ],
                        if (_summary.progress != null) ...[
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: _summary.progress!,
                              minHeight: 7,
                              backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF6366F1)),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Target: ₹${IndianCurrency.formatSmart(_summary.jar.targetAmount!)} (${(_summary.progress! * 100).toStringAsFixed(0)}%)',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colors.textSecondary),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _statPill('Opening', _summary.jar.openingBalance, const Color(0xFF64748B)),
                            const SizedBox(width: 8),
                            _statPill('Collected (+)', _summary.totalIn, const Color(0xFF10B981)),
                            const SizedBox(width: 8),
                            _statPill('Spent (-)', _summary.totalOut, const Color(0xFFEF4444)),
                          ],
                        ),
                        if (_summary.autoContributionTotal > 0) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6366F1).withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.28)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Auto Monthly Share (${_summary.autoContributionMonths} mo × ₹${IndianCurrency.formatSmart(_summary.jar.monthlyContribution)})',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF6366F1),
                                  ),
                                ),
                                Text(
                                  '+₹${IndianCurrency.formatSmart(_summary.autoContributionTotal)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF10B981),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_summary.manualContributionTotal > 0) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.28)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Direct Contributions (${_summary.jar.contributions.length})',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F766E),
                                  ),
                                ),
                                Text(
                                  '+₹${IndianCurrency.formatSmart(_summary.manualContributionTotal)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF10B981),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: _openContributeSheet,
                            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                            label: const Text(
                              'Contribute',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      hintText: 'Search jar transactions...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      isDense: true,
                      filled: true,
                      fillColor: isDark ? const Color(0xFF1E1E2E) : Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final f in const ['All', 'In', 'Out']) ...[
                        ChoiceChip(
                          label: Text(f == 'All' ? 'All (${_summary.entries.length})' : (f == 'In' ? 'Deposits (+)' : 'Withdraws (-)')),
                          selected: _flowFilter == f,
                          onSelected: (_) => setState(() => _flowFilter = f),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: Builder(
                builder: (context) {
                  final q = _searchQuery.trim().toLowerCase();
                  final filteredContribs = _flowFilter == 'Out'
                      ? const <JarContributionEntry>[]
                      : _summary.jar.contributions.where((c) {
                          if (q.isEmpty) return true;
                          return c.note.toLowerCase().contains(q) ||
                              'contribution'.contains(q);
                        }).toList();

                  final timelineItems = <({
                    DateTime date,
                    JarContributionEntry? contrib,
                    JarTransactionEntry? txEntry,
                  })>[
                    for (final c in filteredContribs)
                      (date: c.date, contrib: c, txEntry: null),
                    for (final e in filtered)
                      (date: e.transaction.date, contrib: null, txEntry: e),
                  ]..sort((a, b) => b.date.compareTo(a.date));

                  return ListView(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                    children: [
                      if (timelineItems.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Text(
                              'No jar transactions found',
                              style: TextStyle(color: colors.textSecondary, fontSize: 13),
                            ),
                          ),
                        ),
                      ...timelineItems.map((item) {
                        if (item.contrib != null) {
                          final c = item.contrib!;
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _showContributionDetailSheet(c),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFF10B981).withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(
                                      Icons.volunteer_activism_rounded,
                                      size: 18,
                                      color: Color(0xFF10B981),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          c.note.trim().isNotEmpty ? c.note.trim() : 'Direct Contribution',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${DateFormat('dd MMM yyyy').format(c.date)} • Contribution (Expense)',
                                          style: TextStyle(fontSize: 11, color: colors.textSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '+₹${IndianCurrency.formatSmart(c.amount)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                      color: Color(0xFF10B981),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        final entry = item.txEntry!;
                        final tx = entry.transaction;
                        final color = entry.isDeposit ? const Color(0xFF10B981) : const Color(0xFFEF4444);
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => TransactionDetailsDialog.show(context, tx),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: colors.inputBorder),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    entry.isDeposit ? Icons.south_west_rounded : Icons.north_east_rounded,
                                    size: 16,
                                    color: color,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tx.narration.isNotEmpty ? tx.narration : tx.purpose,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${DateFormat('dd MMM yyyy').format(tx.date)} • ${tx.fromSummary} • ${tx.referenceId}',
                                        style: TextStyle(fontSize: 11, color: colors.textSecondary),
                                      ),
                                      if (InvoiceDetailsDialog.hasValidInvoice(tx.invoice))
                                        Padding(
                                          padding: const EdgeInsets.only(top: 5),
                                          child: InvoiceBadgePill(
                                            invoiceText: tx.invoice,
                                            transactionDate: tx.date,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '${entry.isDeposit ? '+' : '-'}₹${IndianCurrency.formatSmart(entry.amount)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                    color: color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statPill(String label, double amount, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
            const SizedBox(height: 2),
            Text(
              '₹${IndianCurrency.formatSmart(amount)}',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
