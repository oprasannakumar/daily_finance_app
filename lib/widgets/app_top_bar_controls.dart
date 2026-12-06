import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/google_auth_service.dart';
import '../services/google_sheets_service.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import 'due_notifications_sheet.dart';
import 'theme_toggle_button.dart';
import 'top_island_toast.dart';

/// Compact circular Google Profile avatar button used in place of back buttons
/// on primary & secondary AppBars (Item #21).
class ProfileAvatarButton extends StatelessWidget {
  final VoidCallback? onTap;

  const ProfileAvatarButton({super.key, this.onTap});

  Widget _buildFallbackAvatar(GoogleUserProfile user) {
    final name = user.displayName ?? '';
    final initial = name.isNotEmpty
        ? name[0].toUpperCase()
        : (user.email.isNotEmpty ? user.email[0].toUpperCase() : 'G');
    return Container(
      color: const Color(0xFF4F46E5),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppThemeColors.of(context);
    return ValueListenableBuilder<GoogleUserProfile?>(
      valueListenable: GoogleAuthService.instance.currentUserNotifier,
      builder: (context, gUser, _) {
        return Tooltip(
          message: gUser != null ? (gUser.email) : 'Account & Sync',
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              if (onTap != null) {
                onTap!();
              } else {
                showProfileAccountSheet(context);
              }
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              width: 34,
              height: 34,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.inputBg,
                border: Border.all(
                  color: gUser != null
                      ? const Color(0xFF10B981).withValues(alpha: 0.7)
                      : colors.inputBorder,
                  width: 1.4,
                ),
              ),
              child: ClipOval(
                child: gUser?.photoBytes != null
                    ? Image.memory(
                        gUser!.photoBytes!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _buildFallbackAvatar(gUser),
                      )
                    : (gUser?.photoUrl != null
                        ? Image.network(
                            gUser!.photoUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _buildFallbackAvatar(gUser),
                          )
                        : (gUser != null
                            ? _buildFallbackAvatar(gUser)
                            : const Center(
                                child: Text(
                                  'G',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: Color(0xFF4285F4),
                                  ),
                                ),
                              ))),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Standardized top-bar actions replacing back/refresh/PDF buttons (Item #21):
/// Form shortcut + Hub shortcut + Rotating Theme toggle.
class AppNavActions extends StatelessWidget {
  final bool showFormButton;
  final bool showHubButton;
  final bool showBellButton;
  final bool showThemeButton;

  const AppNavActions({
    super.key,
    this.showFormButton = true,
    this.showHubButton = true,
    this.showBellButton = false,
    this.showThemeButton = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showFormButton)
          IconButton(
            icon: const Icon(Icons.note_add_outlined, size: 22),
            tooltip: 'Open Entry Form',
            onPressed: () {
              HapticFeedback.selectionClick();
              QuickNavController.instance.navigateTo('Entry');
            },
          ),
        if (showHubButton)
          IconButton(
            icon: const Icon(Icons.grid_view_rounded, size: 22),
            tooltip: 'Command Hub',
            onPressed: () {
              HapticFeedback.selectionClick();
              QuickNavController.instance.navigateTo('Hub');
            },
          ),
        if (showBellButton)
          const Padding(
            padding: EdgeInsets.only(right: 6),
            child: DueNotificationsBellButton(),
          ),
        if (showThemeButton)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: ThemeToggleRotatingButton(
              isDark: isDark,
              onToggle: () => StorageService.instance.toggleDarkMode(),
            ),
          ),
      ],
    );
  }
}

/// Shows the unified Google Account & Sheets bottom sheet from any screen.
void showProfileAccountSheet(
  BuildContext context, {
  Future<void> Function()? onAfterSyncOrRestore,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final cardBg = isDark ? const Color(0xFF1B2042) : Colors.white;
  final textPrimary = isDark ? Colors.white : const Color(0xFF1E293B);
  final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  final storage = StorageService.instance;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return Container(
            margin: EdgeInsets.only(
              bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
              left: 12,
              right: 12,
              top: 40,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 20,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: ValueListenableBuilder<GoogleUserProfile?>(
                valueListenable: GoogleAuthService.instance.currentUserNotifier,
                builder: (_, user, _) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white24 : Colors.black12,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF4285F4).withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: const Center(
                              child: Text('📊', style: TextStyle(fontSize: 18)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Google Account & Sheets',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.of(sheetCtx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (user != null) ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF242A56) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(0xFF10B981).withValues(alpha: 0.4),
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 28,
                                backgroundColor: const Color(0xFF4285F4).withValues(alpha: 0.2),
                                backgroundImage: user.photoBytes != null
                                    ? MemoryImage(user.photoBytes!)
                                    : (user.photoUrl != null ? NetworkImage(user.photoUrl!) : null),
                                child: (user.photoBytes == null && user.photoUrl == null)
                                    ? Text(
                                        (user.displayName != null && user.displayName!.isNotEmpty)
                                            ? user.displayName![0].toUpperCase()
                                            : 'G',
                                        style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF4285F4),
                                        ),
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      user.displayName ?? 'Google User',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      user.email,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.check_circle_rounded, size: 12, color: Color(0xFF10B981)),
                                          SizedBox(width: 4),
                                          Text(
                                            'Connected to Google Sheets',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF10B981),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        ValueListenableBuilder<bool>(
                          valueListenable: GoogleSheetsService.instance.isSyncingNotifier,
                          builder: (_, isSyncing, _) {
                            return SizedBox(
                              width: double.infinity,
                              height: 46,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4285F4),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  elevation: 0,
                                ),
                                onPressed: isSyncing
                                    ? null
                                    : () async {
                                                                                final txs = await storage.getTransactions(forceRefresh: true);
                                        unawaited(GoogleSheetsService.instance.fetchDealerPrices(forceRefresh: true));
                                        unawaited(GoogleSheetsService.instance.fetchInvoiceItems(forceRefresh: true));
                                        if (onAfterSyncOrRestore != null) {
                                          await onAfterSyncOrRestore();
                                        }
                                        if (!sheetCtx.mounted) return;
                                        TopIslandToast.showSnack(sheetCtx, 
                                          SnackBar(
                                            content: Text(
                                              '✅ Loaded ${txs.length} transactions live from Google Sheets!',
                                              textAlign: TextAlign.center,
                                            ),
                                            backgroundColor: const Color(0xFF10B981),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      },
                                icon: isSyncing
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Icon(Icons.refresh_rounded, size: 20),
                                label: Text(
                                  isSyncing ? 'Refreshing...' : 'Refresh Live from Google Sheets',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: ValueListenableBuilder<int>(
                                valueListenable: StorageService.instance.pendingSyncNotifier,
                                builder: (_, pendingCount, _) {
                                  return OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(vertical: 11),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    ),
                                    onPressed: () => _openPendingSyncSheet(sheetCtx),
                                    icon: Icon(
                                      pendingCount > 0 ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      pendingCount > 0 ? 'Queue ($pendingCount)' : 'Sync Queue',
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                onPressed: () => _openAppLockSetupDialog(sheetCtx),
                                icon: const Icon(Icons.lock_outline_rounded, size: 18),
                                label: const Text(
                                  'PIN Lock',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF10B981),
                                  side: const BorderSide(color: Color(0xFF10B981)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                ),
                                onPressed: () async {
                                                                    TopIslandToast.showSnack(sheetCtx, 
                                    const SnackBar(
                                      content: Text('Backing up Masters, Templates, Balances & Recurring...', textAlign: TextAlign.center),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  final ok = await GoogleSheetsService.instance.backupAllConfigAndMasters();
                                  TopIslandToast.showSnack(sheetCtx, 
                                    SnackBar(
                                      content: Text(
                                        ok ? '✅ Backup completed successfully to Google Drive!' : '❌ Backup failed. Check connection.',
                                        textAlign: TextAlign.center,
                                      ),
                                      backgroundColor: ok ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                                label: const Text('Backup to Drive', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF6366F1),
                                  side: const BorderSide(color: Color(0xFF6366F1)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                ),
                                onPressed: () async {
                                                                    final token = await GoogleAuthService.instance.getAccessToken();
                                  final sheetId = await GoogleSheetsService.instance.getSpreadsheetId();
                                  if (token != null && sheetId != null) {
                                    TopIslandToast.showSnack(sheetCtx, 
                                      const SnackBar(
                                        content: Text('Restoring Masters, Templates & Balances from Google Drive...', textAlign: TextAlign.center),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                    await GoogleSheetsService.instance.restoreAllFromSheet(token, sheetId);
                                    if (onAfterSyncOrRestore != null) {
                                      await onAfterSyncOrRestore();
                                    }
                                    TopIslandToast.showSnack(sheetCtx, 
                                      const SnackBar(
                                        content: Text('✅ Restored all configurations from Google Drive!', textAlign: TextAlign.center),
                                        backgroundColor: Color(0xFF10B981),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.cloud_download_rounded, size: 18),
                                label: const Text('Restore Data', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.redAccent,
                              side: const BorderSide(color: Colors.redAccent, width: 1.2),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            onPressed: () async {
                              await GoogleAuthService.instance.signOut();
                              if (sheetCtx.mounted) setSheetState(() {});
                            },
                            icon: const Icon(Icons.logout_rounded, size: 18),
                            label: const Text('Disconnect Google Account', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            onPressed: () async {
                              final confirmed = await showDialog<bool>(
                                context: sheetCtx,
                                builder: (dlgCtx) => AlertDialog(
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                  title: const Row(
                                    children: [
                                      Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626)),
                                      SizedBox(width: 8),
                                      Text('Delete Account?'),
                                    ],
                                  ),
                                  content: const Text(
                                    'WARNING: This will permanently disconnect your Google account from this app and erase ALL locally stored data on this device (transactions, balances, EMIs, masters, budgets, and PIN lock).\n\nYour Google Drive backup files will remain in Drive unless you delete them manually.',
                                    style: TextStyle(fontSize: 13, height: 1.4),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.of(dlgCtx).pop(false),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                                      onPressed: () => Navigator.of(dlgCtx).pop(true),
                                      child: const Text('Delete Account'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed != true) return;
                              await GoogleAuthService.instance.deleteAccountAndLocalData();
                              if (onAfterSyncOrRestore != null) {
                                await onAfterSyncOrRestore();
                              }
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop();
                                TopIslandToast.showSnack(context, 
                                  const SnackBar(
                                    content: Text('Account disconnected and local data cleared.'),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.delete_forever_rounded, size: 18),
                            label: const Text('Delete Account & Local Data', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF242A56) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isDark ? const Color(0xFF2C3360) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            children: [
                              const Text(
                                'Sign in with your Google account to automatically store transaction logs to Google Sheets.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, height: 1.4),
                              ),
                              const SizedBox(height: 16),
                              ValueListenableBuilder<bool>(
                                valueListenable: GoogleAuthService.instance.isLoadingNotifier,
                                builder: (_, isLoading, _) {
                                  return SizedBox(
                                    width: double.infinity,
                                    height: 48,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: const Color(0xFF1E293B),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(16),
                                          side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.5),
                                        ),
                                        elevation: 1,
                                      ),
                                      onPressed: isLoading
                                          ? null
                                          : () async {
                                                                                            final res = await GoogleAuthService.instance.signIn();
                                              if (sheetCtx.mounted) setSheetState(() {});
                                              if (!sheetCtx.mounted) return;
                                              if (res != null) {
                                                TopIslandToast.showSnack(sheetCtx, 
                                                  SnackBar(
                                                    content: Text(
                                                      '✅ Connected as ${res.displayName ?? res.email}! Checking Google Sheet...',
                                                      textAlign: TextAlign.center,
                                                    ),
                                                    backgroundColor: const Color(0xFF10B981),
                                                    behavior: SnackBarBehavior.floating,
                                                  ),
                                                );
                                                final token = await GoogleAuthService.instance.getAccessToken();
                                                if (token != null) {
                                                  final localTxs = await StorageService.instance.getTransactions();
                                                  final localConfig = await StorageService.instance.getAccountBalanceConfig();
                                                  final hasLocalBalances = localConfig.isConfigured &&
                                                      (localConfig.bankOpeningBalances.isNotEmpty ||
                                                          localConfig.creditCardLimits.isNotEmpty ||
                                                          localConfig.walletOpeningBalances.isNotEmpty ||
                                                          localConfig.rewardOpeningBalances.isNotEmpty ||
                                                          localConfig.cashOpeningDenominations.values.any((v) => v > 0));

                                                  final sheetId = await GoogleSheetsService.instance.findOrCreateLedger(token);
                                                  if (sheetId != null) {
                                                    if (localTxs.isNotEmpty || hasLocalBalances) {
                                                      await StorageService.instance.getTransactions(forceRefresh: true);
                                                      await GoogleSheetsService.instance.backupAllConfigAndMasters();
                                                    } else {
                                                      await GoogleSheetsService.instance.restoreAllFromSheet(token, sheetId);
                                                      await StorageService.instance.getTransactions(forceRefresh: true);
                                                    }
                                                  }
                                                  StorageService.instance.transactionsNotifier.value++;
                                                  if (onAfterSyncOrRestore != null) {
                                                    await onAfterSyncOrRestore();
                                                  }
                                                  if (sheetCtx.mounted) setSheetState(() {});
                                                }
                                              } else {
                                                final err = GoogleAuthService.instance.errorMessageNotifier.value;
                                                if (err != null && err.isNotEmpty) {
                                                  TopIslandToast.showSnack(sheetCtx, 
                                                    SnackBar(
                                                      content: Text(err, textAlign: TextAlign.center),
                                                      backgroundColor: const Color(0xFFEF4444),
                                                      behavior: SnackBarBehavior.floating,
                                                    ),
                                                  );
                                                }
                                              }
                                            },
                                      child: isLoading
                                          ? const SizedBox(
                                              width: 20,
                                              height: 20,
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
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> _openPendingSyncSheet(BuildContext sheetCtx) async {
  final storage = StorageService.instance;
  final details = await storage.getPendingSyncDetails();
  final isOnline = await storage.hasNetworkConnection();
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
                      final ok = await storage.syncPendingNow();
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
  final storage = StorageService.instance;
  final existing = await storage.getAppLockPin();
  final existingBio = await storage.getBiometricLockEnabled();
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
                    await storage.setAppLockPin(null);
                    await storage.setBiometricLockEnabled(false);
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
                  await storage.setAppLockPin(pin.isEmpty ? null : pin);
                  await storage.setBiometricLockEnabled(bioEnabled);
                  if (!dlgCtx.mounted) return;
                  Navigator.of(dlgCtx).pop();
                  TopIslandToast.showSnack(sheetCtx, 
                    const SnackBar(content: Text('App Lock settings saved.')),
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
