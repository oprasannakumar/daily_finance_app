import 'package:flutter/material.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../models/account_mapping_model.dart';
import '../models/purpose_mapping_model.dart';
import '../models/transaction_model.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/glass_surface.dart';
import '../widgets/popup_select_field.dart';
import '../widgets/swipe_to_delete_wrapper.dart';
import '../widgets/top_island_toast.dart';

class ManageDetailsScreen extends StatefulWidget {
  final String? initialCategory;
  final Listenable? refreshListenable;
  final ValueChanged<TransactionTemplate>? onSelectTemplate;
  final ValueChanged<TransactionTemplate>? onEditTemplate;
  final ValueChanged<RecurringTransaction>? onSelectRecurring;
  final ValueChanged<RecurringTransaction>? onEditRecurring;

  const ManageDetailsScreen({
    super.key,
    this.initialCategory,
    this.refreshListenable,
    this.onSelectTemplate,
    this.onEditTemplate,
    this.onSelectRecurring,
    this.onEditRecurring,
  });

  @override
  State<ManageDetailsScreen> createState() => _ManageDetailsScreenState();
}

class _ManageDetailsScreenState extends State<ManageDetailsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final StorageService _storage = StorageService.instance;

  List<String> _purposes = [];
  List<String> _spentFors = [];
  Map<String, List<String>> _categoryAccounts = {};
  List<TransactionTemplate> _templates = [];
  List<RecurringTransaction> _recurring = [];
  List<AccountNumberMapping> _accountMappings = [];
  List<PurposeMapping> _purposeMappings = [];
  bool _isLoading = true;
  bool _isEditMode = false;

  // Categories: Bank Accounts is common for UPI, Debit cards, and Net banking
  final List<String> _categories = [
    'Purpose',
    'Spent For',
    'Bank Accounts', // Common for UPI, Debit & Net
    'Credit Cards',
    'Wallets',
    'Rewards',
    'Templates',
    'A/c Mappings',
    'Purpose Mappings',
  ];

  @override
  void initState() {
    super.initState();
    int initialIndex = 0;
    if (widget.initialCategory != null) {
      final idx = _categories.indexWhere(
        (c) => c.toLowerCase().contains(widget.initialCategory!.toLowerCase()),
      );
      if (idx != -1) initialIndex = idx;
    }

    _tabController = TabController(
      length: _categories.length,
      vsync: this,
      initialIndex: initialIndex,
    );
    _loadData();
    widget.refreshListenable?.addListener(_loadData);
  }

  @override
  void didUpdateWidget(covariant ManageDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshListenable != oldWidget.refreshListenable) {
      oldWidget.refreshListenable?.removeListener(_loadData);
      widget.refreshListenable?.addListener(_loadData);
    }
  }

  @override
  void dispose() {
    widget.refreshListenable?.removeListener(_loadData);
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (_purposes.isEmpty) {
      setState(() => _isLoading = true);
    }
    final purposes = await _storage.getPurposes();
    final spentFors = await _storage.getSpentFors();
    final categoryAccounts = await _storage.getCategoryAccounts();
    final templates = await _storage.getTemplates();
    final recurring = await _storage.getRecurringTransactions();
    final accountMappings = await _storage.getAccountMappings();
    final purposeMappings = await _storage.getPurposeMappings();

    if (mounted) {
      setState(() {
        _purposes = purposes;
        _spentFors = spentFors;
        _categoryAccounts = categoryAccounts;
        _templates = templates;
        _recurring = recurring;
        _accountMappings = accountMappings;
        _purposeMappings = purposeMappings;
        _isLoading = false;
      });
    }
  }

  /// Adds one or multiple items separated by comma (',')
  Future<void> _showAddItemDialog(String category) async {
    if (category == 'Templates') {
      _showAddTemplateDialog();
      return;
    }

    if (category == 'A/c Mappings') {
      _showAddOrEditAccountMappingDialog();
      return;
    }

    if (category == 'Purpose Mappings') {
      _showAddOrEditPurposeMappingDialog();
      return;
    }

    if (category == 'Recurring') {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Text('⏳', style: TextStyle(fontSize: 20)),
              SizedBox(width: 8),
              Text('Recurring Transactions', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: const Text(
            'To set up a new recurring transaction:\n\n'
            '1. Go to the transaction form\n'
            '2. Tap the ⏳ sand timer icon to switch to recurrence mode\n'
            '3. Choose your frequency and preferred date\n'
            '4. Tap Save',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
      return;
    }

    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Add to $category'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: controller,
                autofocus: true,
                maxLines: 3,
                minLines: 2,
                textCapitalization: TextCapitalization.words,
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'Name(s)',
                  hintText: 'e.g. Item 1, Item 2, Item 3',
                  helperText: 'Use comma (,) for bulk add/insert of item',
                  helperMaxLines: 2,
                  isDense: false,
                  constraints: const BoxConstraints(),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF0F766E), width: 1.8),
                  ),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Please enter at least one name';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(controller.text.trim());
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      // Split by comma to support multiple items at the same time
      final itemsToAdd = result
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      for (final item in itemsToAdd) {
        if (category == 'Purpose') {
          await _storage.addPurpose(item);
        } else if (category == 'Spent For') {
          await _storage.addSpentFor(item);
        } else {
          await _storage.addAccountToCategory(category, item);
        }
      }

      await _loadData();
      if (mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text(
              itemsToAdd.length == 1
                  ? 'Added "${itemsToAdd.first}"'
                  : 'Added ${itemsToAdd.length} items to $category',
              textAlign: TextAlign.center,
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF0F766E),
          ),
        );
      }
    }
  }

  Future<void> _showAddTemplateDialog() async {
    final nameCtrl = TextEditingController();
    final narrationCtrl = TextEditingController();
    String flow = 'Withdraw';
    String purpose = _purposes.isNotEmpty ? _purposes.first : 'Others';
    String spentFor = _spentFors.isNotEmpty ? _spentFors.first : 'Self';
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('New Template'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Template Name',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Name required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: narrationCtrl,
                    decoration: InputDecoration(
                      labelText: 'Narration',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Narration required' : null,
                  ),
                  const SizedBox(height: 10),
                  PopupSelectField(
                    key: ValueKey('map_flow_$flow'),
                    label: 'Flow',
                    placeholder: 'Select Flow',
                    items: const ['Withdraw', 'Deposit'],
                    selectedValue: flow,
                    onSelected: (v) => setDlgState(() => flow = v),
                  ),
                  const SizedBox(height: 10),
                  PopupSelectField(
                    key: ValueKey('map_purpose_$purpose'),
                    label: 'Purpose',
                    placeholder: 'Select Purpose',
                    items: _purposes,
                    selectedValue: _purposes.contains(purpose) ? purpose : _purposes.firstOrNull,
                    onSelected: (v) => setDlgState(() => purpose = v),
                  ),
                  const SizedBox(height: 10),
                  PopupSelectField(
                    key: ValueKey('map_spent_$spentFor'),
                    label: 'Spent For',
                    placeholder: 'Select Spent For',
                    items: _spentFors,
                    selectedValue: _spentFors.contains(spentFor) ? spentFor : _spentFors.firstOrNull,
                    onSelected: (v) => setDlgState(() => spentFor = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
              onPressed: () {
                if (formKey.currentState!.validate()) {
                  Navigator.of(ctx).pop(true);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && mounted) {
      final t = TransactionTemplate(
        name: nameCtrl.text.trim(),
        narration: narrationCtrl.text.trim(),
        flow: flow,
        purpose: purpose,
        spentFor: spentFor,
        breakdowns: [
          PaymentBreakdown(paymentType: 'Cash'),
        ],
      );

      final duplicate = _templates.cast<TransactionTemplate?>().firstWhere(
        (existing) => existing != null && t.matchesDataExceptNarration(existing),
        orElse: () => null,
      );

      if (duplicate != null) {
        if (mounted) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: Color(0xFFE11D48), size: 24),
                  SizedBox(width: 8),
                  Text('Duplicate Template', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
              content: Text(
                'A template with identical transaction details already exists ("${duplicate.name}").\n\n'
                'Duplicate templates matching all fields except narration are not allowed.',
                style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
              ),
              actions: [
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
        return;
      }

      await _storage.saveTemplate(t);
      await _loadData();
    }
  }

  Future<void> _onSwipeDelete(String category, String item) async {
    if (category == 'Purpose') {
      await _storage.deletePurpose(item);
    } else if (category == 'Spent For') {
      await _storage.deleteSpentFor(item);
    } else {
      await _storage.deleteAccountFromCategory(category, item);
    }
    await _loadData();
    if (mounted) {
      TopIslandToast.show(
        context,
        message: 'Removed "$item"',
        backgroundColor: const Color(0xFFEF4444),
        icon: Icons.delete_outline_rounded,
        duration: const Duration(seconds: 10),
        actionLabel: 'Undo',
        onAction: () async {
          if (category == 'Purpose') {
            await _storage.addPurpose(item);
          } else if (category == 'Spent For') {
            await _storage.addSpentFor(item);
          } else {
            await _storage.addAccountToCategory(category, item);
          }
          await _loadData();
        },
      );
    }
  }

  Future<void> _onSwipeDeleteTemplate(TransactionTemplate template) async {
    await _storage.deleteTemplate(template.id);
    await _loadData();
    if (mounted) {
      TopIslandToast.show(
        context,
        message: 'Removed template "${template.name}"',
        backgroundColor: const Color(0xFFEF4444),
        icon: Icons.delete_outline_rounded,
        duration: const Duration(seconds: 10),
        actionLabel: 'Undo',
        onAction: () async {
          await _storage.saveTemplate(template);
          await _loadData();
        },
      );
    }
  }

  Future<void> _sortCurrentCategory(String direction) async {
    final currentCat = _categories[_tabController.index];
    if (currentCat == 'Recurring') {
      if (direction == 'asc') {
        _recurring.sort((a, b) => a.narration.toLowerCase().compareTo(b.narration.toLowerCase()));
      } else {
        _recurring.sort((a, b) => b.narration.toLowerCase().compareTo(a.narration.toLowerCase()));
      }
      await _storage.saveAllRecurringTransactions(_recurring);
    } else if (currentCat == 'Templates') {
      if (direction == 'asc') {
        _templates.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      } else {
        _templates.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
      }
      await _storage.saveAllTemplates(_templates);
    } else if (currentCat == 'A/c Mappings') {
      _accountMappings.sort((a, b) {
        final cmp = a.accountName.toLowerCase().compareTo(b.accountName.toLowerCase());
        final res = cmp != 0 ? cmp : a.pattern.toLowerCase().compareTo(b.pattern.toLowerCase());
        return direction == 'asc' ? res : -res;
      });
      await _storage.saveAllAccountMappings(_accountMappings);
    } else if (currentCat == 'Purpose Mappings') {
      _purposeMappings.sort((a, b) {
        final cmp = a.purpose.toLowerCase().compareTo(b.purpose.toLowerCase());
        final res = cmp != 0 ? cmp : a.pattern.toLowerCase().compareTo(b.pattern.toLowerCase());
        return direction == 'asc' ? res : -res;
      });
      await _storage.saveAllPurposeMappings(_purposeMappings);
    } else {
      List<String> list;
      if (currentCat == 'Purpose') {
        list = List<String>.from(_purposes);
      } else if (currentCat == 'Spent For') {
        list = List<String>.from(_spentFors);
      } else {
        list = List<String>.from(_categoryAccounts[currentCat] ?? []);
      }

      final hasOther = list.remove('Other');
      final hasSplit = list.remove('Split');

      if (direction == 'asc') {
        list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      } else {
        list.sort((a, b) => b.toLowerCase().compareTo(a.toLowerCase()));
      }

      if (hasSplit) list.add('Split');
      if (hasOther) list.add('Other');

      if (currentCat == 'Purpose') {
        await _storage.savePurposes(list);
      } else if (currentCat == 'Spent For') {
        await _storage.saveSpentFors(list);
      } else {
        _categoryAccounts[currentCat] = list;
        await _storage.saveCategoryAccounts(_categoryAccounts);
      }
    }

    await _loadData();
    if (mounted) {
      TopIslandToast.showSnack(context, 
        SnackBar(
          content: Text('Sorted $currentCat ${direction == "asc" ? "A to Z" : "Z to A"}', textAlign: TextAlign.center),
          backgroundColor: const Color(0xFF0F766E),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 1),
        ),
      );
    }
  }

  Widget _roundedProxyDecorator(Widget child, int index, Animation<double> animation) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      elevation: 6,
      shadowColor: Colors.black26,
      child: child,
    );
  }

  Widget _buildTemplatesList() {
    if (_templates.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.bookmark_border_rounded, size: 54, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              'No templates saved yet',
              style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                'Swipe left to delete • Swipe right to load →',
                style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            proxyDecorator: _roundedProxyDecorator,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            itemCount: _templates.length,
            onReorderItem: (int oldIndex, int newIndex) async {
              final t = _templates.removeAt(oldIndex);
              _templates.insert(newIndex, t);
              await _storage.saveAllTemplates(_templates);
              await _loadData();
            },
            itemBuilder: (context, index) {
        final t = _templates[index];

        return SwipeToDeleteWrapper(
          key: ValueKey('template_box_${t.id}'),
          borderRadius: BorderRadius.circular(16),
          margin: const EdgeInsets.symmetric(vertical: 4),
          rightLabel: 'EDIT',
          onSwipeRight: () {
            if (widget.onEditTemplate != null) {
              widget.onEditTemplate!(t);
              if (mounted) Navigator.of(context).pop();
            } else {
              QuickNavController.instance.pendingTemplate.value = (template: t, isForEdit: true);
              QuickNavController.instance.navigateTo('Entry');
            }
          },
          onDelete: () => _onSwipeDeleteTemplate(t),
          child: Container(
            decoration: glassTileDecoration(
              context,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              child: ListTile(
                dense: true,
                onTap: () {
                  if (widget.onSelectTemplate != null) {
                    widget.onSelectTemplate!(t);
                    if (mounted) Navigator.of(context).pop();
                  } else if (widget.onEditTemplate != null) {
                    widget.onEditTemplate!(t);
                    if (mounted) Navigator.of(context).pop();
                  } else {
                    QuickNavController.instance.pendingTemplate.value = (template: t, isForEdit: false);
                    QuickNavController.instance.navigateTo('Entry');
                  }
                },
                leading: CircleAvatar(
                  radius: 14,
                  backgroundColor: const Color(0xFF0F766E).withValues(alpha: 0.12),
                  child: const Icon(Icons.auto_awesome, size: 16, color: Color(0xFF0F766E)),
                ),
                title: Text(
                  t.name,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                subtitle: Text(
                  '${t.flow} • ${t.purpose} • ${t.spentFor}\n${t.narration}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFF0F766E)),
                    const SizedBox(width: 8),
                    ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Icon(Icons.drag_handle, color: Color(0xFF94A3B8), size: 20),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    },
  ),
        ),
      ],
    );
  }

  Widget _buildRecurringList() {
    if (_recurring.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.update_disabled_rounded, size: 54, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              'No recurring transactions configured',
              style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 6),
            const Text(
              'Tap the ⏳ sand timer in the transaction form to set one up.',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
          ],
        ),
      );
    }

    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                'Swipe left to delete • Swipe right to load →',
                style: TextStyle(fontSize: 10.5, color: Colors.grey.shade500, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            proxyDecorator: _roundedProxyDecorator,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            itemCount: _recurring.length,
            onReorderItem: (int oldIndex, int newIndex) async {
              final r = _recurring.removeAt(oldIndex);
              _recurring.insert(newIndex, r);
              await _storage.saveAllRecurringTransactions(_recurring);
              await _loadData();
            },
            itemBuilder: (context, index) {
        final r = _recurring[index];
        final isDue = !r.isPaused && !r.nextDueDate.isAfter(endOfToday);

        final recBorder = Border.all(
          color: isDue
              ? const Color(0xFFF59E0B)
              : (r.isPaused ? const Color(0xFFCBD5E1) : const Color(0xFFE2E8F0)),
          width: isDue ? 1.5 : 1.0,
        );

        return SwipeToDeleteWrapper(
          key: ValueKey('recurring_box_${r.id}'),
          borderRadius: BorderRadius.circular(16),
          margin: const EdgeInsets.symmetric(vertical: 4),
          backgroundBorder: recBorder,
          rightLabel: 'EDIT',
          onSwipeRight: () {
            if (widget.onEditRecurring != null) {
              widget.onEditRecurring!(r);
              if (mounted) Navigator.of(context).pop();
            } else {
              QuickNavController.instance.pendingRecurring.value = (recurring: r, isForEdit: true);
              QuickNavController.instance.navigateTo('Entry');
            }
          },
          onDelete: () async {
            await _storage.deleteRecurringTransaction(r.id);
            await _loadData();
          },
          child: Container(
            decoration: glassTileDecoration(
              context,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              child: ListTile(
                  dense: true,
                  onTap: () {
                    if (widget.onSelectRecurring != null) {
                      widget.onSelectRecurring!(r);
                      if (mounted) Navigator.of(context).pop();
                    } else if (widget.onEditRecurring != null) {
                      widget.onEditRecurring!(r);
                      if (mounted) Navigator.of(context).pop();
                    } else {
                      QuickNavController.instance.pendingRecurring.value = (recurring: r, isForEdit: false);
                      QuickNavController.instance.navigateTo('Entry');
                    }
                  },
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundColor: r.isPaused
                        ? const Color(0xFF94A3B8).withValues(alpha: 0.15)
                        : (isDue
                            ? const Color(0xFFF59E0B).withValues(alpha: 0.18)
                            : const Color(0xFF0F766E).withValues(alpha: 0.12)),
                    child: Text(
                      r.isPaused ? '⏸️' : (isDue ? '⏰' : '⏳'),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          r.narration.isNotEmpty ? r.narration : 'Recurring',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: r.isPaused
                                ? const Color(0xFF64748B)
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: r.isPaused
                              ? const Color(0xFF64748B).withValues(alpha: 0.15)
                              : (isDue
                                  ? const Color(0xFFF59E0B).withValues(alpha: 0.18)
                                  : const Color(0xFF0F766E).withValues(alpha: 0.15)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          r.isPaused ? 'PAUSED' : (isDue ? 'DUE' : 'ACTIVE'),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: r.isPaused
                                ? const Color(0xFF64748B)
                                : (isDue ? const Color(0xFFB45309) : const Color(0xFF0F766E)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    '${r.frequency} • Next: ${FinanceTransaction.formatDate(r.nextDueDate)}${r.totalAmount > 0 ? " • ₹${IndianCurrency.format(r.totalAmount)}" : ""}',
                    style: TextStyle(
                      fontSize: 12,
                      color: r.isPaused ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          r.isPaused ? Icons.play_circle_fill_rounded : Icons.pause_circle_filled_rounded,
                          color: r.isPaused ? const Color(0xFF0F766E) : const Color(0xFFF59E0B),
                          size: 26,
                        ),
                        tooltip: r.isPaused ? 'Resume recurrence' : 'Pause recurrence',
                        onPressed: () async {
                          await _storage.togglePauseRecurringTransaction(r.id);
                          await _loadData();
                        },
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(Icons.drag_handle, color: Color(0xFF94A3B8), size: 20),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ),
        );
      },
    ),
        ),
      ],
    );
  }

  List<String> _allConfiguredAccountNames() {
    final all = <String>{};
    for (final cat in const ['Bank Accounts', 'Credit Cards', 'Wallets', 'Rewards']) {
      for (final item in (_categoryAccounts[cat] ?? const [])) {
        if (item != 'Other' && item.trim().isNotEmpty) {
          all.add(item.trim());
        }
      }
    }
    return all.toList()..sort();
  }

  Future<void> _showAddOrEditAccountMappingDialog({AccountNumberMapping? existing}) async {
    final accounts = _allConfiguredAccountNames();
    if (accounts.isEmpty) {
      TopIslandToast.show(
        context,
        message: 'Add Bank Accounts or Credit Cards first',
        backgroundColor: const Color(0xFFF59E0B),
        icon: Icons.info_outline_rounded,
      );
      return;
    }

    String selectedAccount = existing != null && accounts.contains(existing.accountName)
        ? existing.accountName
        : accounts.first;
    String matchType = existing?.matchType ?? 'last_digits';
    String? paymentType = existing?.paymentType;
    final patternCtrl = TextEditingController(text: existing?.pattern ?? '');

    final saved = await showDialog<AccountNumberMapping>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final colors = AppThemeColors.of(ctx);
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final matchLabels = <String, String>{
            for (final t in AccountNumberMapping.supportedMatchTypes)
              AccountNumberMapping.labelForMatchType(t): t,
          };
          const paymentTypeMap = <String, String?>{
            'Auto-detect from SMS': null,
            'UPI': 'UPI',
            'Credit Card': 'Credit Card',
            'Debit Card': 'Debit Card',
            'Net Banking': 'Net',
            'Wallets': 'Wallets',
          };
          final currentPaymentLabel = paymentTypeMap.entries
              .firstWhere(
                (e) => e.value == paymentType,
                orElse: () => const MapEntry('Auto-detect from SMS', null),
              )
              .key;

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF151932) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: colors.inputBorder),
            ),
            title: Text(
              existing == null ? 'Map Account Number' : 'Edit Account Mapping',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: colors.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Target Account',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: colors.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 46,
                    child: PopupSelectField(
                      label: 'Target Account',
                      placeholder: 'Select Account',
                      items: accounts,
                      selectedValue: selectedAccount,
                      enableSearch: true,
                      onSelected: (v) => setLocal(() => selectedAccount = v),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Match Rule',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: colors.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 46,
                    child: PopupSelectField(
                      label: 'Match Rule',
                      placeholder: 'Select Match Rule',
                      items: matchLabels.keys.toList(),
                      selectedValue: AccountNumberMapping.labelForMatchType(matchType),
                      onSelected: (v) {
                        final mapped = matchLabels[v];
                        if (mapped != null) setLocal(() => matchType = mapped);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Account Number / Pattern',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: colors.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: patternCtrl,
                    style: TextStyle(color: colors.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600),
                    decoration: InputDecoration(
                      hintText: matchType == 'last_digits' ? 'e.g. 4821' : 'e.g. XX4821 or SBI',
                      filled: true,
                      fillColor: colors.inputBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.inputBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.inputBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: colors.primaryGradStart, width: 1.4),
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Default Payment Type (Optional)',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: colors.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 46,
                    child: PopupSelectField(
                      label: 'Default Payment Type',
                      placeholder: 'Auto-detect from SMS',
                      items: paymentTypeMap.keys.toList(),
                      selectedValue: currentPaymentLabel,
                      onSelected: (v) => setLocal(() => paymentType = paymentTypeMap[v]),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final pat = patternCtrl.text.trim();
                  if (pat.isEmpty) return;
                  Navigator.of(ctx).pop(
                    AccountNumberMapping(
                      id: existing?.id ?? 'map_${DateTime.now().millisecondsSinceEpoch}',
                      accountName: selectedAccount,
                      paymentType: paymentType,
                      matchType: matchType,
                      pattern: pat,
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    if (saved != null) {
      await _storage.saveAccountMapping(saved);
      await _loadData();
    }
  }

  Widget _buildAccountMappingsList() {
    if (_accountMappings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.pin_outlined, size: 54, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              Text(
                'No Account Number Mappings yet',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 6),
              Text(
                'Map SMS account numbers (e.g. last 4 digits 4821 or XX4821) to your Bank or Card names for SMS Auto-Fill.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _showAddOrEditAccountMappingDialog(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Mapping Rule'),
              ),
            ],
          ),
        ),
      );
    }

    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      proxyDecorator: _roundedProxyDecorator,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      itemCount: _accountMappings.length,
      onReorderItem: (int oldIndex, int newIndex) async {
        final moved = _accountMappings.removeAt(oldIndex);
        _accountMappings.insert(newIndex, moved);
        await _storage.saveAllAccountMappings(_accountMappings);
        await _loadData();
      },
      itemBuilder: (context, index) {
        final m = _accountMappings[index];
        return SwipeToDeleteWrapper(
          key: ValueKey('ac_map_${m.id}'),
          enabled: _isEditMode,
          borderRadius: BorderRadius.circular(14),
          margin: const EdgeInsets.only(bottom: 8),
          onDelete: () async {
            await _storage.deleteAccountMapping(m.id);
            await _loadData();
          },
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _isEditMode ? () => _showAddOrEditAccountMappingDialog(existing: m) : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.22)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      m.pattern,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: Color(0xFF6366F1),
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.accountName,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${AccountNumberMapping.labelForMatchType(m.matchType)}${m.paymentType != null ? ' · ${m.paymentType}' : ''}',
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ),
                  if (_isEditMode)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(Icons.edit_outlined, size: 17, color: Colors.grey.shade500),
                    ),
                  ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.drag_handle, color: Color(0xFF94A3B8), size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showAddOrEditPurposeMappingDialog({PurposeMapping? existing}) async {
    final availablePurposes = _purposes.where((p) => p != 'Other' && p != 'Split').toList();
    if (availablePurposes.isEmpty) {
      availablePurposes.add('Others');
    }

    String selectedPurpose = existing != null && availablePurposes.contains(existing.purpose)
        ? existing.purpose
        : (existing?.purpose.isNotEmpty == true ? existing!.purpose : availablePurposes.first);
    if (!availablePurposes.contains(selectedPurpose)) {
      availablePurposes.insert(0, selectedPurpose);
    }

    String matchType = existing?.matchType ?? 'contains';
    final patternCtrl = TextEditingController(text: existing?.pattern ?? '');

    final saved = await showDialog<PurposeMapping>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final colors = AppThemeColors.of(ctx);
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final matchLabels = <String, String>{
            for (final t in PurposeMapping.supportedMatchTypes)
              PurposeMapping.labelForMatchType(t): t,
          };

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF151932) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: colors.inputBorder),
            ),
            title: Text(
              existing == null ? 'Map Message to Purpose' : 'Edit Purpose Mapping',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: colors.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Auto-assign a Purpose whenever a UPI message or merchant name matches your keywords.',
                    style: TextStyle(fontSize: 12, color: colors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  PopupSelectField(
                    label: 'Target Purpose',
                    selectedValue: selectedPurpose,
                    items: availablePurposes,
                    onSelected: (val) => setLocal(() => selectedPurpose = val),
                  ),
                  const SizedBox(height: 12),
                  PopupSelectField(
                    label: 'Match Rule',
                    selectedValue: PurposeMapping.labelForMatchType(matchType),
                    items: matchLabels.keys.toList(),
                    onSelected: (label) => setLocal(() {
                      matchType = matchLabels[label] ?? 'contains';
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: patternCtrl,
                    maxLines: 3,
                    minLines: 1,
                    decoration: InputDecoration(
                      labelText: matchType == 'contains'
                          ? 'Keywords (comma-separated)'
                          : 'Exact / Prefix Text',
                      hintText: matchType == 'contains'
                          ? 'e.g. tomato, onion, rythu bazar'
                          : 'e.g. Swiggy',
                      prefixIcon: const Icon(Icons.tag_rounded, size: 18),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final pat = patternCtrl.text.trim();
                  if (pat.isEmpty) {
                    TopIslandToast.show(
                      ctx,
                      message: 'Enter at least one keyword or pattern',
                      backgroundColor: const Color(0xFFF59E0B),
                      icon: Icons.warning_amber_rounded,
                    );
                    return;
                  }
                  Navigator.pop(
                    ctx,
                    PurposeMapping(
                      id: existing?.id ?? 'pm_${DateTime.now().millisecondsSinceEpoch}',
                      purpose: selectedPurpose,
                      matchType: matchType,
                      pattern: pat,
                    ),
                  );
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );

    if (saved != null) {
      await _storage.savePurposeMapping(saved);
      await _loadData();
      if (mounted) {
        TopIslandToast.show(
          context,
          message: existing == null
              ? 'Saved mapping → ${saved.purpose}'
              : 'Updated mapping → ${saved.purpose}',
          backgroundColor: const Color(0xFF10B981),
          icon: Icons.check_circle_rounded,
        );
      }
    }
  }

  Widget _buildPurposeMappingsList() {
    if (_purposeMappings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.category_outlined, size: 54, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              Text(
                'No Purpose Mappings yet',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 6),
              Text(
                'Map message keywords (e.g. tomato, milk, recharge) to your Purpose categories for automatic selection.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _showAddOrEditPurposeMappingDialog(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Purpose Mapping'),
              ),
            ],
          ),
        ),
      );
    }

    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      proxyDecorator: _roundedProxyDecorator,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      itemCount: _purposeMappings.length,
      onReorderItem: (int oldIndex, int newIndex) async {
        final moved = _purposeMappings.removeAt(oldIndex);
        _purposeMappings.insert(newIndex, moved);
        await _storage.saveAllPurposeMappings(_purposeMappings);
        await _loadData();
      },
      itemBuilder: (context, index) {
        final m = _purposeMappings[index];
        return SwipeToDeleteWrapper(
          key: ValueKey('purpose_map_${m.id}'),
          enabled: _isEditMode,
          borderRadius: BorderRadius.circular(14),
          margin: const EdgeInsets.only(bottom: 8),
          onDelete: () async {
            await _storage.deletePurposeMapping(m.id);
            await _loadData();
          },
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _isEditMode ? () => _showAddOrEditPurposeMappingDialog(existing: m) : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.22)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      m.purpose,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12.5,
                        color: Color(0xFF059669),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.pattern,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${PurposeMapping.labelForMatchType(m.matchType)} · ${m.keywordsList.length} keyword(s)',
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ),
                  if (_isEditMode)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(Icons.edit_outlined, size: 17, color: Colors.grey.shade500),
                    ),
                  ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.drag_handle, color: Color(0xFF94A3B8), size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildListForCategory(String category) {
    if (category == 'Templates') {
      return _buildTemplatesList();
    }
    if (category == 'Recurring') {
      return _buildRecurringList();
    }
    if (category == 'A/c Mappings') {
      return _buildAccountMappingsList();
    }
    if (category == 'Purpose Mappings') {
      return _buildPurposeMappingsList();
    }

    List<String> items = [];
    if (category == 'Purpose') {
      items = _purposes;
    } else if (category == 'Spent For') {
      items = _spentFors;
    } else {
      items = _categoryAccounts[category] ?? [];
    }

    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inventory_2_outlined, size: 54, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              'No items in $category',
              style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
            ),
          ],
        ),
      );
    }

    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      proxyDecorator: _roundedProxyDecorator,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      itemCount: items.length,
      onReorderItem: (int oldIndex, int newIndex) async {
        final item = items.removeAt(oldIndex);
        items.insert(newIndex, item);

        if (category == 'Purpose') {
          await _storage.savePurposes(items);
        } else if (category == 'Spent For') {
          await _storage.saveSpentFors(items);
        } else {
          _categoryAccounts[category] = items;
          await _storage.saveCategoryAccounts(_categoryAccounts);
        }
        await _loadData();
      },
      itemBuilder: (context, index) {
        final item = items[index];
        final isOther = item == 'Other';

        if (isOther) {
          // Cannot delete 'Other'
          return Container(
            key: ValueKey('${category}_$item'),
            margin: const EdgeInsets.symmetric(vertical: 4),
            decoration: glassTileDecoration(
              context,
              borderRadius: BorderRadius.circular(14),
            ),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.lock_outline, size: 18, color: Colors.grey),
              title: Text(item, style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: ReorderableDragStartListener(
                index: index,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(Icons.drag_handle, color: Color(0xFF94A3B8), size: 20),
                ),
              ),
            ),
          );
        }

        return SwipeToDeleteWrapper(
          key: ValueKey('${category}_$item'),
          enabled: _isEditMode,
          borderRadius: BorderRadius.circular(14),
          margin: const EdgeInsets.symmetric(vertical: 4),
          onDelete: () => _onSwipeDelete(category, item),
          child: Container(
            decoration: glassTileDecoration(
              context,
              borderRadius: BorderRadius.circular(14),
            ),
            child: ListTile(
              dense: true,
              onTap: _isEditMode ? () => _showEditItemDialog(category, item) : null,
              leading: CircleAvatar(
                radius: 12,
                backgroundColor: const Color(0xFF0F766E).withValues(alpha: 0.12),
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F766E),
                  ),
                ),
              ),
              title: Text(item, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isEditMode) ...[
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18, color: Color(0xFF0F766E)),
                      tooltip: 'Edit $item',
                      onPressed: () => _showEditItemDialog(category, item),
                    ),
                  ],
                  ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.drag_handle, color: Color(0xFF94A3B8), size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showEditItemDialog(String category, String oldItem) async {
    final controller = TextEditingController(text: oldItem);
    final formKey = GlobalKey<FormState>();

    final newName = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Edit $category Item'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            validator: (val) {
              if (val == null || val.trim().isEmpty) return 'Name cannot be empty';
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dlgCtx).pop(controller.text.trim());
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (newName == null || newName == oldItem) return;
    if (category == 'Purpose') {
      final list = List<String>.from(_purposes);
      final idx = list.indexOf(oldItem);
      if (idx != -1) {
        list[idx] = newName;
        await _storage.savePurposes(list);
      }
    } else if (category == 'Spent For') {
      final list = List<String>.from(_spentFors);
      final idx = list.indexOf(oldItem);
      if (idx != -1) {
        list[idx] = newName;
        await _storage.saveSpentFors(list);
      }
    } else {
      final map = Map<String, List<String>>.from(_categoryAccounts);
      final list = List<String>.from(map[category] ?? []);
      final idx = list.indexOf(oldItem);
      if (idx != -1) {
        list[idx] = newName;
        map[category] = list;
        await _storage.saveCategoryAccounts(map);
      }
    }
    await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppThemeColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
          title: const Text('Parameters'),
          actions: [
            TextButton.icon(
              onPressed: () => setState(() => _isEditMode = !_isEditMode),
              icon: Icon(
                _isEditMode ? Icons.check_circle_rounded : Icons.edit_rounded,
                size: 18,
                color: _isEditMode ? colors.secondaryGradStart : colors.primaryGradStart,
              ),
              label: Text(
                _isEditMode ? 'Done' : 'Edit',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: _isEditMode ? colors.secondaryGradStart : colors.primaryGradStart,
                ),
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.sort_by_alpha, size: 22),
              tooltip: 'Sort items in tab',
              onSelected: (val) => _sortCurrentCategory(val),
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: 'asc',
                  child: Row(
                    children: [
                      Icon(Icons.arrow_upward, size: 18, color: colors.secondaryGradStart),
                      const SizedBox(width: 8),
                      const Text('Sort A to Z'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'desc',
                  child: Row(
                    children: [
                      Icon(Icons.arrow_downward, size: 18, color: colors.primaryGradStart),
                      const SizedBox(width: 8),
                      const Text('Sort Z to A'),
                    ],
                  ),
                ),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.refresh, size: 22),
              tooltip: 'Refresh Masters',
              onPressed: _loadData,
            ),
          ],
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: colors.primaryGradStart,
            labelColor: isDark ? Colors.white : colors.primaryGradStart,
            unselectedLabelColor: colors.textSecondary,
            tabs: _categories.map((c) => Tab(text: c)).toList(),
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_isEditMode)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            colors.secondaryGradStart.withValues(alpha: 0.16),
                            colors.secondaryGradEnd.withValues(alpha: 0.12),
                          ],
                        ),
                      ),
                      child: Text(
                        'Edit Mode: Tap item to rename • Swipe left to delete',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: isDark ? colors.secondaryGradStart : const Color(0xFF0F766E),
                        ),
                      ),
                    ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      physics: _isEditMode ? const NeverScrollableScrollPhysics() : null,
                      children: _categories.map((c) => _buildListForCategory(c)).toList(),
                    ),
                  ),
                ],
              ),
        floatingActionButton: MediaQuery.of(context).viewInsets.bottom > 80
            ? null
            : Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: colors.primaryGradient,
            boxShadow: [
              BoxShadow(
                color: colors.primaryGradStart.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: FloatingActionButton(
            mini: true,
            backgroundColor: Colors.transparent,
            elevation: 0,
            foregroundColor: Colors.white,
            onPressed: () {
              final currentCategory = _categories[_tabController.index];
              _showAddItemDialog(currentCategory);
            },
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
  }
}
