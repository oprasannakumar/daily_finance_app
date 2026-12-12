import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/jar_model.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/glass_surface.dart';
import 'jar_detail_screen.dart';

class JarsScreen extends StatefulWidget {
  final double bottomContentPadding;

  const JarsScreen({super.key, this.bottomContentPadding = 0.0});

  @override
  State<JarsScreen> createState() => _JarsScreenState();
}

class _JarsScreenState extends State<JarsScreen> {
  final StorageService _storage = StorageService.instance;
  List<LiveJarSummary> _summaries = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _storage.jarsNotifier.addListener(_load);
    _storage.transactionsNotifier.addListener(_load);
  }

  @override
  void dispose() {
    _storage.jarsNotifier.removeListener(_load);
    _storage.transactionsNotifier.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final list = await _storage.getLiveJarSummaries(includeArchived: false);
    if (!mounted) return;
    setState(() {
      _summaries = list;
      _isLoading = false;
    });
  }

  Future<void> _openCreateJarSheet() async {
    final nameCtrl = TextEditingController();
    final openingCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    final monthlyCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    DateTime startDate = DateTime.now();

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
                    const Icon(Icons.savings_rounded, color: Color(0xFF6366F1)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('New Jar', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Jar Name (e.g. Apartment Maintenance)',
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
                          hintText: '0',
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
                        JarDefinition(
                          name: name,
                          openingBalance: openAmt,
                          targetAmount: (targetAmt != null && targetAmt > 0) ? targetAmt : null,
                          note: noteCtrl.text.trim(),
                          monthlyContribution: monthlyAmt > 0 ? monthlyAmt : 0.0,
                          contributionStartDate: monthlyAmt > 0 ? startDate : null,
                        ),
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      await _load();
                    },
                    child: const Text('Create Jar', style: TextStyle(fontWeight: FontWeight.bold)),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final totalHeld = _summaries
        .where((s) => !s.jar.isArchived)
        .fold(0.0, (sum, s) => sum + s.currentBalance);

    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: buildGlassAppBarFlexibleSpace(context),
          leading: const Padding(
            padding: EdgeInsets.only(left: 12),
            child: Center(child: ProfileAvatarButton()),
          ),
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Jars', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              Text('Track apartment maintenance & pooled money', style: TextStyle(fontSize: 11.5, color: Colors.grey)),
            ],
          ),
          actions: const [
            AppNavActions(showFormButton: false),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(14, 12, 14, 24 + widget.bottomContentPadding),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isDark
                              ? [const Color(0xFF312E81), const Color(0xFF1E1B4B)]
                              : [const Color(0xFFEEF2FF), const Color(0xFFE0E7FF)],
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF6366F1).withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6366F1).withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.savings_rounded, color: Color(0xFF6366F1), size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'TOTAL HELD IN JARS',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '₹${IndianCurrency.formatSmart(totalHeld)}',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: _openCreateJarSheet,
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: const Text('New Jar'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF6366F1),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_summaries.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: colors.inputBorder),
                        ),
                        child: Column(
                          children: [
                            const Icon(Icons.savings_outlined, size: 42, color: Color(0xFF6366F1)),
                            const SizedBox(height: 10),
                            const Text('No Jars Yet', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text(
                              'Create a jar (e.g. Apartment Maintenance) and allocate regular Deposits or Withdrawals to track pooled amounts separately.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: colors.textSecondary),
                            ),
                          ],
                        ),
                      )
                    else
                      ..._summaries.map((s) {
                        final balColor = s.currentBalance >= 0
                            ? const Color(0xFF10B981)
                            : const Color(0xFFEF4444);
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => JarDetailScreen(initialSummary: s),
                              ),
                            );
                          },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: colors.inputBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.savings_rounded, color: Color(0xFF6366F1), size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        s.jar.name,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '₹${IndianCurrency.formatSmart(s.currentBalance)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16,
                                        color: balColor,
                                      ),
                                    ),
                                  ],
                                ),
                                if (s.progress != null) ...[
                                  const SizedBox(height: 8),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: s.progress!,
                                      minHeight: 6,
                                      backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF6366F1)),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'In: +₹${IndianCurrency.formatSmart(s.totalIn)}  •  Out: -₹${IndianCurrency.formatSmart(s.totalOut)}',
                                      style: TextStyle(fontSize: 11.5, color: colors.textSecondary, fontWeight: FontWeight.w600),
                                    ),
                                    Text(
                                      '${s.entries.length} logs ›',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF6366F1)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
      ),
    );
  }
}
