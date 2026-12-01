import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/google_auth_service.dart';
import '../services/google_sheets_service.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import 'theme_toggle_button.dart';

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
  final bool showThemeButton;

  const AppNavActions({
    super.key,
    this.showFormButton = true,
    this.showHubButton = true,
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

/// Shows the Google Account & Cloud Sync bottom sheet from any screen.
void showProfileAccountSheet(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final cardBg = isDark ? const Color(0xFF1B2042) : Colors.white;
  final textPrimary = isDark ? Colors.white : const Color(0xFF1E293B);
  final textSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  bool isSyncing = false;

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
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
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
                builder: (context, user, _) {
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
                      const SizedBox(height: 14),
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
                              child: Icon(Icons.person_outline_rounded, color: Color(0xFF4285F4), size: 20),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Profile & Cloud Sync',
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
                      const SizedBox(height: 14),
                      if (user != null) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF242A56) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.verified_user_rounded, color: Color(0xFF10B981), size: 26),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (user.displayName ?? '').isNotEmpty ? user.displayName! : 'Google Account',
                                      style: TextStyle(fontWeight: FontWeight.bold, color: textPrimary),
                                    ),
                                    Text(
                                      user.email,
                                      style: TextStyle(fontSize: 12, color: textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: isSyncing
                                ? null
                                : () async {
                                    setSheetState(() => isSyncing = true);
                                    try {
                                      final txs = await StorageService.instance.getTransactions(forceRefresh: true);
                                      unawaited(GoogleSheetsService.instance.fetchDealerPrices(forceRefresh: true));
                                      unawaited(GoogleSheetsService.instance.fetchInvoiceItems(forceRefresh: true));
                                      if (!sheetCtx.mounted) return;
                                      ScaffoldMessenger.of(sheetCtx).showSnackBar(
                                        SnackBar(
                                          content: Text('Synced ${txs.length} transactions from Google Sheets'),
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    } finally {
                                      if (sheetCtx.mounted) setSheetState(() => isSyncing = false);
                                    }
                                  },
                            icon: isSyncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.sync_rounded),
                            label: Text(isSyncing ? 'Syncing...' : 'Sync Now from Google Sheets'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              await GoogleAuthService.instance.signOut();
                              if (sheetCtx.mounted) setSheetState(() {});
                            },
                            icon: const Icon(Icons.logout_rounded),
                            label: const Text('Sign Out'),
                          ),
                        ),
                      ] else ...[
                        Text(
                          'Sign in with Google to sync transactions, balances, invoices, and vault backups.',
                          style: TextStyle(fontSize: 13, color: textSecondary),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () async {
                              final res = await GoogleAuthService.instance.signIn();
                              if (res != null) {
                                await StorageService.instance.getTransactions(forceRefresh: true);
                              }
                              if (sheetCtx.mounted) setSheetState(() {});
                            },
                            icon: const Icon(Icons.login_rounded),
                            label: const Text('Sign in with Google'),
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
