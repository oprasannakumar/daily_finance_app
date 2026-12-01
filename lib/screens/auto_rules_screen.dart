import 'package:flutter/material.dart';
import '../models/auto_rule_model.dart';
import '../services/auto_rule_engine.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/glass_surface.dart';
import '../widgets/popup_select_field.dart';
import '../widgets/top_island_toast.dart';

class AutoRulesScreen extends StatefulWidget {
  const AutoRulesScreen({super.key});

  @override
  State<AutoRulesScreen> createState() => _AutoRulesScreenState();
}

class _AutoRulesScreenState extends State<AutoRulesScreen> {
  final AutoRuleEngine _engine = AutoRuleEngine.instance;
  final StorageService _storage = StorageService.instance;

  List<AutoClassificationRule> _rules = [];
  List<String> _purposes = [];
  List<String> _spentFor = [];
  Map<String, List<String>> _categoryAccounts = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait<dynamic>([
      _engine.getRules(),
      _storage.getPurposes(),
      _storage.getSpentFors(),
      _storage.getCategoryAccounts(),
    ]);
    if (!mounted) return;
    setState(() {
      _rules = results[0] as List<AutoClassificationRule>;
      _purposes = results[1] as List<String>;
      _spentFor = results[2] as List<String>;
      _categoryAccounts = results[3] as Map<String, List<String>>;
      _isLoading = false;
    });
  }

  List<String> _accountsForType(String? type) {
    if (type == null || type.isEmpty) return [];
    if (type == 'UPI' || type == 'Debit' || type == 'Net') {
      return _categoryAccounts['Bank Accounts'] ?? [];
    }
    if (type == 'Credit') return _categoryAccounts['Credit Cards'] ?? [];
    if (type == 'Wallet') return _categoryAccounts['Wallets'] ?? [];
    if (type == 'Cash') return ['Cash'];
    return [];
  }

  Future<void> _openRuleEditor({AutoClassificationRule? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final kwCtrl = TextEditingController(text: existing?.keyword ?? '');
    final minCtrl = TextEditingController(
      text: existing?.minAmount != null ? existing!.minAmount!.toStringAsFixed(0) : '',
    );
    final maxCtrl = TextEditingController(
      text: existing?.maxAmount != null ? existing!.maxAmount!.toStringAsFixed(0) : '',
    );
    String matchType = existing?.matchType ?? 'contains';
    String? flow = existing?.targetFlow;
    String? purpose = existing?.targetPurpose;
    String? spentFor = existing?.targetSpentFor;
    String? payType = existing?.targetPaymentType;
    String? account = existing?.targetAccount;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final colors = AppThemeColors.of(ctx);
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final accOpts = _accountsForType(payType);
            return Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
              padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(ctx).viewInsets.bottom + 20),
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
                        const Icon(Icons.auto_fix_high_rounded, color: Color(0xFF6366F1)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            existing == null ? 'New Auto-Rule' : 'Edit Auto-Rule',
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Rule Name (e.g. Food Delivery, Rent)',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: kwCtrl,
                      decoration: InputDecoration(
                        labelText: 'Narration / Merchant Keywords (comma-separated)',
                        hintText: 'e.g. swiggy, zomato',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: ['contains', 'startsWith', 'exact'].map((mt) {
                        final isSel = matchType == mt;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(mt, style: const TextStyle(fontSize: 11.5)),
                            selected: isSel,
                            selectedColor: colors.primaryGradStart,
                            labelStyle: TextStyle(color: isSel ? Colors.white : colors.textPrimary),
                            onSelected: (_) => setSheetState(() => matchType = mt),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: minCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Min ₹ (opt)',
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: maxCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Max ₹ (opt)',
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text('AUTO-FILL ACTIONS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: colors.textSecondary)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: PopupSelectField(
                            label: 'Flow',
                            items: const ['Withdraw', 'Deposit'],
                            selectedValue: flow,
                            onSelected: (v) => setSheetState(() => flow = v),
                            onCleared: () => setSheetState(() => flow = null),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: PopupSelectField(
                            label: 'Purpose',
                            items: _purposes,
                            selectedValue: purpose,
                            onSelected: (v) => setSheetState(() => purpose = v),
                            onCleared: () => setSheetState(() => purpose = null),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    PopupSelectField(
                      label: 'Spent For',
                      items: _spentFor,
                      selectedValue: spentFor,
                      onSelected: (v) => setSheetState(() => spentFor = v),
                      onCleared: () => setSheetState(() => spentFor = null),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: PopupSelectField(
                            label: 'Payment Type',
                            items: const ['UPI', 'Debit', 'Net', 'Credit', 'Cash', 'Wallet'],
                            selectedValue: payType,
                            onSelected: (v) => setSheetState(() {
                              payType = v;
                              account = v == 'Cash' ? 'Cash' : null;
                            }),
                            onCleared: () => setSheetState(() {
                              payType = null;
                              account = null;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: PopupSelectField(
                            label: 'Account',
                            items: accOpts,
                            selectedValue: account,
                            onSelected: (v) => setSheetState(() => account = v),
                            onCleared: () => setSheetState(() => account = null),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () async {
                          final name = nameCtrl.text.trim();
                          final kw = kwCtrl.text.trim();
                          if (name.isEmpty || (kw.isEmpty && minCtrl.text.isEmpty && maxCtrl.text.isEmpty)) {
                            TopIslandToast.show(
                              sheetCtx,
                              message: 'Enter a Rule Name and Keyword or Amount range',
                              backgroundColor: const Color(0xFFEF4444),
                              icon: Icons.warning_amber_rounded,
                            );
                            return;
                          }
                          final rule = AutoClassificationRule(
                            id: existing?.id ?? 'rule_${DateTime.now().millisecondsSinceEpoch}',
                            name: name,
                            keyword: kw,
                            matchType: matchType,
                            minAmount: double.tryParse(minCtrl.text.trim()),
                            maxAmount: double.tryParse(maxCtrl.text.trim()),
                            targetFlow: flow,
                            targetPurpose: purpose,
                            targetSpentFor: spentFor,
                            targetPaymentType: payType,
                            targetAccount: account,
                            isEnabled: existing?.isEnabled ?? true,
                            priority: existing?.priority ?? _rules.length,
                          );
                          await _engine.saveRule(rule);
                          await _load();
                          if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                          if (mounted) {
                            TopIslandToast.show(
                              context,
                              message: 'Saved rule "${rule.name}"',
                              backgroundColor: const Color(0xFF10B981),
                              icon: Icons.check_circle_outline_rounded,
                            );
                          }
                        },
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Save Rule'),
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
    nameCtrl.dispose();
    kwCtrl.dispose();
    minCtrl.dispose();
    maxCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);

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
          title: const Text('Auto-Rules Engine', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          actions: const [
            AppNavActions(showFormButton: false),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _rules.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: GlassContainer(
                        borderRadius: BorderRadius.circular(24),
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.auto_fix_high_rounded, size: 42, color: Color(0xFF6366F1)),
                            const SizedBox(height: 12),
                            const Text('Smart Auto-Classification', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 6),
                            Text(
                              'Create rules to auto-fill Flow, Purpose, Spent For, and Account whenever you type a narration or amount.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => _openRuleEditor(),
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Create First Rule'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                    itemCount: _rules.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final r = _rules[idx];
                      final actionsSummary = [
                        if (r.targetFlow != null) r.targetFlow!,
                        if (r.targetPurpose != null) r.targetPurpose!,
                        if (r.targetSpentFor != null) r.targetSpentFor!,
                        if (r.targetAccount != null) r.targetAccount!,
                      ].join(' · ');

                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E2240) : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: r.isEnabled
                                ? const Color(0xFF6366F1).withValues(alpha: 0.4)
                                : colors.inputBorder,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r.name,
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5),
                                  ),
                                ),
                                Switch.adaptive(
                                  value: r.isEnabled,
                                  onChanged: (v) async {
                                    await _engine.saveRule(
                                      AutoClassificationRule(
                                        id: r.id,
                                        name: r.name,
                                        keyword: r.keyword,
                                        matchType: r.matchType,
                                        minAmount: r.minAmount,
                                        maxAmount: r.maxAmount,
                                        targetFlow: r.targetFlow,
                                        targetPurpose: r.targetPurpose,
                                        targetSpentFor: r.targetSpentFor,
                                        targetPaymentType: r.targetPaymentType,
                                        targetAccount: r.targetAccount,
                                        splitTargets: r.splitTargets,
                                        isEnabled: v,
                                        priority: r.priority,
                                      ),
                                    );
                                    await _load();
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  onPressed: () => _openRuleEditor(existing: r),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                                  onPressed: () async {
                                    await _engine.deleteRule(r.id);
                                    await _load();
                                  },
                                ),
                              ],
                            ),
                            if (r.keyword.isNotEmpty)
                              Text(
                                'If narration ${r.matchType}: "${r.keyword}"',
                                style: TextStyle(fontSize: 12, color: colors.textSecondary),
                              ),
                            if (actionsSummary.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                '→ $actionsSummary',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF6366F1),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openRuleEditor(),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add Rule'),
        ),
      ),
    );
  }
}
