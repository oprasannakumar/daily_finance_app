import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/transaction_model.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/borrower_faceted_filter_sheet.dart';
import '../widgets/bulk_edit_transactions_dialog.dart';
import '../widgets/glass_surface.dart';
import '../widgets/invoice_details_dialog.dart';
import '../widgets/top_island_toast.dart';
import '../widgets/transaction_details_dialog.dart';
import '../widgets/borrower_export_dialog.dart';
import 'borrower_detail_screen.dart';

class BorrowersLedgerScreen extends StatefulWidget {
  final String? initialBorrowerName;
  final double bottomContentPadding;

  const BorrowersLedgerScreen({
    super.key,
    this.initialBorrowerName,
    this.bottomContentPadding = 0.0,
  });

  @override
  State<BorrowersLedgerScreen> createState() => _BorrowersLedgerScreenState();
}

class _BorrowersLedgerScreenState extends State<BorrowersLedgerScreen>
    with SingleTickerProviderStateMixin {
  bool _isLoading = true;
  bool _isFetchingEntries = false;
  List<LoanEntry> _entries = [];

  // Flipkart & Amazon style Faceted Filter Criteria
  BorrowerFilterCriteria _filterCriteria = BorrowerFilterCriteria();

  // Quick Type Filter (All, Given, Received)
  String _quickType = 'All';
  String? _selectedEventTag;

  // Dashboard vs Ledger View Toggle
  late TabController _tabController;
  String _dashboardStatusFilter = 'All'; // All, Pending, Settled

  // Search Query
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  // Multi-select state for Entries tab
  final Set<String> _selectedEntryKeys = {};
  bool get _isSelectionMode => _selectedEntryKeys.isNotEmpty;

  String _entryKey(LoanEntry e) => '${e.referenceId}_${e.borrower}_${e.isGiven}_${e.amount}';

  void _toggleEntrySelection(LoanEntry entry) {
    final key = _entryKey(entry);
    setState(() {
      if (_selectedEntryKeys.contains(key)) {
        _selectedEntryKeys.remove(key);
      } else {
        _selectedEntryKeys.add(key);
      }
    });
  }

  void _clearSelection() {
    setState(() => _selectedEntryKeys.clear());
  }

  void _selectAllEntries(List<LoanEntry> entries) {
    setState(() {
      _selectedEntryKeys.addAll(entries.map(_entryKey));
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

  Future<void> _editSelectedEntries(List<LoanEntry> filtered) async {
    final selected = filtered.where((e) => _selectedEntryKeys.contains(_entryKey(e))).toList();
    if (selected.isEmpty) return;
    final txs = await _resolveTransactionsForEntries(selected);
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

  Future<void> _bulkEditSelectedEntries(List<LoanEntry> filtered) async {
    final selected = filtered.where((e) => _selectedEntryKeys.contains(_entryKey(e))).toList();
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
    final hasMultiModes = txs.any(transactionHasMultiplePaymentModes);
    final values = await BulkEditTransactionsDialog.show(
      context,
      itemCount: txs.length,
      itemLabel: txs.length == 1 ? 'log' : 'logs',
      hasMultiplePaymentModes: hasMultiModes,
    );
    if (values == null || !values.hasAnyChange || !mounted) return;

    for (final tx in txs) {
      final updated = applyBulkEditToTransaction(tx, values);
      await StorageService.instance.saveTransaction(updated);
    }

    if (!mounted) return;
    _clearSelection();
    await _loadEntries(forceRefresh: true);
    if (!mounted) return;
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
    _tabController = TabController(length: 3, vsync: this);
    final initial = widget.initialBorrowerName?.trim();
    if (initial != null && initial.isNotEmpty) {
      _searchQuery = initial;
      _searchCtrl.text = initial;
    }
    final warm = StorageService.instance.cachedLoanEntriesSync;
    if (warm != null && warm.isNotEmpty) {
      _entries = warm;
      _isLoading = false;
    }
    StorageService.instance.loansNotifier.addListener(_onLoansChanged);
    StorageService.instance.transactionsNotifier.addListener(_onLoansChanged);
    _loadEntries();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    StorageService.instance.loansNotifier.removeListener(_onLoansChanged);
    StorageService.instance.transactionsNotifier.removeListener(_onLoansChanged);
    super.dispose();
  }

  void _onLoansChanged() {
    if (!_isFetchingEntries && mounted) {
      _loadEntries();
    }
  }

  Future<void> _loadEntries({bool forceRefresh = false}) async {
    _isFetchingEntries = true;
    try {
      final list = await StorageService.instance.getLoanEntries(forceRefresh: forceRefresh);
      if (mounted) {
        setState(() {
          _entries = list;
          _isLoading = false;
        });
      }
    } finally {
      _isFetchingEntries = false;
    }
  }

  Future<void> _openBorrowerFilters() async {
    HapticFeedback.lightImpact();
    final result = await BorrowerFacetedFilterSheet.show(
      context: context,
      allEntries: _entries,
      initialCriteria: _filterCriteria,
    );

    if (result != null && mounted) {
      setState(() {
        _filterCriteria = result;
      });
    }
  }

  String get _dateRangeDisplayString {
    final fmt = DateFormat('d MMM');
    if (_filterCriteria.startDate == null && _filterCriteria.endDate == null) {
      if (_filterCriteria.datePreset.isNotEmpty && _filterCriteria.datePreset != 'All Time') {
        return _filterCriteria.datePreset;
      }
      return 'All Dates';
    } else if (_filterCriteria.startDate != null && _filterCriteria.endDate != null &&
        _filterCriteria.startDate!.year == _filterCriteria.endDate!.year &&
        _filterCriteria.startDate!.month == _filterCriteria.endDate!.month &&
        _filterCriteria.startDate!.day == _filterCriteria.endDate!.day) {
      return fmt.format(_filterCriteria.startDate!);
    } else if (_filterCriteria.startDate != null && _filterCriteria.endDate != null) {
      return '${fmt.format(_filterCriteria.startDate!)} - ${fmt.format(_filterCriteria.endDate!)}';
    } else if (_filterCriteria.startDate != null) {
      return 'From ${fmt.format(_filterCriteria.startDate!)}';
    } else {
      return 'All Dates';
    }
  }

  void _resetAllFilters() {
    HapticFeedback.lightImpact();
    setState(() {
      _filterCriteria.clear();
      _quickType = 'All';
      _searchQuery = '';
      _searchCtrl.clear();
    });
  }

  Widget _buildActiveChip(String label, VoidCallback onDeleted) {
    return Padding(
      padding: const EdgeInsets.only(right: 6.0),
      child: InkWell(
        onTap: onDeleted,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF0F766E).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0F766E)),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.close, size: 13, color: Color(0xFF0F766E)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final primaryColor = isDark ? colors.secondaryGradStart : const Color(0xFF0F766E);
    final gradStart = colors.primaryGradStart;
    final gradEnd = colors.secondaryGradStart;
    final cardBg = colors.cardBg;
    final textPrimary = colors.textPrimary;
    final textSecondary = colors.textSecondary;
    final borderColor = colors.inputBorder;

    // Extract unique [Event: ...] tags from loan entries for tracking (Item #8)
    final eventTagRegex = RegExp(r'\[Event:\s*([^\]]+)\]', caseSensitive: false);
    final Set<String> availableEventTags = {};
    for (final e in _entries) {
      final match = eventTagRegex.firstMatch(e.narration);
      if (match != null) {
        final tag = match.group(1)?.trim() ?? '';
        if (tag.isNotEmpty) availableEventTags.add(tag);
      }
    }

    // Filter entries using faceted filter criteria + quick filters
    final filtered = _entries.where((e) {
      if (!_filterCriteria.matches(e)) {
        return false;
      }
      if (_selectedEventTag != null) {
        final match = eventTagRegex.firstMatch(e.narration);
        final tag = match?.group(1)?.trim() ?? '';
        if (tag != _selectedEventTag) return false;
      }
      if (_quickType == 'Given' && !e.isGiven) {
        return false;
      }
      if (_quickType == 'Received' && e.isGiven) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final matchBorrower = e.borrower.toLowerCase().contains(q);
        final matchNarr = e.narration.toLowerCase().contains(q);
        final matchAcc = e.account.toLowerCase().contains(q);
        final matchRef = e.referenceId.toLowerCase().contains(q);
        final matchInv = e.invoice.toLowerCase().contains(q);
        if (!(matchBorrower || matchNarr || matchAcc || matchRef || matchInv)) {
          return false;
        }
      }
      return true;
    }).toList();

    // Summary calculations on filtered
    double totalGiven = 0.0;
    double totalReceived = 0.0;
    for (final e in filtered) {
      totalGiven += e.givenAmount;
      totalReceived += e.receivedAmount;
    }
    final netDue = totalGiven - totalReceived;

    final hasActiveFilter = !_filterCriteria.isEmpty ||
        _quickType != 'All' ||
        _searchQuery.isNotEmpty;

    final activeFilterCount = _filterCriteria.activeFilterCount;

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
          title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '🤝 Borrowers Ledger',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            Text(
              '${filtered.length} logs · loan sheet',
              style: TextStyle(fontSize: 11, color: textSecondary, fontWeight: FontWeight.normal),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 22),
            tooltip: 'Export Borrower PDF',
            onPressed: () {
              HapticFeedback.lightImpact();
              final initialBorrower = _filterCriteria.selectedBorrowers.length == 1
                  ? _filterCriteria.selectedBorrowers.first
                  : null;
              BorrowerExportDialog.show(
                context,
                allEntries: _entries,
                filteredEntries: hasActiveFilter ? filtered : null,
                initialBorrower: initialBorrower,
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh, size: 22),
            tooltip: 'Refresh from Google Sheets',
            onPressed: () => _loadEntries(forceRefresh: true),
          ),
          if (hasActiveFilter)
            IconButton(
              icon: const Icon(Icons.filter_alt_off_outlined, size: 22),
              tooltip: 'Clear all filters',
              onPressed: _resetAllFilters,
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : GestureDetector(
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              behavior: HitTestBehavior.translucent,
              child: RefreshIndicator(
                notificationPredicate: (notification) =>
                    notification.metrics.axis == Axis.vertical && notification.depth <= 1,
                onRefresh: () => _loadEntries(forceRefresh: true),
                child: Column(
                  children: [
                    // Mode Switcher: Dashboard vs All Entries (Invoice Manager gradient style)
                    Container(
                      margin: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
                        ),
                      ),
                      child: TabBar(
                        controller: _tabController,
                        dividerColor: Colors.transparent,
                        indicatorSize: TabBarIndicatorSize.tab,
                        indicator: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [gradStart, gradEnd],
                          ),
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                              color: gradStart.withValues(alpha: 0.28),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        labelColor: Colors.white,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                        labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        unselectedLabelColor: textSecondary,
                        unselectedLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        tabs: [
                          const Tab(
                            height: 36,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.dashboard_outlined, size: 15),
                                  SizedBox(width: 4),
                                  Text('Dashboard'),
                                ],
                              ),
                            ),
                          ),
                          Tab(
                            height: 36,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.receipt_long_outlined, size: 15),
                                  const SizedBox(width: 4),
                                  Text('Entries (${filtered.length})'),
                                ],
                              ),
                            ),
                          ),
                          Tab(
                            height: 36,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.event_note_rounded, size: 15),
                                  const SizedBox(width: 4),
                                  Text('Events (${availableEventTags.length})'),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Search Bar
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      child: TextField(
                        controller: _searchCtrl,
                        decoration: InputDecoration(
                          hintText: 'Search borrower, description, card, ref...',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIconConstraints: const BoxConstraints(
                            minWidth: 40,
                            minHeight: 40,
                          ),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 28,
                                      minHeight: 28,
                                    ),
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    splashRadius: 18,
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  ),
                                )
                              : null,
                          isDense: true,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                        ),
                        onChanged: (val) {
                          setState(() => _searchQuery = val.trim());
                        },
                      ),
                    ),

                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildBorrowerDashboard(
                          context,
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                          primaryColor: primaryColor,
                        ),
                        Column(
                          children: [
                  // Filter Action Bar: Filters trigger button + Type quick chips
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          // Faceted Filter Trigger Button
                          Padding(
                            padding: const EdgeInsets.only(right: 8.0),
                            child: InkWell(
                              onTap: _openBorrowerFilters,
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: activeFilterCount > 0
                                      ? primaryColor.withValues(alpha: 0.15)
                                      : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: activeFilterCount > 0
                                        ? primaryColor
                                        : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.tune_rounded,
                                      size: 15,
                                      color: activeFilterCount > 0 ? primaryColor : (isDark ? Colors.white70 : const Color(0xFF475569)),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      activeFilterCount > 0 ? 'Filters ($activeFilterCount)' : 'Filters',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: activeFilterCount > 0 ? primaryColor : (isDark ? Colors.white : const Color(0xFF1E293B)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // Type Quick Chips (All, Given, Received)
                          ...['All', 'Given', 'Received'].map((type) {
                            final isSelected = _quickType == type;
                            Color activeBg = primaryColor;
                            if (type == 'Given') activeBg = const Color(0xFFF97316);
                            if (type == 'Received') activeBg = const Color(0xFF10B981);

                            return Padding(
                              padding: const EdgeInsets.only(right: 6.0),
                              child: ChoiceChip(
                                label: Text(type, style: const TextStyle(fontSize: 12)),
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  color: isSelected ? Colors.white : textSecondary,
                                ),
                                selected: isSelected,
                                selectedColor: activeBg,
                                backgroundColor: cardBg,
                                visualDensity: VisualDensity.compact,
                                onSelected: (val) {
                                  if (val) setState(() => _quickType = type);
                                },
                              ),
                            );
                          }),
                          if (availableEventTags.isNotEmpty)
                            ...availableEventTags.map((tag) {
                              final isEventSelected = _selectedEventTag == tag;
                              return Padding(
                                padding: const EdgeInsets.only(right: 6.0),
                                child: ChoiceChip(
                                  label: Text('🏷️ $tag', style: const TextStyle(fontSize: 12)),
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isEventSelected ? FontWeight.bold : FontWeight.normal,
                                    color: isEventSelected ? Colors.white : textSecondary,
                                  ),
                                  selected: isEventSelected,
                                  selectedColor: const Color(0xFF8B5CF6),
                                  backgroundColor: cardBg,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (val) {
                                    setState(() => _selectedEventTag = val ? tag : null);
                                  },
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),

                  // Active Filter Chips Row (Date, Borrower, Narration, Invoice, etc.)
                  if (_filterCriteria.startDate != null ||
                      (_filterCriteria.datePreset != 'All Time' && _filterCriteria.datePreset.isNotEmpty) ||
                      _filterCriteria.selectedBorrowers.isNotEmpty ||
                      _filterCriteria.selectedNarrations.isNotEmpty ||
                      _filterCriteria.selectedInvoices.isNotEmpty ||
                      _filterCriteria.selectedPaymentTypes.isNotEmpty ||
                      _filterCriteria.selectedAccounts.isNotEmpty ||
                      _filterCriteria.selectedGivenAmounts.isNotEmpty ||
                      _filterCriteria.selectedReceivedAmounts.isNotEmpty ||
                      _filterCriteria.selectedReferenceIds.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            if (_filterCriteria.startDate != null ||
                                (_filterCriteria.datePreset != 'All Time' && _filterCriteria.datePreset.isNotEmpty))
                              _buildActiveChip(
                                '📅 $_dateRangeDisplayString',
                                () => setState(() {
                                  _filterCriteria.startDate = null;
                                  _filterCriteria.endDate = null;
                                  _filterCriteria.datePreset = 'All Time';
                                }),
                              ),
                            ..._filterCriteria.selectedBorrowers.map((b) =>
                              _buildActiveChip('👤 $b', () => setState(() => _filterCriteria.selectedBorrowers.remove(b))),
                            ),
                            ..._filterCriteria.selectedNarrations.map((n) =>
                              _buildActiveChip('📝 $n', () => setState(() => _filterCriteria.selectedNarrations.remove(n))),
                            ),
                            ..._filterCriteria.selectedInvoices.map((inv) =>
                              _buildActiveChip('🧾 $inv', () => setState(() => _filterCriteria.selectedInvoices.remove(inv))),
                            ),
                            ..._filterCriteria.selectedPaymentTypes.map((pt) =>
                              _buildActiveChip('⚡ $pt', () => setState(() => _filterCriteria.selectedPaymentTypes.remove(pt))),
                            ),
                            ..._filterCriteria.selectedAccounts.map((acc) =>
                              _buildActiveChip('💳 $acc', () => setState(() => _filterCriteria.selectedAccounts.remove(acc))),
                            ),
                            ..._filterCriteria.selectedGivenAmounts.map((amt) =>
                              _buildActiveChip('⬆️ ₹${IndianCurrency.formatSmart(amt)}', () => setState(() => _filterCriteria.selectedGivenAmounts.remove(amt))),
                            ),
                            ..._filterCriteria.selectedReceivedAmounts.map((amt) =>
                              _buildActiveChip('⬇️ ₹${IndianCurrency.formatSmart(amt)}', () => setState(() => _filterCriteria.selectedReceivedAmounts.remove(amt))),
                            ),
                            ..._filterCriteria.selectedReferenceIds.map((ref) =>
                              _buildActiveChip('🏷 $ref', () => setState(() => _filterCriteria.selectedReferenceIds.remove(ref))),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(left: 4.0),
                              child: InkWell(
                                onTap: () {
                                  setState(() {
                                    _filterCriteria.clear();
                                  });
                                },
                                child: const Text(
                                  'Clear',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Summary Metric Card
                  _buildSummaryHeader(
                    context,
                    totalGiven: totalGiven,
                    totalReceived: totalReceived,
                    netDue: netDue,
                    cardBg: cardBg,
                    textPrimary: textPrimary,
                    textSecondary: textSecondary,
                    borderColor: borderColor,
                  ),

                  if (_isSelectionMode)
                    Container(
                      margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: primaryColor.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        children: [
                          Text(
                            '${_selectedEntryKeys.length} selected',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: primaryColor,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(
                              Icons.picture_as_pdf_outlined,
                              size: 19,
                              color: Color(0xFFEF4444),
                            ),
                            tooltip: 'Export Selected PDF',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
                            onPressed: () {
                              final selected = filtered
                                  .where((e) => _selectedEntryKeys.contains(_entryKey(e)))
                                  .toList();
                              if (selected.isEmpty) return;
                              final uniqueBorrowers = selected
                                  .map((e) => e.borrower.trim())
                                  .where((b) => b.isNotEmpty)
                                  .toSet();
                              BorrowerExportDialog.show(
                                context,
                                allEntries: _entries,
                                filteredEntries: selected,
                                initialBorrower: uniqueBorrowers.length == 1
                                    ? uniqueBorrowers.first
                                    : widget.initialBorrowerName,
                              );
                            },
                          ),
                          TextButton(
                            onPressed: () => _selectAllEntries(filtered),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            child: const Text('Select All', style: TextStyle(fontSize: 11.5)),
                          ),
                          TextButton.icon(
                            onPressed: () => _bulkEditSelectedEntries(filtered),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            icon: const Icon(Icons.tune_rounded, size: 15),
                            label: const Text('Bulk Edit', style: TextStyle(fontSize: 11.5)),
                          ),
                          TextButton.icon(
                            onPressed: () => _editSelectedEntries(filtered),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            icon: const Icon(Icons.edit_rounded, size: 15),
                            label: const Text('Form', style: TextStyle(fontSize: 11.5)),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            onPressed: _clearSelection,
                          ),
                        ],
                      ),
                    ),

                  // List of Loan Records
                  Expanded(
                    child: filtered.isEmpty
                        ? _buildEmptyState(context, hasActiveFilter, textSecondary, primaryColor)
                        : ListView.separated(
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: EdgeInsets.fromLTRB(14, 6, 14, 28 + widget.bottomContentPadding),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (ctx, index) {
                              final item = filtered[index];
                              return _buildLoanCard(
                                context,
                                item,
                                cardBg: cardBg,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                                borderColor: borderColor,
                              );
                            },
                          ),
                  ),
                          ],
                        ),
                        _buildEventsTab(
                          context,
                          isDark: isDark,
                          cardBg: cardBg,
                          borderColor: borderColor,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                          primaryColor: primaryColor,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ),
    );
  }

  Widget _buildEventsTab(
    BuildContext context, {
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required Color primaryColor,
  }) {
    final eventTagRegex = RegExp(r'\[Event:\s*([^\]]+)\]', caseSensitive: false);
    final Map<String, List<LoanEntry>> grouped = {};
    for (final e in _entries) {
      final match = eventTagRegex.firstMatch(e.narration);
      if (match == null) continue;
      final tag = match.group(1)?.trim() ?? '';
      if (tag.isEmpty) continue;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        if (!tag.toLowerCase().contains(q) &&
            !e.borrower.toLowerCase().contains(q) &&
            !e.narration.toLowerCase().contains(q)) {
          continue;
        }
      }
      grouped.putIfAbsent(tag, () => []).add(e);
    }

    if (grouped.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.event_note_rounded, size: 46, color: primaryColor.withValues(alpha: 0.6)),
              const SizedBox(height: 10),
              Text('No Event-Tagged Splits Yet',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary)),
              const SizedBox(height: 6),
              Text(
                'Add an Event Tag in Split Mode (e.g. Goa Trip, Dinner) to track expenses & settlements by event.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    final eventNames = grouped.keys.toList();
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(14, 8, 14, 28 + widget.bottomContentPadding),
      itemCount: eventNames.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (ctx, idx) {
        final eventName = eventNames[idx];
        final items = grouped[eventName]!;
        double given = 0;
        double received = 0;
        final people = <String>{};
        for (final item in items) {
          given += item.givenAmount;
          received += item.receivedAmount;
          if (item.borrower.trim().isNotEmpty) people.add(item.borrower.trim());
        }
        final net = given - received;
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showEventDetailSheet(
            context,
            eventName: eventName,
            items: items,
            isDark: isDark,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
          ),
          child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B5CF6).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.event_available_rounded, size: 18, color: Color(0xFF8B5CF6)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          eventName,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textPrimary),
                        ),
                        Text(
                          '${items.length} entries · ${people.length} people',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Net: ₹${IndianCurrency.formatSmart(net.abs())}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: net > 0.01 ? const Color(0xFFF97316) : const Color(0xFF10B981),
                        ),
                      ),
                      Text(
                        net > 0.01 ? 'Pending' : 'Settled',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: net > 0.01 ? const Color(0xFFF97316) : const Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text('Given: ₹${IndianCurrency.formatSmart(given)}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: textSecondary)),
                  const SizedBox(width: 14),
                  Text('Received: ₹${IndianCurrency.formatSmart(received)}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF10B981))),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: people.map((p) {
                  return ActionChip(
                    label: Text(p, style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        _selectedEventTag = eventName;
                        _searchQuery = p;
                        _searchCtrl.text = p;
                      });
                      _tabController.animateTo(1);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        );
      },
    );
  }

  void _showEventDetailSheet(
    BuildContext context, {
    required String eventName,
    required List<LoanEntry> items,
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    double totalGiven = 0;
    double totalReceived = 0;
    final Map<String, ({double given, double received})> byPerson = {};
    for (final e in items) {
      totalGiven += e.givenAmount;
      totalReceived += e.receivedAmount;
      final name = e.borrower.trim().isNotEmpty ? e.borrower.trim() : 'Unknown';
      final prev = byPerson[name] ?? (given: 0.0, received: 0.0);
      byPerson[name] = (
        given: prev.given + e.givenAmount,
        received: prev.received + e.receivedAmount,
      );
    }
    final netDue = totalGiven - totalReceived;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF151932) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.event_available_rounded, color: Color(0xFF8B5CF6)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      eventName,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: textPrimary),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Column(
                      children: [
                        Text('Given', style: TextStyle(fontSize: 11, color: textSecondary)),
                        Text('₹${IndianCurrency.formatSmart(totalGiven)}',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF97316))),
                      ],
                    ),
                    Column(
                      children: [
                        Text('Received', style: TextStyle(fontSize: 11, color: textSecondary)),
                        Text('₹${IndianCurrency.formatSmart(totalReceived)}',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF10B981))),
                      ],
                    ),
                    Column(
                      children: [
                        Text('Net Due', style: TextStyle(fontSize: 11, color: textSecondary)),
                        Text('₹${IndianCurrency.formatSmart(netDue.abs())}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: netDue > 0.01 ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                            )),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text('Person-wise Breakdown',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
              const SizedBox(height: 6),
              ...byPerson.entries.map((entry) {
                final pNet = entry.value.given - entry.value.received;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(entry.key, style: TextStyle(fontWeight: FontWeight.w600, color: textPrimary)),
                      ),
                      Text(
                        'G: ₹${IndianCurrency.formatSmart(entry.value.given)}  ·  R: ₹${IndianCurrency.formatSmart(entry.value.received)}',
                        style: TextStyle(fontSize: 11.5, color: textSecondary),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '₹${IndianCurrency.formatSmart(pNet.abs())}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: pNet > 0.01 ? const Color(0xFFF97316) : const Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const Divider(height: 16),
              Text('Entries (${items.length})',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
              const SizedBox(height: 6),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final e = items[idx];
                    return ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      tileColor: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.04),
                      title: Text(
                        '${e.borrower} · ${e.narration}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: textPrimary),
                      ),
                      subtitle: Text(
                        DateFormat('dd MMM yyyy').format(e.date),
                        style: TextStyle(fontSize: 11, color: textSecondary),
                      ),
                      trailing: Text(
                        '${e.isGiven ? '-' : '+'}₹${IndianCurrency.formatSmart(e.amount)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: e.isGiven ? const Color(0xFFF97316) : const Color(0xFF10B981),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBorrowerDashboard(
    BuildContext context, {
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required Color primaryColor,
  }) {
    final Map<String, ({String name, double given, double received, int count, DateTime lastDate})> byPerson = {};
    for (final e in _entries) {
      final rawName = e.borrower.trim();
      if (rawName.isEmpty) continue;
      final key = rawName.toLowerCase();
      final prev = byPerson[key];
      final latestDate = prev == null || e.date.isAfter(prev.lastDate) ? e.date : prev.lastDate;
      byPerson[key] = (
        name: prev?.name ?? rawName,
        given: (prev?.given ?? 0.0) + e.givenAmount,
        received: (prev?.received ?? 0.0) + e.receivedAmount,
        count: (prev?.count ?? 0) + 1,
        lastDate: latestDate,
      );
    }

    double portfolioReceivable = 0.0;
    double portfolioPayable = 0.0;
    double portfolioGiven = 0.0;
    double portfolioReceived = 0.0;
    int activePeople = 0;

    for (final p in byPerson.values) {
      portfolioGiven += p.given;
      portfolioReceived += p.received;
      final net = p.given - p.received;
      if (net > 0.01) {
        portfolioReceivable += net;
        activePeople++;
      } else if (net < -0.01) {
        portfolioPayable += net.abs();
        activePeople++;
      }
    }

    final overallRecovery = portfolioGiven > 0
        ? ((portfolioReceived / portfolioGiven) * 100).clamp(0.0, 100.0)
        : 0.0;

    final q = _searchQuery.toLowerCase();
    final peopleList = byPerson.values.where((p) {
      if (q.isNotEmpty && !p.name.toLowerCase().contains(q)) return false;
      final net = (p.given - p.received).abs();
      if (_dashboardStatusFilter == 'Pending') return net > 0.01;
      if (_dashboardStatusFilter == 'Settled') return net <= 0.01;
      return true;
    }).toList()
      ..sort((a, b) {
        final netA = (a.given - a.received).abs();
        final netB = (b.given - b.received).abs();
        final cmp = netB.compareTo(netA);
        if (cmp != 0) return cmp;
        return b.lastDate.compareTo(a.lastDate);
      });

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(14, 4, 14, 28 + widget.bottomContentPadding),
      children: [
        // Portfolio Hero Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? [const Color(0xFF1E1B4B), const Color(0xFF312E81)]
                  : [const Color(0xFF4F46E5), const Color(0xFF6366F1)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4F46E5).withValues(alpha: isDark ? 0.35 : 0.25),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'TOTAL RECEIVABLE',
                        style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '₹${IndianCurrency.format(portfolioReceivable)}',
                        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'TOTAL PAYABLE',
                        style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '₹${IndianCurrency.format(portfolioPayable)}',
                        style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: (overallRecovery / 100).clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: Colors.white.withValues(alpha: 0.22),
                  valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF34D399)),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$activePeople active · ${byPerson.length} total borrowers',
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                  Text(
                    '${overallRecovery.toStringAsFixed(0)}% recovered',
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Quick Status Filter Chips
        Row(
          children: ['All', 'Pending', 'Settled'].map((status) {
            final selected = _dashboardStatusFilter == status;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(status),
                selected: selected,
                selectedColor: primaryColor.withValues(alpha: 0.16),
                labelStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: selected ? primaryColor : textSecondary,
                ),
                onSelected: (_) => setState(() => _dashboardStatusFilter = status),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),

        if (peopleList.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: Text(
                'No matching borrowers found',
                style: TextStyle(fontSize: 13.5, color: textSecondary),
              ),
            ),
          )
        else
          ...peopleList.map((p) {
            final net = p.given - p.received;
            final isReceivable = net > 0.01;
            final isPayable = net < -0.01;
            final recPct = p.given > 0 ? ((p.received / p.given) * 100).clamp(0.0, 100.0) : 0.0;
            final daysPending = DateTime.now().difference(p.lastDate).inDays;
            final netColor = isReceivable
                ? const Color(0xFF10B981)
                : (isPayable ? const Color(0xFFEF4444) : textSecondary);

            return InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    settings: const RouteSettings(name: 'BorrowerDetail'),
                    builder: (_) => BorrowerDetailScreen(
                      borrowerName: p.name,
                      initialEntries: _entries,
                    ),
                  ),
                );
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: glassTileDecoration(
                  context,
                  borderRadius: BorderRadius.circular(18),
                  borderColor: borderColor,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: isReceivable
                                  ? [const Color(0xFF10B981), const Color(0xFF059669)]
                                  : (isPayable
                                      ? [const Color(0xFFEF4444), const Color(0xFFDC2626)]
                                      : [primaryColor, primaryColor.withValues(alpha: 0.7)]),
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: (isReceivable
                                        ? const Color(0xFF10B981)
                                        : (isPayable ? const Color(0xFFEF4444) : primaryColor))
                                    .withValues(alpha: 0.25),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            p.name.substring(0, 1).toUpperCase(),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: textPrimary),
                              ),
                              Text(
                                '${p.count} entries · Last ${DateFormat('dd MMM yy').format(p.lastDate)}',
                                style: TextStyle(fontSize: 11, color: textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              isReceivable
                                  ? 'Gets ₹${IndianCurrency.format(net)}'
                                  : (isPayable ? 'Owes ₹${IndianCurrency.format(net.abs())}' : 'Settled'),
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: netColor),
                            ),
                            if ((isReceivable || isPayable) && daysPending > 0)
                              Text(
                                '${daysPending}d pending',
                                style: TextStyle(fontSize: 10, color: textSecondary),
                              ),
                          ],
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.chevron_right_rounded, size: 18, color: textSecondary),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (recPct / 100).clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          recPct >= 99.9 ? const Color(0xFF10B981) : primaryColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Given: ₹${IndianCurrency.format(p.given)}',
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                        Text(
                          'Received: ₹${IndianCurrency.format(p.received)} (${recPct.toStringAsFixed(0)}%)',
                          style: TextStyle(fontSize: 11, color: textSecondary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildSummaryHeader(
    BuildContext context, {
    required double totalGiven,
    required double totalReceived,
    required double netDue,
    required Color cardBg,
    required Color textPrimary,
    required Color textSecondary,
    required Color borderColor,
  }) {
    final totalFlow = totalGiven + totalReceived;
    final givenRatio = totalFlow > 0 ? (totalGiven / totalFlow).clamp(0.0, 1.0) : 0.5;

    return GlassContainer(
      margin: const EdgeInsets.fromLTRB(14, 6, 14, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: BorderRadius.circular(20),
      borderColor: borderColor,
      child: Column(
        children: [
          Row(
            children: [
              // Total Given
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.arrow_upward_rounded, size: 13, color: Color(0xFFF97316)),
                        const SizedBox(width: 3),
                        Text(
                          'Total Given',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: textSecondary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '₹${IndianCurrency.format(totalGiven)}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFF97316),
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 32, color: borderColor),
              // Total Received
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.arrow_downward_rounded, size: 13, color: Color(0xFF10B981)),
                          const SizedBox(width: 3),
                          Text(
                            'Received',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '₹${IndianCurrency.format(totalReceived)}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(width: 1, height: 32, color: borderColor),
              // Net Balance
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            netDue > 0 ? Icons.pending_actions_rounded : Icons.check_circle_outline,
                            size: 13,
                            color: netDue > 0 ? const Color(0xFFE11D48) : const Color(0xFF0F766E),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            netDue >= 0 ? 'To Collect' : 'Surplus',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '₹${IndianCurrency.format(netDue.abs())}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: netDue > 0 ? const Color(0xFFE11D48) : const Color(0xFF0F766E),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 5,
              child: Row(
                children: [
                  Expanded(
                    flex: (givenRatio * 100).round().clamp(1, 100),
                    child: Container(color: const Color(0xFFF97316)),
                  ),
                  Expanded(
                    flex: ((1.0 - givenRatio) * 100).round().clamp(1, 100),
                    child: Container(color: const Color(0xFF10B981)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoanCard(
    BuildContext context,
    LoanEntry item, {
    required Color cardBg,
    required Color textPrimary,
    required Color textSecondary,
    required Color borderColor,
  }) {
    final dateFmt = DateFormat('dd MMM yyyy');
    final isGiven = item.isGiven;
    final isSelected = _selectedEntryKeys.contains(_entryKey(item));
    final primaryColor = AppThemeColors.of(context).purpleAccent;

    return InkWell(
      onLongPress: () {
        HapticFeedback.selectionClick();
        _toggleEntrySelection(item);
      },
      onTap: () {
        if (_isSelectionMode) {
          _toggleEntrySelection(item);
          return;
        }
        if (item.parentTransaction != null) {
          TransactionDetailsDialog.show(context, item.parentTransaction!);
        } else {
          _showLoanDetailSheet(context, item);
        }
      },
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: glassTileDecoration(
          context,
          borderRadius: BorderRadius.circular(18),
          borderColor: isSelected ? primaryColor : borderColor,
        ).copyWith(
          border: isSelected ? Border.all(color: primaryColor, width: 1.8) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Borrower Avatar & Name + Status Badge + Amount
            Row(
              children: [
                if (_isSelectionMode) ...[
                  Icon(
                    isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    color: isSelected ? primaryColor : textSecondary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                ],
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isGiven
                          ? [const Color(0xFFF97316), const Color(0xFFEA580C)]
                          : [const Color(0xFF10B981), const Color(0xFF059669)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: (isGiven ? const Color(0xFFF97316) : const Color(0xFF10B981))
                            .withValues(alpha: 0.25),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    item.borrower.isNotEmpty ? item.borrower[0].toUpperCase() : '?',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.borrower,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dateFmt.format(item.date),
                        style: TextStyle(fontSize: 11, color: textSecondary),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: (isGiven ? const Color(0xFFF97316) : const Color(0xFF10B981)).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isGiven ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                            size: 11,
                            color: isGiven ? const Color(0xFFF97316) : const Color(0xFF10B981),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            isGiven ? 'GIVEN' : 'RECEIVED',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: isGiven ? const Color(0xFFF97316) : const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '₹${IndianCurrency.format(item.amount)}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isGiven ? const Color(0xFFEA580C) : const Color(0xFF059669),
                      ),
                    ),
                  ],
                ),
              ],
            ),

            if (item.narration.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                item.narration,
                style: TextStyle(fontSize: 12.5, color: textPrimary.withValues(alpha: 0.85)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],

            const SizedBox(height: 8),
            // Bottom Metadata: Card / Account Badge + Reference Badge
            Row(
              children: [
                if (item.account.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.credit_card, size: 12, color: Color(0xFF2563EB)),
                        const SizedBox(width: 4),
                        Text(
                          item.account,
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF2563EB)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                if (item.referenceId.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      item.referenceId,
                      style: TextStyle(fontSize: 10, fontFamily: 'monospace', color: textSecondary),
                    ),
                  ),
                const Spacer(),
                if (item.parentTransaction != null)
                  const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Details',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0F766E)),
                      ),
                      Icon(Icons.chevron_right, size: 16, color: Color(0xFF0F766E)),
                    ],
                  ),
              ],
            ),
            if (InvoiceDetailsDialog.hasValidInvoice(item.invoice))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: InvoiceBadgePill(
                    invoiceText: item.invoice,
                    transactionDate: item.date,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showLoanDetailSheet(BuildContext context, LoanEntry item) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateFmt = DateFormat('dd MMMM yyyy');

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Loan Sheet Record',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF1E293B),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(),
              _buildSheetRow('Borrower', item.borrower),
              _buildSheetRow('Date', dateFmt.format(item.date)),
              _buildSheetRow('Type', item.isGiven ? 'Given (Loan/Borrowing)' : 'Received (Repayment)'),
              _buildSheetRow('Amount', '₹${IndianCurrency.format(item.amount)}'),
              if (item.transactionType.isNotEmpty) ...[
                () {
                  final parsed = PaymentBreakdown.parseTypeAndApp(item.transactionType);
                  return Column(
                    children: [
                      _buildSheetRow('Payment Mode', parsed.type ?? item.transactionType),
                      if (parsed.upiApp != null && parsed.upiApp!.isNotEmpty)
                        _buildSheetRow('UPI App', parsed.upiApp!),
                    ],
                  );
                }(),
              ],
              if (item.account.isNotEmpty) _buildSheetRow('Account / Card', item.account),
              if (item.narration.isNotEmpty) _buildSheetRow('Description', item.narration),
              if (item.invoice.isNotEmpty)
                InvoiceDetailsDialog.hasValidInvoice(item.invoice)
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Invoice No.', style: TextStyle(fontSize: 13, color: Colors.grey)),
                            InvoiceBadgePill(
                              invoiceText: item.invoice,
                              transactionDate: item.date,
                            ),
                          ],
                        ),
                      )
                    : _buildSheetRow('Invoice No.', item.invoice),
              if (item.referenceId.isNotEmpty) _buildSheetRow('Reference ID', item.referenceId),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSheetRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: Colors.grey)),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    bool hasActiveFilter,
    Color textSecondary,
    Color primaryColor,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.handshake_outlined, size: 64, color: textSecondary.withValues(alpha: 0.5)),
            const SizedBox(height: 14),
            Text(
              hasActiveFilter ? 'No matching loan logs found' : 'No loan or borrower records yet',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: textSecondary),
            ),
            const SizedBox(height: 6),
            Text(
              hasActiveFilter
                  ? 'Try adjusting or clearing your filters to see more results.'
                  : 'Split transactions and loan sheet entries will appear here automatically.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: textSecondary.withValues(alpha: 0.8)),
            ),
            if (hasActiveFilter) ...[
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: _resetAllFilters,
                icon: const Icon(Icons.clear_all, size: 18),
                label: const Text('Reset All Filters'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
