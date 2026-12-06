import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/google_auth_service.dart';
import '../services/google_sheets_service.dart';
import '../services/quick_nav_controller.dart';
import '../services/storage_service.dart';
import '../theme/app_theme_colors.dart';
import '../widgets/app_top_bar_controls.dart';
import '../widgets/glass_surface.dart';

/// Unified command center hub grouping analytics, invoices, EMIs, masters,
/// templates, cloud sync, and AI configuration into a modern Bento grid.
class WorkspaceHubScreen extends StatefulWidget {
  final double bottomContentPadding;
  final ValueChanged<String>? onNavigateTool;

  const WorkspaceHubScreen({
    super.key,
    this.bottomContentPadding = 0.0,
    this.onNavigateTool,
  });

  @override
  State<WorkspaceHubScreen> createState() => _WorkspaceHubScreenState();
}

class _WorkspaceHubScreenState extends State<WorkspaceHubScreen> {
  final StorageService _storage = StorageService.instance;

  int _activeEmiCount = 0;
  int _templateCount = 0;
  int _recurringCount = 0;
  int _invoiceCount = 0;
  bool _hasPinLock = false;

  @override
  void initState() {
    super.initState();
    _loadOverview();
    _storage.transactionsNotifier.addListener(_loadOverview);
    _storage.balanceConfigNotifier.addListener(_loadOverview);
    _storage.emiPlansNotifier.addListener(_loadOverview);
  }

  @override
  void dispose() {
    _storage.transactionsNotifier.removeListener(_loadOverview);
    _storage.balanceConfigNotifier.removeListener(_loadOverview);
    _storage.emiPlansNotifier.removeListener(_loadOverview);
    super.dispose();
  }

  Future<void> _loadOverview() async {
    try {
      final results = await Future.wait<dynamic>([
        _storage.getCachedEmiPlans(),
        _storage.getTemplates(),
        _storage.getRecurringTransactions(),
        _storage.getCachedInvoices(),
        _storage.getAppLockPin(),
      ]);
      if (!mounted) return;
      final emis = results[0] as List;
      final templates = results[1] as List;
      final recurrings = results[2] as List;
      final invoices = results[3] as List;
      final pin = results[4] as String?;
      setState(() {
        _activeEmiCount = emis.where((e) => (e.status as String).toUpperCase() == 'ACTIVE').length;
        _templateCount = templates.length;
        _recurringCount = recurrings.length;
        _invoiceCount = invoices.length;
        _hasPinLock = pin != null && pin.isNotEmpty;
      });
    } catch (_) {}
  }

  void _open(String routeLabel) {
    HapticFeedback.selectionClick();
    if (widget.onNavigateTool != null) {
      widget.onNavigateTool!(routeLabel);
    } else {
      QuickNavController.instance.navigateTo(routeLabel);
    }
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
          title: GradientText(
            'Command Hub',
            gradient: LinearGradient(
              colors: isDark
                  ? [colors.purpleAccent, colors.secondaryGradStart]
                  : [colors.heroGradStart, colors.primaryGradEnd],
            ),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          actions: const [
            AppNavActions(showFormButton: false, showHubButton: false),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _loadOverview,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 24 + widget.bottomContentPadding),
            children: [
              // 1. Bento Workspace Grid (2 blocks per row)
              Text(
                'WORKSPACES',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.85,
                children: [
                  _BentoToolCard(
                    title: 'Financial Health',
                    subtitle: 'Liquidity, trends & gauges',
                    icon: Icons.analytics_rounded,
                    gradientColors: const [Color(0xFF6366F1), Color(0xFF3B82F6)],
                    onTap: () => _open('Dashboard'),
                  ),
                  _BentoToolCard(
                    title: 'Balances & Limits',
                    subtitle: 'Banks, cards, cash',
                    icon: Icons.account_balance_wallet_rounded,
                    gradientColors: const [Color(0xFF2563EB), Color(0xFF06B6D4)],
                    onTap: () => _open('Balances'),
                  ),
                  _BentoToolCard(
                    title: 'History',
                    subtitle: 'All transactions',
                    icon: Icons.receipt_long_rounded,
                    gradientColors: const [Color(0xFFEC4899), Color(0xFFF43F5E)],
                    onTap: () => _open('History'),
                  ),
                  _BentoToolCard(
                    title: 'Borrowers History',
                    subtitle: 'Loans & splits',
                    icon: Icons.people_alt_rounded,
                    gradientColors: const [Color(0xFF0F766E), Color(0xFF14B8A6)],
                    onTap: () => _open('Borrowers'),
                  ),
                  _BentoToolCard(
                    title: 'Invoice Studio',
                    subtitle: '$_invoiceCount saved · OCR + AI',
                    icon: Icons.document_scanner_rounded,
                    gradientColors: const [Color(0xFFFF5C38), Color(0xFFEC4899)],
                    onTap: () => _open('Invoices'),
                  ),
                  _BentoToolCard(
                    title: 'EMIs & Recurring',
                    subtitle: '$_activeEmiCount EMIs · $_recurringCount recurring',
                    icon: Icons.credit_score_rounded,
                    gradientColors: const [Color(0xFF8B5CF6), Color(0xFFEC4899)],
                    onTap: () => _open('EMIs'),
                  ),
                  _BentoToolCard(
                    title: 'AI Engine & API Keys',
                    subtitle: 'Groq, Gemini & OCR',
                    icon: Icons.auto_awesome_rounded,
                    gradientColors: const [Color(0xFF00C9A7), Color(0xFF0EA5E9)],
                    onTap: () => _open('API Keys'),
                  ),
                  _BentoToolCard(
                    title: 'Parameters',
                    subtitle: 'Categories, banks & $_templateCount templates',
                    icon: Icons.tune_rounded,
                    gradientColors: const [Color(0xFFF59E0B), Color(0xFFFF5C38)],
                    onTap: () => _open('Masters'),
                  ),
                  _BentoToolCard(
                    title: 'Jars & Funds',
                    subtitle: 'Earmarked & pooled funds',
                    icon: Icons.savings_rounded,
                    gradientColors: const [Color(0xFF10B981), Color(0xFF06B6D4)],
                    onTap: () => _open('Jars'),
                  ),
                  _BentoToolCard(
                    title: 'Vault',
                    subtitle: 'Custom forms & records',
                    icon: Icons.lock_person_rounded,
                    gradientColors: const [Color(0xFF10B981), Color(0xFF06B6D4)],
                    onTap: () => _open('Vault'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildSyncAndSecurityBar(context, colors, isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSyncAndSecurityBar(BuildContext context, AppThemeColors colors, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: glassTileDecoration(
        context,
        borderRadius: BorderRadius.circular(18),
        borderColor: colors.inputBorder,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'SYNC & SECURITY',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<GoogleUserProfile?>(
                  valueListenable: GoogleAuthService.instance.currentUserNotifier,
                  builder: (_, gUser, _) {
                    return ValueListenableBuilder<int>(
                      valueListenable: StorageService.instance.pendingSyncNotifier,
                      builder: (_, pendingCount, _) {
                        final isSignedIn = gUser != null;
                        final statusColor = !isSignedIn
                            ? const Color(0xFFF59E0B)
                            : (pendingCount > 0 ? const Color(0xFF3B82F6) : const Color(0xFF10B981));
                        final statusText = !isSignedIn
                            ? 'Local only · Tap to sync'
                            : (pendingCount > 0
                                ? '$pendingCount pending · Tap to sync'
                                : 'Sheets synced');
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () async {
                            HapticFeedback.selectionClick();
                            if (!isSignedIn) {
                              showProfileAccountSheet(context, onAfterSyncOrRestore: _loadOverview);
                            } else {
                              await openPendingSyncSheet(context);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: statusColor.withValues(alpha: 0.28)),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  !isSignedIn
                                      ? Icons.cloud_off_rounded
                                      : (pendingCount > 0
                                          ? Icons.cloud_upload_rounded
                                          : Icons.cloud_done_rounded),
                                  size: 17,
                                  color: statusColor,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    statusText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: statusColor,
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
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  HapticFeedback.selectionClick();
                  await openAppLockSetupDialog(context);
                  await _loadOverview();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: (_hasPinLock ? const Color(0xFF6366F1) : colors.textSecondary)
                        .withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (_hasPinLock ? const Color(0xFF6366F1) : colors.inputBorder)
                          .withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _hasPinLock ? Icons.lock_rounded : Icons.lock_open_rounded,
                        size: 16,
                        color: _hasPinLock ? const Color(0xFF6366F1) : colors.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _hasPinLock ? 'PIN On' : 'PIN',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _hasPinLock ? const Color(0xFF6366F1) : colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  HapticFeedback.selectionClick();
                  StorageService.instance.toggleDarkMode();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: (isDark ? const Color(0xFFF59E0B) : colors.primaryGradStart)
                        .withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (isDark ? const Color(0xFFF59E0B) : colors.primaryGradStart)
                          .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                        size: 16,
                        color: isDark ? const Color(0xFFF59E0B) : colors.primaryGradStart,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isDark ? 'Light' : 'Dark',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isDark ? const Color(0xFFF59E0B) : colors.primaryGradStart,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BentoToolCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> gradientColors;
  final VoidCallback onTap;

  const _BentoToolCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradientColors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppThemeColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: glassTileDecoration(
          context,
          borderRadius: BorderRadius.circular(18),
          borderColor: gradientColors.first.withValues(alpha: 0.28),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: gradientColors,
                ),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: gradientColors.first.withValues(alpha: 0.32),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    softWrap: true,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    softWrap: true,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.15,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
