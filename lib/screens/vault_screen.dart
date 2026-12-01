import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme_colors.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/glass_surface.dart';
import '../widgets/top_island_toast.dart';

class VaultFieldDef {
  final String id;
  final String label;
  final String type; // Text, Number, Date, Secret, Notes

  const VaultFieldDef({
    required this.id,
    required this.label,
    required this.type,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'type': type,
      };

  factory VaultFieldDef.fromJson(Map<String, dynamic> json) => VaultFieldDef(
        id: json['id']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
        type: json['type']?.toString() ?? 'Text',
      );
}

class VaultFormTemplate {
  final String id;
  final String title;
  final List<VaultFieldDef> fields;

  const VaultFormTemplate({
    required this.id,
    required this.title,
    required this.fields,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'fields': fields.map((f) => f.toJson()).toList(),
      };

  factory VaultFormTemplate.fromJson(Map<String, dynamic> json) => VaultFormTemplate(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? 'Untitled Form',
        fields: (json['fields'] as List? ?? [])
            .map((e) => VaultFieldDef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class VaultRecord {
  final String id;
  final String templateId;
  final Map<String, String> values;
  final DateTime createdAt;

  const VaultRecord({
    required this.id,
    required this.templateId,
    required this.values,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'templateId': templateId,
        'values': values,
        'createdAt': createdAt.toIso8601String(),
      };

  factory VaultRecord.fromJson(Map<String, dynamic> json) => VaultRecord(
        id: json['id']?.toString() ?? '',
        templateId: json['templateId']?.toString() ?? '',
        values: Map<String, String>.from(json['values'] as Map? ?? {}),
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
      );
}

/// Redesigned Google-Form-style customizable Vault (Items #8, #11).
class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  static const _templatesKey = 'vault_templates_v1';
  static const _recordsKey = 'vault_records_v1';

  List<VaultFormTemplate> _templates = [];
  List<VaultRecord> _records = [];
  String? _selectedTemplateId;
  String _searchQuery = '';
  final Set<String> _revealedSecrets = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadVault();
  }

  Future<void> _loadVault() async {
    final prefs = await SharedPreferences.getInstance();
    final tRaw = prefs.getString(_templatesKey);
    final rRaw = prefs.getString(_recordsKey);
    final loadedTemplates = tRaw != null
        ? (jsonDecode(tRaw) as List)
            .map((e) => VaultFormTemplate.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList()
        : <VaultFormTemplate>[];
    final loadedRecords = rRaw != null
        ? (jsonDecode(rRaw) as List)
            .map((e) => VaultRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList()
        : <VaultRecord>[];

    if (mounted) {
      setState(() {
        _templates = loadedTemplates;
        _records = loadedRecords;
        if (_templates.isNotEmpty &&
            (_selectedTemplateId == null || !_templates.any((t) => t.id == _selectedTemplateId))) {
          _selectedTemplateId = _templates.first.id;
        }
        _isLoading = false;
      });
    }
  }

  Future<void> _persistVault() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_templatesKey, jsonEncode(_templates.map((t) => t.toJson()).toList()));
    await prefs.setString(_recordsKey, jsonEncode(_records.map((r) => r.toJson()).toList()));
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'Number':
        return Icons.numbers_rounded;
      case 'Date':
        return Icons.calendar_today_rounded;
      case 'Secret':
        return Icons.lock_outline_rounded;
      case 'Notes':
        return Icons.notes_rounded;
      default:
        return Icons.short_text_rounded;
    }
  }

  Future<void> _openFormBuilder({VaultFormTemplate? existing}) async {
    final result = await Navigator.of(context).push<VaultFormTemplate>(
      MaterialPageRoute(
        builder: (_) => _VaultFormBuilderPage(
          existing: existing,
          iconForType: _iconForType,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (existing != null) {
        final idx = _templates.indexWhere((t) => t.id == existing.id);
        if (idx != -1) _templates[idx] = result;
      } else {
        _templates.add(result);
      }
      _selectedTemplateId = result.id;
    });
    await _persistVault();
    if (mounted) {
      TopIslandToast.show(
        context,
        message: 'Saved form "${result.title}"',
        backgroundColor: const Color(0xFF10B981),
        icon: Icons.check_circle_outline_rounded,
      );
    }
  }

  Future<void> _openManageFormsSheet() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final colors = AppThemeColors.of(ctx);
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.78),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF151932) : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 5,
                    width: 60,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  Row(
                    children: [
                      const Icon(Icons.tune_rounded, size: 22),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Manage Vault Forms',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(sheetCtx).pop();
                          _openFormBuilder();
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('New'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_templates.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('No forms created yet.', style: TextStyle(color: colors.textSecondary)),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _templates.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final t = _templates[idx];
                          final entryCount = _records.where((r) => r.templateId == t.id).length;
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF1E2240) : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: colors.inputBorder),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.title,
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${t.fields.length} field${t.fields.length == 1 ? '' : 's'} • $entryCount entr${entryCount == 1 ? 'y' : 'ies'}',
                                        style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                                  tooltip: 'Move Up',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: idx == 0
                                      ? null
                                      : () async {
                                          setState(() {
                                            final item = _templates.removeAt(idx);
                                            _templates.insert(idx - 1, item);
                                          });
                                          setSheetState(() {});
                                          await _persistVault();
                                        },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                                  tooltip: 'Move Down',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: idx == _templates.length - 1
                                      ? null
                                      : () async {
                                          setState(() {
                                            final item = _templates.removeAt(idx);
                                            _templates.insert(idx + 1, item);
                                          });
                                          setSheetState(() {});
                                          await _persistVault();
                                        },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.copy_rounded, size: 18),
                                  tooltip: 'Duplicate',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () async {
                                    final now = DateTime.now().microsecondsSinceEpoch;
                                    final copy = VaultFormTemplate(
                                      id: 'tpl_$now',
                                      title: '${t.title} (Copy)',
                                      fields: [
                                        for (int i = 0; i < t.fields.length; i++)
                                          VaultFieldDef(
                                            id: 'f_${now}_$i',
                                            label: t.fields[i].label,
                                            type: t.fields[i].type,
                                          ),
                                      ],
                                    );
                                    setState(() {
                                      _templates.add(copy);
                                      _selectedTemplateId = copy.id;
                                    });
                                    setSheetState(() {});
                                    await _persistVault();
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  tooltip: 'Edit Form',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    Navigator.of(sheetCtx).pop();
                                    _openFormBuilder(existing: t);
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                                  tooltip: 'Delete Form',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () async {
                                    final confirm = await showDialog<bool>(
                                      context: sheetCtx,
                                      builder: (dCtx) => AlertDialog(
                                        title: const Text('Delete Form?'),
                                        content: Text(
                                          entryCount > 0
                                              ? 'Delete "${t.title}" and its $entryCount saved entr${entryCount == 1 ? 'y' : 'ies'}?'
                                              : 'Delete "${t.title}"?',
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.of(dCtx).pop(false),
                                            child: const Text('Cancel'),
                                          ),
                                          TextButton(
                                            onPressed: () => Navigator.of(dCtx).pop(true),
                                            child: const Text('Delete', style: TextStyle(color: Colors.red)),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirm == true) {
                                      setState(() {
                                        _templates.removeWhere((tpl) => tpl.id == t.id);
                                        _records.removeWhere((rec) => rec.templateId == t.id);
                                        if (_selectedTemplateId == t.id) {
                                          _selectedTemplateId =
                                              _templates.isNotEmpty ? _templates.first.id : null;
                                        }
                                      });
                                      setSheetState(() {});
                                      await _persistVault();
                                    }
                                  },
                                ),
                              ],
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
      },
    );
  }

  Future<void> _openRecordEntryDialog(VaultFormTemplate template, {VaultRecord? existing}) async {
    final ctrls = <String, TextEditingController>{
      for (final f in template.fields)
        f.id: TextEditingController(text: existing?.values[f.id] ?? ''),
    };

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.assignment_outlined, color: Color(0xFF6366F1), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                existing == null ? 'New ${template.title}' : 'Edit ${template.title}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: template.fields.map((f) {
                final isDate = f.type == 'Date';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: ctrls[f.id],
                    readOnly: isDate,
                    obscureText: f.type == 'Secret',
                    maxLines: f.type == 'Notes' ? 3 : 1,
                    keyboardType: f.type == 'Number'
                        ? const TextInputType.numberWithOptions(decimal: true)
                        : TextInputType.text,
                    inputFormatters: f.type == 'Number'
                        ? [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))]
                        : null,
                    onTap: isDate
                        ? () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: DateTime.now(),
                              firstDate: DateTime(1950),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              ctrls[f.id]!.text = DateFormat('dd MMM yyyy').format(picked);
                            }
                          }
                        : null,
                    decoration: InputDecoration(
                      labelText: f.label,
                      prefixIcon: Icon(_iconForType(f.type), size: 17),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      isDense: true,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final values = <String, String>{
                for (final f in template.fields) f.id: ctrls[f.id]?.text.trim() ?? '',
              };
              final rec = VaultRecord(
                id: existing?.id ?? 'rec_${DateTime.now().millisecondsSinceEpoch}',
                templateId: template.id,
                values: values,
                createdAt: existing?.createdAt ?? DateTime.now(),
              );
              setState(() {
                if (existing != null) {
                  final idx = _records.indexWhere((r) => r.id == existing.id);
                  if (idx != -1) _records[idx] = rec;
                } else {
                  _records.insert(0, rec);
                }
              });
              await _persistVault();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final selectedTemplate = _templates.where((t) => t.id == _selectedTemplateId).firstOrNull;
    final matchingRecords = selectedTemplate == null
        ? <VaultRecord>[]
        : _records.where((r) {
            if (r.templateId != selectedTemplate.id) return false;
            if (_searchQuery.isEmpty) return true;
            final q = _searchQuery.toLowerCase();
            return r.values.values.any((v) => v.toLowerCase().contains(q));
          }).toList();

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
          title: const Text('Vault', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          actions: [
            if (_templates.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.tune_rounded, size: 22),
                tooltip: 'Manage Forms',
                onPressed: _openManageFormsSheet,
              ),
            IconButton(
              icon: const Icon(Icons.post_add_rounded, size: 22),
              tooltip: 'Create Form Template',
              onPressed: () => _openFormBuilder(),
            ),
            const AppNavActions(showFormButton: false),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _templates.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: GlassContainer(
                        borderRadius: BorderRadius.circular(24),
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [colors.primaryGradStart, colors.purpleAccent],
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.lock_person_rounded, size: 34, color: Colors.white),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Your Custom Vault',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Build Google-Form-style templates with custom fields (Text, Number, Date, Secret, Notes).',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: colors.textSecondary),
                            ),
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              onPressed: () => _openFormBuilder(),
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Create First Form'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      SizedBox(
                        height: 44,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          scrollDirection: Axis.horizontal,
                          itemCount: _templates.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final t = _templates[idx];
                            final isSel = t.id == _selectedTemplateId;
                            return ChoiceChip(
                              label: Text(t.title),
                              selected: isSel,
                              selectedColor: colors.primaryGradStart,
                              labelStyle: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isSel ? Colors.white : colors.textPrimary,
                              ),
                              onSelected: (_) => setState(() => _selectedTemplateId = t.id),
                            );
                          },
                        ),
                      ),
                      if (selectedTemplate != null) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  decoration: InputDecoration(
                                    hintText: 'Search ${selectedTemplate.title}...',
                                    prefixIcon: const Icon(Icons.search, size: 18),
                                    isDense: true,
                                    filled: true,
                                    fillColor: colors.inputBg,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                                    contentPadding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
                                  ),
                                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(Icons.edit_note_rounded),
                                tooltip: 'Edit Form Fields',
                                onPressed: () => _openFormBuilder(existing: selectedTemplate),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: matchingRecords.isEmpty
                              ? Center(
                                  child: Text(
                                    'No entries yet. Tap + to add one.',
                                    style: TextStyle(color: colors.textSecondary),
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                                  itemCount: matchingRecords.length,
                                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                                  itemBuilder: (_, idx) {
                                    final rec = matchingRecords[idx];
                                    return Container(
                                      decoration: BoxDecoration(
                                        color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(color: colors.inputBorder),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.04),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            height: 4,
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [colors.primaryGradStart, colors.purpleAccent],
                                              ),
                                              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                                            ),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.all(14),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        rec.values[selectedTemplate.fields.first.id]?.isNotEmpty == true
                                                            ? rec.values[selectedTemplate.fields.first.id]!
                                                            : selectedTemplate.title,
                                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                                      ),
                                                    ),
                                                    IconButton(
                                                      icon: const Icon(Icons.edit_outlined, size: 18),
                                                      visualDensity: VisualDensity.compact,
                                                      onPressed: () =>
                                                          _openRecordEntryDialog(selectedTemplate, existing: rec),
                                                    ),
                                                    IconButton(
                                                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                                      visualDensity: VisualDensity.compact,
                                                      onPressed: () async {
                                                        setState(() => _records.removeWhere((r) => r.id == rec.id));
                                                        await _persistVault();
                                                      },
                                                    ),
                                                  ],
                                                ),
                                                const Divider(height: 12),
                                                ...selectedTemplate.fields.map((f) {
                                                  final val = rec.values[f.id] ?? '';
                                                  if (val.isEmpty) return const SizedBox.shrink();
                                                  final isSecret = f.type == 'Secret';
                                                  final secretKey = '${rec.id}_${f.id}';
                                                  final isRevealed = _revealedSecrets.contains(secretKey);
                                                  return Padding(
                                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                                    child: Row(
                                                      children: [
                                                        Icon(_iconForType(f.type),
                                                            size: 14, color: colors.textSecondary),
                                                        const SizedBox(width: 6),
                                                        SizedBox(
                                                          width: 92,
                                                          child: Text(
                                                            f.label,
                                                            style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                                                          ),
                                                        ),
                                                        Expanded(
                                                          child: Text(
                                                            isSecret && !isRevealed ? '••••••••' : val,
                                                            style: const TextStyle(
                                                                fontSize: 12.5, fontWeight: FontWeight.w600),
                                                          ),
                                                        ),
                                                        if (isSecret)
                                                          InkWell(
                                                            onTap: () {
                                                              setState(() {
                                                                if (isRevealed) {
                                                                  _revealedSecrets.remove(secretKey);
                                                                } else {
                                                                  _revealedSecrets.add(secretKey);
                                                                }
                                                              });
                                                            },
                                                            child: Padding(
                                                              padding: const EdgeInsets.all(4),
                                                              child: Icon(
                                                                isRevealed ? Icons.visibility_off : Icons.visibility,
                                                                size: 16,
                                                                color: colors.textSecondary,
                                                              ),
                                                            ),
                                                          ),
                                                        InkWell(
                                                          onTap: () {
                                                            Clipboard.setData(ClipboardData(text: val));
                                                            TopIslandToast.show(
                                                              context,
                                                              message: 'Copied ${f.label}',
                                                              icon: Icons.copy_rounded,
                                                              duration: const Duration(seconds: 1),
                                                            );
                                                          },
                                                          child: Padding(
                                                            padding: const EdgeInsets.all(4),
                                                            child: Icon(Icons.copy_rounded,
                                                                size: 15, color: colors.primaryGradStart),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  );
                                                }),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ],
                  ),
        floatingActionButton: selectedTemplate == null
            ? null
            : FloatingActionButton.extended(
                onPressed: () => _openRecordEntryDialog(selectedTemplate),
                icon: const Icon(Icons.add_rounded),
                label: Text('Add ${selectedTemplate.title}'),
              ),
      ),
    );
  }
}

class _VaultFormBuilderPage extends StatefulWidget {
  final VaultFormTemplate? existing;
  final IconData Function(String type) iconForType;

  const _VaultFormBuilderPage({
    required this.existing,
    required this.iconForType,
  });

  @override
  State<_VaultFormBuilderPage> createState() => _VaultFormBuilderPageState();
}

class _VaultFormBuilderPageState extends State<_VaultFormBuilderPage> {
  late TextEditingController _titleCtrl;
  late List<VaultFieldDef> _fields;
  late Map<String, TextEditingController> _labelCtrls;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? '');
    _fields = widget.existing != null
        ? widget.existing!.fields
            .map((f) => VaultFieldDef(id: f.id, label: f.label, type: f.type))
            .toList()
        : <VaultFieldDef>[
            VaultFieldDef(
              id: 'f_${DateTime.now().millisecondsSinceEpoch}',
              label: 'Title / Label',
              type: 'Text',
            ),
          ];
    _labelCtrls = {
      for (final f in _fields) f.id: TextEditingController(text: f.label),
    };
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    for (final c in _labelCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      TopIslandToast.show(
        context,
        message: 'Please enter a Form Name first',
        backgroundColor: const Color(0xFFEF4444),
        icon: Icons.warning_amber_rounded,
      );
      return;
    }
    final finalFields = _fields.map((f) {
      final lbl = _labelCtrls[f.id]?.text.trim() ?? '';
      return VaultFieldDef(
        id: f.id,
        label: lbl.isEmpty ? 'Field' : lbl,
        type: f.type,
      );
    }).toList();

    Navigator.of(context).pop(
      VaultFormTemplate(
        id: widget.existing?.id ?? 'tpl_${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        fields: finalFields,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);

    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: buildGlassAppBarFlexibleSpace(context),
          title: Text(
            widget.existing == null ? 'Design Vault Form' : 'Edit Vault Form',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          actions: [
            TextButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Save', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E2240) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border(
                  top: BorderSide(color: colors.purpleAccent, width: 4),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                controller: _titleCtrl,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                decoration: InputDecoration(
                  labelText: 'Form Name (e.g. Bank Logins, Insurance, Docs)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 14),
            ...List.generate(_fields.length, (idx) {
              final f = _fields[idx];
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E2240) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.inputBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 11,
                          backgroundColor: colors.purpleAccent.withValues(alpha: 0.14),
                          child: Text(
                            '${idx + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: colors.purpleAccent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _labelCtrls[f.id],
                            decoration: InputDecoration(
                              hintText: 'Field label',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                            ),
                          ),
                        ),
                        if (_fields.length > 1)
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, color: Colors.red, size: 20),
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              setState(() {
                                _labelCtrls[f.id]?.dispose();
                                _labelCtrls.remove(f.id);
                                _fields.removeAt(idx);
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: ['Text', 'Number', 'Date', 'Secret', 'Notes'].map((t) {
                          final isSel = f.type == t;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              avatar: Icon(
                                widget.iconForType(t),
                                size: 14,
                                color: isSel ? Colors.white : colors.textSecondary,
                              ),
                              label: Text(t, style: const TextStyle(fontSize: 11)),
                              labelStyle: TextStyle(
                                fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                                color: isSel ? Colors.white : colors.textSecondary,
                              ),
                              selected: isSel,
                              selectedColor: colors.purpleAccent,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) {
                                setState(() {
                                  _fields[idx] = VaultFieldDef(id: f.id, label: f.label, type: t);
                                });
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              color: (isDark ? const Color(0xFF151932) : Colors.white).withValues(alpha: 0.92),
              border: Border(top: BorderSide(color: colors.inputBorder)),
            ),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    final id = 'f_${DateTime.now().microsecondsSinceEpoch}';
                    setState(() {
                      _fields.add(VaultFieldDef(id: id, label: '', type: 'Text'));
                      _labelCtrls[id] = TextEditingController();
                    });
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Field'),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Save Form'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
