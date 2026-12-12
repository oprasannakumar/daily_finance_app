import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/storage_service.dart';
import '../services/vault_security_service.dart';
import '../theme/app_theme_colors.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/calculator_keyboard_sheet.dart';
import '../widgets/glass_surface.dart';
import '../widgets/popup_select_field.dart';
import '../widgets/top_island_toast.dart';

class VaultFieldDef {
  final String id;
  final String label;
  final String type; // Text, Number, Date, Expiry Date, Secret, Dropdown, URL, Phone, Notes
  final List<String> options; // Used for Dropdown
  final String? recurrence; // null, 'Monthly', 'Quarterly', 'Half-Yearly', 'Yearly', 'Custom'
  final int? customRepeatCount;
  final String? customRepeatUnit; // 'Days', 'Months'

  const VaultFieldDef({
    required this.id,
    required this.label,
    required this.type,
    this.options = const [],
    this.recurrence,
    this.customRepeatCount,
    this.customRepeatUnit,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'type': type,
        if (options.isNotEmpty) 'options': options,
        if (recurrence != null && recurrence!.isNotEmpty) 'recurrence': recurrence,
        if (customRepeatCount != null) 'customRepeatCount': customRepeatCount,
        if (customRepeatUnit != null && customRepeatUnit!.isNotEmpty)
          'customRepeatUnit': customRepeatUnit,
      };

  factory VaultFieldDef.fromJson(Map<String, dynamic> json) => VaultFieldDef(
        id: json['id']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
        type: json['type']?.toString() ?? 'Text',
        options: (json['options'] as List? ?? [])
            .map((e) => e.toString())
            .where((e) => e.trim().isNotEmpty)
            .toList(),
        recurrence: json['recurrence']?.toString(),
        customRepeatCount: (json['customRepeatCount'] as num?)?.toInt(),
        customRepeatUnit: json['customRepeatUnit']?.toString(),
      );
}

class VaultFormTemplate {
  final String id;
  final String title;
  final List<VaultFieldDef> fields;
  final bool isLocked;

  const VaultFormTemplate({
    required this.id,
    required this.title,
    required this.fields,
    this.isLocked = false,
  });

  VaultFormTemplate copyWith({
    String? id,
    String? title,
    List<VaultFieldDef>? fields,
    bool? isLocked,
  }) {
    return VaultFormTemplate(
      id: id ?? this.id,
      title: title ?? this.title,
      fields: fields ?? this.fields,
      isLocked: isLocked ?? this.isLocked,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'fields': fields.map((f) => f.toJson()).toList(),
        'isLocked': isLocked,
      };

  factory VaultFormTemplate.fromJson(Map<String, dynamic> json) => VaultFormTemplate(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? 'Untitled Form',
        fields: (json['fields'] as List? ?? [])
            .map((e) => VaultFieldDef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        isLocked: json['isLocked'] == true,
      );
}

class VaultRecord {
  final String id;
  final String templateId;
  final Map<String, String> values;
  final Map<String, String> fieldRecurrences; // fieldId -> 'Monthly' | 'Quarterly' | 'Half-Yearly' | 'Yearly' | 'Custom:<count>:<Days|Months>'
  final String? encryptedPayload;
  final bool isPinned;
  final DateTime createdAt;

  const VaultRecord({
    required this.id,
    required this.templateId,
    required this.values,
    this.fieldRecurrences = const {},
    this.encryptedPayload,
    this.isPinned = false,
    required this.createdAt,
  });

  bool get isEncrypted => encryptedPayload != null && encryptedPayload!.isNotEmpty;

  VaultRecord copyWith({
    String? id,
    String? templateId,
    Map<String, String>? values,
    Map<String, String>? fieldRecurrences,
    String? encryptedPayload,
    bool clearEncryptedPayload = false,
    bool? isPinned,
    DateTime? createdAt,
  }) {
    return VaultRecord(
      id: id ?? this.id,
      templateId: templateId ?? this.templateId,
      values: values ?? this.values,
      fieldRecurrences: fieldRecurrences ?? this.fieldRecurrences,
      encryptedPayload: clearEncryptedPayload ? null : (encryptedPayload ?? this.encryptedPayload),
      isPinned: isPinned ?? this.isPinned,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'templateId': templateId,
        // Never write plaintext values when encryptedPayload is present.
        'values': isEncrypted ? <String, String>{} : values,
        if (!isEncrypted && fieldRecurrences.isNotEmpty) 'fieldRecurrences': fieldRecurrences,
        if (encryptedPayload != null) 'encryptedPayload': encryptedPayload,
        'isEncrypted': isEncrypted,
        if (isPinned) 'isPinned': true,
        'createdAt': createdAt.toIso8601String(),
      };

  factory VaultRecord.fromJson(Map<String, dynamic> json) => VaultRecord(
        id: json['id']?.toString() ?? '',
        templateId: json['templateId']?.toString() ?? '',
        values: Map<String, String>.from(json['values'] as Map? ?? {}),
        fieldRecurrences: Map<String, String>.from(json['fieldRecurrences'] as Map? ?? {}),
        encryptedPayload: json['encryptedPayload']?.toString(),
        isPinned: json['isPinned'] == true,
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
      );
}

/// Customizable Google-Form-style Vault with collapsible side menu,
/// per-form/global AES-256 encryption, Biometric + PIN unlock, auto-lock,
/// pinned records, compact view, and Dropdown / quick-fill fields.
class VaultScreen extends StatefulWidget {
  const VaultScreen({super.key});

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> with WidgetsBindingObserver {
  static const _templatesKey = 'vault_templates_v1';
  static const _recordsKey = 'vault_records_v1';

  final VaultSecurityService _security = VaultSecurityService.instance;

  List<VaultFormTemplate> _templates = [];
  List<VaultRecord> _records = [];
  String? _selectedTemplateId;
  String _searchQuery = '';
  final Set<String> _revealedSecrets = {};
  final Set<String> _collapsedRecordIds = {};
  final Set<String> _expandedInCompactIds = {};
  bool _isLoading = true;
  bool _isSideMenuExpanded = false;
  bool _isCompactView = false;
  Timer? _clipboardClearTimer;

  bool _isRecordExpanded(String id) =>
      _isCompactView ? _expandedInCompactIds.contains(id) : !_collapsedRecordIds.contains(id);

  void _toggleRecordExpanded(String id) {
    setState(() {
      if (_isCompactView) {
        if (_expandedInCompactIds.contains(id)) {
          _expandedInCompactIds.remove(id);
        } else {
          _expandedInCompactIds.add(id);
        }
      } else {
        if (_collapsedRecordIds.contains(id)) {
          _collapsedRecordIds.remove(id);
        } else {
          _collapsedRecordIds.add(id);
        }
      }
    });
  }

  // Unlock gate controllers
  final TextEditingController _unlockPassCtrl = TextEditingController();
  bool _obscureUnlockPass = true;
  String? _unlockError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _security.addListener(_onSecurityChanged);
    StorageService.instance.vaultNotifier.addListener(_loadVault);
    _initVault();
  }

  Future<void> _initVault() async {
    await _security.ensureLoaded();
    await _loadVault();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _security.removeListener(_onSecurityChanged);
    StorageService.instance.vaultNotifier.removeListener(_loadVault);
    _clipboardClearTimer?.cancel();
    _unlockPassCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_security.isSecurityEnabled && _security.isUnlocked) {
        _security.lockNow();
      }
    }
  }

  void _onSecurityChanged() {
    if (!mounted) return;
    if (!_security.isUnlocked) {
      _revealedSecrets.clear();
    } else {
      setState(() {
        _records = _records.map(_decryptRecordIfPossible).toList();
      });
    }
    _loadVault();
  }

  bool _shouldEncryptRecord(VaultRecord rec) {
    if (!_security.isSecurityEnabled) return false;
    if (_security.config.requireVaultEntryLock) return true;
    final tpl = _templates.where((t) => t.id == rec.templateId).firstOrNull;
    return tpl?.isLocked ?? false;
  }

  VaultRecord _decryptRecordIfPossible(VaultRecord raw) {
    if (!raw.isEncrypted) return raw;
    if (!_security.isUnlocked) return raw;
    final plainJson = _security.tryDecryptString(raw.encryptedPayload!);
    if (plainJson == null) return raw;
    try {
      final decoded = Map<String, dynamic>.from(jsonDecode(plainJson) as Map);
      if (decoded['__v'] == 2 && decoded['values'] is Map) {
        return raw.copyWith(
          values: Map<String, String>.from(decoded['values'] as Map),
          fieldRecurrences: Map<String, String>.from(decoded['fieldRecurrences'] as Map? ?? {}),
        );
      }
      return raw.copyWith(
        values: decoded.map((k, v) => MapEntry(k, v.toString())),
      );
    } catch (_) {
      return raw;
    }
  }

  VaultRecord _prepareRecordForStorage(VaultRecord rec) {
    // Always ensure encrypted records are decrypted in memory before re-evaluating encryption.
    final working = (rec.isEncrypted && rec.values.isEmpty) ? _decryptRecordIfPossible(rec) : rec;
    if (_shouldEncryptRecord(working)) {
      if (_security.isUnlocked) {
        final payload = working.fieldRecurrences.isEmpty
            ? jsonEncode(working.values)
            : jsonEncode({
                '__v': 2,
                'values': working.values,
                'fieldRecurrences': working.fieldRecurrences,
              });
        final cipher = _security.encryptString(payload);
        return working.copyWith(
          values: <String, String>{},
          fieldRecurrences: const <String, String>{},
          encryptedPayload: cipher,
        );
      }
      // Still locked: keep encryptedPayload intact.
      return working;
    }
    // Safety guard: never drop encryptedPayload if values were not decrypted.
    if (working.isEncrypted && working.values.isEmpty) {
      return working;
    }
    return working.copyWith(clearEncryptedPayload: true);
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
            .map(_decryptRecordIfPossible)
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
    final preparedRecords = _records.map(_prepareRecordForStorage).toList();
    await prefs.setString(_templatesKey, jsonEncode(_templates.map((t) => t.toJson()).toList()));
    await prefs.setString(_recordsKey, jsonEncode(preparedRecords.map((r) => r.toJson()).toList()));
    StorageService.instance.triggerConfigBackup();
  }

  Future<void> _reEncryptAllAndPersist() async {
    await _persistVault();
    await _loadVault();
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'Number':
        return Icons.numbers_rounded;
      case 'Amount':
        return Icons.currency_rupee_rounded;
      case 'Date':
        return Icons.calendar_today_rounded;
      case 'Expiry Date':
        return Icons.event_available_rounded;
      case 'Secret':
        return Icons.lock_outline_rounded;
      case 'Dropdown':
        return Icons.arrow_drop_down_circle_outlined;
      case 'URL':
        return Icons.link_rounded;
      case 'Phone':
        return Icons.phone_outlined;
      case 'Notes':
        return Icons.notes_rounded;
      default:
        return Icons.short_text_rounded;
    }
  }

  Future<void> _attemptPassphraseUnlock() async {
    final pass = _unlockPassCtrl.text;
    if (pass.isEmpty) {
      setState(() => _unlockError = 'Enter your Vault PIN / Passphrase');
      return;
    }
    final ok = await _security.unlockWithPassphrase(pass);
    if (!mounted) return;
    if (ok) {
      _unlockPassCtrl.clear();
      setState(() => _unlockError = null);
    } else {
      setState(() => _unlockError = 'Incorrect PIN / Passphrase');
    }
  }

  Future<void> _attemptBiometricUnlock() async {
    final ok = await _security.unlockWithBiometric();
    if (!mounted) return;
    if (!ok) {
      setState(() => _unlockError = 'Biometric unlock cancelled or unavailable');
    } else {
      setState(() => _unlockError = null);
    }
  }

  Future<bool> _ensureSecurityConfigured({bool defaultEntryLock = false}) async {
    if (_security.isSecurityEnabled && _security.hasPassphraseConfigured) {
      if (!_security.isUnlocked) {
        final unlocked = await _showUnlockModal();
        return unlocked;
      }
      return true;
    }
    return _showSetupPassphraseDialog(defaultEntryLock: defaultEntryLock);
  }

  Future<bool> _showUnlockModal() async {
    final ctrl = TextEditingController();
    String? err;
    final hasBio = await _security.hasSavedBiometricUnlock();
    if (!mounted) return false;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) {
          final colors = AppThemeColors.of(dCtx);
          return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.lock_rounded, color: Color(0xFF6366F1)),
              SizedBox(width: 8),
              Text('Unlock Vault', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Master PIN / Passphrase',
                  errorText: err,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
                onSubmitted: (_) async {
                  final ok = await _security.unlockWithPassphrase(ctrl.text);
                  if (ok && dCtx.mounted) {
                    Navigator.of(dCtx).pop(true);
                  } else {
                    setDState(() => err = 'Incorrect PIN / Passphrase');
                  }
                },
              ),
              if (hasBio) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await _security.unlockWithBiometric();
                    if (ok && dCtx.mounted) {
                      Navigator.of(dCtx).pop(true);
                    } else {
                      setDState(() => err = 'Biometric failed. Use Master PIN.');
                    }
                  },
                  icon: const Icon(Icons.fingerprint_rounded),
                  label: const Text('Use Biometric'),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dCtx).pop(false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final ok = await _security.unlockWithPassphrase(ctrl.text);
                if (ok && dCtx.mounted) {
                  Navigator.of(dCtx).pop(true);
                } else {
                  setDState(() => err = 'Incorrect PIN / Passphrase');
                }
              },
              child: const Text('Unlock'),
            ),
          ],
        );
        },
      ),
    );
    ctrl.dispose();
    return result == true;
  }

  Future<bool> _showSetupPassphraseDialog({bool defaultEntryLock = true}) async {
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool entryLock = defaultEntryLock;
    bool useBio = await _security.canUseBiometrics();
    int autoLockSec = _security.config.autoLockSeconds;
    String? err;

    if (!mounted) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) {
          final colors = AppThemeColors.of(dCtx);
          return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.shield_rounded, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Setup Vault Encryption',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Data in locked forms is encrypted with AES-256 on both your device and Google Sheets.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Master PIN / Passphrase (min 4 chars)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Confirm PIN / Passphrase',
                    errorText: err,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Lock Vault on Entry', style: TextStyle(fontSize: 13)),
                  subtitle: const Text(
                    'Off = only individually locked forms ask for unlock',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: entryLock,
                  onChanged: (v) => setDState(() => entryLock = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Biometric Unlock', style: TextStyle(fontSize: 13)),
                  value: useBio,
                  onChanged: (v) => setDState(() => useBio = v),
                ),
                DropdownButtonFormField<int>(
                  initialValue: autoLockSec,
                  decoration: InputDecoration(
                    labelText: 'Auto-Lock Timer',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 30, child: Text('30 seconds')),
                    DropdownMenuItem(value: 60, child: Text('1 minute')),
                    DropdownMenuItem(value: 300, child: Text('5 minutes')),
                    DropdownMenuItem(value: 0, child: Text('Only on app background')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDState(() => autoLockSec = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dCtx).pop(false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final p1 = passCtrl.text;
                final p2 = confirmCtrl.text;
                if (p1.length < 4) {
                  setDState(() => err = 'Use at least 4 characters');
                  return;
                }
                if (p1 != p2) {
                  setDState(() => err = 'PINs / Passphrases do not match');
                  return;
                }
                await _security.setupMasterPassphrase(
                  passphrase: p1,
                  requireVaultEntryLock: entryLock,
                  useBiometric: useBio,
                  autoLockSeconds: autoLockSec,
                );
                if (dCtx.mounted) Navigator.of(dCtx).pop(true);
              },
              child: const Text('Enable'),
            ),
          ],
        );
        },
      ),
    );
    passCtrl.dispose();
    confirmCtrl.dispose();
    if (confirmed == true) {
      await _reEncryptAllAndPersist();
      return true;
    }
    return false;
  }

  Future<void> _openSecuritySettingsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final colors = AppThemeColors.of(ctx);
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final cfg = _security.config;
            return Container(
              padding: EdgeInsets.fromLTRB(
                18,
                14,
                18,
                MediaQuery.of(ctx).padding.bottom + 18,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF151932) : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        cfg.isSecurityEnabled ? Icons.verified_user_rounded : Icons.shield_outlined,
                        color: cfg.isSecurityEnabled ? const Color(0xFF10B981) : colors.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Vault Security & Encryption',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Enable Vault Security', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      cfg.isSecurityEnabled
                          ? 'Locked forms are AES-256 encrypted on device & Google Sheets'
                          : 'Off — data stored unencrypted',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    value: cfg.isSecurityEnabled,
                    onChanged: (val) async {
                      if (val) {
                        Navigator.of(sheetCtx).pop();
                        await _showSetupPassphraseDialog(defaultEntryLock: false);
                      } else {
                        if (!_security.isUnlocked) {
                          final ok = await _showUnlockModal();
                          if (!ok) return;
                        }
                        // Decrypt all records in memory first, then disable security and persist plaintext.
                        await _loadVault();
                        await _security.disableSecurity();
                        await _reEncryptAllAndPersist();
                        if (sheetCtx.mounted) setSheetState(() {});
                      }
                    },
                  ),
                  if (cfg.isSecurityEnabled) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Lock Entire Vault on Entry', style: TextStyle(fontSize: 14)),
                      subtitle: const Text(
                        'Keep off to lock only selected forms',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: cfg.requireVaultEntryLock,
                      onChanged: (v) async {
                        if (!_security.isUnlocked) {
                          final ok = await _showUnlockModal();
                          if (!ok) return;
                        }
                        await _security.saveConfig(cfg.copyWith(requireVaultEntryLock: v));
                        await _reEncryptAllAndPersist();
                        if (sheetCtx.mounted) setSheetState(() {});
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Biometric Unlock', style: TextStyle(fontSize: 14)),
                      value: cfg.useBiometric,
                      onChanged: (v) async {
                        await _security.saveConfig(cfg.copyWith(useBiometric: v));
                        if (sheetCtx.mounted) setSheetState(() {});
                      },
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<int>(
                      initialValue: cfg.autoLockSeconds,
                      decoration: InputDecoration(
                        labelText: 'Auto-Lock After Inactivity',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 30, child: Text('30 seconds')),
                        DropdownMenuItem(value: 60, child: Text('1 minute')),
                        DropdownMenuItem(value: 300, child: Text('5 minutes')),
                        DropdownMenuItem(value: 0, child: Text('Only on app background')),
                      ],
                      onChanged: (v) async {
                        if (v == null) return;
                        await _security.saveConfig(cfg.copyWith(autoLockSeconds: v));
                        if (sheetCtx.mounted) setSheetState(() {});
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              _showSetupPassphraseDialog(defaultEntryLock: cfg.requireVaultEntryLock);
                            },
                            icon: const Icon(Icons.key_rounded, size: 17),
                            label: const Text('Change PIN'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (_security.isUnlocked)
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                _security.lockNow();
                                Navigator.of(sheetCtx).pop();
                              },
                              icon: const Icon(Icons.lock_rounded, size: 17),
                              label: const Text('Lock Now'),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openFormBuilder({VaultFormTemplate? existing}) async {
    final result = await Navigator.of(context).push<VaultFormTemplate>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _VaultFormBuilderPage(
          existing: existing,
          iconForType: _iconForType,
        ),
      ),
    );
    if (result == null || !mounted) return;

    var finalTpl = result;
    if (finalTpl.isLocked && !_security.isSecurityEnabled) {
      final enabled = await _ensureSecurityConfigured(defaultEntryLock: false);
      if (!enabled) {
        finalTpl = finalTpl.copyWith(isLocked: false);
      }
    } else if (existing != null &&
        existing.isLocked &&
        !finalTpl.isLocked &&
        _security.isSecurityEnabled &&
        !_security.isUnlocked) {
      final unlocked = await _showUnlockModal();
      if (!unlocked || !mounted) return;
      await _loadVault();
    }

    setState(() {
      if (existing != null) {
        final idx = _templates.indexWhere((t) => t.id == existing.id);
        if (idx != -1) _templates[idx] = finalTpl;
      } else {
        _templates.add(finalTpl);
      }
      _selectedTemplateId = finalTpl.id;
    });
    await _reEncryptAllAndPersist();
    if (mounted) {
      TopIslandToast.show(
        context,
        message: 'Saved form "${finalTpl.title}"',
        backgroundColor: const Color(0xFF10B981),
        icon: Icons.check_circle_outline_rounded,
      );
    }
  }

  Future<void> _toggleFormLock(VaultFormTemplate t) async {
    final nextLocked = !t.isLocked;
    if (nextLocked) {
      final ready = await _ensureSecurityConfigured(defaultEntryLock: false);
      if (!ready || !mounted) return;
    } else if (_security.isSecurityEnabled && !_security.isUnlocked) {
      final unlocked = await _showUnlockModal();
      if (!unlocked || !mounted) return;
    }
    // Ensure records in memory are decrypted before changing lock state & re-encrypting.
    await _loadVault();
    if (!mounted) return;

    setState(() {
      final idx = _templates.indexWhere((item) => item.id == t.id);
      if (idx != -1) {
        _templates[idx] = t.copyWith(isLocked: nextLocked);
      }
    });
    await _reEncryptAllAndPersist();
    if (mounted) {
      TopIslandToast.show(
        context,
        message: nextLocked ? '"${t.title}" locked & encrypted' : '"${t.title}" unlocked',
        backgroundColor: nextLocked ? const Color(0xFF6366F1) : const Color(0xFF10B981),
        icon: nextLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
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
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _templates.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final t = _templates[idx];
                        final count = _records.where((r) => r.templateId == t.id).length;
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E2240) : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: colors.inputBorder),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                t.isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                                size: 18,
                                color: t.isLocked ? const Color(0xFF6366F1) : colors.textSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(t.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                                    Text(
                                      '${t.fields.length} fields • $count entries',
                                      style: TextStyle(fontSize: 11.5, color: colors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  t.isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                                  size: 19,
                                  color: t.isLocked ? const Color(0xFF6366F1) : colors.textSecondary,
                                ),
                                tooltip: t.isLocked ? 'Unlock Form' : 'Lock Form',
                                onPressed: () async {
                                  await _toggleFormLock(t);
                                  if (sheetCtx.mounted) setSheetState(() {});
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 19),
                                tooltip: 'Edit Form',
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  _openFormBuilder(existing: t);
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.red, size: 19),
                                tooltip: 'Delete Form',
                                onPressed: () async {
                                  final confirmed = await showDialog<bool>(
                                    context: ctx,
                                    builder: (dCtx) => AlertDialog(
                                      title: Text('Delete "${t.title}"?'),
                                      content: Text(
                                        'This will delete this form and its $count stored record(s).',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.of(dCtx).pop(false),
                                          child: const Text('Cancel'),
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.red,
                                            foregroundColor: Colors.white,
                                          ),
                                          onPressed: () => Navigator.of(dCtx).pop(true),
                                          child: const Text('Delete'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed == true) {
                                    setState(() {
                                      _templates.removeWhere((item) => item.id == t.id);
                                      _records.removeWhere((r) => r.templateId == t.id);
                                      if (_selectedTemplateId == t.id) {
                                        _selectedTemplateId = _templates.firstOrNull?.id;
                                      }
                                    });
                                    await _persistVault();
                                    setSheetState(() {});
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
    _security.touchActivity();
    if (template.isLocked && _security.isSecurityEnabled && !_security.isUnlocked) {
      final ok = await _showUnlockModal();
      if (!ok || !mounted) return;
    }

    final ctrls = {
      for (final f in template.fields) f.id: TextEditingController(text: existing?.values[f.id] ?? ''),
    };
    final dropdownValues = <String, String?>{
      for (final f in template.fields)
        if (f.type == 'Dropdown')
          f.id: f.options.contains(existing?.values[f.id]) ? existing?.values[f.id] : null,
    };
    final secretVisibility = <String, bool>{};
    final fieldRecurrences = <String, String>{
      for (final f in template.fields)
        if (f.type == 'Date')
          if ((existing?.fieldRecurrences[f.id] ?? '').isNotEmpty)
            f.id: existing!.fieldRecurrences[f.id]!
          else if ((f.recurrence ?? '').isNotEmpty)
            f.id: f.recurrence == 'Custom'
                ? 'Custom:${f.customRepeatCount ?? 15}:${f.customRepeatUnit ?? 'Days'}'
                : f.recurrence!,
    };
    final customCountCtrls = <String, TextEditingController>{
      for (final f in template.fields)
        if (f.type == 'Date')
          f.id: TextEditingController(
            text: _parseRecurrenceSpec(fieldRecurrences[f.id]).customCount.toString(),
          ),
    };

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => StatefulBuilder(
          builder: (dCtx, setDState) {
            final colors = AppThemeColors.of(dCtx);
            return GlassBackdrop(
              child: Scaffold(
                backgroundColor: Colors.transparent,
                appBar: AppBar(
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  title: Row(
                    children: [
                      const Icon(Icons.lock_person_rounded, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          existing == null ? 'New ${template.title}' : 'Edit ${template.title}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                body: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                        child: GlassContainer(
                          padding: const EdgeInsets.all(14),
                          borderRadius: BorderRadius.circular(22),
                          blurSigma: 18,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: template.fields.map((f) {
                  final accent = colors.purpleAccent;
                  if (f.type == 'Dropdown') {
                    final items = f.options.isEmpty ? ['Option 1'] : f.options;
                    final currentVal = items.contains(dropdownValues[f.id]) ? dropdownValues[f.id] : null;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SizedBox(
                        height: 48,
                        child: PopupSelectField(
                          key: ValueKey('vault_dd_${f.id}_$currentVal'),
                          label: f.label,
                          placeholder: 'Select ${f.label}',
                          items: items,
                          selectedValue: currentVal,
                          enableSearch: items.length > 6,
                          onSelected: (val) {
                            setDState(() {
                              dropdownValues[f.id] = val;
                              ctrls[f.id]?.text = val;
                            });
                          },
                          onCleared: () {
                            setDState(() {
                              dropdownValues[f.id] = null;
                              ctrls[f.id]?.clear();
                            });
                          },
                        ),
                      ),
                    );
                  }

                  final isDate = f.type == 'Date' || f.type == 'Expiry Date';
                  final isAmount = f.type == 'Amount';
                  final isSecret = f.type == 'Secret';
                  final revealed = secretVisibility[f.id] == true;
                  final recSpec = _parseRecurrenceSpec(fieldRecurrences[f.id]);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: ctrls[f.id],
                          readOnly: isDate || isAmount,
                          obscureText: isSecret && !revealed,
                          maxLines: f.type == 'Notes' ? 3 : 1,
                          keyboardType: f.type == 'Number'
                              ? const TextInputType.numberWithOptions(decimal: true)
                              : (f.type == 'Phone'
                                  ? TextInputType.phone
                                  : (f.type == 'URL' ? TextInputType.url : TextInputType.text)),
                          inputFormatters: f.type == 'Number'
                              ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
                              : null,
                          onTap: isDate
                              ? () async {
                                  final picked = await showDatePicker(
                                    context: dCtx,
                                    initialDate: DateTime.now(),
                                    firstDate: DateTime(1950),
                                    lastDate: DateTime(2100),
                                  );
                                  if (picked != null) {
                                    ctrls[f.id]!.text = DateFormat('dd MMM yyyy').format(picked);
                                  }
                                }
                              : (isAmount
                                  ? () async {
                                      FocusScope.of(dCtx).unfocus();
                                      final initial = double.tryParse(
                                            ctrls[f.id]!.text.replaceAll(',', '').trim(),
                                          ) ??
                                          0.0;
                                      final result = await CalculatorKeyboardSheet.show(
                                        dCtx,
                                        initialAmount: initial,
                                      );
                                      if (result != null) {
                                        ctrls[f.id]!.text = result == result.roundToDouble()
                                            ? result.toInt().toString()
                                            : result.toStringAsFixed(2);
                                      }
                                    }
                                  : null),
                          decoration: InputDecoration(
                            labelText: f.label,
                            labelStyle: TextStyle(fontWeight: FontWeight.w700, color: accent),
                            filled: true,
                            fillColor: colors.inputBg,
                            prefixIcon: Icon(_iconForType(f.type), size: 18, color: accent),
                            suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                            suffixIcon: isSecret
                                ? Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: IconButton(
                                      icon: Icon(
                                        revealed ? Icons.visibility_off : Icons.visibility,
                                        size: 19,
                                        color: accent,
                                      ),
                                      onPressed: () =>
                                          setDState(() => secretVisibility[f.id] = !revealed),
                                    ),
                                  )
                                : null,
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: colors.inputBorder),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: accent, width: 1.6),
                            ),
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          ),
                        ),
                        if (f.type == 'Date') ...[
                          const SizedBox(height: 6),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                Text(
                                  'Repeat:',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                ...['None', 'Monthly', 'Quarterly', 'Half-Yearly', 'Yearly', 'Custom']
                                    .map((cycle) {
                                  final isSel = recSpec.cycle == cycle;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 5),
                                    child: ChoiceChip(
                                      label: Text(cycle, style: const TextStyle(fontSize: 11)),
                                      selected: isSel,
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) {
                                        setDState(() {
                                          if (cycle == 'None') {
                                            fieldRecurrences.remove(f.id);
                                          } else if (cycle == 'Custom') {
                                            final cnt = int.tryParse(
                                                    customCountCtrls[f.id]?.text.trim() ?? '') ??
                                                recSpec.customCount;
                                            fieldRecurrences[f.id] =
                                                'Custom:${cnt.clamp(1, 3650)}:${recSpec.customUnit}';
                                          } else {
                                            fieldRecurrences[f.id] = cycle;
                                          }
                                        });
                                      },
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                          if (recSpec.cycle == 'Custom') ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                SizedBox(
                                  width: 96,
                                  child: TextField(
                                    controller: customCountCtrls[f.id],
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                    decoration: InputDecoration(
                                      labelText: 'Every',
                                      border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(10)),
                                      isDense: true,
                                      contentPadding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 8),
                                    ),
                                    onChanged: (v) {
                                      final cnt = (int.tryParse(v.trim()) ?? 1).clamp(1, 3650);
                                      fieldRecurrences[f.id] = 'Custom:$cnt:${recSpec.customUnit}';
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ...['Days', 'Months'].map((unit) {
                                  final sel = recSpec.customUnit == unit;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(unit, style: const TextStyle(fontSize: 11)),
                                      selected: sel,
                                      visualDensity: VisualDensity.compact,
                                      onSelected: (_) {
                                        setDState(() {
                                          final cnt = (int.tryParse(
                                                      customCountCtrls[f.id]?.text.trim() ?? '') ??
                                                  recSpec.customCount)
                                              .clamp(1, 3650);
                                          fieldRecurrences[f.id] = 'Custom:$cnt:$unit';
                                        });
                                      },
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ],
                        ],
                      ],
                    ),
                  );
                }).toList(),
                          ),
                        ),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: () => Navigator.of(dCtx).pop(),
                                child: const Text(
                                  'Cancel',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 4,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.primaryGradStart,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: () async {
                final values = <String, String>{
                  for (final f in template.fields) f.id: ctrls[f.id]?.text.trim() ?? '',
                };
                final finalRecurrences = <String, String>{};
                for (final f in template.fields) {
                  if (f.type != 'Date') continue;
                  final spec = _parseRecurrenceSpec(fieldRecurrences[f.id]);
                  if (spec.cycle == 'None') continue;
                  if (spec.cycle == 'Custom') {
                    final cnt = (int.tryParse(customCountCtrls[f.id]?.text.trim() ?? '') ??
                            spec.customCount)
                        .clamp(1, 3650);
                    finalRecurrences[f.id] = 'Custom:$cnt:${spec.customUnit}';
                  } else {
                    finalRecurrences[f.id] = spec.cycle;
                  }
                }
                final rec = VaultRecord(
                  id: existing?.id ?? 'rec_${DateTime.now().millisecondsSinceEpoch}',
                  templateId: template.id,
                  values: values,
                  fieldRecurrences: finalRecurrences,
                  isPinned: existing?.isPinned ?? false,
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
                if (dCtx.mounted) Navigator.of(dCtx).pop();
                                },
                                child: const Text(
                                  'Save',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    for (final c in ctrls.values) {
      c.dispose();
    }
    for (final c in customCountCtrls.values) {
      c.dispose();
    }
  }

  void _copyFieldValue(String label, String value, {required bool isSecret}) {
    _security.touchActivity();
    Clipboard.setData(ClipboardData(text: value));
    _clipboardClearTimer?.cancel();
    if (isSecret) {
      _clipboardClearTimer = Timer(const Duration(seconds: 30), () {
        Clipboard.setData(const ClipboardData(text: ''));
      });
    }
    TopIslandToast.show(
      context,
      message: isSecret ? 'Copied $label (auto-clears in 30s)' : 'Copied $label',
      icon: Icons.copy_rounded,
      duration: const Duration(seconds: 2),
    );
  }

  DateTime? _parseVaultDate(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      return DateFormat('dd MMM yyyy').parse(raw.trim());
    } catch (_) {
      return DateTime.tryParse(raw.trim());
    }
  }

  ({String cycle, int customCount, String customUnit}) _parseRecurrenceSpec(String? spec) {
    if (spec == null || spec.trim().isEmpty || spec == 'None') {
      return (cycle: 'None', customCount: 15, customUnit: 'Days');
    }
    if (spec.startsWith('Custom:')) {
      final parts = spec.split(':');
      final cnt = parts.length >= 2 ? (int.tryParse(parts[1]) ?? 15).clamp(1, 3650) : 15;
      final unit = parts.length >= 3 && parts[2] == 'Months' ? 'Months' : 'Days';
      return (cycle: 'Custom', customCount: cnt, customUnit: unit);
    }
    return (cycle: spec, customCount: 15, customUnit: 'Days');
  }

  String? _effectiveRecurrenceSpec(VaultRecord rec, VaultFieldDef field) {
    final recSpec = rec.fieldRecurrences[field.id];
    if (recSpec != null && recSpec.isNotEmpty) return recSpec;
    if ((field.recurrence ?? '').isEmpty) return null;
    if (field.recurrence == 'Custom') {
      return 'Custom:${field.customRepeatCount ?? 15}:${field.customRepeatUnit ?? 'Days'}';
    }
    return field.recurrence;
  }

  DateTime _advanceDate(DateTime dt, String recurrenceSpec) {
    final parsed = _parseRecurrenceSpec(recurrenceSpec);
    if (parsed.cycle == 'Custom') {
      final count = parsed.customCount;
      if (parsed.customUnit == 'Days') {
        return DateTime(dt.year, dt.month, dt.day + count);
      }
      final targetYear = dt.year + ((dt.month - 1 + count) ~/ 12);
      final targetMonth = ((dt.month - 1 + count) % 12) + 1;
      final lastDayOfMonth = DateTime(targetYear, targetMonth + 1, 0).day;
      final clampedDay = dt.day > lastDayOfMonth ? lastDayOfMonth : dt.day;
      return DateTime(targetYear, targetMonth, clampedDay);
    }
    final monthsToAdd = switch (parsed.cycle) {
      'Quarterly' => 3,
      'Half-Yearly' => 6,
      'Yearly' => 12,
      _ => 1,
    };
    final targetYear = dt.year + ((dt.month - 1 + monthsToAdd) ~/ 12);
    final targetMonth = ((dt.month - 1 + monthsToAdd) % 12) + 1;
    final lastDayOfMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final clampedDay = dt.day > lastDayOfMonth ? lastDayOfMonth : dt.day;
    return DateTime(targetYear, targetMonth, clampedDay);
  }

  DateTime? _findExpiryDate(VaultFormTemplate tpl, VaultRecord rec) {
    for (final f in tpl.fields) {
      if (f.type != 'Expiry Date') continue;
      final dt = _parseVaultDate(rec.values[f.id] ?? '');
      if (dt != null) return dt;
    }
    return null;
  }

  Future<void> _pushFieldToNextDate(VaultRecord rec, VaultFieldDef field) async {
    final spec = _effectiveRecurrenceSpec(rec, field);
    if (spec == null || spec.isEmpty) return;
    final currentDt = _parseVaultDate(rec.values[field.id] ?? '') ?? DateTime.now();
    final nextDt = _advanceDate(currentDt, spec);
    final formatted = DateFormat('dd MMM yyyy').format(nextDt);
    final updatedValues = Map<String, String>.from(rec.values)..[field.id] = formatted;
    setState(() {
      final idx = _records.indexWhere((r) => r.id == rec.id);
      if (idx != -1) {
        _records[idx] = rec.copyWith(values: updatedValues);
      }
    });
    await _persistVault();
    if (mounted) {
      TopIslandToast.show(
        context,
        message: 'Pushed ${field.label} to $formatted',
        backgroundColor: const Color(0xFF10B981),
        icon: Icons.event_repeat_rounded,
      );
    }
  }

  Future<void> _launchPhoneCall(String rawNumber) async {
    final sanitized = rawNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    if (sanitized.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: sanitized);
    if (!await launchUrl(uri)) {
      if (mounted) {
        TopIslandToast.show(
          context,
          message: 'Unable to open dialer for $rawNumber',
          backgroundColor: const Color(0xFFEF4444),
          icon: Icons.call_rounded,
        );
      }
    }
  }

  Future<void> _launchExternalUrl(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return;
    final normalized = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        TopIslandToast.show(
          context,
          message: 'Unable to open link',
          backgroundColor: const Color(0xFFEF4444),
          icon: Icons.link_rounded,
        );
      }
    }
  }

  ({String label, bool isExpired})? _expiryBadgeInfo(VaultFormTemplate tpl, VaultRecord rec) {
    final exp = _findExpiryDate(tpl, rec);
    if (exp == null) return null;
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final expDate = DateTime(exp.year, exp.month, exp.day);
    final days = expDate.difference(todayDate).inDays;
    if (days <= 0) return (label: days == 0 ? 'Expires Today' : 'Expired', isExpired: true);
    if (days <= 30) return (label: 'Expiring in ${days}d', isExpired: false);
    return null;
  }

  ({String label, bool reachedExpiry})? _nextRecurringDateInfo(VaultFormTemplate tpl, VaultRecord rec) {
    final exp = _findExpiryDate(tpl, rec);
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final expDate = exp != null ? DateTime(exp.year, exp.month, exp.day) : null;

    for (final f in tpl.fields) {
      if (f.type != 'Date') continue;
      final spec = _effectiveRecurrenceSpec(rec, f);
      if (spec == null || spec.isEmpty) continue;
      final dt = _parseVaultDate(rec.values[f.id] ?? '');
      if (dt == null) continue;
      final d = DateTime(dt.year, dt.month, dt.day);
      final reachedExpiry = expDate != null && (!todayDate.isBefore(expDate) || !d.isBefore(expDate));
      return (
        label: 'Next: ${DateFormat('dd MMM yyyy').format(dt)}',
        reachedExpiry: reachedExpiry,
      );
    }
    return null;
  }

  Widget _buildLockGate({
    required String title,
    required String subtitle,
    required AppThemeColors colors,
    required bool isDark,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: GlassContainer(
          borderRadius: BorderRadius.circular(24),
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [colors.primaryGradStart, colors.purpleAccent]),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lock_rounded, size: 32, color: Colors.white),
                ),
                const SizedBox(height: 12),
                Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _unlockPassCtrl,
                  obscureText: _obscureUnlockPass,
                  decoration: InputDecoration(
                    labelText: 'Master PIN / Passphrase',
                    errorText: _unlockError,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    suffixIcon: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: IconButton(
                        icon: Icon(
                          _obscureUnlockPass ? Icons.visibility : Icons.visibility_off,
                          size: 19,
                        ),
                        onPressed: () => setState(() => _obscureUnlockPass = !_obscureUnlockPass),
                      ),
                    ),
                  ),
                  onSubmitted: (_) => _attemptPassphraseUnlock(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (_security.config.useBiometric)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _attemptBiometricUnlock,
                          icon: const Icon(Icons.fingerprint_rounded, size: 18),
                          label: const Text('Biometric'),
                        ),
                      ),
                    if (_security.config.useBiometric) const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _attemptPassphraseUnlock,
                        icon: const Icon(Icons.lock_open_rounded, size: 18),
                        label: const Text('Unlock'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsibleSideMenu(AppThemeColors colors, bool isDark) {
    return Container(
      width: 244,
      height: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF151932) : Colors.white,
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 18,
            offset: const Offset(4, 0),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [colors.primaryGradStart, colors.purpleAccent],
              ),
              borderRadius: const BorderRadius.only(topRight: Radius.circular(22)),
            ),
            child: Row(
              children: [
                const Icon(Icons.folder_special_rounded, size: 18, color: Colors.white),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'VAULT FORMS',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: Colors.white,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 20, color: Colors.white),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'New Form',
                  onPressed: () {
                    setState(() => _isSideMenuExpanded = false);
                    _openFormBuilder();
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 16),
              itemCount: _templates.length,
              itemBuilder: (_, idx) {
                final t = _templates[idx];
                final isSel = t.id == _selectedTemplateId;
                final count = _records.where((r) => r.templateId == t.id).length;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      _security.touchActivity();
                      setState(() {
                        _selectedTemplateId = t.id;
                        _isSideMenuExpanded = false;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        gradient: isSel
                            ? LinearGradient(
                                colors: [
                                  colors.primaryGradStart.withValues(alpha: 0.16),
                                  colors.purpleAccent.withValues(alpha: 0.12),
                                ],
                              )
                            : null,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSel ? colors.purpleAccent : colors.inputBorder,
                        ),
                      ),
                      child: Row(
                        children: [
                          if (t.isLocked) ...[
                            Icon(
                              Icons.lock_rounded,
                              size: 14,
                              color: isSel ? colors.purpleAccent : colors.textSecondary,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              t.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
                                color: isSel ? colors.purpleAccent : colors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: isSel ? colors.purpleAccent : colors.inputBg,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '$count',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isSel ? Colors.white : colors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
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
        : (_records.where((r) {
            if (r.templateId != selectedTemplate.id) return false;
            if (_searchQuery.isEmpty) return true;
            final q = _searchQuery.toLowerCase();
            return r.values.values.any((v) => v.toLowerCase().contains(q));
          }).toList()
          ..sort((a, b) {
            if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
            return b.createdAt.compareTo(a.createdAt);
          }));

    final isVaultEntryLocked =
        _security.isSecurityEnabled && _security.config.requireVaultEntryLock && !_security.isUnlocked;
    final isSelectedFormLocked = selectedTemplate != null &&
        selectedTemplate.isLocked &&
        _security.isSecurityEnabled &&
        !_security.isUnlocked;

    return Listener(
      onPointerDown: (_) => _security.touchActivity(),
      child: GlassBackdrop(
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
              IconButton(
                icon: Icon(
                  _security.isSecurityEnabled
                      ? (_security.isUnlocked ? Icons.verified_user_rounded : Icons.lock_rounded)
                      : Icons.shield_outlined,
                  size: 21,
                  color: _security.isSecurityEnabled ? const Color(0xFF10B981) : null,
                ),
                tooltip: 'Vault Security',
                onPressed: _openSecuritySettingsSheet,
              ),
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
              : isVaultEntryLocked
                  ? _buildLockGate(
                      title: 'Vault is Locked',
                      subtitle: 'Authenticate to view your encrypted Vault forms and records.',
                      colors: colors,
                      isDark: isDark,
                    )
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
                                    'Build custom forms with Text, Number, Date, Expiry Date, Secret, Dropdown, URL, Phone & Notes.',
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
                      : Stack(
                          children: [
                            Column(
                              children: [
                                if (selectedTemplate != null)
                                  Container(
                                    margin: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          colors.primaryGradStart,
                                          colors.purpleAccent,
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(20),
                                      boxShadow: [
                                        BoxShadow(
                                          color: colors.purpleAccent.withValues(alpha: 0.28),
                                          blurRadius: 14,
                                          offset: const Offset(0, 6),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      children: [
                                        Row(
                                          children: [
                                            Material(
                                              color: Colors.white.withValues(alpha: 0.20),
                                              borderRadius: BorderRadius.circular(12),
                                              child: InkWell(
                                                key: const Key('vault_side_menu_toggle'),
                                                borderRadius: BorderRadius.circular(12),
                                                onTap: () => setState(
                                                    () => _isSideMenuExpanded = !_isSideMenuExpanded),
                                                child: Padding(
                                                  padding: const EdgeInsets.all(8),
                                                  child: Icon(
                                                    _isSideMenuExpanded
                                                        ? Icons.menu_open_rounded
                                                        : Icons.menu_rounded,
                                                    size: 20,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Flexible(
                                                        child: Text(
                                                          selectedTemplate.title,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: const TextStyle(
                                                            fontSize: 16.5,
                                                            fontWeight: FontWeight.w800,
                                                            color: Colors.white,
                                                          ),
                                                        ),
                                                      ),
                                                      if (selectedTemplate.isLocked) ...[
                                                        const SizedBox(width: 6),
                                                        const Icon(
                                                          Icons.lock_rounded,
                                                          size: 14,
                                                          color: Colors.white,
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  Text(
                                                    '${matchingRecords.length} ${matchingRecords.length == 1 ? 'entry' : 'entries'} • ${selectedTemplate.fields.length} fields',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: Colors.white.withValues(alpha: 0.85),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              icon: Icon(
                                                _isCompactView
                                                    ? Icons.view_agenda_outlined
                                                    : Icons.view_headline_rounded,
                                                size: 20,
                                                color: Colors.white,
                                              ),
                                              tooltip: _isCompactView ? 'Expanded View' : 'Compact View',
                                              onPressed: () =>
                                                  setState(() => _isCompactView = !_isCompactView),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.edit_note_rounded,
                                                  size: 22, color: Colors.white),
                                              tooltip: 'Edit Form Fields',
                                              onPressed: () =>
                                                  _openFormBuilder(existing: selectedTemplate),
                                            ),
                                          ],
                                        ),
                                        if (!isSelectedFormLocked) ...[
                                          const SizedBox(height: 10),
                                          TextField(
                                            style: const TextStyle(color: Colors.white, fontSize: 13.5),
                                            decoration: InputDecoration(
                                              hintText: 'Search ${selectedTemplate.title}...',
                                              hintStyle: TextStyle(
                                                color: Colors.white.withValues(alpha: 0.78),
                                                fontSize: 13,
                                              ),
                                              prefixIcon: Icon(
                                                Icons.search,
                                                size: 18,
                                                color: Colors.white.withValues(alpha: 0.90),
                                              ),
                                              isDense: true,
                                              filled: true,
                                              fillColor: Colors.white.withValues(alpha: 0.18),
                                              enabledBorder: OutlineInputBorder(
                                                borderRadius: BorderRadius.circular(14),
                                                borderSide: BorderSide(
                                                    color: Colors.white.withValues(alpha: 0.25)),
                                              ),
                                              focusedBorder: OutlineInputBorder(
                                                borderRadius: BorderRadius.circular(14),
                                                borderSide: const BorderSide(color: Colors.white),
                                              ),
                                              contentPadding: const EdgeInsets.symmetric(
                                                  vertical: 9, horizontal: 12),
                                            ),
                                            onChanged: (v) => setState(() => _searchQuery = v.trim()),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                if (selectedTemplate != null && isSelectedFormLocked)
                                  Expanded(
                                    child: _buildLockGate(
                                      title: '${selectedTemplate.title} is Locked',
                                      subtitle:
                                          'This form contains encrypted data. Authenticate to view or edit entries.',
                                      colors: colors,
                                      isDark: isDark,
                                    ),
                                  )
                                else if (selectedTemplate != null)
                                  Expanded(
                                    child: matchingRecords.isEmpty
                                        ? Center(
                                            child: Text(
                                              'No entries yet. Tap + to add one.',
                                              style: TextStyle(color: colors.textSecondary),
                                            ),
                                          )
                                        : ListView.separated(
                                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 92),
                                            itemCount: matchingRecords.length,
                                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                                            itemBuilder: (_, idx) {
                                              final rec = matchingRecords[idx];
                                              final expiryInfo =
                                                  _expiryBadgeInfo(selectedTemplate, rec);
                                              final nextInfo =
                                                  _nextRecurringDateInfo(selectedTemplate, rec);
                                              final isExpanded = _isRecordExpanded(rec.id);
                                              final primaryTitle = selectedTemplate.fields.isNotEmpty &&
                                                      (rec.values[selectedTemplate.fields.first.id] ??
                                                              '')
                                                          .isNotEmpty
                                                  ? rec.values[selectedTemplate.fields.first.id]!
                                                  : selectedTemplate.title;
                                              final reachedOrExpired = (expiryInfo?.isExpired == true) ||
                                                  (nextInfo?.reachedExpiry == true);
                                              final cardAccent = reachedOrExpired
                                                  ? const Color(0xFFEF4444)
                                                  : colors.purpleAccent;

                                              return Container(
                                                decoration: BoxDecoration(
                                                  color: isDark ? const Color(0xFF1E1E2E) : Colors.white,
                                                  borderRadius: BorderRadius.circular(18),
                                                  border: Border.all(
                                                    color: reachedOrExpired
                                                        ? const Color(0xFFEF4444).withValues(alpha: 0.70)
                                                        : (rec.isPinned
                                                            ? colors.primaryGradStart
                                                                .withValues(alpha: 0.65)
                                                            : colors.inputBorder),
                                                    width: (rec.isPinned || reachedOrExpired) ? 1.5 : 1.0,
                                                  ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: cardAccent.withValues(alpha: 0.08),
                                                      blurRadius: 10,
                                                      offset: const Offset(0, 3),
                                                    ),
                                                  ],
                                                ),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Padding(
                                                      padding: EdgeInsets.all(isExpanded ? 14 : 11),
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Row(
                                                            children: [
                                                              Expanded(
                                                                child: InkWell(
                                                                  borderRadius:
                                                                      BorderRadius.circular(8),
                                                                  onTap: () =>
                                                                      _toggleRecordExpanded(rec.id),
                                                                  child: Column(
                                                                    crossAxisAlignment:
                                                                        CrossAxisAlignment.start,
                                                                    children: [
                                                                      Text(
                                                                        primaryTitle,
                                                                        style: const TextStyle(
                                                                          fontWeight: FontWeight.bold,
                                                                          fontSize: 15.5,
                                                                        ),
                                                                      ),
                                                                      if (expiryInfo != null ||
                                                                          nextInfo != null) ...[
                                                                        const SizedBox(height: 5),
                                                                        Wrap(
                                                                          spacing: 6,
                                                                          runSpacing: 4,
                                                                          children: [
                                                                            if (nextInfo != null)
                                                                              Container(
                                                                                padding: const EdgeInsets
                                                                                    .symmetric(
                                                                                    horizontal: 8,
                                                                                    vertical: 3),
                                                                                decoration: BoxDecoration(
                                                                                  color: (nextInfo
                                                                                              .reachedExpiry
                                                                                          ? const Color(
                                                                                              0xFFEC4899)
                                                                                          : const Color(
                                                                                              0xFF6366F1))
                                                                                      .withValues(
                                                                                          alpha: 0.14),
                                                                                  borderRadius:
                                                                                      BorderRadius
                                                                                          .circular(8),
                                                                                ),
                                                                                child: Text(
                                                                                  nextInfo.label,
                                                                                  style: TextStyle(
                                                                                    fontSize: 10.5,
                                                                                    fontWeight:
                                                                                        FontWeight.bold,
                                                                                    color: nextInfo
                                                                                            .reachedExpiry
                                                                                        ? const Color(
                                                                                            0xFFDB2777)
                                                                                        : const Color(
                                                                                            0xFF6366F1),
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            if (expiryInfo != null)
                                                                              Container(
                                                                                padding: const EdgeInsets
                                                                                    .symmetric(
                                                                                    horizontal: 8,
                                                                                    vertical: 3),
                                                                                decoration: BoxDecoration(
                                                                                  color: (expiryInfo
                                                                                              .isExpired
                                                                                          ? Colors.red
                                                                                          : Colors.orange)
                                                                                      .withValues(
                                                                                          alpha: 0.16),
                                                                                  borderRadius:
                                                                                      BorderRadius
                                                                                          .circular(8),
                                                                                ),
                                                                                child: Text(
                                                                                  expiryInfo.label,
                                                                                  style: TextStyle(
                                                                                    fontSize: 10.5,
                                                                                    fontWeight:
                                                                                        FontWeight.bold,
                                                                                    color: expiryInfo
                                                                                            .isExpired
                                                                                        ? Colors.red
                                                                                        : Colors.orange
                                                                                            .shade800,
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                          ],
                                                                        ),
                                                                      ],
                                                                    ],
                                                                  ),
                                                                ),
                                                              ),
                                                              IconButton(
                                                                icon: Icon(
                                                                  rec.isPinned
                                                                      ? Icons.push_pin_rounded
                                                                      : Icons.push_pin_outlined,
                                                                  size: 17,
                                                                  color: rec.isPinned
                                                                      ? colors.primaryGradStart
                                                                      : colors.textSecondary,
                                                                ),
                                                                visualDensity: VisualDensity.compact,
                                                                tooltip: rec.isPinned
                                                                    ? 'Unpin'
                                                                    : 'Pin to top',
                                                                onPressed: () async {
                                                                  setState(() {
                                                                    final i = _records
                                                                        .indexWhere((r) => r.id == rec.id);
                                                                    if (i != -1) {
                                                                      _records[i] = rec.copyWith(
                                                                          isPinned: !rec.isPinned);
                                                                    }
                                                                  });
                                                                  await _persistVault();
                                                                },
                                                              ),
                                                              IconButton(
                                                                icon: const Icon(Icons.edit_outlined,
                                                                    size: 18),
                                                                visualDensity: VisualDensity.compact,
                                                                onPressed: () => _openRecordEntryDialog(
                                                                    selectedTemplate,
                                                                    existing: rec),
                                                              ),
                                                              IconButton(
                                                                icon: const Icon(Icons.delete_outline,
                                                                    size: 18, color: Colors.red),
                                                                visualDensity: VisualDensity.compact,
                                                                onPressed: () async {
                                                                  setState(() => _records
                                                                      .removeWhere((r) => r.id == rec.id));
                                                                  await _persistVault();
                                                                },
                                                              ),
                                                              IconButton(
                                                                icon: Icon(
                                                                  isExpanded
                                                                      ? Icons.keyboard_arrow_up_rounded
                                                                      : Icons.keyboard_arrow_down_rounded,
                                                                  size: 20,
                                                                  color: colors.textSecondary,
                                                                ),
                                                                visualDensity: VisualDensity.compact,
                                                                tooltip:
                                                                    isExpanded ? 'Collapse' : 'Expand',
                                                                onPressed: () =>
                                                                    _toggleRecordExpanded(rec.id),
                                                              ),
                                                            ],
                                                          ),
                                                          if (isExpanded) ...[
                                                            const Divider(height: 14),
                                                            ...selectedTemplate.fields.map((f) {
                                                              final val = rec.values[f.id] ?? '';
                                                              if (val.isEmpty) {
                                                                return const SizedBox.shrink();
                                                              }
                                                              final isSecret = f.type == 'Secret';
                                                              final isPhone = f.type == 'Phone';
                                                              final isUrl = f.type == 'URL';
                                                              final hasRecurrence = f.type == 'Date' &&
                                                                  (_effectiveRecurrenceSpec(rec, f) ?? '')
                                                                      .isNotEmpty;
                                                              final secretKey = '${rec.id}_${f.id}';
                                                              final isRevealed =
                                                                  _revealedSecrets.contains(secretKey);
                                                              return InkWell(
                                                                borderRadius: BorderRadius.circular(10),
                                                                onTap: () => _copyFieldValue(
                                                                  f.label,
                                                                  val,
                                                                  isSecret: isSecret,
                                                                ),
                                                                child: Padding(
                                                                  padding: const EdgeInsets.symmetric(
                                                                      vertical: 6, horizontal: 4),
                                                                  child: Row(
                                                                    children: [
                                                                      Icon(
                                                                        _iconForType(f.type),
                                                                        size: 15,
                                                                        color: colors.purpleAccent,
                                                                      ),
                                                                      const SizedBox(width: 8),
                                                                      SizedBox(
                                                                        width: 96,
                                                                        child: Text(
                                                                          f.label,
                                                                          style: TextStyle(
                                                                            fontSize: 12,
                                                                            fontWeight: FontWeight.w700,
                                                                            color: isDark
                                                                                ? Colors.white
                                                                                : const Color(0xFF1E293B),
                                                                          ),
                                                                        ),
                                                                      ),
                                                                      const SizedBox(width: 6),
                                                                      Expanded(
                                                                        child: Row(
                                                                          children: [
                                                                            Flexible(
                                                                              child: Text(
                                                                                isSecret && !isRevealed
                                                                                    ? '••••••••'
                                                                                    : val,
                                                                                style: TextStyle(
                                                                                  fontSize: 13,
                                                                                  fontWeight:
                                                                                      FontWeight.w400,
                                                                                  color: (f.type ==
                                                                                              'Expiry Date' &&
                                                                                          expiryInfo
                                                                                                  ?.isExpired ==
                                                                                              true)
                                                                                      ? Colors.red
                                                                                      : (isDark
                                                                                          ? Colors.white70
                                                                                          : const Color(
                                                                                              0xFF334155)),
                                                                                ),
                                                                              ),
                                                                            ),
                                                                            if (isSecret) ...[
                                                                              const SizedBox(width: 6),
                                                                              InkWell(
                                                                                borderRadius:
                                                                                    BorderRadius.circular(
                                                                                        8),
                                                                                onTap: () {
                                                                                  setState(() {
                                                                                    if (isRevealed) {
                                                                                      _revealedSecrets
                                                                                          .remove(
                                                                                              secretKey);
                                                                                    } else {
                                                                                      _revealedSecrets
                                                                                          .add(secretKey);
                                                                                    }
                                                                                  });
                                                                                },
                                                                                child: Padding(
                                                                                  padding:
                                                                                      const EdgeInsets.all(
                                                                                          4),
                                                                                  child: Icon(
                                                                                    isRevealed
                                                                                        ? Icons
                                                                                            .visibility_off
                                                                                        : Icons.visibility,
                                                                                    size: 17,
                                                                                    color: colors
                                                                                        .purpleAccent,
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            ],
                                                                            if (isPhone) ...[
                                                                              const SizedBox(width: 6),
                                                                              InkWell(
                                                                                borderRadius:
                                                                                    BorderRadius.circular(
                                                                                        8),
                                                                                onTap: () =>
                                                                                    _launchPhoneCall(val),
                                                                                child: Container(
                                                                                  padding:
                                                                                      const EdgeInsets
                                                                                          .all(4),
                                                                                  decoration: BoxDecoration(
                                                                                    color: const Color(
                                                                                            0xFF10B981)
                                                                                        .withValues(
                                                                                            alpha: 0.14),
                                                                                    borderRadius:
                                                                                        BorderRadius
                                                                                            .circular(7),
                                                                                  ),
                                                                                  child: const Icon(
                                                                                    Icons.call_rounded,
                                                                                    size: 15,
                                                                                    color:
                                                                                        Color(0xFF10B981),
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            ],
                                                                            if (isUrl) ...[
                                                                              const SizedBox(width: 6),
                                                                              InkWell(
                                                                                borderRadius:
                                                                                    BorderRadius.circular(
                                                                                        8),
                                                                                onTap: () =>
                                                                                    _launchExternalUrl(
                                                                                        val),
                                                                                child: Padding(
                                                                                  padding:
                                                                                      const EdgeInsets.all(
                                                                                          4),
                                                                                  child: Icon(
                                                                                    Icons
                                                                                        .open_in_new_rounded,
                                                                                    size: 16,
                                                                                    color: colors
                                                                                        .purpleAccent,
                                                                                  ),
                                                                                ),
                                                                              ),
                                                                            ],
                                                                            if (hasRecurrence) ...[
                                                                              const SizedBox(width: 6),
                                                                              TextButton.icon(
                                                                                style:
                                                                                    TextButton.styleFrom(
                                                                                  padding: const EdgeInsets
                                                                                      .symmetric(
                                                                                      horizontal: 8,
                                                                                      vertical: 2),
                                                                                  minimumSize: Size.zero,
                                                                                  tapTargetSize:
                                                                                      MaterialTapTargetSize
                                                                                          .shrinkWrap,
                                                                                ),
                                                                                onPressed: () =>
                                                                                    _pushFieldToNextDate(
                                                                                        rec, f),
                                                                                icon: const Icon(
                                                                                    Icons
                                                                                        .fast_forward_rounded,
                                                                                    size: 14),
                                                                                label: const Text('Next',
                                                                                    style: TextStyle(
                                                                                        fontSize: 11)),
                                                                              ),
                                                                            ],
                                                                          ],
                                                                        ),
                                                                      ),
                                                                    ],
                                                                  ),
                                                                ),
                                                              );
                                                            }),
                                                          ],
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
                            ),
                            if (_isSideMenuExpanded) ...[
                              Positioned.fill(
                                child: GestureDetector(
                                  onTap: () => setState(() => _isSideMenuExpanded = false),
                                  child: Container(
                                    color: Colors.black.withValues(alpha: 0.28),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 0,
                                top: 0,
                                bottom: 0,
                                child: _buildCollapsibleSideMenu(colors, isDark),
                              ),
                            ],
                          ],
                        ),
          floatingActionButton: (selectedTemplate == null || isVaultEntryLocked || isSelectedFormLocked)
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _openRecordEntryDialog(selectedTemplate),
                  icon: const Icon(Icons.add_rounded),
                  label: Text('Add ${selectedTemplate.title}'),
                ),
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
  static const List<String> _fieldTypes = [
    'Text',
    'Number',
    'Amount',
    'Date',
    'Expiry Date',
    'Secret',
    'Dropdown',
    'URL',
    'Phone',
    'Notes',
  ];

  late TextEditingController _titleCtrl;
  late bool _isLocked;
  late List<VaultFieldDef> _fields;
  late Map<String, TextEditingController> _labelCtrls;
  late Map<String, TextEditingController> _optionsCtrls;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? '');
    _isLocked = widget.existing?.isLocked ?? false;
    _fields = widget.existing != null
        ? widget.existing!.fields
            .map((f) => VaultFieldDef(
                  id: f.id,
                  label: f.label,
                  type: f.type,
                  options: f.options,
                ))
            .toList()
        : <VaultFieldDef>[
            VaultFieldDef(
              id: 'f_${DateTime.now().millisecondsSinceEpoch}',
              label: '',
              type: 'Text',
            ),
          ];
    _labelCtrls = {
      for (final f in _fields) f.id: TextEditingController(text: f.label),
    };
    _optionsCtrls = {
      for (final f in _fields) f.id: TextEditingController(text: f.options.join(', ')),
    };
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    for (final c in _labelCtrls.values) {
      c.dispose();
    }
    for (final c in _optionsCtrls.values) {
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
      final opts = f.type == 'Dropdown'
          ? (_optionsCtrls[f.id]?.text ?? '')
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList()
          : const <String>[];
      return VaultFieldDef(
        id: f.id,
        label: lbl.isEmpty ? 'Field' : lbl,
        type: f.type,
        options: opts,
      );
    }).toList();

    Navigator.of(context).pop(
      VaultFormTemplate(
        id: widget.existing?.id ?? 'tpl_${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        fields: finalFields,
        isLocked: _isLocked,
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
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Container(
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
                child: Column(
                  children: [
                    TextField(
                      controller: _titleCtrl,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      decoration: InputDecoration(
                        labelText: 'Form Name (e.g. Bank Logins, Insurance, Docs)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Material(
                      color: Colors.transparent,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        secondary: Icon(
                          _isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                          size: 19,
                          color: _isLocked ? colors.purpleAccent : colors.textSecondary,
                        ),
                        title: const Text('Lock & Encrypt This Form', style: TextStyle(fontSize: 13)),
                        subtitle: const Text(
                          'Require PIN/Biometric to view this form',
                          style: TextStyle(fontSize: 11),
                        ),
                        value: _isLocked,
                        onChanged: (v) => setState(() => _isLocked = v),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                buildDefaultDragHandles: false,
                itemCount: _fields.length,
                onReorder: (oldIndex, newIndex) {
                  setState(() {
                    if (newIndex > oldIndex) newIndex -= 1;
                    final moved = _fields.removeAt(oldIndex);
                    _fields.insert(newIndex, moved);
                  });
                },
                itemBuilder: (ctx, idx) {
                  final f = _fields[idx];
                  return Container(
                    key: ValueKey('builder_field_${f.id}'),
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
                            ReorderableDragStartListener(
                              index: idx,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Icon(
                                  Icons.drag_handle_rounded,
                                  size: 20,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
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
                                  hintText: idx == 0 ? 'Title / Label' : 'Field label',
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
                                    _optionsCtrls[f.id]?.dispose();
                                    _optionsCtrls.remove(f.id);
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
                            children: _fieldTypes.map((t) {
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
                                      _fields[idx] = VaultFieldDef(
                                        id: f.id,
                                        label: f.label,
                                        type: t,
                                        options: f.options,
                                        recurrence: t == 'Date' ? f.recurrence : null,
                                      );
                                    });
                                  },
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        if (f.type == 'Dropdown') ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: _optionsCtrls[f.id],
                            decoration: InputDecoration(
                              labelText: 'Dropdown Options (comma-separated)',
                              hintText: 'e.g. Personal, Work, Family',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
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
                      _optionsCtrls[id] = TextEditingController();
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
