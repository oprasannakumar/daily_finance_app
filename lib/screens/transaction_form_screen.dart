import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import '../models/transaction_model.dart';
import '../models/account_balance_model.dart';
import '../models/account_mapping_model.dart';
import '../models/jar_model.dart';
import '../utils/currency_formatter.dart';
import '../services/storage_service.dart';
import '../services/upi_image_extractor_service.dart';
import '../services/ai_transaction_service.dart';
import '../services/google_auth_service.dart';
import '../services/google_sheets_service.dart';
import '../services/clipboard_transaction_parser.dart';
import '../services/quick_nav_controller.dart';
import '../services/sms_listener_service.dart';
import '../widgets/swipeable_date_picker.dart';
import '../widgets/payment_breakdown_card.dart';
import '../widgets/popup_select_field.dart';
import '../widgets/calculator_keyboard_sheet.dart';
import '../widgets/batch_review_sheet.dart';
import '../widgets/theme_action_emojis.dart';
import '../widgets/theme_toggle_button.dart';
import '../widgets/swipe_to_delete_wrapper.dart';
import '../widgets/ai_settings_dialog.dart';
import '../widgets/other_input_dialog.dart';
import '../widgets/top_island_toast.dart';
import '../widgets/glass_surface.dart';
import '../widgets/due_notifications_sheet.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/bulk_edit_transactions_dialog.dart';
import '../theme/app_theme_colors.dart';
import 'transaction_history_screen.dart';
import 'manage_details_screen.dart';
import 'borrowers_ledger_screen.dart';
import 'account_balances_screen.dart';
import 'financial_health_dashboard_screen.dart';
import '../models/invoice_model.dart';
import 'invoice_manager_screen.dart';
import 'emi_manager_screen.dart';

class TransactionFormScreen extends StatefulWidget {
  final VoidCallback? onTransactionSaved;
  final VoidCallback? onTemplateSaved;
  final ValueNotifier<TransactionTemplate?>? templateToLoadNotifier;
  final Listenable? mastersRefreshListenable;
  final double bottomContentPadding;

  const TransactionFormScreen({
    super.key,
    this.onTransactionSaved,
    this.onTemplateSaved,
    this.templateToLoadNotifier,
    this.mastersRefreshListenable,
    this.bottomContentPadding = 0.0,
  });

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final StorageService _storage = StorageService.instance;

  DateTime _selectedDate = DateTime.now();
  late String _referenceId;
  late TextEditingController _referenceIdController;
  final TextEditingController _narrationController = TextEditingController();
  final TextEditingController _invoiceController = TextEditingController();
  final TextEditingController _customPurposeController = TextEditingController();
  final TextEditingController _customSpentForController = TextEditingController();
  final TextEditingController _eventTagController = TextEditingController();
  final FocusNode _referenceIdFocusNode = FocusNode();
  bool _isReferenceIdEditable = false;
  final Set<String> _customOtherRecipientIds = {};
  final Map<String, TextEditingController> _splitOtherControllers = {};

  String? _flow; // Nullable: defaults to "Select"
  String? _selectedPurpose; // Nullable: defaults to "Select"
  String? _selectedSpentFor; // Nullable: defaults to "Select"

  List<String> _purposes = [];
  List<String> _spentFors = [];
  List<String> _availableEventTags = [];
  Map<String, List<String>> _categoryAccounts = {};
  List<TransactionTemplate> _allTemplates = [];
  List<TransactionTemplate> _matchingTemplates = [];

  // Multi-transaction clipboard drafts
  List<ParsedTransactionDraft> _draftTransactions = [];
  int _currentDraftIndex = 0;

  final List<PaymentBreakdown> _breakdowns = [];
  final List<PaymentBreakdown> _toBreakdowns = [];
  bool _isLoading = true;

  // Self Transfer Mode State
  bool _isSelfTransferMode = false;

  // Split Mode State
  bool _isSplitModeEnabled = false;
  bool get _isSplitMode => _isSplitModeEnabled && _selectedSpentFor == 'Split';
  String _splitType = 'Value'; // 'Value' or 'Percentage'
  final List<SplitRecipient> _splitRecipients = [];
  Timer? _narrationDebounce;
  Timer? _aiAutoFillDebounce;

  // Recurrence State
  bool _isRecurrenceMode = false;
  String _recurrenceFrequency = 'Month'; // Month, Quarterly, Half-Yearly, Yearly, Custom
  int? _customMonths;
  int? _customDays;
  String? _editingRecurringId;
  String? _executingRecurringId;
  String? _editingTemplateId;
  String? _editingTemplateName;
  String? _returnToScreen;
  int? _returnToTabIndex;
  List<RecurringTransaction> _recurringTransactions = [];
  List<RecurringTransaction> _matchingRecurrings = [];
  List<JarDefinition> _availableJars = [];
  List<JarAllocation> _jarAllocations = [];
  bool _isJarSectionEnabled = false;
  bool _excludeFromMonthly = false;
  List<String> _historicalPurposes = [];
  List<String> _historicalSpentFors = [];
  List<String> _historicalAccounts = [];
  String? _editingSettledReferenceId;
  String? _editingSettledByReferenceId;
  LiveAccountBalanceSummary? _liveBalancesSummary;
  bool _suppressTemplateSuggestions = false;

  // AI and Speech Recognition State
  late stt.SpeechToText _speech;
  bool _speechAvailable = false;
  bool _isListening = false;
  bool _isAiProcessing = false;
  String _aiExtractionModelName = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _speech = stt.SpeechToText();
    _initSpeech();
    _referenceId = FinanceTransaction.generateReferenceId(_selectedDate);
    _referenceIdController = TextEditingController(text: _referenceId);
    _breakdowns.add(PaymentBreakdown());
    _toBreakdowns.add(PaymentBreakdown());
    _loadMasters();
    _loadRecurringTransactions();
    _loadBalancesSummary();
    GoogleAuthService.instance.init();
    _narrationController.addListener(_onNarrationChanged);
    widget.templateToLoadNotifier?.addListener(_onTemplateToLoadChanged);
    widget.mastersRefreshListenable?.addListener(_loadMasters);
    StorageService.instance.mastersNotifier.addListener(_loadMasters);
    StorageService.instance.jarsNotifier.addListener(_reloadAvailableJars);
    StorageService.instance.recurringNotifier.addListener(_loadRecurringTransactions);
    StorageService.instance.balanceConfigNotifier.addListener(_loadBalancesSummary);
    StorageService.instance.transactionsNotifier.addListener(_refreshFloatingStats);
    SmsListenerService.instance.startListening();
    SmsListenerService.instance.latestIncomingSms.addListener(_onIncomingBankSms);
    QuickNavController.instance.pendingEntryDraft.addListener(_onPendingEntryDraft);
    QuickNavController.instance.pendingEditTransactions.addListener(_onPendingEditTransactions);
    QuickNavController.instance.pendingTemplate.addListener(_onPendingTemplate);
    QuickNavController.instance.pendingRecurring.addListener(_onPendingRecurring);
    QuickNavController.instance.pendingSharedUpiImages.addListener(_onPendingSharedUpiImages);
    QuickNavController.instance.pendingSharedText.addListener(_onPendingSharedText);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleStartupFlow();
      _checkDueEmiInstallmentsOnStartup();
      _checkUpcomingDueReminders();
      _onPendingEntryDraft();
      _onPendingEditTransactions();
      _onPendingTemplate();
      _onPendingRecurring();
      _onPendingSharedUpiImages();
      _onPendingSharedText();
    });
  }

  void _onIncomingBankSms() {
    final sms = SmsListenerService.instance.latestIncomingSms.value;
    if (sms == null || !mounted) return;
    TopIslandToast.show(
      context,
      message: 'New Bank SMS (${sms.sender}) — Tap Auto-Fill to parse',
      backgroundColor: const Color(0xFF6366F1),
      icon: Icons.sms_rounded,
    );
  }

  void _onPendingTemplate() {
    final p = QuickNavController.instance.pendingTemplate.value;
    if (p == null || !mounted) return;
    QuickNavController.instance.pendingTemplate.value = null;
    _applyTemplate(p.template, isForEdit: p.isForEdit);
  }

  void _onPendingRecurring() {
    final p = QuickNavController.instance.pendingRecurring.value;
    if (p == null || !mounted) return;
    QuickNavController.instance.pendingRecurring.value = null;
    _loadRecurringIntoForm(p.recurring, isEdit: p.isForEdit);
  }

  void _onPendingEditTransactions() {
    final txs = QuickNavController.instance.pendingEditTransactions.value;
    if (txs == null || txs.isEmpty || !mounted) return;
    QuickNavController.instance.pendingEditTransactions.value = null;

    if (txs.length == 1) {
      _loadTransactionForEditing(txs[0]);
    } else {
      _loadMultipleTransactionsForEditing(txs);
    }
  }

  Future<void> _onPendingSharedUpiImages() async {
    final paths = QuickNavController.instance.pendingSharedUpiImages.value;
    if (paths == null || paths.isEmpty || !mounted) return;
    QuickNavController.instance.pendingSharedUpiImages.value = null;
    await _extractAndFillFromUpiImages(paths);
  }

  Future<void> _onPendingSharedText() async {
    final text = QuickNavController.instance.pendingSharedText.value;
    if (text == null || text.trim().isEmpty || !mounted) return;
    QuickNavController.instance.pendingSharedText.value = null;
    await _autoFillFromText(text.trim());
  }

  Future<void> _extractAndFillFromUpiImages(List<String> imagePaths) async {
    if (imagePaths.isEmpty || !mounted) return;
    setState(() {
      _resetEntireForm();
      _isAiProcessing = true;
      _aiExtractionModelName = '';
    });
    TopIslandToast.show(
      context,
      message: imagePaths.length > 1
          ? 'Extracting ${imagePaths.length} UPI screenshots...'
          : 'Extracting UPI screenshot...',
      backgroundColor: const Color(0xFF4F46E5),
      icon: Icons.document_scanner_rounded,
    );

    try {
      final mappings = await _storage.getAccountMappings();
      final purposeMappings = await _storage.getPurposeMappings();
      final catAccounts = await _storage.getCategoryAccounts();
      final knownAccounts = catAccounts.values.expand((e) => e).toSet().toList();
      final drafts = <ParsedTransactionDraft>[];
      String lastEngine = 'On-Device OCR';
      String? lastAiError;

      for (final path in imagePaths) {
        final extracted = await UpiImageExtractorService.extractFromImage(
          path,
          accountMappings: mappings,
          availablePurposes: _purposes,
          purposeMappings: purposeMappings,
          knownAccounts: knownAccounts,
          onModelChange: (modelName) {
            if (mounted) {
              setState(() => _aiExtractionModelName = modelName);
            }
          },
        );
        lastEngine = extracted.sourceEngine;
        lastAiError = extracted.aiError;
        final refId = FinanceTransaction.generateReferenceId(extracted.date);
        drafts.add(
          ParsedTransactionDraft(
            date: extracted.date,
            referenceId: refId,
            narration: extracted.buildNarration(),
            flow: extracted.flow,
            purpose: extracted.purpose ??
                (_purposes.contains('Others')
                    ? 'Others'
                    : (_purposes.isNotEmpty ? _purposes.first : 'Others')),
            spentFor: '__LEAVE_BLANK__',
            paymentType: extracted.paymentType,
            account: extracted.account ?? '',
            amount: extracted.amount,
            charges: extracted.charges,
            app: extracted.app,
            rawId: extracted.transactionId ?? '',
          ),
        );
      }

      if (!mounted || drafts.isEmpty) return;
      setState(() {
        _draftTransactions = drafts;
        _currentDraftIndex = 0;
      });
      await _applyDraft(drafts.first);

      if (mounted) {
        final first = drafts.first;
        final engineLabel = (lastAiError != null && lastEngine == 'On-Device OCR')
            ? '$lastEngine • $lastAiError'
            : lastEngine;
        TopIslandToast.show(
          context,
          message: drafts.length > 1
              ? '✨ Extracted ${drafts.length} UPI screenshots ($engineLabel)!'
              : '✨ Auto-filled ($engineLabel): ₹${IndianCurrency.formatSmart(first.amount)}${first.account.isNotEmpty ? ' • ${first.account}' : ''}',
          backgroundColor: lastAiError != null && lastEngine == 'On-Device OCR'
              ? const Color(0xFFF59E0B)
              : const Color(0xFF10B981),
          icon: Icons.check_circle_rounded,
        );
      }
    } catch (e) {
      debugPrint('UPI image extraction error: $e');
      if (mounted) {
        TopIslandToast.show(
          context,
          message: 'Could not extract UPI screenshot. Please fill manually.',
          backgroundColor: const Color(0xFFEF4444),
          icon: Icons.error_outline_rounded,
        );
      }
    } finally {
      if (mounted) setState(() => _isAiProcessing = false);
    }
  }

  void _onPendingEntryDraft() {
    final draft = QuickNavController.instance.pendingEntryDraft.value;
    if (draft == null || !mounted) return;
    QuickNavController.instance.pendingEntryDraft.value = null;

    setState(() {
      _resetEntireForm();
      _returnToScreen = draft.returnToScreen;
      _returnToTabIndex = draft.returnToTabIndex;
      _isSelfTransferMode = draft.isSelfTransfer;
      if (draft.flow != null) _flow = draft.flow;
      if (draft.purpose != null && draft.purpose!.isNotEmpty) {
        if (!_purposes.contains(draft.purpose)) {
          _purposes.add(draft.purpose!);
        }
        _selectedPurpose = draft.purpose;
      }
      if (draft.spentFor != null) {
        _selectedSpentFor = draft.spentFor;
      }
      if (draft.narration != null) {
        _narrationController.text = draft.narration!;
      }
      final amt = draft.amount ?? 0.0;
      if (amt > 0) {
        _breakdowns
          ..clear()
          ..add(PaymentBreakdown(amount: amt));
      }
      if (draft.isSelfTransfer && draft.toAccount != null) {
        _toBreakdowns
          ..clear()
          ..add(PaymentBreakdown(
            paymentType: draft.toPaymentType ?? 'Credit',
            account: draft.toAccount!,
            amount: amt,
          ));
      }
      if (draft.enableSplit) {
        _isSplitModeEnabled = true;
        _selectedSpentFor = 'Split';
      }
      if (draft.enableRecurring) {
        _isRecurrenceMode = true;
      }
      if (draft.splitBorrower != null && draft.splitBorrower!.isNotEmpty) {
        _isSplitModeEnabled = true;
        _selectedSpentFor = 'Split';
        _splitRecipients
          ..clear()
          ..add(SplitRecipient(
            name: draft.splitBorrower!,
            amount: amt,
            percentage: 100.0,
            isPersonal: false,
          ));
      }
    });
  }

  bool _shownDueReminderThisSession = false;
  Future<void> _checkUpcomingDueReminders() async {
    final isTesting = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTesting || _shownDueReminderThisSession) return;
    _shownDueReminderThisSession = true;
    try {
      final summary = await _storage.getLiveAccountBalances();
      final recurrings = await _storage.getRecurringTransactions();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final dueSoon = <String>[];
      for (final b in summary.dueBills) {
        if (b.daysUntilDue <= 3) {
          dueSoon.add('${b.cardName} (₹${IndianCurrency.format(b.remainingDue)})');
        }
      }
      for (final r in recurrings) {
        if (r.isPaused) continue;
        final days = r.nextDueDate.difference(today).inDays;
        if (days <= 3) {
          final label = r.narration.trim().isNotEmpty ? r.narration.trim() : r.purpose;
          dueSoon.add('$label (₹${IndianCurrency.format(r.totalAmount)})');
        }
      }
      if (dueSoon.isNotEmpty && mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            backgroundColor: const Color(0xFF1E293B),
            duration: const Duration(seconds: 5),
            content: Text(
              'Due within 3 days: ${dueSoon.take(2).join(' • ')}',
              style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            action: SnackBarAction(
              label: 'Dashboard',
              textColor: const Color(0xFFA78BFA),
              onPressed: () => QuickNavController.instance.navigateTo('Dashboard'),
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _checkDueEmiInstallmentsOnStartup() async {
    final isTesting = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTesting) return;

    try {
      final posted = await _storage.processDueEmiInstallments();
      if (posted.isNotEmpty && mounted) {
        final totalFeeAmt = posted.fold(0.0, (sum, p) => sum + p.installment.interest + p.installment.applicableTaxes);
        final firstItem = posted.first;
        final firstFee = firstItem.installment.interest + firstItem.installment.applicableTaxes;
        final msg = posted.length == 1
            ? 'Logged Interest & GST for Installment #${firstItem.installment.installmentNumber} of "${firstItem.plan.title}" (₹${IndianCurrency.format(firstFee)}) on ${firstItem.plan.account}'
            : 'Logged Interest & GST for ${posted.length} due EMI installments (₹${IndianCurrency.format(totalFeeAmt)}) on credit cards';

        TopIslandToast.showSnack(context, 
          SnackBar(
            backgroundColor: const Color(0xFF1E293B),
            duration: const Duration(seconds: 6),
            content: Row(
              children: [
                const Icon(Icons.credit_card_rounded, color: Color(0xFFFF5C38), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    msg,
                    style: const TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            action: SnackBarAction(
              label: 'Undo',
              textColor: const Color(0xFFFF5C38),
              onPressed: () async {
                await _storage.undoAutoPostedEmiInstallments(posted);
                if (mounted) {
                  TopIslandToast.showSnack(context, 
                    const SnackBar(
                      content: Text('Auto-posted EMI installment(s) undone.', textAlign: TextAlign.center),
                      duration: Duration(seconds: 2),
                    ),
                  );
                }
              },
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('Error processing due EMI installments on startup: $e');
    }
  }

  Future<void> _handleStartupFlow() async {
    // Skip automated prompts in test environments so unit/widget tests aren't obscured
    final isTesting = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTesting) return;

    final prefs = await SharedPreferences.getInstance();
    final hasInitialSynced = prefs.getBool('has_initial_drive_synced_v1') ?? false;
    final config = await _storage.getAccountBalanceConfig();
    final localTxs = await _storage.getTransactions();

    // If local data already exists or initial startup sync was already completed,
    // do NOT check Google Drive or show any prompts on app open.
    if (hasInitialSynced || config.isConfigured || localTxs.isNotEmpty) {
      await prefs.setBool('has_initial_drive_synced_v1', true);
      return;
    }

    // Only on brand-new fresh installation with no local data:
    // Initialize Google Auth (checks cached tokens / silent sign-in)
    await GoogleAuthService.instance.init();

    final isSignedIn = GoogleAuthService.instance.isSignedIn;
    if (!isSignedIn) {
      if (!mounted) return;
      final didConnect = await _showGoogleConnectPrompt();
      if (!didConnect) {
        // User skipped or failed Google Connect. Fall back to manual balances setup if not configured.
        await prefs.setBool('has_initial_drive_synced_v1', true);
        _checkFallbackBalancesConfig();
        return;
      }
    }

    // Google account is connected on fresh setup. Silently check Drive without any snackbars or prompts.
    if (!mounted) return;
    await _checkAndSyncGoogleDriveData(silent: true);
    await prefs.setBool('has_initial_drive_synced_v1', true);
  }

  Future<bool> _showGoogleConnectPrompt() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final result = await showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        bool isConnecting = false;
        String? errorMessage;

        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.15),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Cloud Sync Icon Header
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.cloud_sync_rounded, size: 40, color: primaryColor),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Connect Google Account',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Connect your Google Drive to automatically restore your transactions, bank accounts, balances, credit card limits, templates, and recurring payments from your Account Ledger.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: textSecondary,
                      ),
                    ),
                    if (errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          errorMessage!,
                          style: const TextStyle(fontSize: 12, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),

                    // "Sign in with Google" button
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF1E293B),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
                          ),
                          elevation: 1,
                        ),
                        onPressed: isConnecting
                            ? null
                            : () async {
                                setSheetState(() {
                                  isConnecting = true;
                                  errorMessage = null;
                                });
                                try {
                                  final user = await GoogleAuthService.instance.signIn();
                                  if (user != null) {
                                    if (sheetCtx.mounted) {
                                      Navigator.of(sheetCtx).pop(true);
                                    }
                                  } else {
                                    final err = GoogleAuthService.instance.errorMessageNotifier.value;
                                    setSheetState(() {
                                      isConnecting = false;
                                      errorMessage = err ?? 'Sign in was cancelled or failed. Please try again.';
                                    });
                                  }
                                } catch (e) {
                                  setSheetState(() {
                                    isConnecting = false;
                                    errorMessage = 'Connection error: $e';
                                  });
                                }
                              },
                        child: isConnecting
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    'G',
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF4285F4),
                                    ),
                                  ),
                                  SizedBox(width: 12),
                                  Text(
                                    'Sign in with Google',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    // "Skip & Set Up Manually" button
                    TextButton(
                      onPressed: isConnecting
                          ? null
                          : () {
                              Navigator.of(sheetCtx).pop(false);
                            },
                      child: Text(
                        'Skip & Set Up Manually',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: textSecondary,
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

    return result ?? false;
  }

  Future<void> _checkAndSyncGoogleDriveData({bool silent = false}) async {
    final token = await GoogleAuthService.instance.getAccessToken();
    if (token == null) {
      _checkFallbackBalancesConfig();
      return;
    }

    if (!mounted) return;
        if (!silent) {
      TopIslandToast.showSnack(context, 
        const SnackBar(
          content: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Expanded(child: Text('Checking Google Drive for existing Account Ledger...')),
            ],
          ),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    final sheetId = await GoogleSheetsService.instance.findExistingLedger(token);

    if (sheetId != null && sheetId.isNotEmpty) {
      // Existing spreadsheet file was found on Google Drive! Grab and restore all data!
      debugPrint('Found existing ledger on Google Drive ($sheetId). Restoring data...');

      final txs = await _storage.getTransactions(forceRefresh: true);

      await GoogleSheetsService.instance.restoreAllFromSheet(token, sheetId);
      await _storage.extractAccountsFromTransactions(txs);

      await _loadMasters();
      await _loadRecurringTransactions();
      await _loadBalancesSummary();
      _refreshFloatingStats();

      final config = await _storage.getAccountBalanceConfig();

      if (mounted) {
        if (!silent) {
          TopIslandToast.showSnack(context, 
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '✅ Restored ${txs.length} transactions, bank accounts, and card limits from Google Drive!',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFF10B981),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 4),
            ),
          );
        }

        // If the restored spreadsheet didn't contain balances, prompt user to configure them
        if (!config.isConfigured) {
          _checkFallbackBalancesConfig();
        }
      }
    } else {
      // No existing file found on Drive
      debugPrint('No existing account ledger found on Google Drive.');
      _checkFallbackBalancesConfig();
    }
  }

  Future<void> _checkFallbackBalancesConfig() async {
    final isConfigured = _storage.isBalanceConfigured();
    if (!isConfigured) {
      final config = await _storage.getAccountBalanceConfig();
      if (!config.isConfigured && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const AccountBalancesScreen(isInitialSetup: true),
          ),
        );
      }
    }
  }

  @override
  void didUpdateWidget(covariant TransactionFormScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mastersRefreshListenable != oldWidget.mastersRefreshListenable) {
      oldWidget.mastersRefreshListenable?.removeListener(_loadMasters);
      widget.mastersRefreshListenable?.addListener(_loadMasters);
    }
    if (widget.templateToLoadNotifier != oldWidget.templateToLoadNotifier) {
      oldWidget.templateToLoadNotifier?.removeListener(_onTemplateToLoadChanged);
      widget.templateToLoadNotifier?.addListener(_onTemplateToLoadChanged);
    }
  }

  void _onTemplateToLoadChanged() {
    final t = widget.templateToLoadNotifier?.value;
    if (t != null) {
      _applyTemplate(t);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkDueEmiInstallmentsOnStartup();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    try {
      _speech.stop();
    } catch (_) {}
    _narrationDebounce?.cancel();
    _aiAutoFillDebounce?.cancel();
    widget.templateToLoadNotifier?.removeListener(_onTemplateToLoadChanged);
    widget.mastersRefreshListenable?.removeListener(_loadMasters);
    StorageService.instance.mastersNotifier.removeListener(_loadMasters);
    StorageService.instance.jarsNotifier.removeListener(_reloadAvailableJars);
    StorageService.instance.recurringNotifier.removeListener(_loadRecurringTransactions);
    StorageService.instance.balanceConfigNotifier.removeListener(_loadBalancesSummary);
    StorageService.instance.transactionsNotifier.removeListener(_refreshFloatingStats);
    SmsListenerService.instance.latestIncomingSms.removeListener(_onIncomingBankSms);
    QuickNavController.instance.pendingEntryDraft.removeListener(_onPendingEntryDraft);
    QuickNavController.instance.pendingEditTransactions.removeListener(_onPendingEditTransactions);
    QuickNavController.instance.pendingTemplate.removeListener(_onPendingTemplate);
    QuickNavController.instance.pendingRecurring.removeListener(_onPendingRecurring);
    QuickNavController.instance.pendingSharedUpiImages.removeListener(_onPendingSharedUpiImages);
    QuickNavController.instance.pendingSharedText.removeListener(_onPendingSharedText);
    _referenceIdController.dispose();
    _narrationController.removeListener(_onNarrationChanged);
    _narrationController.dispose();
    _invoiceController.dispose();
    _customPurposeController.dispose();
    _customSpentForController.dispose();
    _eventTagController.dispose();
    _referenceIdFocusNode.dispose();
    for (final ctrl in _splitOtherControllers.values) {
      ctrl.dispose();
    }
    _splitOtherControllers.clear();
    super.dispose();
  }

  String? _editingTransactionId;
  List<FinanceTransaction> _multiEditTransactions = [];
  int _currentMultiEditIndex = 0;

  Future<void> _navigateToInvoiceManager() async {
    HapticFeedback.lightImpact();
    final result = await Navigator.of(context).push<InvoiceSummary>(
      MaterialPageRoute(
        settings: const RouteSettings(name: 'Invoices'),
        builder: (_) => InvoiceManagerScreen(
          initialDate: _selectedDate,
          onInvoiceSelected: _onInvoiceSelected,
        ),
      ),
    );
    if (result != null) {
      _onInvoiceSelected(result);
    }
  }

  void _onInvoiceSelected(InvoiceSummary inv) {
    setState(() {
      _invoiceController.text = inv.billNo;
      
      final total = inv.totalAmount;
      if (_flow == null || _flow == 'Select') {
        _flow = 'Withdraw';
      }

      if (_breakdowns.isEmpty) {
        _breakdowns.add(PaymentBreakdown());
      }
      _breakdowns[0].amount = total;

      if (_narrationController.text.trim().isEmpty && inv.shopName.isNotEmpty) {
        _narrationController.text = inv.shopName;
      }

      if (inv.hasBorrowers) {
        _isSplitModeEnabled = true;
        _isSelfTransferMode = false;
        _selectedSpentFor = 'Split';
        
        final loanGivenPurpose = _purposes.firstWhere(
          (p) => p.toLowerCase().replaceAll(' ', '') == 'loangiven' || p.toLowerCase().contains('loan given'),
          orElse: () => 'Loan Given',
        );
        _selectedPurpose = loanGivenPurpose;

        _splitRecipients.clear();
        
        final selfAmount = inv.selfShare;
        final selfPct = total > 0 ? (selfAmount / total) * 100 : 0.0;
        _splitRecipients.add(SplitRecipient(
          name: 'Personal Share',
          isPersonal: true,
          amount: selfAmount,
          percentage: selfPct,
        ));

        for (final entry in inv.borrowerShares.entries) {
          final bAmount = entry.value;
          final bPct = total > 0 ? (bAmount / total) * 100 : 0.0;
          _splitRecipients.add(SplitRecipient(
            name: entry.key,
            isPersonal: false,
            amount: bAmount,
            percentage: bPct,
          ));
        }
      } else {
        _isSplitModeEnabled = false;
        _splitRecipients.clear();
        if (_selectedSpentFor == 'Split') {
          _selectedSpentFor = 'Self';
        }
        final groceryPurpose = _purposes.firstWhere(
          (p) => p.toLowerCase().contains('groc') || p.toLowerCase().contains('food'),
          orElse: () => _purposes.firstWhere((p) => p != 'Select', orElse: () => 'Grocery'),
        );
        _selectedPurpose = groceryPurpose;
      }
    });

    TopIslandToast.showSnack(context, 
      SnackBar(
        content: Text(
          inv.hasBorrowers
              ? '🧾 Loaded ${inv.billNo} with borrower splits (${inv.borrowerShares.keys.join(", ")})'
              : '🧾 Loaded ${inv.billNo} (${inv.shopName})',
          textAlign: TextAlign.center,
        ),
        backgroundColor: const Color(0xFF4ECDC4),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showInvoicePickerBottomSheet() async {
    HapticFeedback.lightImpact();
    final dateStr = DateFormat('dd-MMM-yyyy').format(_selectedDate);

    String searchFilter = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return FutureBuilder<List<InvoiceItemRecord>>(
              future: GoogleSheetsService.instance.fetchInvoiceItems(forceRefresh: true, filterDate: _selectedDate),
              builder: (ctx, snapshot) {
                final isLoading = snapshot.connectionState == ConnectionState.waiting;
                final rawItems = snapshot.data ?? [];
                final items = rawItems.where((it) =>
                  it.billDate.year == _selectedDate.year &&
                  it.billDate.month == _selectedDate.month &&
                  it.billDate.day == _selectedDate.day
                ).toList();
                final allInvoices = InvoiceSummary.groupItems(items);

                final invoices = allInvoices.where((inv) {
                  if (searchFilter.isEmpty) return true;
                  final q = searchFilter.toLowerCase();
                  final matchBill = inv.billNo.toLowerCase().contains(q);
                  final matchShop = inv.shopName.toLowerCase().contains(q);
                  final matchItem = inv.items.any((it) => it.itemName.toLowerCase().contains(q));
                  final matchBorrower = inv.items.any((it) => it.recipient.toLowerCase().contains(q));
                  return matchBill || matchShop || matchItem || matchBorrower;
                }).toList();

                return Container(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.75,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '🧾 Select Invoice',
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                'For $dateStr',
                                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                              ),
                            ],
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      if (!isLoading && allInvoices.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: TextField(
                            style: const TextStyle(fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Search invoice (bill, dealer, item, borrower)...',
                              hintStyle: const TextStyle(fontSize: 12),
                              prefixIcon: const Icon(Icons.search, size: 18),
                              suffixIcon: searchFilter.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 16),
                                      onPressed: () => setModalState(() => searchFilter = ''),
                                    )
                                  : null,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              filled: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                            ),
                            onChanged: (val) => setModalState(() => searchFilter = val.trim()),
                          ),
                        ),
                      if (isLoading)
                        const Padding(
                          padding: EdgeInsets.all(32.0),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (invoices.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24.0),
                          child: Column(
                            children: [
                              Icon(Icons.receipt_long_outlined, size: 48, color: Colors.grey.shade400),
                              const SizedBox(height: 8),
                              Text(
                                searchFilter.isNotEmpty
                                    ? 'No invoices match "$searchFilter" for $dateStr.'
                                    : 'No invoices found for $dateStr.',
                                style: TextStyle(color: Colors.grey.shade600),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _navigateToInvoiceManager();
                                },
                                icon: const Icon(Icons.add),
                                label: const Text('Create Invoice in Manager'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFF7A5C),
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                    Expanded(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: invoices.length,
                        itemBuilder: (ctx, index) {
                          final inv = invoices[index];
                          final isSelected = _invoiceController.text.trim() == inv.billNo.trim();

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: isSelected ? const Color(0xFFFF7A5C) : Colors.grey.withValues(alpha: 0.2),
                                width: isSelected ? 2 : 1,
                              ),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFFFF7A5C).withValues(alpha: 0.15),
                                child: const Text('🧾', style: TextStyle(fontSize: 16)),
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      inv.billNo.isNotEmpty ? inv.billNo : 'Invoice',
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  Text(
                                    '₹${IndianCurrency.format(inv.totalAmount)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFFF7A5C),
                                    ),
                                  ),
                                ],
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (inv.shopName.isNotEmpty)
                                    Text('Shop: ${inv.shopName}', style: const TextStyle(fontSize: 12)),
                                  if (inv.hasBorrowers)
                                    Wrap(
                                      spacing: 4,
                                      children: inv.borrowerShares.entries.map((e) {
                                        return Text(
                                          '${e.key}: ₹${IndianCurrency.format(e.value)}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFFA78BFA),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                ],
                              ),
                              trailing: isSelected
                                  ? const Icon(Icons.check_circle, color: Color(0xFFFF7A5C))
                                  : null,
                              onTap: () {
                                Navigator.pop(ctx);
                                _onInvoiceSelected(inv);
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (_invoiceController.text.isNotEmpty)
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              setState(() => _invoiceController.clear());
                              Navigator.pop(ctx);
                            },
                            child: const Text('Clear Selection'),
                          ),
                        ),
                      if (_invoiceController.text.isNotEmpty) const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _navigateToInvoiceManager();
                          },
                          icon: const Icon(Icons.tune, size: 16),
                          label: const Text('Invoice Manager'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4ECDC4),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  },
);
}

  Future<void> _navigateToHistory() async {
    HapticFeedback.mediumImpact();
    final result = await Navigator.of(context).push(
      PageRouteBuilder(
        settings: const RouteSettings(name: 'History'),
        pageBuilder: (context, animation, secondaryAnimation) => const TransactionHistoryScreen(
          returnResultOnEdit: true,
        ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          const begin = Offset(1.0, 0.0);
          const end = Offset.zero;
          const curve = Curves.easeInOutCubic;
          final tween = Tween(begin: begin, end: end).chain(CurveTween(curve: curve));
          return SlideTransition(position: animation.drive(tween), child: child);
        },
        transitionDuration: const Duration(milliseconds: 280),
      ),
    );
    if (result != null) {
      if (result is List<FinanceTransaction> && result.isNotEmpty) {
        if (result.length == 1) {
          _loadTransactionForEditing(result[0]);
        } else {
          _loadMultipleTransactionsForEditing(result);
        }
      } else if (result is FinanceTransaction) {
        _loadTransactionForEditing(result);
      }
    }
  }

  void _loadMultipleTransactionsForEditing(List<FinanceTransaction> list) {
    if (list.isEmpty) return;
    setState(() {
      _multiEditTransactions = List<FinanceTransaction>.from(list);
      _currentMultiEditIndex = 0;
      _draftTransactions.clear();
      _currentDraftIndex = 0;
    });
    _loadTransactionForEditing(_multiEditTransactions[0], showSnackbar: false);
    TopIslandToast.show(
      context,
      message: 'Loaded ${list.length} transactions for editing',
      backgroundColor: const Color(0xFF3B82F6),
      icon: Icons.edit_note_rounded,
    );
  }

  Future<void> _refreshFloatingStats() async {
    await _loadBalancesSummary();
    await _loadRecurringTransactions();
  }

  Future<void> _loadBalancesSummary() async {
    try {
      final summary = await _storage.getLiveAccountBalances();
      if (mounted) {
        setState(() {
          _liveBalancesSummary = summary;
        });
      }
    } catch (e) {
      debugPrint('Error loading balances summary: $e');
    }
  }

  Future<void> _loadMasters() async {
    final purposes = await _storage.getPurposes();
    final spentFors = await _storage.getSpentFors();
    final categoryAccounts = await _storage.getCategoryAccounts();
    final templates = await _storage.getTemplates();
    final loans = await _storage.getLoanEntries();
    final jars = await _storage.getJars();
    final txs = await _storage.getTransactions();

    final eventRegex = RegExp(r'\[Event:\s*([^\]]+)\]', caseSensitive: false);
    final tags = <String>{};
    for (final l in loans) {
      final m = eventRegex.firstMatch(l.narration);
      if (m != null) {
        final t = m.group(1)?.trim() ?? '';
        if (t.isNotEmpty) tags.add(t);
      }
    }

    final purposeSet = <String>{};
    final spentForSet = <String>{};
    final accountSet = <String>{};
    void addUnique(Set<String> set, String? val) {
      final v = (val ?? '').trim();
      if (v.isEmpty) return;
      final lower = v.toLowerCase();
      if (lower == 'other' || lower == 'others' || lower == 'split' || lower == 'select') return;
      if (!set.any((e) => e.toLowerCase() == lower)) {
        set.add(v);
      }
    }

    for (final tx in txs) {
      addUnique(purposeSet, tx.purpose);
      addUnique(spentForSet, tx.spentFor);
      for (final r in (tx.splitRecipients ?? const <SplitRecipient>[])) {
        if (!r.isPersonal) addUnique(spentForSet, r.name);
      }
      for (final b in tx.breakdowns) {
        addUnique(accountSet, b.effectiveAccount);
      }
      for (final b in (tx.toBreakdowns ?? const <PaymentBreakdown>[])) {
        addUnique(accountSet, b.effectiveAccount);
      }
    }

    if (mounted) {
      setState(() {
        _purposes = purposes;
        _spentFors = spentFors;
        _categoryAccounts = categoryAccounts;
        _allTemplates = templates;
        _availableEventTags = tags.toList();
        _availableJars = jars;
        _historicalPurposes = purposeSet.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        _historicalSpentFors = spentForSet.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        _historicalAccounts = accountSet.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        _isLoading = false;
      });
    }
  }

  Future<void> _reloadAvailableJars() async {
    final jars = await _storage.getJars();
    if (mounted) {
      setState(() => _availableJars = jars);
    }
  }

  Future<void> _loadRecurringTransactions() async {
    final list = await _storage.getRecurringTransactions();
    if (mounted) {
      setState(() {
        _recurringTransactions = list;
      });
    }
  }

  void _applyAccountToBreakdown(PaymentBreakdown b, String? accName, String paymentType) {
    if (accName == null || accName.trim().isEmpty || paymentType == 'Cash' || paymentType == 'Charges') {
      b.account = null;
      b.otherAccountText = null;
      return;
    }
    final clean = accName.trim();
    final catKey = (paymentType == 'Credit' || paymentType == 'Credit Card')
        ? 'Credit Cards'
        : (paymentType == 'Wallets' || paymentType == 'Wallet')
            ? 'Wallets'
            : (paymentType == 'Rewards' || paymentType == 'Reward')
                ? 'Rewards'
                : 'Bank Accounts';
    final accounts = _categoryAccounts[catKey] ?? [];

    String? matched;
    for (final a in accounts) {
      if (a != 'Other' && a.toLowerCase() == clean.toLowerCase()) {
        matched = a;
        break;
      }
    }
    if (matched == null) {
      for (final a in accounts) {
        if (a != 'Other' &&
            (a.toLowerCase().contains(clean.toLowerCase()) ||
             clean.toLowerCase().contains(a.toLowerCase()))) {
          matched = a;
          break;
        }
      }
    }

    if (matched != null) {
      b.account = matched;
      b.otherAccountText = null;
    } else {
      b.account = clean;
      b.otherAccountText = null;
    }
  }

  void _applyPurpose(String? rawPurpose) {
    if (rawPurpose == null || rawPurpose.trim().isEmpty) return;
    final clean = rawPurpose.trim();

    String? matched;
    for (final p in _purposes) {
      if (p != 'Other' && p != 'Others' && p.toLowerCase() == clean.toLowerCase()) {
        matched = p;
        break;
      }
    }
    if (matched == null) {
      for (final p in _purposes) {
        if (p != 'Other' && p != 'Others' &&
            (p.toLowerCase().contains(clean.toLowerCase()) ||
             clean.toLowerCase().contains(p.toLowerCase()))) {
          matched = p;
          break;
        }
      }
    }

    if (matched != null) {
      _selectedPurpose = matched;
      _customPurposeController.clear();
    } else {
      _selectedPurpose = 'Other';
      _customPurposeController.text = clean;
    }
  }

  void _applySpentFor(String? rawSf) {
    if (rawSf == null || rawSf.trim().isEmpty) {
      _selectedSpentFor = null;
      _customSpentForController.clear();
      return;
    }
    final cleanSf = rawSf.trim();

    String? matched;
    for (final sf in _spentFors) {
      if (sf != 'Other' && sf.toLowerCase() == cleanSf.toLowerCase()) {
        matched = sf;
        break;
      }
    }
    if (matched == null) {
      for (final sf in _spentFors) {
        if (sf != 'Other' &&
            (sf.toLowerCase().contains(cleanSf.toLowerCase()) ||
             cleanSf.toLowerCase().contains(sf.toLowerCase()))) {
          matched = sf;
          break;
        }
      }
    }

    if (matched != null) {
      _selectedSpentFor = matched;
      _customSpentForController.clear();
    } else {
      _selectedSpentFor = 'Other';
      _customSpentForController.text =
          cleanSf[0].toUpperCase() + cleanSf.substring(1).toLowerCase();
    }
  }

  bool _userEditedToAmount = false;

  void _syncFromAmountToToAmountIfClearedCardBill({bool force = false}) {
    if (!_isSelfTransferMode) return;
    if (_toBreakdowns.length == 1 && _breakdowns.isNotEmpty) {
      if (force || !_userEditedToAmount || _toBreakdowns.first.amount == 0) {
        _toBreakdowns.first.amount = _totalFromAmount;
      }
    }
  }

  void _onNarrationChanged() {
    _syncFromAmountToToAmountIfClearedCardBill();
    if (_suppressTemplateSuggestions) {
      return;
    }
    _narrationDebounce?.cancel();
    _narrationDebounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted || _suppressTemplateSuggestions) return;
      final query = _narrationController.text.trim().toLowerCase();
      setState(() {
        if (query.isEmpty) {
          _matchingTemplates = [];
      _matchingRecurrings = [];
      _editingSettledReferenceId = null;
      _editingSettledByReferenceId = null;
          _matchingRecurrings = [];
        } else {
          _matchingTemplates = _allTemplates.where((t) {
            return t.name.toLowerCase().contains(query) ||
                t.narration.toLowerCase().contains(query);
          }).toList();
          _matchingRecurrings = _recurringTransactions.where((r) {
            return !r.isPaused &&
                (r.narration.toLowerCase().contains(query) ||
                    r.purpose.toLowerCase().contains(query) ||
                    r.spentFor.toLowerCase().contains(query));
          }).toList();
        }
      });
    });
  }

  Future<void> _openEventTagPickerSheet() async {
    final searchCtrl = TextEditingController();
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final q = searchCtrl.text.trim().toLowerCase();
            final filtered = _availableEventTags
                .where((t) => q.isEmpty || t.toLowerCase().contains(q))
                .toList();
            return Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.65),
              padding: EdgeInsets.fromLTRB(
                18,
                16,
                18,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF151932) : Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.event_note_rounded, color: Color(0xFF8B5CF6)),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Select or Create Event',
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
                  TextField(
                    controller: searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search events or type new...',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                  const SizedBox(height: 10),
                  if (_eventTagController.text.trim().isNotEmpty) ...[
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: const Color(0xFFEF4444).withValues(alpha: 0.45)),
                      ),
                      tileColor: const Color(0xFFEF4444).withValues(alpha: 0.08),
                      leading: const Icon(Icons.block_rounded, color: Color(0xFFEF4444), size: 18),
                      title: const Text(
                        'Clear / Remove Selection',
                        style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                      ),
                      onTap: () => Navigator.of(sheetCtx).pop('__CLEAR_EVENT__'),
                    ),
                    const SizedBox(height: 8),
                  ],
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    tileColor: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
                    leading: const Icon(Icons.add_circle_outline_rounded, color: Color(0xFF8B5CF6)),
                    title: Text(
                      searchCtrl.text.trim().isNotEmpty
                          ? 'Create "${searchCtrl.text.trim()}"'
                          : '+ Create New Event',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6)),
                    ),
                    onTap: () async {
                      if (searchCtrl.text.trim().isNotEmpty) {
                        Navigator.of(sheetCtx).pop(searchCtrl.text.trim());
                      } else {
                        final created = await showOtherInputDialog(
                          sheetCtx,
                          title: 'New Event Name',
                          hint: 'e.g. Goa Trip, Birthday Dinner',
                        );
                        if (created != null && sheetCtx.mounted) {
                          Navigator.of(sheetCtx).pop(created);
                        }
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  if (filtered.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No existing events found.', style: TextStyle(color: Colors.grey)),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        itemBuilder: (_, idx) {
                          final tag = filtered[idx];
                          final isSel = _eventTagController.text.trim() == tag;
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              isSel ? Icons.check_circle_rounded : Icons.label_outline_rounded,
                              color: isSel ? const Color(0xFF8B5CF6) : Colors.grey,
                              size: 19,
                            ),
                            title: Text(tag, style: const TextStyle(fontWeight: FontWeight.w600)),
                            onTap: () => Navigator.of(sheetCtx).pop(tag),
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
    searchCtrl.dispose();
    if (chosen == '__CLEAR_EVENT__' && mounted) {
      setState(() => _eventTagController.clear());
    } else if (chosen != null && mounted) {
      setState(() {
        _eventTagController.text = chosen;
        if (!_availableEventTags.contains(chosen)) {
          _availableEventTags.insert(0, chosen);
        }
      });
    }
  }

  void _toggleDedicatedSplitMode(bool enabled) {
    setState(() {
      _isSplitModeEnabled = enabled;
      if (enabled) {
        _isSelfTransferMode = false;
        _selectedSpentFor = 'Split';
        if (_flow == 'Withdraw') {
          _selectedPurpose = 'Loan Given';
        } else if (_flow == 'Deposit') {
          _selectedPurpose = 'Loan Received';
        }
        if (_splitRecipients.isEmpty) {
          _initDefaultSplitRecipients();
        }
      } else {
        if (_selectedSpentFor == 'Split') {
          _selectedSpentFor = null;
        }
      }
    });
  }

  void _toggleSelfTransferMode(bool enabled) {
    setState(() {
      _isSelfTransferMode = enabled;
      _userEditedToAmount = false;
      if (enabled) {
        _isSplitModeEnabled = false;
        if (_toBreakdowns.isEmpty) {
          _toBreakdowns.add(PaymentBreakdown());
        }
      }
    });
  }

  void _initDefaultSplitRecipients() {
    _splitRecipients.clear();
    final defaultRecipient = _spentFors.firstWhere(
      (s) => s != 'Split' && s != 'Other',
      orElse: () => 'Friends',
    );
    final count = 2;
    final equalAmount = _totalAmount > 0 ? (_totalAmount / count) : 0.0;
    _splitRecipients.add(SplitRecipient(
      name: 'Personal Share',
      isPersonal: true,
      amount: equalAmount,
      percentage: 50.0,
    ));
    _splitRecipients.add(SplitRecipient(
      name: defaultRecipient,
      isPersonal: false,
      amount: equalAmount,
      percentage: 50.0,
    ));
  }

  List<String> get _availableSpentFors {
    if (!_isSplitModeEnabled) {
      return _spentFors.where((s) => s != 'Split').toList();
    }
    if (!_spentFors.contains('Split')) {
      final list = List<String>.from(_spentFors);
      final otherIdx = list.indexOf('Other');
      if (otherIdx != -1) {
        list.insert(otherIdx, 'Split');
      } else {
        list.add('Split');
      }
      return list;
    }
    return _spentFors;
  }

  void _onFlowSelected(String val) {
    setState(() {
      _flow = val;
      if (_isSplitModeEnabled) {
        _selectedPurpose = (val == 'Deposit') ? 'Loan Received' : 'Loan Given';
      }
    });
  }

  Future<void> _onSpentForSelected(String val) async {
    if (val == 'Other') {
      final custom = await showOtherInputDialog(
        context,
        title: 'Custom Spent For',
        initialValue: _customSpentForController.text,
        hint: 'Enter person / name',
        suggestions: _historicalSpentFors,
        showContactPicker: true,
      );
      if (!mounted) return;
      setState(() {
        _selectedSpentFor = 'Other';
        if (custom != null) {
          _customSpentForController.text = custom;
        }
      });
      return;
    }
    setState(() {
      _selectedSpentFor = val;
      if (val == 'Split' && _isSplitModeEnabled) {
        if (_flow == 'Withdraw') {
          _selectedPurpose = 'Loan Given';
        } else if (_flow == 'Deposit') {
          _selectedPurpose = 'Loan Received';
        }
        if (_splitRecipients.isEmpty) {
          _initDefaultSplitRecipients();
        }
      }
    });
  }

  void _toggleSplitType() {
    setState(() {
      _splitType = _splitType == 'Value' ? 'Percentage' : 'Value';
      if (_splitType == 'Percentage') {
        if (_totalAmount > 0) {
          for (final r in _splitRecipients) {
            r.percentage = (r.amount / _totalAmount) * 100;
          }
        }
      } else {
        for (final r in _splitRecipients) {
          r.amount = (_totalAmount * r.percentage) / 100;
        }
      }
    });
  }

  void _splitEqually() {
    if (_splitRecipients.isEmpty) return;
    setState(() {
      final count = _splitRecipients.length;
      final equalAmount = count > 0 ? (_totalAmount / count) : 0.0;
      final equalPercentage = count > 0 ? (100.0 / count) : 0.0;
      for (final r in _splitRecipients) {
        r.amount = equalAmount;
        r.percentage = equalPercentage;
      }
    });
    TopIslandToast.showSnack(context, 
      SnackBar(
        content: Text('Split ₹${IndianCurrency.format(_totalAmount)} equally among ${_splitRecipients.length} members', textAlign: TextAlign.center),
        backgroundColor: const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _addPersonalShare() {
    setState(() {
      _splitRecipients.insert(
        0,
        SplitRecipient(
          name: 'Personal Share',
          isPersonal: true,
          amount: 0.0,
          percentage: 0.0,
        ),
      );
      _splitEqually();
    });
  }

  void _addRecipientShare() {
    setState(() {
      final availableNames = _spentFors.where((s) => s != 'Split' && s != 'Other').toList();
      final defaultName = availableNames.isNotEmpty ? availableNames.first : 'Friends';
      _splitRecipients.add(SplitRecipient(
        name: defaultName,
        isPersonal: false,
        amount: 0.0,
        percentage: 0.0,
      ));
      _splitEqually();
    });
  }

  Future<void> _onAddSplitPressed() async {
    final hasPersonalShare = _splitRecipients.any((r) => r.isPersonal);

    if (hasPersonalShare) {
      // Personal Share is available: directly add recipient row
      _addRecipientShare();
    } else {
      // Personal Share is NOT available: ask user for Personal Share or Recipient Share
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.call_split_rounded, color: Color(0xFF0F766E), size: 22),
              SizedBox(width: 8),
              Text(
                'Add to Split',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Select the type of share to add:',
                style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFF99F6E4), width: 1.2),
                ),
                tileColor: const Color(0xFFF0FDFA),
                leading: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.person_rounded, color: Color(0xFF0F766E), size: 20),
                ),
                title: const Text(
                  'Personal Share',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF0F766E)),
                ),
                subtitle: const Text(
                  'Add your own share',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
                trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF0F766E)),
                onTap: () => Navigator.of(ctx).pop('personal'),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.2),
                ),
                tileColor: const Color(0xFFF8FAFC),
                leading: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF64748B).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.group_outlined, color: Color(0xFF334155), size: 20),
                ),
                title: const Text(
                  'Recipient Share',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B)),
                ),
                subtitle: const Text(
                  'Add a friend or recipient member',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
                trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF64748B)),
                onTap: () => Navigator.of(ctx).pop('recipient'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
            ),
          ],
        ),
      );

      if (choice == 'personal') {
        _addPersonalShare();
      } else if (choice == 'recipient') {
        _addRecipientShare();
      }
    }
  }

  void _removeSplitRecipient(int index) {
    if (index < 0 || index >= _splitRecipients.length) return;
    final removed = _splitRecipients[index];
    setState(() {
      _splitRecipients.removeAt(index);
    });
    TopIslandToast.showSnack(context, 
      SnackBar(
        content: Text('Removed ${removed.isPersonal ? "My Share" : removed.name} from split', textAlign: TextAlign.center),
        backgroundColor: const Color(0xFF6366F1),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1200),
      ),
    );
  }

  Future<void> _openCalculatorForRecipient(int index) async {
    FocusScope.of(context).unfocus();
    final recipient = _splitRecipients[index];
    final initial = _splitType == 'Value' ? recipient.amount : recipient.percentage;
    final result = await CalculatorKeyboardSheet.show(
      context,
      initialAmount: initial,
    );
    if (result != null) {
      setState(() {
        if (_splitType == 'Value') {
          recipient.amount = result;
          if (_totalAmount > 0) {
            recipient.percentage = (result / _totalAmount) * 100;
          }
        } else {
          recipient.percentage = result;
          recipient.amount = (_totalAmount * result) / 100;
        }
      });
    }
  }

  void _loadTransactionForEditing(FinanceTransaction tx, {bool showSnackbar = true}) {
    setState(() {
      _editingTransactionId = tx.id;
      _editingSettledReferenceId = tx.settledReferenceId;
      _editingSettledByReferenceId = tx.settledByReferenceId;
      _jarAllocations = List<JarAllocation>.from(tx.jarAllocations);
      _isJarSectionEnabled = tx.jarAllocations.isNotEmpty;
      if (_jarAllocations.isEmpty && tx.referenceId.isNotEmpty) {
        Future.microtask(() async {
          final fullList = await _storage.getTransactions();
          final match = fullList.where((t) => t.referenceId == tx.referenceId).toList();
          if (match.isNotEmpty && match.first.jarAllocations.isNotEmpty && mounted) {
            setState(() {
              _jarAllocations = List<JarAllocation>.from(match.first.jarAllocations);
              _isJarSectionEnabled = true;
            });
          }
        });
      }
      _selectedDate = tx.date;
      _referenceId = tx.referenceId;
      _referenceIdController.text = tx.referenceId;
      _narrationController.text = tx.narration;
      _invoiceController.text = tx.invoice;
      _flow = tx.flow;
      _excludeFromMonthly = tx.excludeFromMonthly;

      if (_purposes.contains(tx.purpose)) {
        _selectedPurpose = tx.purpose;
        _customPurposeController.clear();
      } else {
        _selectedPurpose = 'Other';
        _customPurposeController.text = tx.purpose;
      }

      final isSelf = tx.isSelfTransfer || tx.flow == 'Transfer';
      final hasSplitData = tx.isSplitMode ||
          tx.spentFor == 'Split' ||
          (tx.splitRecipients != null && tx.splitRecipients!.isNotEmpty);
      final isSplit = !isSelf && hasSplitData;

      if (isSplit) {
        _selectedSpentFor = 'Split';
        _customSpentForController.clear();
      } else if (_spentFors.contains(tx.spentFor)) {
        _selectedSpentFor = tx.spentFor;
        _customSpentForController.clear();
      } else {
        _selectedSpentFor = 'Other';
        _customSpentForController.text = tx.spentFor;
      }

      _breakdowns.clear();
      if (tx.breakdowns.isNotEmpty) {
        for (final b in tx.breakdowns) {
          _breakdowns.add(b.copy());
        }
      } else {
        _breakdowns.add(PaymentBreakdown());
      }

      _isSelfTransferMode = isSelf;
      _toBreakdowns.clear();
      if (_isSelfTransferMode && tx.toBreakdowns != null && tx.toBreakdowns!.isNotEmpty) {
        for (final b in tx.toBreakdowns!) {
          _toBreakdowns.add(b.copy());
        }
      } else {
        _toBreakdowns.add(PaymentBreakdown());
      }

      _splitRecipients.clear();
      _isSplitModeEnabled = isSplit;
      final eventMatch = RegExp(r'\[Event:\s*([^\]]+)\]', caseSensitive: false).firstMatch(tx.narration);
      if (eventMatch != null) {
        _eventTagController.text = eventMatch.group(1)?.trim() ?? '';
      } else {
        _eventTagController.clear();
      }
      if (isSplit && tx.splitRecipients != null && tx.splitRecipients!.isNotEmpty) {
        final totalAmt = tx.totalAmount > 0
            ? tx.totalAmount
            : tx.splitRecipients!.fold<double>(0.0, (s, r) => s + r.amount);
        for (final s in tx.splitRecipients!) {
          final copy = s.copy();
          if (copy.percentage <= 0 && totalAmt > 0) {
            copy.percentage = (copy.amount / totalAmt) * 100.0;
          }
          _splitRecipients.add(copy);
        }
      } else if (isSplit) {
        _initDefaultSplitRecipients();
      }

      _matchingTemplates = [];
      _matchingRecurrings = [];
      _editingSettledReferenceId = null;
      _editingSettledByReferenceId = null;
    });

    if (showSnackbar) {
      TopIslandToast.show(
        context,
        message: 'Loaded for editing: ${tx.referenceId}',
        backgroundColor: const Color(0xFF3B82F6),
        icon: Icons.edit_note_rounded,
      );
    }
  }

  void _applyTemplate(TransactionTemplate t, {bool isForEdit = false}) {
    _aiAutoFillDebounce?.cancel();
    setState(() {
      if (isForEdit) {
        _editingTemplateId = t.id;
        _editingTemplateName = t.name;
      } else {
        _editingTemplateId = null;
        _editingTemplateName = null;
      }
      _suppressTemplateSuggestions = true;
      _narrationController.text = t.narration;
      _flow = t.flow;

      if (_purposes.contains(t.purpose)) {
        _selectedPurpose = t.purpose;
        _customPurposeController.clear();
      } else {
        _selectedPurpose = 'Other';
        _customPurposeController.text = t.purpose;
      }

      if (_spentFors.contains(t.spentFor)) {
        _selectedSpentFor = t.spentFor;
        _customSpentForController.clear();
      } else {
        _selectedSpentFor = 'Other';
        _customSpentForController.text = t.spentFor;
      }

      _breakdowns.clear();
      if (t.breakdowns.isNotEmpty) {
        for (final b in t.breakdowns) {
          _breakdowns.add(b.copy());
        }
      } else {
        _breakdowns.add(PaymentBreakdown());
      }

      _isSelfTransferMode = t.isSelfTransfer;
      _toBreakdowns.clear();
      if (t.isSelfTransfer && t.toBreakdowns != null && t.toBreakdowns!.isNotEmpty) {
        for (final b in t.toBreakdowns!) {
          _toBreakdowns.add(b.copy());
        }
      } else {
        _toBreakdowns.add(PaymentBreakdown());
      }

      _splitRecipients.clear();
      _isSplitModeEnabled = !_isSelfTransferMode && (t.isSplitMode || t.spentFor == 'Split' || (t.splitRecipients != null && t.splitRecipients!.isNotEmpty));
      if (!_isSelfTransferMode && t.splitRecipients != null && t.splitRecipients!.isNotEmpty) {
        for (final s in t.splitRecipients!) {
          _splitRecipients.add(s.copy());
        }
      } else if (_isSplitModeEnabled && t.spentFor == 'Split') {
        _initDefaultSplitRecipients();
      }

      _matchingTemplates = [];
      _matchingRecurrings = [];
      _jarAllocations = [];
      _isJarSectionEnabled = false;
      _excludeFromMonthly = false;
      _editingSettledReferenceId = null;
      _editingSettledByReferenceId = null;
    });

    QuickNavController.instance.switchShellTab('Entry');

    TopIslandToast.showSnack(context, 
      SnackBar(
        content: Text(isForEdit
            ? 'Loaded template for edit: "${t.name}"'
            : 'Loaded template: "${t.name}"',
          textAlign: TextAlign.center,),
        backgroundColor: const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _loadRecurringIntoForm(RecurringTransaction r, {required bool isEdit}) {
    _aiAutoFillDebounce?.cancel();
    setState(() {
      _editingTemplateId = null;
      _editingTemplateName = null;
      _suppressTemplateSuggestions = true;
      _matchingTemplates = [];
      _matchingRecurrings = [];
      _jarAllocations = [];
      _isJarSectionEnabled = false;
      _excludeFromMonthly = false;
      _editingSettledReferenceId = null;
      _editingSettledByReferenceId = null;
      if (isEdit) {
        _isRecurrenceMode = true;
        _editingRecurringId = r.id;
        _executingRecurringId = null;
        _recurrenceFrequency = r.frequency;
        _customMonths = r.customMonths;
        _customDays = r.customDays;
        _selectedDate = r.nextDueDate;
      } else {
        // Exclude recurrence mode as requested when logging due recurrence
        _isRecurrenceMode = false;
        _editingRecurringId = null;
        _executingRecurringId = r.id;
        _selectedDate = DateTime.now();
      }

      _referenceId = FinanceTransaction.generateReferenceId(_selectedDate);
      _referenceIdController.text = _referenceId;
      _narrationController.text = r.narration;
      _invoiceController.text = r.invoice;
      _flow = r.flow;

      if (_purposes.contains(r.purpose)) {
        _selectedPurpose = r.purpose;
        _customPurposeController.clear();
      } else {
        _selectedPurpose = 'Other';
        _customPurposeController.text = r.purpose;
      }

      if (_spentFors.contains(r.spentFor)) {
        _selectedSpentFor = r.spentFor;
        _customSpentForController.clear();
      } else {
        _selectedSpentFor = 'Other';
        _customSpentForController.text = r.spentFor;
      }

      _breakdowns.clear();
      if (r.breakdowns.isNotEmpty) {
        for (final b in r.breakdowns) {
          _breakdowns.add(b.copy());
        }
      } else {
        _breakdowns.add(PaymentBreakdown());
      }

      _isSelfTransferMode = r.isSelfTransfer;
      _toBreakdowns.clear();
      if (r.isSelfTransfer && r.toBreakdowns != null && r.toBreakdowns!.isNotEmpty) {
        for (final b in r.toBreakdowns!) {
          _toBreakdowns.add(b.copy());
        }
      } else {
        _toBreakdowns.add(PaymentBreakdown());
      }

      _splitRecipients.clear();
      _isSplitModeEnabled = !_isSelfTransferMode && (r.isSplitMode || r.spentFor == 'Split' || (r.splitRecipients != null && r.splitRecipients!.isNotEmpty));
      if (!_isSelfTransferMode && r.splitRecipients != null && r.splitRecipients!.isNotEmpty) {
        for (final s in r.splitRecipients!) {
          _splitRecipients.add(s.copy());
        }
      } else if (_isSplitModeEnabled && r.spentFor == 'Split') {
        _initDefaultSplitRecipients();
      }
    });

    QuickNavController.instance.switchShellTab('Entry');

    TopIslandToast.showSnack(context, 
      SnackBar(
        content: Text(
          isEdit
              ? 'Loaded recurrence for edit: "${r.narration}"'
              : 'Loaded "${r.narration}". Hit Save to record & advance schedule.',
          textAlign: TextAlign.center,
        ),
        backgroundColor: isEdit ? const Color(0xFFF59E0B) : const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _handleAutoFill() async {
    String textToParse = '';
    if (_narrationController.text.trim().isNotEmpty) {
      textToParse = _narrationController.text.trim();
    } else {
      try {
        final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
        textToParse = (clipboardData?.text ?? '').trim();
      } catch (_) {}
    }

    if (textToParse.isEmpty) {
      await _openSmsAutoFillDialog();
      return;
    }

    await _autoFillFromText(textToParse);
  }

  Future<void> _autoFillFromText(String textToParse) async {
    if (textToParse.trim().isEmpty) return;

    // 1. Clear the form first and refresh app state before parsing
    if (mounted) {
      setState(() {
        _resetEntireForm();
      });
    }
    await _loadMasters();
    _refreshFloatingStats();

    // 2. Check if data matches the structured emoji/key-value format
    if (ClipboardTransactionParser.isStructuredFormat(textToParse)) {
      final drafts = ClipboardTransactionParser.parse(textToParse);
      if (drafts.isNotEmpty) {
        if (drafts.length > 1) {
          if (!mounted) return;
          final result = await BatchReviewSheet.show(context, drafts: drafts);
          if (result == null || result.action == BatchReviewResultAction.cancelled) {
            return;
          }
          if (result.action == BatchReviewResultAction.savedAll) {
            setState(() {
              _draftTransactions.clear();
              _currentDraftIndex = 0;
              _resetEntireForm();
            });
            _refreshFloatingStats();
            widget.onTransactionSaved?.call();
            if (mounted) {
              TopIslandToast.showSnack(
                context,
                SnackBar(
                  content: Text(
                    'Saved ${result.remainingDrafts.length} transactions!',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                    textAlign: TextAlign.center,
                  ),
                  backgroundColor: const Color(0xFF10B981),
                  behavior: SnackBarBehavior.floating,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  duration: const Duration(seconds: 2),
                ),
              );
            }
            return;
          }
          if (result.action == BatchReviewResultAction.reviewInForm) {
            setState(() {
              _draftTransactions = result.remainingDrafts;
              _currentDraftIndex = result.selectedIndex;
            });
            await _applyDraft(_draftTransactions[_currentDraftIndex]);
            return;
          }
        } else {
          setState(() {
            _draftTransactions = drafts;
            _currentDraftIndex = 0;
          });
          await _applyDraft(_draftTransactions[0]);
          if (mounted) {
            TopIslandToast.showSnack(
              context,
              SnackBar(
                content: const Text(
                  'Loaded 1 transaction from structured text',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                  textAlign: TextAlign.center,
                ),
                backgroundColor: const Color(0xFFFF5C38),
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                duration: const Duration(seconds: 2),
              ),
            );
          }
          return;
        }
      }
    }

    // 3. Not structured format -> run AI SMS Extraction + Account Number Mapping
    await _processSmsAutoFill(textToParse);
  }

  Future<void> _openSmsAutoFillDialog() async {
    final ctrl = TextEditingController();
    bool hasPerm = await SmsListenerService.instance.hasSmsPermission();
    List<BankSmsMessage> recentSms = hasPerm
        ? await SmsListenerService.instance.getRecentBankSms()
        : const [];

    if (!mounted) return;
    final sms = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.sms_rounded, color: Color(0xFF6366F1), size: 22),
              SizedBox(width: 8),
              Text('SMS / Text Auto-Fill', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Paste a bank/UPI SMS or structured text, or tap a captured Bank SMS below.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: 'e.g. Rs. 1,500.00 debited from A/c XX4821 on 03/Dec/2026...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (SmsListenerService.instance.isSupportedPlatform) ...[
                    const SizedBox(height: 12),
                    if (!hasPerm)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.mark_chat_read_outlined, size: 17),
                        label: const Text('Enable Background SMS Listener'),
                        onPressed: () async {
                          final granted = await SmsListenerService.instance.requestSmsPermission();
                          if (granted) {
                            final fetched = await SmsListenerService.instance.getRecentBankSms();
                            setLocal(() {
                              hasPerm = true;
                              recentSms = fetched;
                            });
                          }
                        },
                      )
                    else if (recentSms.isNotEmpty) ...[
                      Text(
                        'Recent Bank SMS (${recentSms.length})',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.grey),
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 190),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: recentSms.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final m = recentSms[idx];
                            return InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => Navigator.of(ctx).pop(m.body),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.grey.withValues(alpha: 0.25)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          m.sender,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
                                        ),
                                        Text(
                                          DateFormat('dd MMM, HH:mm').format(m.timestamp),
                                          style: const TextStyle(fontSize: 10, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      m.body,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.auto_awesome_rounded, size: 16),
              label: const Text('Auto-Fill'),
              onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            ),
          ],
        ),
      ),
    );
    if (sms == null || sms.isEmpty || !mounted) return;

    // Clear form first and refresh before parsing
    setState(() {
      _resetEntireForm();
    });
    await _loadMasters();
    _refreshFloatingStats();

    if (ClipboardTransactionParser.isStructuredFormat(sms)) {
      final drafts = ClipboardTransactionParser.parse(sms);
      if (drafts.isNotEmpty) {
        await _applyDraft(drafts.first);
        return;
      }
    }
    await _processSmsAutoFill(sms);
  }

  Future<void> _processSmsAutoFill(String smsText) async {
    if (smsText.trim().isEmpty) return;
    setState(() => _isAiProcessing = true);
    try {
      final mappings = await _storage.getAccountMappings();
      final parsed = await AiTransactionService.instance.parseBankSms(
        smsText: smsText,
        availablePurposes: _purposes,
        categoryAccounts: _categoryAccounts,
        accountMappings: mappings,
      );
      if (!mounted) return;

      final mappedRule = AccountNumberMapping.resolve(
        '${parsed.rawAccountHint ?? ''} ${parsed.account ?? ''} $smsText',
        mappings,
      );
      final resolvedAccount = mappedRule?.accountName ?? parsed.account;
      final resolvedType = (mappedRule?.paymentType != null && mappedRule!.paymentType!.isNotEmpty)
          ? mappedRule.paymentType!
          : (parsed.paymentType ?? 'UPI');

      setState(() {
        if (parsed.date != null) {
          _selectedDate = parsed.date!;
        }
        _flow = parsed.flow;
        _isSelfTransferMode = false;
        _isSplitModeEnabled = false;
        _splitRecipients.clear();
        _narrationController.text = parsed.narration;

        if (parsed.purpose != null && _purposes.contains(parsed.purpose)) {
          _selectedPurpose = parsed.purpose!;
          _customPurposeController.clear();
        }
        if (_selectedSpentFor == null || _selectedSpentFor!.isEmpty) {
          _selectedSpentFor = _spentFors.contains('Self') ? 'Self' : null;
        }

        _breakdowns.clear();
        if (parsed.charges > 0) {
          final gross = double.parse((parsed.amount + parsed.charges.abs()).toStringAsFixed(2));
          final b1 = PaymentBreakdown(paymentType: resolvedType, amount: gross);
          _applyAccountToBreakdown(b1, resolvedAccount, resolvedType);
          _breakdowns.add(b1);

          final b2 = PaymentBreakdown(
            paymentType: 'Charges',
            account: 'Charges',
            amount: -double.parse(parsed.charges.abs().toStringAsFixed(2)),
          );
          _breakdowns.add(b2);
        } else {
          final b1 = PaymentBreakdown(paymentType: resolvedType, amount: parsed.amount);
          _applyAccountToBreakdown(b1, resolvedAccount, resolvedType);
          _breakdowns.add(b1);
        }
      });

      if (mounted) {
        TopIslandToast.show(
          context,
          message: '✨ SMS Auto-filled (${parsed.source}): ₹${IndianCurrency.formatSmart(parsed.amount)} • ${resolvedAccount ?? resolvedType}',
          backgroundColor: const Color(0xFF10B981),
          icon: Icons.sms_rounded,
        );
      }
    } catch (e) {
      debugPrint('SMS Auto-fill error: $e');
    } finally {
      if (mounted) setState(() => _isAiProcessing = false);
    }
  }

  Future<void> _applyDraft(ParsedTransactionDraft draft) async {
    final mappings = await _storage.getAccountMappings();
    final mappedRule = AccountNumberMapping.resolve(draft.account, mappings);
    final resolvedAccount = mappedRule?.accountName ?? draft.account;
    final resolvedType = (mappedRule?.paymentType != null && mappedRule!.paymentType!.isNotEmpty)
        ? mappedRule.paymentType!
        : (draft.paymentType.isNotEmpty
            ? PaymentBreakdown.normalizePaymentType(draft.paymentType)
            : 'Credit Card');

    setState(() {
      _selectedDate = draft.date;
      _referenceId = draft.referenceId.isNotEmpty
          ? draft.referenceId
          : FinanceTransaction.generateReferenceId(_selectedDate);
      _referenceIdController.text = _referenceId;
      _narrationController.text = draft.narration;
      _flow = draft.flow;
      _invoiceController.text = draft.invoice.isNotEmpty ? draft.invoice : '';

      // Purpose
      if (_purposes.contains(draft.purpose)) {
        _selectedPurpose = draft.purpose;
        _customPurposeController.clear();
      } else {
        _selectedPurpose = 'Other';
        _customPurposeController.text = draft.purpose;
      }

      // Spent For
      if (draft.spentFor == '__LEAVE_BLANK__') {
        _selectedSpentFor = null;
        _customSpentForController.clear();
      } else if (draft.spentFor == 'Select' || draft.spentFor.isEmpty) {
        _selectedSpentFor = _spentFors.contains('Self') ? 'Self' : null;
        _customSpentForController.clear();
      } else if (_spentFors.contains(draft.spentFor)) {
        _selectedSpentFor = draft.spentFor;
        _customSpentForController.clear();
      } else {
        _selectedSpentFor = 'Other';
        _customSpentForController.text = draft.spentFor;
      }

      _isSelfTransferMode = false;
      _isSplitModeEnabled = false;
      _splitRecipients.clear();

      // Payment Breakdown: If charges exist, generate 2 modes (Gross + Negative Charges)
      _breakdowns.clear();

      final draftApp = draft.app.trim();
      final isUpiOrCredit = resolvedType.toUpperCase() == 'UPI' ||
          resolvedType.toUpperCase().contains('CREDIT');
      final validDraftApp = isUpiOrCredit
          ? ((draftApp.isNotEmpty && draftApp.toLowerCase() != 'null') ? draftApp : '')
          : null;

      if (draft.charges > 0) {
        final grossAmt = double.parse((draft.amount + draft.charges.abs()).toStringAsFixed(2));
        final rewardAmt = -double.parse(draft.charges.abs().toStringAsFixed(2));

        final b1 = PaymentBreakdown();
        b1.paymentType = resolvedType;
        b1.upiApp = validDraftApp;
        _applyAccountToBreakdown(b1, resolvedAccount, resolvedType);
        b1.amount = grossAmt;
        _breakdowns.add(b1);

        final b2 = PaymentBreakdown();
        b2.paymentType = 'Charges';
        b2.account = 'Charges';
        b2.amount = rewardAmt;
        _breakdowns.add(b2);
      } else {
        final b = PaymentBreakdown();
        b.paymentType = resolvedType;
        b.upiApp = validDraftApp;
        _applyAccountToBreakdown(b, resolvedAccount, resolvedType);
        b.amount = draft.amount;
        _breakdowns.add(b);
      }
    });
  }

  Future<void> _repeatLastTransaction() async {
    final latest = await _storage.getLatestTransaction();
    if (latest == null) {
      if (mounted) {
        TopIslandToast.showSnack(context, 
          const SnackBar(
            content: Text('No previous transaction to repeat', textAlign: TextAlign.center),
            backgroundColor: Color(0xFFE11D48),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    setState(() {
      _referenceId = FinanceTransaction.generateReferenceId(_selectedDate);
      _referenceIdController.text = _referenceId;
      _narrationController.text = latest.narration;
      _flow = latest.flow;
      _invoiceController.text = latest.invoice;

      if (_purposes.contains(latest.purpose)) {
        _selectedPurpose = latest.purpose;
        _customPurposeController.clear();
      } else {
        _selectedPurpose = 'Other';
        _customPurposeController.text = latest.purpose;
      }

      if (_spentFors.contains(latest.spentFor)) {
        _selectedSpentFor = latest.spentFor;
        _customSpentForController.clear();
      } else {
        _selectedSpentFor = 'Other';
        _customSpentForController.text = latest.spentFor;
      }

      _breakdowns.clear();
      if (latest.breakdowns.isNotEmpty) {
        for (final b in latest.breakdowns) {
          _breakdowns.add(b.copy());
        }
      } else {
        _breakdowns.add(PaymentBreakdown());
      }

      _isSelfTransferMode = latest.isSelfTransfer;
      _toBreakdowns.clear();
      if (latest.isSelfTransfer && latest.toBreakdowns != null && latest.toBreakdowns!.isNotEmpty) {
        for (final b in latest.toBreakdowns!) {
          _toBreakdowns.add(b.copy());
        }
      } else {
        _toBreakdowns.add(PaymentBreakdown());
      }

      _splitRecipients.clear();
      _isSplitModeEnabled = !_isSelfTransferMode && (latest.isSplitMode || latest.spentFor == 'Split' || (latest.splitRecipients != null && latest.splitRecipients!.isNotEmpty));
      if (!_isSelfTransferMode && latest.splitRecipients != null && latest.splitRecipients!.isNotEmpty) {
        for (final s in latest.splitRecipients!) {
          _splitRecipients.add(s.copy());
        }
      }
    });

    if (mounted) {
      TopIslandToast.showSnack(context, 
        SnackBar(
          content: Text('Repeated transaction (${FinanceTransaction.formatDate(latest.date)})', textAlign: TextAlign.center),
          backgroundColor: const Color(0xFF0F766E),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _resetEntireForm() {
    setState(() {
      _editingTransactionId = null;
      _editingRecurringId = null;
      _executingRecurringId = null;
      _editingTemplateId = null;
      _editingTemplateName = null;
      _isRecurrenceMode = false;
      _recurrenceFrequency = 'Month';
      _customMonths = null;
      _customDays = null;
      _suppressTemplateSuggestions = false;
      _selectedDate = DateTime.now();
      _referenceId = FinanceTransaction.generateReferenceId(_selectedDate);
      _referenceIdController.text = _referenceId;
      _narrationController.clear();
      _invoiceController.clear();
      _customPurposeController.clear();
      _customSpentForController.clear();
      _flow = null;
      _selectedPurpose = null;
      _selectedSpentFor = null;
      _breakdowns.clear();
      _breakdowns.add(PaymentBreakdown());
      _toBreakdowns.clear();
      _toBreakdowns.add(PaymentBreakdown());
      _isSelfTransferMode = false;
      _splitRecipients.clear();
      _splitType = 'Value';
      _isSplitModeEnabled = false;
      _matchingTemplates = [];
      _matchingRecurrings = [];
      _jarAllocations = [];
      _isJarSectionEnabled = false;
      _excludeFromMonthly = false;
      _editingSettledReferenceId = null;
      _editingSettledByReferenceId = null;
      _multiEditTransactions.clear();
      _currentMultiEditIndex = 0;
    });
  }

  Future<void> _showSaveAsTemplateDialog() async {
    final isEditing = _editingTemplateId != null;
    final hasAnyBreakdown = _breakdowns.any((b) =>
            b.amount > 0 ||
            (b.paymentType != null && b.paymentType!.isNotEmpty && b.paymentType != 'Select') ||
            (b.account != null && b.account!.isNotEmpty && b.account != 'Select')) ||
        (_isSelfTransferMode &&
            _toBreakdowns.any((b) =>
                b.amount > 0 ||
                (b.paymentType != null && b.paymentType!.isNotEmpty && b.paymentType != 'Select') ||
                (b.account != null && b.account!.isNotEmpty && b.account != 'Select')));
    final hasTextOrSelection = _narrationController.text.trim().isNotEmpty ||
        _invoiceController.text.trim().isNotEmpty ||
        (_selectedPurpose != null && _selectedPurpose != 'Select') ||
        (_selectedSpentFor != null && _selectedSpentFor != 'Select') ||
        _splitRecipients.isNotEmpty;

    if (!isEditing && !hasAnyBreakdown && !hasTextOrSelection) {
      TopIslandToast.showSnack(context, 
        SnackBar(
          content: const Text(
            'No data is filled in the form',
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
            textAlign: TextAlign.center,
          ),
          backgroundColor: const Color(0xFFE11D48),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    if (_selectedSpentFor == 'Split') {
      if (!_validateSplitAmounts()) return;
    }
    final nameCtrl = TextEditingController(
      text: isEditing
          ? (_editingTemplateName ?? _narrationController.text.trim())
          : (_narrationController.text.trim().isNotEmpty
              ? _narrationController.text.trim()
              : 'My Template'),
    );
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(isEditing ? Icons.edit_note_rounded : Icons.bookmark_add_rounded,
                color: const Color(0xFF0F766E), size: 22),
            const SizedBox(width: 8),
            Text(isEditing ? 'Update Template' : 'Save as Template',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isEditing
                    ? 'Update the template "$_editingTemplateName" with current form details.'
                    : 'Save the current form fields as a template for quick autofill while typing narration.',
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: nameCtrl,
                autofocus: true,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'Template Name',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                validator: (val) => (val == null || val.trim().isEmpty) ? 'Enter a template name' : null,
              ),
            ],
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
            child: Text(isEditing ? 'Update' : 'Save'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      final effectivePurpose = (_selectedPurpose == 'Other' && _customPurposeController.text.trim().isNotEmpty)
          ? _customPurposeController.text.trim()
          : (_selectedPurpose ?? 'Others');

      final effectiveSpentFor = (_selectedSpentFor == 'Other' && _customSpentForController.text.trim().isNotEmpty)
          ? _customSpentForController.text.trim()
          : (_selectedSpentFor ?? 'Self');

      // Exclude Date, Reference ID, and Invoice from template
      List<SplitRecipient>? templateSplits;
      if (!_isSelfTransferMode && (_isSplitModeEnabled || _selectedSpentFor == 'Split')) {
        if (_selectedSpentFor == 'Split') {
          templateSplits = _splitRecipients.map((s) => s.copy()).toList();
        } else {
          templateSplits = [
            SplitRecipient(
              name: effectiveSpentFor,
              isPersonal: false,
              amount: _totalAmount,
              percentage: 100.0,
            ),
          ];
        }
      }

      final newTemplate = _isSelfTransferMode
          ? TransactionTemplate(
              id: isEditing ? _editingTemplateId : null,
              name: nameCtrl.text.trim(),
              narration: _narrationController.text.trim().isNotEmpty
                  ? _narrationController.text.trim()
                  : 'Self Transfer',
              flow: 'Transfer',
              purpose: 'Self Transfer',
              spentFor: 'Self',
              breakdowns: _breakdowns.map((b) => b.copy()).toList(),
              toBreakdowns: _toBreakdowns.map((b) => b.copy()).toList(),
              isSelfTransfer: true,
            )
          : TransactionTemplate(
              id: isEditing ? _editingTemplateId : null,
              name: nameCtrl.text.trim(),
              narration: _narrationController.text.trim().isNotEmpty
                  ? _narrationController.text.trim()
                  : effectivePurpose,
              flow: _flow ?? 'Withdraw',
              purpose: effectivePurpose,
              spentFor: effectiveSpentFor,
              breakdowns: _breakdowns.map((b) => b.copy()).toList(),
              splitRecipients: templateSplits,
              isSplitMode: _isSplitModeEnabled,
            );

      final duplicate = _allTemplates.cast<TransactionTemplate?>().firstWhere(
        (existing) =>
            existing != null &&
            existing.id != _editingTemplateId &&
            newTemplate.matchesDataExceptNarration(existing),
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

      await _storage.saveTemplate(newTemplate);
      final refreshed = await _storage.getTemplates();
      setState(() {
        _allTemplates = refreshed;
        _editingTemplateId = null;
        _editingTemplateName = null;
      });
      widget.onTemplateSaved?.call();

      if (mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text(isEditing
                ? 'Template "${newTemplate.name}" updated successfully!'
                : 'Template "${newTemplate.name}" saved!',
              textAlign: TextAlign.center,),
            backgroundColor: const Color(0xFF0F766E),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }

      // Reset entire form immediately upon saving template!
      _resetEntireForm();
    }
  }

  void _regenerateReferenceId() {
    setState(() {
      _referenceId = FinanceTransaction.generateReferenceId(_selectedDate);
      _referenceIdController.text = _referenceId;
    });
  }

  Future<void> _pickDate() async {
    final picked = await SwipeableDatePickerDialog.show(
      context: context,
      initialDate: _selectedDate,
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _referenceId = FinanceTransaction.generateReferenceId(picked);
        _referenceIdController.text = _referenceId;
      });
    }
  }

  void _addPaymentMode() {
    setState(() {
      _breakdowns.add(PaymentBreakdown());
    });
  }

  void _removePaymentMode(int index) {
    if (_breakdowns.length <= 1) return;
    setState(() {
      _breakdowns.removeAt(index);
      if (_breakdowns.isEmpty) {
        _breakdowns.add(PaymentBreakdown());
      }
    });
  }

  void _addToPaymentMode() {
    setState(() {
      _toBreakdowns.add(PaymentBreakdown());
    });
  }

  void _removeToPaymentMode(int index) {
    if (_toBreakdowns.length <= 1) return;
    setState(() {
      _toBreakdowns.removeAt(index);
      if (_toBreakdowns.isEmpty) {
        _toBreakdowns.add(PaymentBreakdown());
      }
    });
  }

  double get _totalFromAmount => _totalAmount;

  double get _totalToAmount {
    double sum = 0.0;
    for (final b in _toBreakdowns) {
      if (b.paymentType == 'Cash') {
        sum += b.calculatedCashAmount;
      } else {
        sum += b.amount;
      }
    }
    return sum;
  }

  double get _totalAmount {
    double sum = 0.0;
    for (final b in _breakdowns) {
      if (b.paymentType == 'Cash') {
        sum += b.calculatedCashAmount;
      } else {
        sum += b.amount;
      }
    }
    return sum;
  }

  Future<void> _pickContactForSpentFor() async {
    try {
      final contact = await FlutterContacts.native.showPicker();
      final name = contact?.displayName;
      if (name != null && name.trim().isNotEmpty) {
        setState(() {
          _customSpentForController.text = name.trim();
        });
      }
    } catch (_) {}
  }

  bool _validateSplitAmounts() {
    if (_selectedSpentFor != 'Split') return true;

    if (_splitRecipients.isEmpty) {
      TopIslandToast.showSnack(context, 
        const SnackBar(
          content: Text('Split mode requires at least one split member', textAlign: TextAlign.center),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return false;
    }

    double splitSum = 0.0;
    for (final r in _splitRecipients) {
      splitSum += r.amount;
    }

    final double diff = (_totalAmount - splitSum).abs();
    debugPrint('DBG _validateSplitAmounts: count=${_splitRecipients.length}, splitSum=$splitSum, totalAmount=$_totalAmount, diff=$diff');
    if (diff > 0.01) {
      ScaffoldMessenger.of(context).clearSnackBars();
      TopIslandToast.showSnack(context, 
        SnackBar(
          content: Text(
            'Split amount mismatch! Total recipient shares (₹${IndianCurrency.format(splitSum)}) must equal Total Amount (₹${IndianCurrency.format(_totalAmount)})',
            textAlign: TextAlign.center,
          ),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
      return false;
    }

    return true;
  }

  Future<void> _saveTransaction() async {
    debugPrint('DBG _saveTransaction: ref=${_referenceIdController.text}, spentFor=$_selectedSpentFor, totalAmount=$_totalAmount');
    // If currently editing a template, prompt user
    if (_editingTemplateId != null) {
      final shouldUpdate = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.edit_note_rounded, color: Color(0xFF0F766E), size: 22),
              SizedBox(width: 8),
              Text('Update Template?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Text(
            'You are currently editing the template "$_editingTemplateName".\n\n'
            'Do you want to update this template with your changes, or save as a new transaction?',
            style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Save Transaction'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F766E)),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Update Template'),
            ),
          ],
        ),
      );

      if (shouldUpdate == null) return;
      if (shouldUpdate == true) {
        if (!mounted) return;
        await _showSaveAsTemplateDialog();
        return;
      }
      if (!mounted) return;
      // If user selected "Save Transaction", clear editing template and proceed
      setState(() {
        _editingTemplateId = null;
        _editingTemplateName = null;
      });
    }

    // Validate custom requirements
    if (_referenceIdController.text.trim().isEmpty) {
      TopIslandToast.showSnack(context, 
        const SnackBar(
          content: Text('Reference ID cannot be empty', textAlign: TextAlign.center),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final effectiveRefId = _referenceIdController.text.trim();

    // Validate split amounts match total amount if in Split mode
    if (_selectedSpentFor == 'Split') {
      if (!_validateSplitAmounts()) return;
    }

    // ==========================================
    // Handle Recurrence Mode Saving (Optional fields allowed)
    // ==========================================
    if (_isRecurrenceMode) {
      final effectivePurpose = (_selectedPurpose == 'Other' && _customPurposeController.text.trim().isNotEmpty)
          ? _customPurposeController.text.trim()
          : (_selectedPurpose ?? (_isSelfTransferMode ? 'Self Transfer' : 'Others'));

      final effectiveSpentFor = (_selectedSpentFor == 'Other' && _customSpentForController.text.trim().isNotEmpty)
          ? _customSpentForController.text.trim()
          : (_selectedSpentFor ?? 'Self');

      final effectiveAmount = _isSelfTransferMode ? _totalFromAmount : _totalAmount;

      List<SplitRecipient>? recipientsToSave;
      if (!_isSelfTransferMode && (_isSplitModeEnabled || _selectedSpentFor == 'Split')) {
        if (_selectedSpentFor == 'Split') {
          recipientsToSave = _splitRecipients.map((s) => s.copy()).toList();
        } else {
          recipientsToSave = [
            SplitRecipient(
              name: effectiveSpentFor,
              isPersonal: false,
              amount: effectiveAmount,
              percentage: 100.0,
            ),
          ];
        }
      }

      final recurringTx = RecurringTransaction(
        id: _editingRecurringId,
        narration: _narrationController.text.trim().isNotEmpty
            ? _narrationController.text.trim()
            : effectivePurpose,
        nextDueDate: _selectedDate,
        frequency: _recurrenceFrequency,
        customMonths: _customMonths,
        customDays: _customDays,
        totalAmount: effectiveAmount,
        flow: _isSelfTransferMode ? 'Transfer' : (_flow ?? 'Withdraw'),
        purpose: effectivePurpose,
        spentFor: effectiveSpentFor,
        invoice: _invoiceController.text.trim(),
        breakdowns: _breakdowns.map((b) => b.copy()).toList(),
        toBreakdowns: _isSelfTransferMode ? _toBreakdowns.map((b) => b.copy()).toList() : null,
        splitRecipients: recipientsToSave,
        isSplitMode: _isSplitModeEnabled,
        isSelfTransfer: _isSelfTransferMode,
      );

      await _storage.saveRecurringTransaction(recurringTx);

      if (mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text(_editingRecurringId != null
                ? 'Updated recurrence: ${recurringTx.narration}'
                : 'Saved recurring transaction: ${recurringTx.narration}',
              textAlign: TextAlign.center,),
            backgroundColor: const Color(0xFFF59E0B),
            behavior: SnackBarBehavior.floating,
          ),
        );
        _editingRecurringId = null;
        _isRecurrenceMode = false;
        _resetEntireForm();
        await _loadRecurringTransactions();
        _refreshFloatingStats();
      }
      return;
    }

    // ==========================================
    // Handle Self Transfer Mode Saving
    // ==========================================
    if (_isSelfTransferMode) {
      // Validate From breakdowns
      for (int i = 0; i < _breakdowns.length; i++) {
        final b = _breakdowns[i];
        if (b.paymentType == null) {
          TopIslandToast.showSnack(context, 
            SnackBar(
              content: Text('Please select Payment Type for "From" mode #${i + 1}', textAlign: TextAlign.center),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (b.paymentType != 'Cash' && b.paymentType != 'Charges' && (b.account == null || b.account!.isEmpty)) {
          TopIslandToast.showSnack(context, 
            SnackBar(
              content: Text('Please select Account for "From" mode #${i + 1} (${b.paymentType})', textAlign: TextAlign.center),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
      }

      // Validate To breakdowns
      for (int i = 0; i < _toBreakdowns.length; i++) {
        final b = _toBreakdowns[i];
        if (b.paymentType == null) {
          TopIslandToast.showSnack(context, 
            SnackBar(
              content: Text('Please select Payment Type for "To" mode #${i + 1}', textAlign: TextAlign.center),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (b.paymentType != 'Cash' && b.paymentType != 'Charges' && (b.account == null || b.account!.isEmpty)) {
          TopIslandToast.showSnack(context, 
            SnackBar(
              content: Text('Please select Account for "To" mode #${i + 1} (${b.paymentType})', textAlign: TextAlign.center),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
      }

      for (final b in _breakdowns) {
        if (b.paymentType == 'Cash') {
          b.recalculateCashAmount();
        }
      }
      for (final b in _toBreakdowns) {
        if (b.paymentType == 'Cash') {
          b.recalculateCashAmount();
        }
      }

      if (_totalFromAmount <= 0) {
        TopIslandToast.showSnack(context, 
          const SnackBar(
            content: Text('"From" amount must be greater than zero', textAlign: TextAlign.center),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if ((_totalFromAmount - _totalToAmount).abs() > 0.05) {
        final diff = (_totalFromAmount - _totalToAmount).abs();
        final proceed = await showDialog<bool>(
          context: context,
          builder: (dlgCtx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 24),
                SizedBox(width: 8),
                Text('Amount Mismatch', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ],
            ),
            content: Text(
              'From total (₹${IndianCurrency.format(_totalFromAmount)}) and To total (₹${IndianCurrency.format(_totalToAmount)}) differ by ₹${IndianCurrency.format(diff)}.\n\nDo you want to proceed and save anyway?',
              style: const TextStyle(fontSize: 13.5, height: 1.4),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dlgCtx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFF59E0B)),
                onPressed: () => Navigator.of(dlgCtx).pop(true),
                child: const Text('Proceed'),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
      }

      final isUpdate = _editingTransactionId != null;
      final transaction = FinanceTransaction(
        id: _editingTransactionId,
        date: _selectedDate,
        referenceId: effectiveRefId,
        narration: _narrationController.text.trim().isNotEmpty
          ? _narrationController.text.trim()
          : 'Self Transfer',
        flow: 'Transfer',
        invoice: '',
        purpose: 'Self Transfer',
        spentFor: 'Self',
        breakdowns: _breakdowns.map((b) => b.copy()).toList(),
        toBreakdowns: _toBreakdowns.map((b) => b.copy()).toList(),
        isSelfTransfer: true,
        totalAmount: _totalFromAmount,
      );

      await _storage.saveTransaction(transaction);

      if (_executingRecurringId != null) {
        final recurrences = await _storage.getRecurringTransactions();
        final idx = recurrences.indexWhere((item) => item.id == _executingRecurringId);
        if (idx != -1) {
          final existing = recurrences[idx];
          final forwardedDate = existing.computeNextDate(existing.nextDueDate);
          final updatedRecurrence = existing.copyWith(nextDueDate: forwardedDate);
          await _storage.saveRecurringTransaction(updatedRecurrence);
        }
        _executingRecurringId = null;
        await _loadRecurringTransactions();
      }

      if (mounted) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text(isUpdate ? 'Updated Transfer [$effectiveRefId]' : 'Saved Transfer [$effectiveRefId]', textAlign: TextAlign.center),
            backgroundColor: const Color(0xFF6366F1),
            behavior: SnackBarBehavior.floating,
          ),
        );

        final returnScreen = _returnToScreen;
        final returnTab = _returnToTabIndex;
        _returnToScreen = null;
        _returnToTabIndex = null;
        _resetEntireForm();
        _refreshFloatingStats();
        widget.onTransactionSaved?.call();
        if (returnScreen == 'Balances') {
          QuickNavController.instance.pendingBalancesTabIndex.value = returnTab ?? 1;
          Navigator.of(context).popUntil((r) => r.settings.name == 'Balances' || r.isFirst);
          if (QuickNavController.instance.currentScreen != 'Balances') {
            QuickNavController.instance.navigateTo('Balances');
          }
        }
      }
      return;
    }

    // ==========================================
    // Regular / Split Transaction Saving
    // ==========================================
    if (_flow == null) {
      TopIslandToast.showSnack(context, 
        const SnackBar(
          content: Text('Please select Flow (Withdraw or Deposit)', textAlign: TextAlign.center),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_selectedPurpose == null) {
      TopIslandToast.showSnack(context, 
        const SnackBar(
          content: Text('Please select Purpose', textAlign: TextAlign.center),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_selectedSpentFor == null) {
      TopIslandToast.showSnack(context, 
        const SnackBar(
          content: Text('Please select Spent For', textAlign: TextAlign.center),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    for (int i = 0; i < _breakdowns.length; i++) {
      final b = _breakdowns[i];
      if (b.paymentType == null) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text('Please select Payment Type for mode #${i + 1}', textAlign: TextAlign.center),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      if (b.paymentType != 'Cash' && b.paymentType != 'Charges' && (b.account == null || b.account!.isEmpty)) {
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text('Please select Account for mode #${i + 1} (${b.paymentType})', textAlign: TextAlign.center),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }

    if (!_formKey.currentState!.validate()) return;

    if (_totalAmount <= 0) {
      TopIslandToast.showSnack(context, 
        SnackBar(
          content: Text('Overall total amount must be positive (currently ₹${IndianCurrency.format(_totalAmount)})', textAlign: TextAlign.center),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Split Mode: strictly validate that total of all recipient shares matches total amount
    if (_selectedSpentFor == 'Split') {
      if (!_validateSplitAmounts()) return;
    }

    for (final b in _breakdowns) {
      if (b.paymentType == 'Cash') {
        b.recalculateCashAmount();
      }
    }

    final effectivePurpose = (_selectedPurpose == 'Other' && _customPurposeController.text.trim().isNotEmpty)
        ? _customPurposeController.text.trim()
        : (_selectedPurpose ?? 'Others');

    final effectiveSpentFor = (_selectedSpentFor == 'Other' && _customSpentForController.text.trim().isNotEmpty)
        ? _customSpentForController.text.trim()
        : (_selectedSpentFor ?? 'Self');

    final isSplitActive = !_isSelfTransferMode && (_isSplitModeEnabled || _selectedSpentFor == 'Split');
    List<SplitRecipient>? recipientsToSave;
    if (isSplitActive) {
      if (_selectedSpentFor == 'Split') {
        if (_splitRecipients.isNotEmpty) {
          recipientsToSave = _splitRecipients
              .where((s) => !((s.isPersonal || s.name.trim().toLowerCase() == 'personal share') && s.amount <= 0))
              .map((s) => s.copy())
              .toList();
        }
      } else {
        // When split mode is enabled and spent for is not 'Split',
        // assign 100% of total amount to the person in spent for and treat it as a split transaction
        recipientsToSave = [
          SplitRecipient(
            name: effectiveSpentFor,
            isPersonal: false,
            amount: _totalAmount,
            percentage: 100.0,
          ),
        ];
      }
    }

    final isUpdate = _editingTransactionId != null;
    final baseNarration = _narrationController.text.trim().isNotEmpty
        ? _narrationController.text.trim()
        : effectivePurpose;
    final eventTag = _eventTagController.text.trim();
    final finalNarration = (isSplitActive && eventTag.isNotEmpty && !baseNarration.contains('[Event:'))
        ? '$baseNarration [Event: $eventTag]'
        : baseNarration;

    final List<JarAllocation> validJarAllocations =
        (!_isSelfTransferMode && _isJarSectionEnabled)
            ? _jarAllocations.where((j) => j.amount > 0).toList()
            : const [];
    final double totalJarAllocated =
        validJarAllocations.fold(0.0, (sum, j) => sum + j.amount);
    if (validJarAllocations.isNotEmpty && _totalAmount > 0 && totalJarAllocated > _totalAmount + 0.01) {
      TopIslandToast.showSnack(
        context,
        const SnackBar(
          content: Text('Jar allocations cannot exceed transaction total', textAlign: TextAlign.center),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final transaction = FinanceTransaction(
      id: _editingTransactionId,
      date: _selectedDate,
      referenceId: effectiveRefId,
      narration: finalNarration,
      flow: _flow!,
      invoice: _invoiceController.text.trim(), // Invoice is optional!
      purpose: effectivePurpose,
      spentFor: effectiveSpentFor,
      breakdowns: _breakdowns.map((b) => b.copy()).toList(),
      totalAmount: _totalAmount,
      splitRecipients: recipientsToSave,
      isSplitMode: isSplitActive,
      jarAllocations: validJarAllocations,
      settledReferenceId: _editingSettledReferenceId,
      settledByReferenceId: _editingSettledByReferenceId,
      excludeFromMonthly: _excludeFromMonthly,
    );

    await _storage.saveTransaction(transaction);

    if (_executingRecurringId != null) {
      final recurrences = await _storage.getRecurringTransactions();
      final idx = recurrences.indexWhere((item) => item.id == _executingRecurringId);
      if (idx != -1) {
        final existing = recurrences[idx];
        final forwardedDate = existing.computeNextDate(existing.nextDueDate);
        final updatedRecurrence = existing.copyWith(nextDueDate: forwardedDate);
        await _storage.saveRecurringTransaction(updatedRecurrence);
      }
      _executingRecurringId = null;
      await _loadRecurringTransactions();
    }

    if (mounted) {
      TopIslandToast.show(
        context,
        message: isUpdate ? 'Updated [$effectiveRefId]' : 'Saved [$effectiveRefId]',
        backgroundColor: const Color(0xFF10B981),
        icon: Icons.check_circle_outline_rounded,
      );

      // Advance draft or multi-edit transaction, otherwise reset form
      if (_multiEditTransactions.isNotEmpty) {
        _multiEditTransactions.removeAt(_currentMultiEditIndex);
        if (_multiEditTransactions.isNotEmpty) {
          if (_currentMultiEditIndex >= _multiEditTransactions.length) {
            _currentMultiEditIndex = _multiEditTransactions.length - 1;
          }
          _loadTransactionForEditing(_multiEditTransactions[_currentMultiEditIndex], showSnackbar: false);
        } else {
          _resetEntireForm();
        }
      } else if (_draftTransactions.isNotEmpty) {
        _draftTransactions.removeAt(_currentDraftIndex);
        if (_draftTransactions.isNotEmpty) {
          if (_currentDraftIndex >= _draftTransactions.length) {
            _currentDraftIndex = _draftTransactions.length - 1;
          }
          _applyDraft(_draftTransactions[_currentDraftIndex]);
        } else {
          _resetEntireForm();
        }
      } else {
        final returnScreen = _returnToScreen;
        final returnTab = _returnToTabIndex;
        _returnToScreen = null;
        _returnToTabIndex = null;
        _resetEntireForm();
        if (returnScreen == 'Balances') {
          QuickNavController.instance.pendingBalancesTabIndex.value = returnTab ?? 1;
          Navigator.of(context).popUntil((r) => r.settings.name == 'Balances' || r.isFirst);
          if (QuickNavController.instance.currentScreen != 'Balances') {
            QuickNavController.instance.navigateTo('Balances');
          }
        }
      }
      _refreshFloatingStats();
      widget.onTransactionSaved?.call();
    }
  }

  Future<void> _showCustomRecurrenceDialog() async {
    final monthsCtrl = TextEditingController(
      text: (_customMonths != null && _customMonths! > 0) ? _customMonths.toString() : '',
    );
    final daysCtrl = TextEditingController(
      text: (_customDays != null && _customDays! > 0) ? _customDays.toString() : '',
    );
    String? errorText;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1B2042) : Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Row(
                children: [
                  const Text('⏳', style: TextStyle(fontSize: 22)),
                  const SizedBox(width: 8),
                  Text(
                    'Custom Recurrence',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF1E293B),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Enter custom days and/or months. Both are optional, but at least one must be entered.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: monthsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Months (Optional)',
                      hintText: 'e.g. 1',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: daysCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Days (Optional)',
                      hintText: 'e.g. 15',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorText!,
                      style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    if (_customMonths == null && _customDays == null) {
                      setState(() => _recurrenceFrequency = 'Month');
                    }
                    Navigator.of(ctx).pop();
                  },
                  child: Text('Cancel', style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : Colors.grey)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () {
                    final m = int.tryParse(monthsCtrl.text.trim()) ?? 0;
                    final d = int.tryParse(daysCtrl.text.trim()) ?? 0;
                    if (m <= 0 && d <= 0) {
                      setDialogState(() {
                        errorText = 'Please enter at least 1 month or 1 day.';
                      });
                      return;
                    }
                    setState(() {
                      _customMonths = m > 0 ? m : null;
                      _customDays = d > 0 ? d : null;
                      _recurrenceFrequency = 'Custom';
                    });
                    Navigator.of(ctx).pop();
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showNotificationsPopup() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF151932) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isDarkInner = Theme.of(ctx).brightness == Brightness.dark;
            final currentDue = _recurringTransactions
                .where((r) => !r.isPaused && !r.nextDueDate.isAfter(endOfToday))
                .toList();
            final dueBills = _liveBalancesSummary?.dueBills ?? [];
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
                    // Header Row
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
                              // ==========================================
                              // 1. CREDIT CARD BILLS DUE SECTION
                              // ==========================================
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
                                        Row(
                                          children: [
                                            Text(
                                              'Due Date: ${FinanceTransaction.formatDate(bill.dueDate)}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isDarkInner ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.end,
                                          children: [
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
                                                await _loadBalancesSummary();
                                                setSheetState(() {});
                                                if (mounted) {
                                                  setState(() {});
                                                  TopIslandToast.showSnack(context, 
                                                    SnackBar(
                                                      content: Text('✅ Marked ${bill.cardName} bill as paid', textAlign: TextAlign.center),
                                                      backgroundColor: const Color(0xFF10B981),
                                                      behavior: SnackBarBehavior.floating,
                                                      duration: const Duration(seconds: 4),
                                                      action: SnackBarAction(
                                                        label: 'Undo',
                                                        textColor: Colors.white,
                                                        onPressed: () async {
                                                          await _storage.markCreditCardBillUnpaid(bill.cardName);
                                                          await _loadBalancesSummary();
                                                          if (mounted) setState(() {});
                                                        },
                                                      ),
                                                    ),
                                                  );
                                                }
                                                if ((_liveBalancesSummary?.totalDueBillsCount ?? 0) + currentDue.length == 0) {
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
                                                setState(() {
                                                  _isSelfTransferMode = true;
                                                  _isSplitModeEnabled = false;
                                                  _flow = 'Transfer';
                                                  _selectedPurpose = 'Self Transfer';
                                                  _narrationController.text = 'Cleared Card Bill';
                                                  _userEditedToAmount = true;

                                                  if (_breakdowns.isEmpty) {
                                                    _breakdowns.add(PaymentBreakdown(amount: bill.remainingDue));
                                                  } else {
                                                    _breakdowns[0].amount = bill.remainingDue;
                                                  }

                                                  _toBreakdowns.clear();
                                                  _toBreakdowns.add(
                                                    PaymentBreakdown(
                                                      paymentType: 'Credit',
                                                      account: bill.cardName,
                                                      amount: bill.remainingDue,
                                                    ),
                                                  );
                                                });
                                                TopIslandToast.showSnack(context, 
                                                  SnackBar(
                                                    content: Text('⚡ Pre-filled Self Transfer to pay bill for ${bill.cardName}', textAlign: TextAlign.center),
                                                    backgroundColor: const Color(0xFF0F766E),
                                                    behavior: SnackBarBehavior.floating,
                                                    duration: const Duration(seconds: 2),
                                                  ),
                                                );
                                              },
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],

                              // ==========================================
                              // 2. RECURRING TRANSACTIONS SECTION
                              // ==========================================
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
                                  separatorBuilder: (_, index) => Divider(
                                    color: isDarkInner ? const Color(0xFF262C54) : const Color(0xFFF1E5DC),
                                  ),
                                  itemBuilder: (itemCtx, idx) {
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
                              _loadRecurringIntoForm(r, isEdit: true);
                            },
                            onDelete: () async {
                              await _storage.deleteRecurringTransaction(r.id);
                              setState(() {
                                _recurringTransactions.removeWhere((item) => item.id == r.id);
                              });
                              setSheetState(() {});
                              if (mounted) {
                                TopIslandToast.showSnack(context, 
                                  SnackBar(
                                    content: Text('Deleted recurrence: "${r.narration}"', textAlign: TextAlign.center),
                                    backgroundColor: const Color(0xFFEF4444),
                                    behavior: SnackBarBehavior.floating,
                                    duration: const Duration(seconds: 1),
                                  ),
                                );
                              }
                            },
                            child: InkWell(
                              onTap: () {
                                Navigator.of(ctx).pop();
                                _loadRecurringIntoForm(r, isEdit: false);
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
                                    // Narration & Date ONLY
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
                                    // Amount ONLY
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
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildGoogleFallbackAvatar(GoogleUserProfile user) {
    final initial = (user.displayName != null && user.displayName!.isNotEmpty)
        ? user.displayName![0].toUpperCase()
        : 'G';
    return Center(
      child: Text(
        initial,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 15,
          color: Color(0xFF4285F4),
        ),
      ),
    );
  }

  void _showGoogleAccountSheet() {
    showProfileAccountSheet(
      context,
      onAfterSyncOrRestore: () async {
        await _loadMasters();
        await _loadRecurringTransactions();
        await _loadBalancesSummary();
        if (mounted) _refreshFloatingStats();
      },
    );
  }

  void _handleMenuItemClick(String label) {
    switch (label) {
      case 'Dashboard':
      case 'Financial Health':
        Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'Dashboard'),
            builder: (_) => const FinancialHealthDashboardScreen(),
          ),
        );
        break;
      case 'History':
        _navigateToHistory();
        break;
      case 'Invoices':
      case 'Invoice Manager':
        _navigateToInvoiceManager();
        break;
      case 'Masters':
        Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'Masters'),
            builder: (_) => ManageDetailsScreen(
              onSelectTemplate: (t) => _applyTemplate(t, isForEdit: false),
              onEditTemplate: (t) => _applyTemplate(t, isForEdit: true),
              onSelectRecurring: (r) => _loadRecurringIntoForm(r, isEdit: false),
              onEditRecurring: (r) => _loadRecurringIntoForm(r, isEdit: true),
            ),
          ),
        );
        break;
      case 'Templates':
        Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'Templates'),
            builder: (_) => ManageDetailsScreen(
              initialCategory: 'Templates',
              onSelectTemplate: (t) => _applyTemplate(t, isForEdit: false),
              onEditTemplate: (t) => _applyTemplate(t, isForEdit: true),
              onSelectRecurring: (r) => _loadRecurringIntoForm(r, isEdit: false),
              onEditRecurring: (r) => _loadRecurringIntoForm(r, isEdit: true),
            ),
          ),
        );
        break;
      case 'Recurring':
        Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'Recurring'),
            builder: (_) => ManageDetailsScreen(
              initialCategory: 'Recurring',
              onSelectTemplate: (t) => _applyTemplate(t, isForEdit: false),
              onEditTemplate: (t) => _applyTemplate(t, isForEdit: true),
              onSelectRecurring: (r) => _loadRecurringIntoForm(r, isEdit: false),
              onEditRecurring: (r) => _loadRecurringIntoForm(r, isEdit: true),
            ),
          ),
        );
        break;
      case 'Borrowers':
        Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'Borrowers'),
            builder: (_) => const BorrowersLedgerScreen(),
          ),
        );
        break;
      case 'Balances':
        Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'Balances'),
            builder: (_) => const AccountBalancesScreen(),
          ),
        );
        break;
      case 'EMIs':
      case 'Credit Card EMIs':
        Navigator.of(context).push(
          MaterialPageRoute(
            settings: const RouteSettings(name: 'EMIs'),
            builder: (_) => const EmiManagerScreen(),
          ),
        );
        break;
      case 'Google Sheets':
        _showGoogleAccountSheet();
        break;
      case 'API Keys':
        _showApiKeysDialog();
        break;
      default:
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text('$label: Coming soon in future update!', textAlign: TextAlign.center),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            duration: const Duration(seconds: 1),
          ),
        );
    }
  }

  Future<void> _initSpeech() async {
    try {
      _speechAvailable = await _speech.initialize(
        onError: (val) {
          if (mounted) setState(() => _isListening = false);
        },
        onStatus: (val) {
          if (val == 'done' || val == 'notListening') {
            if (mounted) {
              setState(() => _isListening = false);
            }
          }
        },
      );
    } catch (e) {
      debugPrint('Speech init error: $e');
    }
  }

  Future<void> _toggleVoiceInput() async {
    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
      return;
    }

    try {
      if (!_speechAvailable) {
        _speechAvailable = await _speech.initialize();
      }

      if (_speechAvailable) {
        setState(() => _isListening = true);
        _speech.listen(
          onResult: (result) {
            if (mounted) {
              setState(() {
                _narrationController.text = result.recognizedWords;
                _narrationController.selection = TextSelection.fromPosition(
                  TextPosition(offset: _narrationController.text.length),
                );
              });
              if (result.finalResult) {
                setState(() => _isListening = false);
              }
            }
          },
        );
        if (mounted) {
          TopIslandToast.showSnack(context, 
            const SnackBar(
              content: Text('🎙️ Listening... Speak your transaction', textAlign: TextAlign.center),
              backgroundColor: Color(0xFF6366F1),
              duration: Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        if (mounted) {
          TopIslandToast.showSnack(context, 
            const SnackBar(
              content: Text('Speech recognition unavailable or microphone permission denied.', textAlign: TextAlign.center),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isListening = false);
        TopIslandToast.showSnack(context, 
          SnackBar(
            content: Text('Microphone error: $e', textAlign: TextAlign.center),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _processAiAutoFill(
    String input, {
    bool updateNarration = true,
    bool isSilent = false,
  }) async {
    _aiAutoFillDebounce?.cancel();
    final clean = input.trim();
    if (clean.isEmpty) return;
    if (!isSilent) {
      setState(() => _isAiProcessing = true);
    }

    try {
      final parsed = await AiTransactionService.instance.parse(
        text: clean,
        availablePurposes: _purposes,
        availableSpentFors: _spentFors,
        categoryAccounts: _categoryAccounts,
      );

      if (!mounted) return;

      if (parsed.action == 'reset_form') {
        setState(() {
          _resetEntireForm();
        });
        if (mounted) {
          TopIslandToast.showSnack(context, 
            const SnackBar(
              content: Text('🧹 Form Cleared', textAlign: TextAlign.center),
              backgroundColor: Color(0xFF10B981),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      if (parsed.action == 'load_template') {
        if (parsed.templateName != null && parsed.templateName!.isNotEmpty) {
          final q = parsed.templateName!.toLowerCase();
          final matchIdx = _allTemplates.indexWhere((t) => t.name.toLowerCase().contains(q));
          if (matchIdx != -1) {
            _applyTemplate(_allTemplates[matchIdx]);
            if (mounted) {
              TopIslandToast.showSnack(context, 
                SnackBar(
                  content: Text('✨ \'${_allTemplates[matchIdx].name}\' Loaded', textAlign: TextAlign.center),
                  backgroundColor: const Color(0xFF10B981),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
            return;
          }
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ManageDetailsScreen(
              initialCategory: 'Templates',
              onSelectTemplate: (t) => _applyTemplate(t, isForEdit: false),
              onEditTemplate: (t) => _applyTemplate(t, isForEdit: true),
              onSelectRecurring: (r) => _loadRecurringIntoForm(r, isEdit: false),
              onEditRecurring: (r) => _loadRecurringIntoForm(r, isEdit: true),
            ),
          ),
        );
        return;
      }

      if (parsed.action == 'set_mode') {
        final target = (parsed.modeTarget ?? '').toLowerCase();
        setState(() {
          if (target.contains('recurring')) {
            _isRecurrenceMode = true;
          } else if (target.contains('split')) {
            _isSplitModeEnabled = true;
            _selectedSpentFor = 'Split';
          } else if (target.contains('self')) {
            _isSelfTransferMode = true;
          }
        });
        if (mounted) {
          TopIslandToast.showSnack(context, 
            const SnackBar(
              content: Text('⚙️ Mode Switched', textAlign: TextAlign.center),
              backgroundColor: Color(0xFF10B981),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      setState(() {
        if (parsed.date != null) {
          _selectedDate = parsed.date!;
          _referenceId = FinanceTransaction.generateReferenceId(_selectedDate);
          _referenceIdController.text = _referenceId;
        }
        if (parsed.isSelfTransfer) {
          _isSelfTransferMode = true;
          _isSplitModeEnabled = false;
          _flow = 'Transfer';
          _selectedPurpose = 'Self Transfer';
          _selectedSpentFor = null;

          if (updateNarration && parsed.narration.isNotEmpty) {
            _narrationController.value = TextEditingValue(
              text: parsed.narration,
              selection: TextSelection.collapsed(offset: parsed.narration.length),
            );
          }

          // FROM
          final fromPaymentType = parsed.fromPaymentType ?? 'UPI';
          final fromAmount = parsed.fromAmount ?? parsed.amount;

          if (_breakdowns.isNotEmpty) {
            final b = _breakdowns.first;
            b.paymentType = fromPaymentType;
            b.amount = fromAmount;
            _applyAccountToBreakdown(b, parsed.fromAccount, fromPaymentType);
            if (fromPaymentType == 'Cash') {
              b.denominations = parsed.denominations != null ? Map.from(parsed.denominations!) : {};
              b.recalculateCashAmount();
            } else {
              b.denominations = {};
            }
            if (_breakdowns.length > 1) {
              _breakdowns.removeRange(1, _breakdowns.length);
            }
          } else {
            final fromBd = PaymentBreakdown(
              paymentType: fromPaymentType,
              amount: fromAmount,
            );
            _applyAccountToBreakdown(fromBd, parsed.fromAccount, fromPaymentType);
            if (fromPaymentType == 'Cash') {
              fromBd.denominations = parsed.denominations != null ? Map.from(parsed.denominations!) : {};
              fromBd.recalculateCashAmount();
            }
            _breakdowns.add(fromBd);
          }

          // TO
          final toPaymentType = parsed.toPaymentType ?? 'Credit';
          final toAmount = parsed.toAmount ?? parsed.amount;

          if (_toBreakdowns.isNotEmpty) {
            final b = _toBreakdowns.first;
            b.paymentType = toPaymentType;
            b.amount = toAmount;
            _applyAccountToBreakdown(b, parsed.toAccount, toPaymentType);
            if (toPaymentType == 'Cash') {
              b.denominations = parsed.denominations != null ? Map.from(parsed.denominations!) : {};
              b.recalculateCashAmount();
            } else {
              b.denominations = {};
            }
            if (_toBreakdowns.length > 1) {
              _toBreakdowns.removeRange(1, _toBreakdowns.length);
            }
          } else {
            final toBd = PaymentBreakdown(
              paymentType: toPaymentType,
              amount: toAmount,
            );
            _applyAccountToBreakdown(toBd, parsed.toAccount, toPaymentType);
            if (toPaymentType == 'Cash') {
              toBd.denominations = parsed.denominations != null ? Map.from(parsed.denominations!) : {};
              toBd.recalculateCashAmount();
            }
            _toBreakdowns.add(toBd);
          }

        } else {
          // Regular or Split transaction
          _isSelfTransferMode = false;
          _flow = parsed.flow;

          // Narration
          if (updateNarration && parsed.narration.isNotEmpty) {
            _narrationController.value = TextEditingValue(
              text: parsed.narration,
              selection: TextSelection.collapsed(offset: parsed.narration.length),
            );
          }

          // Purpose
          _applyPurpose(parsed.purpose);

          // Spent For & Split Handling
          if (parsed.isLoanOrSplit || parsed.isSplitEqually) {
            _isSplitModeEnabled = true;
            _selectedSpentFor = 'Split';
            if (parsed.isSplitEqually) {
              final includeSelf = parsed.includesSelfInSplit;
              final totalPeople = parsed.splitRecipientNames.length + (includeSelf ? 1 : 0);
              final splitAmount = totalPeople > 0 ? (parsed.amount / totalPeople) : parsed.amount;
              final splitPct = totalPeople > 0 ? (100.0 / totalPeople) : 0.0;
              _splitRecipients.clear();
              if (includeSelf) {
                _splitRecipients.add(
                  SplitRecipient(
                    name: 'Personal Share',
                    isPersonal: true,
                    amount: splitAmount,
                    percentage: splitPct,
                  ),
                );
              }
              for (final name in parsed.splitRecipientNames) {
                _splitRecipients.add(
                  SplitRecipient(
                    name: name,
                    isPersonal: false,
                    amount: splitAmount,
                    percentage: splitPct,
                  ),
                );
              }
            } else {
              _splitRecipients.clear();
              final count = parsed.splitRecipientNames.isEmpty ? 1 : parsed.splitRecipientNames.length;
              for (final name in parsed.splitRecipientNames) {
                _splitRecipients.add(
                  SplitRecipient(
                    name: name,
                    isPersonal: false,
                    amount: parsed.amount / count,
                    percentage: 100.0 / count,
                  ),
                );
              }
            }
          } else {
            _applySpentFor(parsed.spentFor);
          }

          // Breakdowns
          _breakdowns.clear();
          final paymentType = parsed.paymentType ?? 'UPI';
          final amount = parsed.amount;

          final bd = PaymentBreakdown(
            paymentType: paymentType,
            amount: amount,
          );
          _applyAccountToBreakdown(bd, parsed.account, paymentType);
          if (paymentType == 'Cash') {
            bd.denominations = parsed.denominations != null ? Map.from(parsed.denominations!) : {};
            bd.recalculateCashAmount();
          } else {
            bd.denominations = {};
          }
          _breakdowns.add(bd);
        }
      });

      if (!isSilent) {
        final grokKey = await _storage.getGrokApiKey() ?? '';
        final geminiKey = await _storage.getGeminiApiKey() ?? '';
        final hasKeys = grokKey.trim().isNotEmpty || geminiKey.trim().isNotEmpty;

        final sourceLabel = parsed.source == 'local_rules'
            ? (hasKeys ? 'Local Rules (Cloud AI fallback)' : 'Local Engine (No API keys set)')
            : parsed.source;

        if (mounted) {
          TopIslandToast.showSnack(context, 
            SnackBar(
              content: Text(
                parsed.isSelfTransfer
                    ? '✨ Auto-filled [$sourceLabel]: Self Transfer • From ${parsed.fromAccount ?? parsed.fromPaymentType} to ${parsed.toAccount ?? parsed.toPaymentType} (₹${IndianCurrency.formatSmart(parsed.amount)})'
                    : '✨ Auto-filled [$sourceLabel]: ₹${IndianCurrency.formatSmart(parsed.amount)} • ${parsed.flow} • ${parsed.purpose ?? ""} • ${parsed.account ?? ""}',
                textAlign: TextAlign.center,
              ),
              backgroundColor: const Color(0xFF10B981),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 4),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('AI Auto-fill error: $e');
    } finally {
      if (mounted) {
        setState(() => _isAiProcessing = false);
      }
    }
  }

  Future<void> _showApiKeysDialog() async {
    final saved = await showAiSettingsDialog(context);
    if (saved && mounted) {
      TopIslandToast.showSnack(context, 
        const SnackBar(
          content: Text('AI API Keys & Models saved!', textAlign: TextAlign.center),
          backgroundColor: Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildModeCard({
    required String emoji,
    String? label,
    required bool isSelected,
    required bool isDark,
    Color? activeColor,
    Color? activeBg,
    required VoidCallback onTap,
  }) {
    final themeColors = AppThemeColors.of(context);
    final accent = activeColor ?? const Color(0xFFF43F5E);
    final borderColor = isSelected
        ? accent.withValues(alpha: 0.90)
        : themeColors.inputBorder.withValues(alpha: isDark ? 0.65 : 0.85);
    final gradColors = isSelected
        ? [
            accent.withValues(alpha: isDark ? 0.42 : 0.22),
            (activeBg ?? accent).withValues(alpha: isDark ? 0.26 : 0.14),
          ]
        : [
            themeColors.inputBg,
            themeColors.cardBg.withValues(alpha: isDark ? 0.72 : 0.84),
          ];

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: label != null ? 58 : 44,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradColors,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: borderColor,
              width: isSelected ? 1.6 : 1.15,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: isDark ? 0.34 : 0.22),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    )
                  ]
                : [
                    BoxShadow(
                      color: isDark
                          ? Colors.black.withValues(alpha: 0.16)
                          : const Color(0xFF6366F1).withValues(alpha: 0.04),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                emoji,
                style: TextStyle(fontSize: label != null ? 18 : 20),
              ),
              if (label != null) ...[
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected
                        ? (isDark ? Colors.white : accent)
                        : themeColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFieldLabel(String label, {Color? color, bool isOtherSelected = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: color,
            letterSpacing: 0.5,
          ),
          children: [
            if (isOtherSelected)
              TextSpan(
                text: ' (other)',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.normal,
                  color: color,
                  letterSpacing: 0.2,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openBulkEditAllInForm() async {
    final isMultiEdit = _multiEditTransactions.length > 1;
    final count = isMultiEdit ? _multiEditTransactions.length : _draftTransactions.length;
    if (count <= 1) return;

    final hasMultiModes = isMultiEdit
        ? _multiEditTransactions.any(transactionHasMultiplePaymentModes)
        : _draftTransactions.any((d) => d.charges > 0);
    final values = await BulkEditTransactionsDialog.show(
      context,
      itemCount: count,
      itemLabel: isMultiEdit ? 'logs' : 'drafts',
      hasMultiplePaymentModes: hasMultiModes,
    );
    if (values == null || !values.hasAnyChange || !mounted) return;

    if (isMultiEdit) {
      for (int i = 0; i < _multiEditTransactions.length; i++) {
        final updated = applyBulkEditToTransaction(_multiEditTransactions[i], values);
        _multiEditTransactions[i] = updated;
        await _storage.saveTransaction(updated);
      }
      if (!mounted) return;
      _loadTransactionForEditing(
        _multiEditTransactions[_currentMultiEditIndex],
        showSnackbar: false,
      );
    } else {
      for (int i = 0; i < _draftTransactions.length; i++) {
        final d = _draftTransactions[i];
        _draftTransactions[i] = ParsedTransactionDraft(
          date: d.date,
          referenceId: d.referenceId,
          narration: d.narration,
          flow: values.flow ?? d.flow,
          purpose: values.purpose ?? d.purpose,
          spentFor: values.spentFor ?? d.spentFor,
          paymentType: values.paymentType ?? d.paymentType,
          account: values.account ?? d.account,
          amount: d.amount,
          charges: d.charges,
          invoice: d.invoice,
          app: d.app,
          rawId: d.rawId,
        );
      }
      if (!mounted) return;
      await _applyDraft(_draftTransactions[_currentDraftIndex]);
    }

    if (mounted) {
      TopIslandToast.show(
        context,
        message: 'Updated $count ${isMultiEdit ? 'logs' : 'drafts'}!',
        backgroundColor: const Color(0xFF10B981),
        icon: Icons.check_circle_rounded,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const GlassBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = theme.extension<AppThemeColors>() ?? (isDark ? AppThemeColors.dark : AppThemeColors.light);

    final inputBg = colors.inputBg;
    final inputBorder = colors.inputBorder;
    final textPrimary = colors.textPrimary;
    final textSecondary = colors.textSecondary;
    final purpleAccent = colors.purpleAccent;
    const coralAccent = Color(0xFFFF5C38);
    const cyanAccent = Color(0xFF00D2B4);

    final isOtherPurpose = _selectedPurpose == 'Other';
    final isOtherSpentFor = _selectedSpentFor == 'Other';

    double splitSum = 0.0;
    for (final r in _splitRecipients) {
      splitSum += r.amount;
    }
    final double splitDiff = (_totalAmount - splitSum).abs();
    final double transferDiff = (_totalFromAmount - _totalToAmount).abs();

    final isKeyboardOpen = MediaQuery.of(context).viewInsets.bottom > 80;
    final nowDate = DateTime.now();
    final endOfToday = DateTime(nowDate.year, nowDate.month, nowDate.day, 23, 59, 59);
    final dueRecurringCount = _recurringTransactions
        .where((r) => !r.isPaused && !r.nextDueDate.isAfter(endOfToday))
        .length;
    final dueBillsCount = _liveBalancesSummary?.totalDueBillsCount ?? 0;
    final totalDueCount = dueRecurringCount + dueBillsCount;

    return GlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            SafeArea(
              child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  children: [
                    // 1. Floating App Command Header (over Aurora Mesh)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                      child: Row(
                        children: [
                          ValueListenableBuilder<GoogleUserProfile?>(
                            valueListenable: GoogleAuthService.instance.currentUserNotifier,
                            builder: (context, gUser, _) {
                              return InkWell(
                                onTap: _showGoogleAccountSheet,
                                borderRadius: BorderRadius.circular(20),
                                child: Container(
                                  height: 36,
                                  padding: const EdgeInsets.only(left: 3, right: 10),
                                  decoration: BoxDecoration(
                                    color: colors.inputBg,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: gUser != null
                                          ? const Color(0xFF10B981).withValues(alpha: 0.65)
                                          : colors.inputBorder,
                                      width: 1.2,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 28,
                                        height: 28,
                                        decoration: const BoxDecoration(shape: BoxShape.circle),
                                        clipBehavior: Clip.antiAlias,
                                        child: gUser?.photoBytes != null
                                            ? Image.memory(
                                                gUser!.photoBytes!,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) => _buildGoogleFallbackAvatar(gUser),
                                              )
                                            : (gUser?.photoUrl != null
                                                ? Image.network(
                                                    gUser!.photoUrl!,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, _, _) => _buildGoogleFallbackAvatar(gUser),
                                                  )
                                                : (gUser != null
                                                    ? _buildGoogleFallbackAvatar(gUser)
                                                    : const Center(
                                                        child: Text(
                                                          'G',
                                                          style: TextStyle(
                                                            fontWeight: FontWeight.bold,
                                                            fontSize: 15,
                                                            color: Color(0xFF4285F4),
                                                          ),
                                                        ),
                                                      ))),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: gUser != null ? const Color(0xFF10B981) : colors.textSecondary,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          Expanded(
                            child: Center(
                              child: GradientText(
                                'Smart Entry',
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: isDark
                                      ? [colors.purpleAccent, colors.secondaryGradStart]
                                      : [colors.purpleAccent, colors.primaryGradEnd],
                                ),
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.2,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: DueNotificationsBellButton(
                              onPayBill: (bill) {
                                setState(() {
                                  _isSelfTransferMode = true;
                                  _isSplitModeEnabled = false;
                                  _flow = 'Transfer';
                                  _selectedPurpose = 'Self Transfer';
                                  _narrationController.text = 'Cleared Card Bill';
                                  _userEditedToAmount = true;

                                  if (_breakdowns.isEmpty) {
                                    _breakdowns.add(PaymentBreakdown(amount: bill.remainingDue));
                                  } else {
                                    _breakdowns[0].amount = bill.remainingDue;
                                  }

                                  _toBreakdowns.clear();
                                  _toBreakdowns.add(
                                    PaymentBreakdown(
                                      paymentType: 'Credit',
                                      account: bill.cardName,
                                      amount: bill.remainingDue,
                                    ),
                                  );
                                });
                                TopIslandToast.show(
                                  context,
                                  message: 'Pre-filled Self Transfer to pay bill for ${bill.cardName}',
                                  backgroundColor: const Color(0xFF0F766E),
                                  icon: Icons.flash_on_rounded,
                                );
                              },
                              onLoadRecurring: (r, isEdit) => _loadRecurringIntoForm(r, isEdit: isEdit),
                            ),
                          ),
                          ThemeToggleRotatingButton(
                            isDark: isDark,
                            onToggle: () => StorageService.instance.toggleDarkMode(),
                          ),
                        ],
                      ),
                    ),

                    // 2. Scrollable Multi-Card Bento Workspace
                    Expanded(
                      child: RefreshIndicator(
                        color: coralAccent,
                        backgroundColor: isDark ? const Color(0xFF1B2042) : Colors.white,
                        onRefresh: () async {
                          setState(() {
                            _resetEntireForm();
                            _draftTransactions.clear();
                            _currentDraftIndex = 0;
                          });
                          if (mounted) {
                            TopIslandToast.showSnack(context, 
                              SnackBar(
                                content: const Text(
                                  'Form cleared',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                  textAlign: TextAlign.center,
                                ),
                                backgroundColor: isDark ? const Color(0xFF2C3360) : const Color(0xFF64748B),
                                behavior: SnackBarBehavior.floating,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                duration: const Duration(seconds: 1),
                              ),
                            );
                          }
                        },
                        child: Form(
                          key: _formKey,
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                            children: [
                              // BENTO CARD 1: Tap to Auto-Fill & Labeled 5-Mode Quick Strip
                              GlassContainer(
                                padding: const EdgeInsets.all(14),
                                borderRadius: BorderRadius.circular(24),
                                blurSigma: 20,
                                gradientColors: isDark
                                    ? [
                                        colors.heroGradStart.withValues(alpha: 0.42),
                                        colors.glassSurfaceBottom,
                                      ]
                                    : [
                                        const Color(0xECFFFFFF),
                                        const Color(0xDEFFF4EE),
                                      ],
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    // Labeled 5-Mode Quick Strip (Top large Auto-Fill banner removed - Item #2)
                                    Row(
                                      children: [
                                        Expanded(
                                          child: InkWell(
                                            onTap: _handleAutoFill,
                                            onLongPress: _openSmsAutoFillDialog,
                                            borderRadius: BorderRadius.circular(14),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                                              decoration: BoxDecoration(
                                                color: isDark
                                                    ? const Color(0xFF2B1F4D)
                                                    : const Color(0xFFF5F3FF),
                                                borderRadius: BorderRadius.circular(14),
                                                border: Border.all(
                                                  color: colors.purpleAccent.withValues(alpha: 0.35),
                                                  width: 1.1,
                                                ),
                                              ),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.assignment_returned_outlined,
                                                    size: 19,
                                                    color: colors.purpleAccent,
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    'Auto-Fill',
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: isDark ? Colors.white : const Color(0xFF4C1D95),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        _buildModeCard(
                                          emoji: '🧾',
                                          label: 'Scan',
                                          isSelected: false,
                                          isDark: isDark,
                                          onTap: () {
                                            Navigator.of(context).push(
                                              MaterialPageRoute(
                                                settings: const RouteSettings(name: 'Invoices'),
                                                builder: (_) => const InvoiceManagerScreen(),
                                              ),
                                            );
                                          },
                                        ),
                                        const SizedBox(width: 6),
                                        _buildModeCard(
                                          emoji: '⌛',
                                          label: 'Recur',
                                          isSelected: _isRecurrenceMode,
                                          isDark: isDark,
                                          activeColor: const Color(0xFFF59E0B),
                                          activeBg: isDark ? const Color(0xFF382914) : const Color(0xFFFEF3C7),
                                          onTap: () {
                                            setState(() {
                                              _isRecurrenceMode = !_isRecurrenceMode;
                                              if (_isRecurrenceMode) {
                                                _editingRecurringId = null;
                                              }
                                            });
                                            TopIslandToast.showSnack(context, 
                                              SnackBar(
                                                content: Text(_isRecurrenceMode ? 'Recurrence mode enabled (⏳)' : 'Recurrence mode disabled', textAlign: TextAlign.center),
                                                behavior: SnackBarBehavior.floating,
                                                duration: const Duration(milliseconds: 900),
                                              ),
                                            );
                                          },
                                        ),
                                        const SizedBox(width: 6),
                                        _buildModeCard(
                                          emoji: '💸',
                                          label: 'Split',
                                          isSelected: _isSplitModeEnabled,
                                          isDark: isDark,
                                          activeColor: const Color(0xFFF43F5E),
                                          activeBg: isDark ? const Color(0xFF381A2D) : const Color(0xFFFFF1F2),
                                          onTap: () => _toggleDedicatedSplitMode(!_isSplitModeEnabled),
                                        ),
                                        const SizedBox(width: 6),
                                        _buildModeCard(
                                          emoji: '🏦',
                                          label: 'Self',
                                          isSelected: _isSelfTransferMode,
                                          isDark: isDark,
                                          activeColor: const Color(0xFFA78BFA),
                                          activeBg: isDark ? const Color(0xFF231C48) : const Color(0xFFF5F3FF),
                                          onTap: () => _toggleSelfTransferMode(!_isSelfTransferMode),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),

                            // Template Editing Banner
                            if (_editingTemplateId != null) ...[
                              Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF0FDF4),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: const Color(0xFF22C55E).withValues(alpha: 0.6),
                                    width: 1.2,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.edit_note_rounded, color: Color(0xFF16A34A), size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Editing Template: $_editingTemplateName',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close, size: 18),
                                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(),
                                      tooltip: 'Cancel template edit',
                                      onPressed: () {
                                        setState(() {
                                          _editingTemplateId = null;
                                          _editingTemplateName = null;
                                        });
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // Recurrence Frequency Dropdown (Visible when ⏳ is active)
                            if (_isRecurrenceMode) ...[
                              Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF262C54) : const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.5) : const Color(0xFFFCD34D),
                                    width: 1.2,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: _buildFieldLabel('⏳ RECURRENCE FREQUENCY', color: isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309)),
                                        ),
                                        if (_recurrenceFrequency == 'Custom')
                                          InkWell(
                                            onTap: _showCustomRecurrenceDialog,
                                            borderRadius: BorderRadius.circular(6),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                (_customMonths != null || _customDays != null)
                                                    ? '${_customMonths ?? 0}m, ${_customDays ?? 0}d ✏️'
                                                    : 'Set interval ✏️',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      height: 44,
                                      child: PopupSelectField(
                                        key: ValueKey('freq_${_recurrenceFrequency}_${_customMonths}_$_customDays'),
                                        label: 'Frequency',
                                        placeholder: 'Select Frequency',
                                        items: const ['Month', 'Quarterly', 'Half-Yearly', 'Yearly', 'Custom'],
                                        selectedValue: _recurrenceFrequency == 'Custom' &&
                                                (_customMonths != null || _customDays != null)
                                            ? 'Custom (${_customMonths ?? 0} months, ${_customDays ?? 0} days)'
                                            : _recurrenceFrequency,
                                        onSelected: (val) {
                                          final normalized = val.startsWith('Custom') ? 'Custom' : val;
                                          setState(() => _recurrenceFrequency = normalized);
                                          if (normalized == 'Custom') {
                                            _showCustomRecurrenceDialog();
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // BENTO CARD 2: Timing, Narration & Classification
                            GlassContainer(
                              padding: const EdgeInsets.all(14),
                              borderRadius: BorderRadius.circular(22),
                              blurSigma: 18,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                            // 4. 📅 DATE & 🔖 REFERENCE Row
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _buildFieldLabel('📅 DATE', color: textSecondary),
                                      SizedBox(
                                        height: 46,
                                        child: InkWell(
                                          onTap: _pickDate,
                                          borderRadius: BorderRadius.circular(12),
                                          child: InputDecorator(
                                            decoration: InputDecoration(
                                              isDense: true,
                                              constraints: const BoxConstraints(minHeight: 46, maxHeight: 46),
                                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                              filled: true,
                                              fillColor: inputBg,
                                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                              enabledBorder: OutlineInputBorder(
                                                borderRadius: BorderRadius.circular(12),
                                                borderSide: BorderSide(color: inputBorder, width: 1.2),
                                              ),
                                            ),
                                            child: Text(
                                              FinanceTransaction.formatDate(_selectedDate),
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: textPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 6,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _buildFieldLabel('🔖 REFERENCE', color: textSecondary),
                                      SizedBox(
                                        height: 46,
                                        child: TextFormField(
                                          controller: _referenceIdController,
                                          focusNode: _referenceIdFocusNode,
                                          readOnly: !_isReferenceIdEditable,
                                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: textPrimary),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            constraints: const BoxConstraints(minHeight: 46, maxHeight: 46),
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                            filled: true,
                                            fillColor: inputBg,
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                            enabledBorder: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              borderSide: BorderSide(
                                                color: _isReferenceIdEditable ? cyanAccent : inputBorder,
                                                width: 1.2,
                                              ),
                                            ),
                                            suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 26, maxWidth: 26, maxHeight: 26),
                                            suffixIcon: IconButton(
                                              icon: Icon(
                                                _isReferenceIdEditable ? Icons.check_rounded : Icons.edit_rounded,
                                                size: 16,
                                                color: _isReferenceIdEditable ? const Color(0xFF10B981) : cyanAccent,
                                              ),
                                              tooltip: _isReferenceIdEditable ? 'Lock Reference ID' : 'Edit Reference ID',
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                              onPressed: () {
                                                setState(() => _isReferenceIdEditable = !_isReferenceIdEditable);
                                                if (_isReferenceIdEditable) {
                                                  Future.microtask(() => _referenceIdFocusNode.requestFocus());
                                                }
                                              },
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // 5. 📝 DESCRIPTION Row
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildFieldLabel('📝 DESCRIPTION', color: textSecondary),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 46,
                                        child: TextFormField(
                                          controller: _narrationController,
                                          maxLines: 1,
                                          enableInteractiveSelection: true,
                                          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
                                          onChanged: (val) {
                                            _suppressTemplateSuggestions = false;
                                            _onNarrationChanged();
                                          },
                                          style: TextStyle(fontSize: 13, color: textPrimary),
                                          decoration: InputDecoration(
                                            hintText: 'Enter description',
                                            hintStyle: TextStyle(
                                              fontSize: 12,
                                              color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                                            ),
                                            isDense: true,
                                            constraints: const BoxConstraints(minHeight: 46, maxHeight: 46),
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                            filled: true,
                                            fillColor: inputBg,
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                            enabledBorder: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              borderSide: BorderSide(color: inputBorder, width: 1.2),
                                            ),
                                            focusedBorder: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                              borderSide: BorderSide(color: isDark ? purpleAccent : cyanAccent, width: 1.8),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),

                            // Live Template & Recurring Suggestions List while typing narration
                            if (_matchingTemplates.isNotEmpty || _matchingRecurrings.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF142030) : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: cyanAccent.withValues(alpha: 0.4)),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(12, 6, 6, 4),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.auto_awesome_rounded, size: 14, color: cyanAccent),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Suggestions (${_matchingTemplates.length + _matchingRecurrings.length})',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: cyanAccent,
                                            ),
                                          ),
                                          const Spacer(),
                                          InkWell(
                                            borderRadius: BorderRadius.circular(12),
                                            onTap: () => setState(() {
                                              _matchingTemplates = [];
                                              _matchingRecurrings = [];
                                            }),
                                            child: const Padding(
                                              padding: EdgeInsets.all(4),
                                              child: Icon(Icons.close_rounded, size: 15, color: Colors.grey),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxHeight: 176),
                                      child: ListView(
                                        shrinkWrap: true,
                                        padding: EdgeInsets.zero,
                                        children: [
                                          ..._matchingTemplates.map((t) {
                                            return InkWell(
                                              onTap: () => _applyTemplate(t),
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: cyanAccent.withValues(alpha: 0.14),
                                                        borderRadius: BorderRadius.circular(6),
                                                      ),
                                                      child: const Text(
                                                        'TEMPLATE',
                                                        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: cyanAccent),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            t.name,
                                                            style: TextStyle(
                                                              fontSize: 12.5,
                                                              fontWeight: FontWeight.w700,
                                                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                                                            ),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                          ),
                                                          if (t.narration.isNotEmpty || t.purpose.isNotEmpty)
                                                            Text(
                                                              '${t.narration.isNotEmpty ? t.narration : t.purpose} • ${t.flow}',
                                                              style: TextStyle(fontSize: 10.5, color: textSecondary),
                                                              maxLines: 1,
                                                              overflow: TextOverflow.ellipsis,
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                    if (t.totalAmount > 0)
                                                      Text(
                                                        '₹${IndianCurrency.formatSmart(t.totalAmount)}',
                                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cyanAccent),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          }),
                                          ..._matchingRecurrings.map((r) {
                                            return InkWell(
                                              onTap: () => _loadRecurringIntoForm(r, isEdit: false),
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFF6366F1).withValues(alpha: 0.14),
                                                        borderRadius: BorderRadius.circular(6),
                                                      ),
                                                      child: const Text(
                                                        'RECURRING',
                                                        style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Color(0xFF6366F1)),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            r.narration.isNotEmpty ? r.narration : r.purpose,
                                                            style: TextStyle(
                                                              fontSize: 12.5,
                                                              fontWeight: FontWeight.w700,
                                                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                                                            ),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                          ),
                                                          Text(
                                                            '${r.frequency} • ${r.flow}${r.purpose.isNotEmpty ? ' • ${r.purpose}' : ''}',
                                                            style: TextStyle(fontSize: 10.5, color: textSecondary),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    if (r.totalAmount > 0)
                                                      Text(
                                                        '₹${IndianCurrency.formatSmart(r.totalAmount)}',
                                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF6366F1)),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          }),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),

                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            // 6. Conditional Section: Self Transfer vs Normal / Split Mode
                            if (_isSelfTransferMode) ...[
                            // BENTO CARD 3 (Transfer Mode): Visual Source -> Destination Card
                            GlassContainer(
                              padding: const EdgeInsets.all(14),
                              borderRadius: BorderRadius.circular(22),
                              blurSigma: 18,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                              // 🏦 FROM (SOURCES)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _buildFieldLabel('🏦 FROM (SOURCES)', color: coralAccent),
                                  InkWell(
                                    onTap: _addPaymentMode,
                                    borderRadius: BorderRadius.circular(14),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: coralAccent,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: const Text(
                                        '+ Add',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_breakdowns.length > 1)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 2, right: 4),
                                    child: Text(
                                      '← Swipe to delete',
                                      style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              ..._breakdowns.asMap().entries.map((entry) {
                                final index = entry.key;
                                final breakdown = entry.value;
                                final accountsForThisType = breakdown.paymentType != null
                                    ? _storage.getAccountsForType(breakdown.paymentType!, _categoryAccounts)
                                    : <String>[];
                                if (breakdown.account != null && breakdown.account!.isNotEmpty && !accountsForThisType.contains(breakdown.account)) {
                                  accountsForThisType.insert(0, breakdown.account!);
                                }
                                return PaymentBreakdownCard(
                                  key: ValueKey('from_${breakdown.id}'),
                                  index: index,
                                  breakdown: breakdown,
                                  availableAccounts: accountsForThisType,
                                  isOnlyMode: _breakdowns.length <= 1,
                                  onChanged: () {
                                    _syncFromAmountToToAmountIfClearedCardBill();
                                    setState(() {});
                                  },
                                  onDelete: () => _removePaymentMode(index),
                                );
                              }),

                              // Visual Transfer Bridge Connector
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                child: Row(
                                  children: [
                                    Expanded(child: Divider(color: colors.inputBorder)),
                                    Container(
                                      margin: const EdgeInsets.symmetric(horizontal: 10),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        gradient: colors.heroGradient,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.south_rounded, size: 13, color: Colors.white),
                                          SizedBox(width: 4),
                                          Text(
                                            'Transfer To',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Expanded(child: Divider(color: colors.inputBorder)),
                                  ],
                                ),
                              ),

                              // 🏦 TO (DESTINATIONS)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _buildFieldLabel('🏦 TO (DESTINATIONS)', color: cyanAccent),
                                  InkWell(
                                    onTap: _addToPaymentMode,
                                    borderRadius: BorderRadius.circular(14),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: coralAccent,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: const Text(
                                        '+ Add',
                                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_toBreakdowns.length > 1)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 2, right: 4),
                                    child: Text(
                                      '← Swipe to delete',
                                      style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              ..._toBreakdowns.asMap().entries.map((entry) {
                                final index = entry.key;
                                final breakdown = entry.value;
                                final accountsForThisType = breakdown.paymentType != null
                                    ? _storage.getAccountsForType(breakdown.paymentType!, _categoryAccounts)
                                    : <String>[];
                                if (breakdown.account != null && breakdown.account!.isNotEmpty && !accountsForThisType.contains(breakdown.account)) {
                                  accountsForThisType.insert(0, breakdown.account!);
                                }
                                return PaymentBreakdownCard(
                                  key: ValueKey('to_${breakdown.id}'),
                                  index: index,
                                  breakdown: breakdown,
                                  availableAccounts: accountsForThisType,
                                  isOnlyMode: _toBreakdowns.length <= 1,
                                  onChanged: () {
                                    if (breakdown.amount > 0 && (breakdown.amount - _totalFromAmount).abs() > 0.01) {
                                      _userEditedToAmount = true;
                                    }
                                    setState(() {});
                                  },
                                  onDelete: () => _removeToPaymentMode(index),
                                );
                              }),
                              const SizedBox(height: 14),

                              // ⚖️ BALANCE SUMMARY
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF1B2042) : Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: isDark ? const Color(0xFF262C54) : const Color(0xFFF1E5DC), width: 1.2),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildFieldLabel('⚖️ BALANCE SUMMARY', color: coralAccent),
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('Total Out:', style: TextStyle(fontSize: 12, color: textSecondary)),
                                        Text('₹${IndianCurrency.format(_totalFromAmount)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('Total In:', style: TextStyle(fontSize: 12, color: textSecondary)),
                                        Text('₹${IndianCurrency.format(_totalToAmount)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('Difference:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: textPrimary)),
                                        Text('₹${IndianCurrency.format(transferDiff)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: cyanAccent)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                                ],
                              ),
                            ),
                            ] else ...[
                              // BENTO CARD 3A: Classification (Flow, Invoice, Purpose, Spent For)
                              GlassContainer(
                                padding: const EdgeInsets.all(14),
                                borderRadius: BorderRadius.circular(22),
                                blurSigma: 18,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                              // 💧 FLOW & 🧾 INVOICE (OPT)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _buildFieldLabel('💧 FLOW', color: textSecondary),
                                        SizedBox(
                                          height: 44,
                                          child: PopupSelectField(
                                            key: ValueKey('flow_$_flow'),
                                            label: 'Flow',
                                            placeholder: 'Select',
                                            items: const ['Withdraw', 'Deposit'],
                                            selectedValue: _flow,
                                            validator: (val) => (val == null || val.isEmpty) ? 'Select Flow' : null,
                                            onSelected: _onFlowSelected,
                                            onCleared: () => setState(() => _flow = null),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 5,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _buildFieldLabel('🧾 INVOICE (OPT)', color: textSecondary),
                                        SizedBox(
                                          height: 46,
                                          child: InkWell(
                                            onTap: _showInvoicePickerBottomSheet,
                                            borderRadius: BorderRadius.circular(12),
                                            child: Container(
                                              height: 46,
                                              padding: const EdgeInsets.symmetric(horizontal: 12),
                                              decoration: BoxDecoration(
                                                color: isDark ? const Color(0xFF1B2042) : Colors.white,
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(
                                                  color: isDark ? const Color(0xFF2C3360) : const Color(0xFFCBD5E1),
                                                  width: 1.2,
                                                ),
                                              ),
                                              child: Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      _invoiceController.text.isNotEmpty ? _invoiceController.text : 'Select invoice',
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 13.5,
                                                        fontWeight: _invoiceController.text.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                                                        color: _invoiceController.text.isNotEmpty
                                                            ? (isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B))
                                                            : (isDark ? const Color(0xFF8E9AC2) : const Color(0xFF94A3B8)),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Icon(
                                                    Icons.arrow_drop_down,
                                                    size: 20,
                                                    color: isDark ? const Color(0xFF818CF8) : const Color(0xFF64748B),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // 🎯 PURPOSE & 👤 SPENT FOR in Same Row (Items #3 & #4)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _buildFieldLabel(
                                          '🎯 PURPOSE',
                                          color: textSecondary,
                                          isOtherSelected: isOtherPurpose,
                                        ),
                                        SizedBox(
                                          height: 46,
                                          child: PopupSelectField(
                                            key: ValueKey('purpose_${_selectedPurpose}_${_customPurposeController.text}_${_flow}_$_isSplitModeEnabled'),
                                            label: 'Purpose',
                                            placeholder: 'Select',
                                            items: _purposes,
                                            selectedValue: (_selectedPurpose == 'Other' && _customPurposeController.text.trim().isNotEmpty)
                                                ? _customPurposeController.text.trim()
                                                : _selectedPurpose,
                                            enableSearch: true,
                                            validator: (val) => (val == null || val.isEmpty) ? 'Select Purpose' : null,
                                            onSelected: (val) async {
                                              if (val == 'Other') {
                                                final custom = await showOtherInputDialog(
                                                  context,
                                                  title: 'Custom Purpose',
                                                  initialValue: _customPurposeController.text,
                                                  hint: 'Enter purpose',
                                                  suggestions: _historicalPurposes,
                                                );
                                                if (!mounted) return;
                                                setState(() {
                                                  _selectedPurpose = 'Other';
                                                  if (custom != null) {
                                                    _customPurposeController.text = custom;
                                                  }
                                                });
                                              } else {
                                                setState(() {
                                                  _selectedPurpose = val;
                                                  _customPurposeController.clear();
                                                });
                                              }
                                            },
                                            onCleared: () => setState(() {
                                              _selectedPurpose = null;
                                              _customPurposeController.clear();
                                            }),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _buildFieldLabel(
                                          '👤 SPENT FOR',
                                          color: textSecondary,
                                          isOtherSelected: isOtherSpentFor,
                                        ),
                                        SizedBox(
                                          height: 46,
                                          child: PopupSelectField(
                                            key: ValueKey('spentFor_${_selectedSpentFor}_${_customSpentForController.text}_$_isSplitModeEnabled'),
                                            label: 'Spent For',
                                            placeholder: 'Select',
                                            items: _availableSpentFors,
                                            selectedValue: (_selectedSpentFor == 'Other' && _customSpentForController.text.trim().isNotEmpty)
                                                ? _customSpentForController.text.trim()
                                                : _selectedSpentFor,
                                            enableSearch: true,
                                            validator: (val) => (val == null || val.isEmpty) ? 'Select Spent For' : null,
                                            onSelected: _onSpentForSelected,
                                            onCleared: () => setState(() {
                                              _selectedSpentFor = null;
                                              _customSpentForController.clear();
                                            }),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            // BENTO CARD 3: Wallet & Payment Modes Studio
                            GlassContainer(
                              padding: const EdgeInsets.all(14),
                              borderRadius: BorderRadius.circular(22),
                              blurSigma: 18,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                              // 💳 PAYMENT BREAKDOWN Section
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _buildFieldLabel('💳 PAYMENT BREAKDOWN', color: textSecondary),
                                  InkWell(
                                    onTap: _addPaymentMode,
                                    borderRadius: BorderRadius.circular(14),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                      decoration: BoxDecoration(
                                        gradient: colors.secondaryGradient,
                                        borderRadius: BorderRadius.circular(14),
                                        boxShadow: [
                                          BoxShadow(
                                            color: colors.secondaryGradStart.withValues(alpha: 0.25),
                                            blurRadius: 8,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: const Text(
                                        '+ Add Mode',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_breakdowns.length > 1)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 2, right: 4),
                                    child: Text(
                                      '← Swipe to delete',
                                      style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              ..._breakdowns.asMap().entries.map((entry) {
                                final index = entry.key;
                                final breakdown = entry.value;
                                final accountsForThisType = breakdown.paymentType != null
                                    ? _storage.getAccountsForType(breakdown.paymentType!, _categoryAccounts)
                                    : <String>[];
                                if (breakdown.account != null && breakdown.account!.isNotEmpty && !accountsForThisType.contains(breakdown.account)) {
                                  accountsForThisType.insert(0, breakdown.account!);
                                }
                                return PaymentBreakdownCard(
                                  key: ValueKey('reg_${breakdown.id}'),
                                  index: index,
                                  breakdown: breakdown,
                                  availableAccounts: accountsForThisType,
                                  isOnlyMode: _breakdowns.length <= 1,
                                  customAccountSuggestions: _historicalAccounts,
                                  onChanged: () {
                                    setState(() {});
                                    if (_isSplitMode) {
                                      _splitEqually();
                                    }
                                  },
                                  onDelete: () => _removePaymentMode(index),
                                );
                              }),
                                ],
                              ),
                            ),

                            // 🏺 JARS Studio (Available in both Regular & Split Mode)
                            const SizedBox(height: 12),
                            _buildJarAllocationCard(isDark, textPrimary, textSecondary),

                              // 💸 SPLIT / LOAN Studio (Only visible when Split mode is enabled at top AND selected in Spent For)
                              if (_isSplitModeEnabled && _selectedSpentFor == 'Split') ...[
                                const SizedBox(height: 12),
                                GlassContainer(
                                  padding: const EdgeInsets.all(14),
                                  borderRadius: BorderRadius.circular(22),
                                  blurSigma: 18,
                                  borderColor: const Color(0xFFF43F5E).withValues(alpha: 0.30),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    _buildFieldLabel('💸 SPLIT / LOAN', color: textSecondary),
                                    Row(
                                      children: [
                                        InkWell(
                                          onTap: _toggleSplitType,
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: isDark ? const Color(0xFF142B30) : const Color(0xFFF0FDFA),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: cyanAccent, width: 1.2),
                                            ),
                                            child: Text(
                                              _splitType,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: cyanAccent,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        InkWell(
                                          onTap: _splitEqually,
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: isDark ? const Color(0xFF381A2D) : const Color(0xFFFFF1F2),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: coralAccent, width: 1.2),
                                            ),
                                            child: const Text(
                                              'Equal',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: coralAccent,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        InkWell(
                                          onTap: _onAddSplitPressed,
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            width: 28,
                                            height: 28,
                                            decoration: BoxDecoration(
                                              color: isDark ? const Color(0xFF1B2042) : const Color(0xFFF8FAFC),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: inputBorder, width: 1.2),
                                            ),
                                            child: Center(
                                              child: Icon(
                                                Icons.add,
                                                size: 18,
                                                color: textPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),

                                ..._splitRecipients.asMap().entries.map((entry) {
                                  final idx = entry.key;
                                  final recipient = entry.value;
                                  final isPersonal = recipient.isPersonal;

                                  final rowWidget = SizedBox(
                                    height: 46,
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 7,
                                          child: isPersonal
                                              ? Container(
                                                  height: 46,
                                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                                  decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      colors: isDark
                                                          ? [const Color(0xFF064E3B).withValues(alpha: 0.5), const Color(0xFF042F2E).withValues(alpha: 0.5)]
                                                          : [const Color(0xFFECFDF5), const Color(0xFFF0FDFA)],
                                                    ),
                                                    borderRadius: BorderRadius.circular(10),
                                                    border: Border.all(
                                                      color: isDark ? const Color(0xFF10B981) : const Color(0xFF059669),
                                                      width: 1.4,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      Container(
                                                        padding: const EdgeInsets.all(3),
                                                        decoration: BoxDecoration(
                                                          color: (isDark ? const Color(0xFF10B981) : const Color(0xFF059669)).withValues(alpha: 0.15),
                                                          shape: BoxShape.circle,
                                                        ),
                                                        child: const Icon(
                                                          Icons.person_pin_rounded,
                                                          size: 18,
                                                          color: Color(0xFF10B981),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                        child: Text(
                                                          'My Share (You)',
                                                          style: TextStyle(
                                                            fontSize: 13,
                                                            fontWeight: FontWeight.bold,
                                                            color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46),
                                                            letterSpacing: 0.2,
                                                          ),
                                                        ),
                                                      ),
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                        decoration: BoxDecoration(
                                                          color: (isDark ? const Color(0xFF10B981) : const Color(0xFF059669)).withValues(alpha: 0.18),
                                                          borderRadius: BorderRadius.circular(6),
                                                        ),
                                                        child: Text(
                                                          'Self',
                                                          style: TextStyle(
                                                            fontSize: 10,
                                                            fontWeight: FontWeight.w700,
                                                            color: isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                )
                                              : PopupSelectField(
                                                  key: ValueKey('split_rep_${recipient.id}_${recipient.name}'),
                                                  label: 'Spent For',
                                                  placeholder: 'Select Member',
                                                  items: _spentFors.where((s) => s != 'Split' && s != 'Self').toList(),
                                                  selectedValue: recipient.name,
                                                  onSelected: (val) async {
                                                    if (val == 'Other') {
                                                      final custom = await showOtherInputDialog(
                                                        context,
                                                        title: 'Custom Borrower / Person',
                                                        initialValue: recipient.name == 'Other' ? '' : recipient.name,
                                                        hint: 'Enter person name',
                                                        suggestions: _historicalSpentFors,
                                                        showContactPicker: true,
                                                      );
                                                      if (!mounted) return;
                                                      if (custom != null) {
                                                        setState(() {
                                                          recipient.name = custom;
                                                        });
                                                      }
                                                    } else {
                                                      setState(() {
                                                        recipient.name = val;
                                                      });
                                                    }
                                                  },
                                                  onCleared: () => setState(() => recipient.name = ''),
                                                ),
                                        ),
                                        const SizedBox(width: 6),
                                        SizedBox(
                                          width: 100,
                                          height: 46,
                                          child: InkWell(
                                            onTap: () => _openCalculatorForRecipient(idx),
                                            borderRadius: BorderRadius.circular(12),
                                            child: InputDecorator(
                                              decoration: InputDecoration(
                                                isDense: true,
                                                constraints: const BoxConstraints(minHeight: 46, maxHeight: 46),
                                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                                filled: true,
                                                fillColor: inputBg,
                                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                                enabledBorder: OutlineInputBorder(
                                                  borderRadius: BorderRadius.circular(12),
                                                  borderSide: BorderSide(color: inputBorder, width: 1.2),
                                                ),
                                              ),
                                              child: Text(
                                                _splitType == 'Percentage'
                                                    ? '${recipient.percentage.toStringAsFixed(1)}%'
                                                    : recipient.amount.toStringAsFixed(2),
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                  color: textPrimary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );

                                  return SwipeToDeleteWrapper(
                                    key: ValueKey('split_dismiss_${recipient.id}'),
                                    borderRadius: BorderRadius.circular(12),
                                    margin: const EdgeInsets.symmetric(vertical: 3),
                                    backgroundBorder: Border.all(color: inputBorder, width: 1.2),
                                    onDelete: () => _removeSplitRecipient(idx),
                                    child: rowWidget,
                                  );
                                }),
                                const SizedBox(height: 8),
                                // Event Tagging Selector + Quick Chips for Split Mode (Item #2a)
                                InkWell(
                                  onTap: _openEventTagPickerSheet,
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    height: 42,
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    decoration: BoxDecoration(
                                      color: inputBg,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: _eventTagController.text.trim().isNotEmpty
                                            ? const Color(0xFF8B5CF6)
                                            : inputBorder,
                                        width: 1.1,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.event_note_rounded, size: 17, color: Color(0xFF8B5CF6)),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _eventTagController.text.trim().isNotEmpty
                                                ? _eventTagController.text.trim()
                                                : 'Select or Create Event (optional)',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: _eventTagController.text.trim().isNotEmpty
                                                  ? FontWeight.w700
                                                  : FontWeight.normal,
                                              color: _eventTagController.text.trim().isNotEmpty
                                                  ? textPrimary
                                                  : textSecondary,
                                            ),
                                          ),
                                        ),
                                        Icon(Icons.arrow_drop_down_rounded, size: 20, color: textSecondary),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: _totalAmount > 0 ? (splitSum / _totalAmount).clamp(0.0, 1.0) : 0.0,
                                    minHeight: 6,
                                    backgroundColor: colors.inputBorder.withValues(alpha: 0.4),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      splitDiff <= 0.01 ? const Color(0xFF10B981) : coralAccent,
                                    ),
                                  ),
                                ),
                                    ],
                                  ),
                                ),
                              ],

                              if (_isSplitModeEnabled && _selectedSpentFor != 'Split') ...[
                                const SizedBox(height: 12),
                                GlassContainer(
                                  padding: const EdgeInsets.all(14),
                                  borderRadius: BorderRadius.circular(22),
                                  blurSigma: 18,
                                  borderColor: const Color(0xFF8B5CF6).withValues(alpha: 0.30),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      _buildFieldLabel('🏷️ SPLIT EVENT TAG', color: textSecondary),
                                      const SizedBox(height: 8),
                                      InkWell(
                                        onTap: _openEventTagPickerSheet,
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          height: 42,
                                          padding: const EdgeInsets.symmetric(horizontal: 10),
                                          decoration: BoxDecoration(
                                            color: inputBg,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: _eventTagController.text.trim().isNotEmpty
                                                  ? const Color(0xFF8B5CF6)
                                                  : inputBorder,
                                              width: 1.1,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              const Icon(Icons.event_note_rounded, size: 17, color: Color(0xFF8B5CF6)),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  _eventTagController.text.trim().isNotEmpty
                                                      ? _eventTagController.text.trim()
                                                      : 'Select or Create Event (optional)',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: _eventTagController.text.trim().isNotEmpty
                                                        ? FontWeight.w700
                                                        : FontWeight.normal,
                                                    color: _eventTagController.text.trim().isNotEmpty
                                                        ? textPrimary
                                                        : textSecondary,
                                                  ),
                                                ),
                                              ),
                                              Icon(Icons.arrow_drop_down_rounded, size: 20, color: textSecondary),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              const SizedBox(height: 12),

                              // TOTAL AMOUNT & DIFFERENCE Box
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: glassTileDecoration(
                                  context,
                                  borderRadius: BorderRadius.circular(14),
                                  borderColor: (_selectedSpentFor == 'Split' && splitDiff > 0.01)
                                      ? const Color(0xFFEF4444)
                                      : colors.purpleAccent.withValues(alpha: isDark ? 0.35 : 0.28),
                                  borderWidth: (_selectedSpentFor == 'Split' && splitDiff > 0.01) ? 1.5 : 1.2,
                                  gradientColors: isDark
                                      ? [
                                          colors.glassSurfaceTop,
                                          colors.heroGradStart.withValues(alpha: 0.16),
                                        ]
                                      : [
                                          Colors.white.withValues(alpha: 0.90),
                                          const Color(0xFFF3E8FF).withValues(alpha: 0.65),
                                        ],
                                ),
                                child: Column(
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        _buildFieldLabel('TOTAL AMOUNT:', color: textSecondary),
                                        Text(
                                          '₹${IndianCurrency.format(_totalAmount)}',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: isDark ? purpleAccent : coralAccent,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (_selectedSpentFor == 'Split') ...[
                                      const SizedBox(height: 6),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          _buildFieldLabel('DIFFERENCE:', color: textSecondary),
                                          Text(
                                            '₹${IndianCurrency.format(splitDiff)}',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                              color: splitDiff > 0.01 ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (splitDiff > 0.01) ...[
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            const Icon(Icons.error_outline_rounded, color: Color(0xFFEF4444), size: 14),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                'Split sum (₹${IndianCurrency.format(splitSum)}) does not match main total (₹${IndianCurrency.format(_totalAmount)})',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: Color(0xFFEF4444),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 14),

                            // Multi-transaction Draft / Multi-Edit Switcher
                            if (_multiEditTransactions.length > 1 || _draftTransactions.length > 1) ...[
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _multiEditTransactions.length > 1
                                        ? 'Editing ${_currentMultiEditIndex + 1} of ${_multiEditTransactions.length}'
                                        : 'Draft ${_currentDraftIndex + 1} of ${_draftTransactions.length}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: textPrimary,
                                    ),
                                  ),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: _openBulkEditAllInForm,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: purpleAccent.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: purpleAccent.withValues(alpha: 0.4)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.tune_rounded, size: 13, color: purpleAccent),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Bulk Edit All',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: purpleAccent,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  // ◀ Prev
                                  Expanded(
                                    child: InkWell(
                                      onTap: (_multiEditTransactions.length > 1 ? _currentMultiEditIndex > 0 : _currentDraftIndex > 0)
                                          ? () {
                                              setState(() {
                                                if (_multiEditTransactions.length > 1) {
                                                  _currentMultiEditIndex--;
                                                  _loadTransactionForEditing(_multiEditTransactions[_currentMultiEditIndex], showSnackbar: false);
                                                } else {
                                                  _currentDraftIndex--;
                                                  _applyDraft(_draftTransactions[_currentDraftIndex]);
                                                }
                                              });
                                            }
                                          : null,
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF102830) : const Color(0xFFF0FDFA),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: (_multiEditTransactions.length > 1 ? _currentMultiEditIndex > 0 : _currentDraftIndex > 0)
                                                ? cyanAccent
                                                : cyanAccent.withValues(alpha: 0.3),
                                            width: 1.2,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          '◀ Prev',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color: (_multiEditTransactions.length > 1 ? _currentMultiEditIndex > 0 : _currentDraftIndex > 0)
                                                ? cyanAccent
                                                : cyanAccent.withValues(alpha: 0.3),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),

                                  // 🗑️ Remove
                                  Expanded(
                                    child: InkWell(
                                      onTap: () {
                                        setState(() {
                                          if (_multiEditTransactions.length > 1) {
                                            _multiEditTransactions.removeAt(_currentMultiEditIndex);
                                            if (_multiEditTransactions.isEmpty) {
                                              _resetEntireForm();
                                            } else {
                                              if (_currentMultiEditIndex >= _multiEditTransactions.length) {
                                                _currentMultiEditIndex = _multiEditTransactions.length - 1;
                                              }
                                              _loadTransactionForEditing(_multiEditTransactions[_currentMultiEditIndex], showSnackbar: false);
                                            }
                                          } else {
                                            _draftTransactions.removeAt(_currentDraftIndex);
                                            if (_draftTransactions.isEmpty) {
                                              _resetEntireForm();
                                            } else {
                                              if (_currentDraftIndex >= _draftTransactions.length) {
                                                _currentDraftIndex = _draftTransactions.length - 1;
                                              }
                                              _applyDraft(_draftTransactions[_currentDraftIndex]);
                                            }
                                          }
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF2A1620) : const Color(0xFFFFF1F2),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: coralAccent,
                                            width: 1.2,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text('🗑️', style: TextStyle(fontSize: 13)),
                                            SizedBox(width: 4),
                                            Text(
                                              'Remove',
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: coralAccent,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),

                                  // Next ▶
                                  Expanded(
                                    child: InkWell(
                                      onTap: (_multiEditTransactions.length > 1
                                              ? _currentMultiEditIndex < _multiEditTransactions.length - 1
                                              : _currentDraftIndex < _draftTransactions.length - 1)
                                          ? () {
                                              setState(() {
                                                if (_multiEditTransactions.length > 1) {
                                                  _currentMultiEditIndex++;
                                                  _loadTransactionForEditing(_multiEditTransactions[_currentMultiEditIndex], showSnackbar: false);
                                                } else {
                                                  _currentDraftIndex++;
                                                  _applyDraft(_draftTransactions[_currentDraftIndex]);
                                                }
                                              });
                                            }
                                          : null,
                                      borderRadius: BorderRadius.circular(12),
                                      child: Container(
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF102830) : const Color(0xFFF0FDFA),
                                          borderRadius: BorderRadius.circular(12),
                                          border: Border.all(
                                            color: (_multiEditTransactions.length > 1
                                                    ? _currentMultiEditIndex < _multiEditTransactions.length - 1
                                                    : _currentDraftIndex < _draftTransactions.length - 1)
                                                ? cyanAccent
                                                : cyanAccent.withValues(alpha: 0.3),
                                            width: 1.2,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          'Next ▶',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color: (_multiEditTransactions.length > 1
                                                    ? _currentMultiEditIndex < _multiEditTransactions.length - 1
                                                    : _currentDraftIndex < _draftTransactions.length - 1)
                                                ? cyanAccent
                                                : cyanAccent.withValues(alpha: 0.3),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                            ],

                            if (!_isSelfTransferMode) ...[
                              GlassContainer(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                borderRadius: BorderRadius.circular(16),
                                child: Row(
                                  children: [
                                    Icon(
                                      _excludeFromMonthly
                                          ? Icons.event_busy_rounded
                                          : Icons.calendar_month_rounded,
                                      size: 20,
                                      color: _excludeFromMonthly
                                          ? Colors.orange.shade600
                                          : colors.primaryGradStart,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Log to Monthly Sheet',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: colors.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            _excludeFromMonthly
                                                ? 'Excluded from Monthly Transaction sheet (Full Statement only)'
                                                : 'Included in Full Statement & Monthly Transaction',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: colors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Switch.adaptive(
                                      value: !_excludeFromMonthly,
                                      activeThumbColor: colors.primaryGradStart,
                                      onChanged: (val) => setState(() => _excludeFromMonthly = !val),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],

                            ],
                          ),
                        ),
                      ),
                    ),

                    // 3. Docked Frosted Action Capsule (Always reachable with 1 thumb)
                    if (!isKeyboardOpen)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          12,
                          4,
                          12,
                          widget.bottomContentPadding > 0 ? widget.bottomContentPadding - 8 : 10,
                        ),
                        child: GlassContainer(
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                          borderRadius: BorderRadius.circular(22),
                          blurSigma: 20,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: GlassGradientButton(
                                      height: 44,
                                      borderRadius: BorderRadius.circular(14),
                                      colors: [colors.primaryGradStart, colors.primaryGradEnd],
                                      onPressed: _saveTransaction,
                                      child: const Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          SaveThemeEmoji(size: 19),
                                          SizedBox(width: 8),
                                          Text(
                                            'Save',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 4,
                                    child: Container(
                                      height: 44,
                                      decoration: glassTileDecoration(
                                        context,
                                        borderRadius: BorderRadius.circular(14),
                                        borderColor: colors.secondaryGradStart.withValues(alpha: 0.45),
                                        gradientColors: isDark
                                            ? [
                                                colors.secondaryGradStart.withValues(alpha: 0.20),
                                                colors.secondaryGradEnd.withValues(alpha: 0.12),
                                              ]
                                            : [
                                                const Color(0xFFECFEFF).withValues(alpha: 0.90),
                                                const Color(0xFFF0FDF4).withValues(alpha: 0.85),
                                              ],
                                      ),
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(14),
                                          onTap: _repeatLastTransaction,
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              RepeatThemeEmoji(
                                                size: 17,
                                                color: colors.secondaryGradStart,
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                'Repeat',
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Container(
                                height: 34,
                                width: double.infinity,
                                decoration: glassTileDecoration(
                                  context,
                                  borderRadius: BorderRadius.circular(12),
                                  borderColor: colors.purpleAccent.withValues(alpha: 0.35),
                                  gradientColors: isDark
                                      ? [
                                          colors.purpleAccent.withValues(alpha: 0.18),
                                          colors.primaryGradEnd.withValues(alpha: 0.10),
                                        ]
                                      : [
                                          const Color(0xFFF5F3FF).withValues(alpha: 0.92),
                                          const Color(0xFFFCE7F3).withValues(alpha: 0.80),
                                        ],
                                ),
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: _showSaveAsTemplateDialog,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(_editingTemplateId != null ? '💾' : '⭐', style: const TextStyle(fontSize: 13)),
                                        const SizedBox(width: 6),
                                        Text(
                                          _editingTemplateId != null
                                              ? 'Update Template'
                                              : 'Save as Template',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: colors.purpleAccent,
                                          ),
                                        ),
                                      ],
                                    ),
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
            ),
          ),
            if (_isAiProcessing) _buildImageExtractionOverlay(isDark, colors),
          ],
        ),
      ),
    );
  }

  Widget _buildImageExtractionOverlay(bool isDark, AppThemeColors colors) {
    return Positioned.fill(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: Container(
          color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.32),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: GlassContainer(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            borderRadius: BorderRadius.circular(24),
            blurSigma: 20,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.92, end: 1.08),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeInOut,
                    builder: (context, scale, child) {
                      return Transform.scale(scale: scale, child: child);
                    },
                    onEnd: () {},
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [
                            colors.purpleAccent.withValues(alpha: 0.25),
                            const Color(0xFF10B981).withValues(alpha: 0.20),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        border: Border.all(
                          color: colors.purpleAccent.withValues(alpha: 0.5),
                          width: 1.5,
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 56,
                            height: 56,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              valueColor: AlwaysStoppedAnimation<Color>(colors.purpleAccent),
                            ),
                          ),
                          Icon(
                            Icons.document_scanner_rounded,
                            size: 28,
                            color: colors.purpleAccent,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Extracting Receipt Details...',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (_aiExtractionModelName.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: colors.purpleAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: colors.purpleAccent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome,
                            size: 13,
                            color: colors.purpleAccent,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              _aiExtractionModelName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: colors.purpleAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    'Analyzing screenshot & filling the form automatically',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.textSecondary,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      minHeight: 5,
                      backgroundColor: colors.purpleAccent.withValues(alpha: 0.15),
                      valueColor: AlwaysStoppedAnimation<Color>(colors.purpleAccent),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openPendingSyncSheet(BuildContext sheetCtx) async {
    final details = await _storage.getPendingSyncDetails();
    final isOnline = await _storage.hasNetworkConnection();
    if (!sheetCtx.mounted) return;
    final isDark = Theme.of(sheetCtx).brightness == Brightness.dark;

    await showModalBottomSheet<void>(
      context: sheetCtx,
      backgroundColor: isDark ? const Color(0xFF151932) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final total = details.saves.length + details.deletes.length;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).padding.bottom + 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isOnline ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                    size: 18,
                    color: isOnline ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Pending Sync Queue ($total)',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  if (total > 0)
                    FilledButton(
                      onPressed: () async {
                        final ok = await _storage.syncPendingNow();
                        if (!ctx.mounted) return;
                        Navigator.of(ctx).pop();
                        TopIslandToast.showSnack(sheetCtx, 
                          SnackBar(
                            content: Text(ok
                                ? 'All queued items synced!'
                                : 'Offline or server unreachable — kept in queue.'),
                          ),
                        );
                      },
                      child: const Text('Sync Now'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (total == 0)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text('All local entries are synced with Google Sheets.'),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 260),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ...details.saves.map((tx) => ListTile(
                            dense: true,
                            leading: const Icon(Icons.upload_rounded, color: Color(0xFF6366F1)),
                            title: Text(
                              tx.narration.isNotEmpty ? tx.narration : tx.purpose,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text('${tx.referenceId} · ₹${IndianCurrency.format(tx.totalAmount)}'),
                          )),
                      ...details.deletes.map((ref) => ListTile(
                            dense: true,
                            leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444)),
                            title: Text('Pending Delete: $ref'),
                          )),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openAppLockSetupDialog(BuildContext sheetCtx) async {
    final existing = await _storage.getAppLockPin();
    final existingBio = await _storage.getBiometricLockEnabled();
    if (!sheetCtx.mounted) return;
    final ctrl = TextEditingController(text: existing ?? '');
    bool showPin = false;
    bool bioEnabled = existingBio;

    await showDialog<void>(
      context: sheetCtx,
      builder: (dlgCtx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: Text(existing != null ? 'App Lock Settings' : 'Set 4-Digit App PIN'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: ctrl,
                    maxLength: 4,
                    keyboardType: TextInputType.number,
                    obscureText: !showPin,
                    textAlignVertical: TextAlignVertical.center,
                    decoration: InputDecoration(
                      hintText: 'Enter 4-digit PIN',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: const OutlineInputBorder(),
                      suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      suffixIcon: IconButton(
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          showPin ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                          size: 20,
                        ),
                        onPressed: () => setDlgState(() => showPin = !showPin),
                      ),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Biometric Unlock', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Fingerprint / Face only (no password fallback)', style: TextStyle(fontSize: 11)),
                    value: bioEnabled,
                    onChanged: (v) => setDlgState(() => bioEnabled = v),
                  ),
                ],
              ),
              actions: [
                if (existing != null || existingBio)
                  TextButton(
                    onPressed: () async {
                      await _storage.setAppLockPin(null);
                      await _storage.setBiometricLockEnabled(false);
                      if (!dlgCtx.mounted) return;
                      Navigator.of(dlgCtx).pop();
                      TopIslandToast.showSnack(sheetCtx, 
                        const SnackBar(content: Text('App Lock disabled.')),
                      );
                    },
                    child: const Text('Disable Lock', style: TextStyle(color: Color(0xFFEF4444))),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(dlgCtx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final pin = ctrl.text.trim();
                    if (pin.isNotEmpty && (pin.length != 4 || int.tryParse(pin) == null)) return;
                    if (pin.isEmpty && !bioEnabled) return;
                    await _storage.setAppLockPin(pin.isEmpty ? null : pin);
                    await _storage.setBiometricLockEnabled(bioEnabled);
                    if (!dlgCtx.mounted) return;
                    Navigator.of(dlgCtx).pop();
                    TopIslandToast.showSnack(sheetCtx, 
                      const SnackBar(content: Text('App Lock updated!')),
                    );
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
    ctrl.dispose();
  }

  Future<void> _openQuickCreateJarDialog() async {
    final created = await showOtherInputDialog(
      context,
      title: 'New Jar Name',
      hint: 'e.g. Apartment Maintenance',
    );
    if (created == null || created.trim().isEmpty) return;
    final jar = JarDefinition(name: created.trim());
    await _storage.saveJar(jar);
    final updated = await _storage.getJars();
    if (!mounted) return;
    setState(() {
      _availableJars = updated;
      _isJarSectionEnabled = true;
      final remaining = (_totalAmount - _jarAllocations.fold(0.0, (s, j) => s + j.amount))
          .clamp(0.0, double.infinity);
      _jarAllocations.add(
        JarAllocation(
          jarId: jar.id,
          jarName: jar.name,
          amount: _jarAllocations.isEmpty && _totalAmount > 0 ? _totalAmount : remaining,
        ),
      );
    });
  }

  Widget _buildJarAllocationCard(bool isDark, Color textPrimary, Color textSecondary) {
    final allocatedSum = _jarAllocations.fold(0.0, (sum, j) => sum + j.amount);
    final remaining = (_totalAmount - allocatedSum).clamp(0.0, double.infinity);
    const emerald = Color(0xFF10B981);
    final colors = AppThemeColors.of(context);

    return GlassContainer(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(22),
      blurSigma: 18,
      borderColor: _isJarSectionEnabled ? emerald.withValues(alpha: 0.35) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.savings_rounded, size: 17, color: emerald),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildFieldLabel('🏺 JAR ALLOCATION', color: textSecondary),
                    Text(
                      _isJarSectionEnabled
                          ? 'Allocated: ₹${IndianCurrency.formatSmart(allocatedSum)}${_totalAmount > 0 ? ' / ₹${IndianCurrency.formatSmart(_totalAmount)}' : ''}'
                          : 'Hold or spend from earmarked jars',
                      style: TextStyle(fontSize: 10.5, color: textSecondary),
                    ),
                  ],
                ),
              ),
              if (_isJarSectionEnabled) ...[
                InkWell(
                  onTap: _openQuickCreateJarDialog,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: emerald.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: emerald.withValues(alpha: 0.35)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.create_new_folder_outlined, size: 13, color: emerald),
                        SizedBox(width: 4),
                        Text(
                          'New Jar',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: emerald,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Switch.adaptive(
                value: _isJarSectionEnabled,
                activeTrackColor: emerald,
                onChanged: (val) {
                  setState(() {
                    _isJarSectionEnabled = val;
                    if (val && _jarAllocations.isEmpty && _availableJars.isNotEmpty) {
                      final first = _availableJars.first;
                      _jarAllocations.add(
                        JarAllocation(
                          jarId: first.id,
                          jarName: first.name,
                          amount: _totalAmount > 0 ? _totalAmount : 0.0,
                        ),
                      );
                    }
                  });
                },
              ),
            ],
          ),
          if (_isJarSectionEnabled) ...[
            if (_availableJars.isEmpty && _jarAllocations.isEmpty) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _openQuickCreateJarDialog,
                icon: const Icon(Icons.add_rounded, size: 18, color: emerald),
                label: const Text('Create Your First Jar', style: TextStyle(color: emerald, fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: emerald.withValues(alpha: 0.45)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ] else ...[
              if (_jarAllocations.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 6, right: 2),
                    child: Text(
                      '← Swipe to delete',
                      style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
                    ),
                  ),
                )
              else
                const SizedBox(height: 8),
              ..._jarAllocations.asMap().entries.map((entry) {
                final idx = entry.key;
                final alloc = entry.value;
                return SwipeToDeleteWrapper(
                  key: ValueKey('jar_row_${idx}_${alloc.jarId}'),
                  borderRadius: BorderRadius.circular(14),
                  margin: const EdgeInsets.only(bottom: 8),
                  deleteToastMessage: 'Jar allocation removed',
                  onDelete: () {
                    setState(() {
                      _jarAllocations.removeAt(idx);
                    });
                  },
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        flex: 6,
                        child: SizedBox(
                          height: 46,
                          child: PopupSelectField(
                            key: ValueKey('jar_pick_${idx}_${alloc.jarId}_${alloc.jarName}'),
                            label: 'Jar',
                            placeholder: 'Select Jar',
                            items: {
                              ..._availableJars.map((j) => j.name),
                              if (alloc.jarName.isNotEmpty) alloc.jarName,
                            }.toList(),
                            selectedValue: alloc.jarName.isNotEmpty ? alloc.jarName : null,
                            onSelected: (name) {
                              final match = _availableJars.firstWhere(
                                (j) => j.name == name,
                                orElse: () => _availableJars.first,
                              );
                              setState(() {
                                _jarAllocations[idx] = JarAllocation(
                                  jarId: match.id,
                                  jarName: match.name,
                                  amount: alloc.amount,
                                );
                              });
                            },
                            onCleared: () {
                              setState(() {
                                _jarAllocations[idx] = JarAllocation(
                                  jarId: '',
                                  jarName: '',
                                  amount: alloc.amount,
                                );
                              });
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 4,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            final ctrl = TextEditingController(
                              text: alloc.amount > 0 ? alloc.amount.toStringAsFixed(2) : '',
                            );
                            CalculatorKeyboardSheet.openForController(
                              context,
                              ctrl,
                              onApplied: () {
                                final parsed = double.tryParse(ctrl.text.trim()) ?? 0.0;
                                setState(() {
                                  _jarAllocations[idx] = JarAllocation(
                                    jarId: alloc.jarId,
                                    jarName: alloc.jarName,
                                    amount: parsed,
                                  );
                                });
                              },
                            );
                          },
                          child: Container(
                            height: 46,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: colors.cardBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colors.inputBorder, width: 1.0),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  '₹',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    alloc.amount > 0 ? IndianCurrency.formatSmart(alloc.amount) : '0',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: textPrimary,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Icon(Icons.calculate_outlined, size: 15, color: textSecondary),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        final usedIds = _jarAllocations.map((e) => e.jarId).toSet();
                        final candidate = _availableJars.firstWhere(
                          (j) => !usedIds.contains(j.id),
                          orElse: () => _availableJars.first,
                        );
                        setState(() {
                          _jarAllocations.add(
                            JarAllocation(
                              jarId: candidate.id,
                              jarName: candidate.name,
                              amount: remaining,
                            ),
                          );
                        });
                      },
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          gradient: colors.secondaryGradient,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: colors.secondaryGradStart.withValues(alpha: 0.22),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.call_split_rounded, size: 15, color: Colors.white),
                            SizedBox(width: 6),
                            Text(
                              'Split to Jar',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (remaining > 0.01 && _jarAllocations.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          setState(() {
                            final last = _jarAllocations.last;
                            _jarAllocations[_jarAllocations.length - 1] = JarAllocation(
                              jarId: last.jarId,
                              jarName: last.jarName,
                              amount: last.amount + remaining,
                            );
                          });
                        },
                        child: Container(
                          height: 38,
                          decoration: BoxDecoration(
                            color: emerald.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: emerald.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.auto_fix_high_rounded, size: 15, color: emerald),
                              const SizedBox(width: 5),
                              Text(
                                'Fill ₹${IndianCurrency.formatSmart(remaining)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: emerald,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}
