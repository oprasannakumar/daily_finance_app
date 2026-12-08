import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/invoice_model.dart';
import '../services/google_sheets_service.dart';
import '../theme/app_theme_colors.dart';
import '../utils/currency_formatter.dart';
import '../widgets/top_island_toast.dart';

class InvoiceDetailsDialog extends StatefulWidget {
  final String invoiceText;
  final DateTime? transactionDate;

  const InvoiceDetailsDialog({
    super.key,
    required this.invoiceText,
    this.transactionDate,
  });

  static bool hasValidInvoice(String? raw) {
    final t = (raw ?? '').trim().toLowerCase();
    if (t.isEmpty) return false;
    return t != 'no invoice' && t != 'none' && t != 'na' && t != 'n/a' && t != '-';
  }

  static Future<void> show(
    BuildContext context, {
    required String invoiceText,
    DateTime? transactionDate,
  }) {
    return showDialog(
      context: context,
      builder: (_) => InvoiceDetailsDialog(
        invoiceText: invoiceText,
        transactionDate: transactionDate,
      ),
    );
  }

  @override
  State<InvoiceDetailsDialog> createState() => _InvoiceDetailsDialogState();
}

class _InvoiceDetailsDialogState extends State<InvoiceDetailsDialog> {
  bool _isLoading = true;
  bool _didForceRefresh = false;
  String? _error;
  List<InvoiceItemRecord> _matchedItems = [];

  @override
  void initState() {
    super.initState();
    _loadInvoice(forceRefresh: false);
  }

  List<InvoiceItemRecord> _matchItems(List<InvoiceItemRecord> all) {
    final query = widget.invoiceText.trim().toLowerCase();
    if (query.isEmpty) return const [];

    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final normQuery = norm(query);

    final exactOrContains = all.where((item) {
      final bill = item.billNo.trim().toLowerCase();
      final shop = item.shopName.trim().toLowerCase();
      if (bill.isEmpty) return false;
      if (bill == query) return true;
      if (query.contains(bill) || bill.contains(query)) return true;
      final normBill = norm(bill);
      if (normBill.isNotEmpty && normQuery.isNotEmpty) {
        if (normBill == normQuery || normQuery.contains(normBill)) return true;
      }
      if (shop.isNotEmpty && '$shop $bill'.contains(query)) return true;
      return false;
    }).toList();

    if (exactOrContains.isEmpty) return const [];

    // If multiple dates exist for the same generic bill number, prefer the transaction's date
    if (widget.transactionDate != null) {
      final txDate = widget.transactionDate!;
      final sameDay = exactOrContains
          .where(
            (item) =>
                item.billDate.year == txDate.year &&
                item.billDate.month == txDate.month &&
                item.billDate.day == txDate.day,
          )
          .toList();
      if (sameDay.isNotEmpty) return sameDay;
    }
    return exactOrContains;
  }

  Future<void> _loadInvoice({required bool forceRefresh}) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      var all = await GoogleSheetsService.instance.fetchInvoiceItems(
        forceRefresh: forceRefresh,
      );
      var matches = _matchItems(all);

      // If local cache had no match and we haven't hit Grocery_DB live yet, refresh from sheet
      if (matches.isEmpty && !forceRefresh && !_didForceRefresh) {
        _didForceRefresh = true;
        all = await GoogleSheetsService.instance.fetchInvoiceItems(forceRefresh: true);
        matches = _matchItems(all);
      }

      if (!mounted) return;
      setState(() {
        _matchedItems = matches;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  String _formatQty(double qty) {
    if (qty == qty.roundToDouble()) {
      return qty.toInt().toString();
    }
    return qty.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppThemeColors.of(context);
    final accent = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final textPrimary = colors.textPrimary;
    final textSecondary = colors.textSecondary;
    final borderColor = colors.inputBorder;

    final first = _matchedItems.isNotEmpty ? _matchedItems.first : null;
    final grandTotal = _matchedItems.fold<double>(0, (sum, item) => sum + item.total);
    final recipients = _matchedItems
        .map((e) => e.recipient.trim())
        .where((r) => r.isNotEmpty && r.toLowerCase() != 'self')
        .toSet()
        .toList();

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 620, maxWidth: 460),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF0F172A).withValues(alpha: 0.97)
              : Colors.white.withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderColor),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.receipt_long_rounded, color: accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Invoice Details',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.invoiceText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh from Grocery_DB',
                  icon: Icon(Icons.refresh_rounded, color: textSecondary, size: 20),
                  onPressed: _isLoading ? null : () => _loadInvoice(forceRefresh: true),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: Icon(Icons.close_rounded, color: textSecondary, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),

            const SizedBox(height: 12),

            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 42),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(strokeWidth: 2.6),
                    SizedBox(height: 12),
                    Text('Loading invoice from Grocery_DB...', style: TextStyle(fontSize: 12.5)),
                  ],
                ),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, color: Color(0xFFEF4444), size: 36),
                    const SizedBox(height: 10),
                    Text(
                      'Could not load Grocery_DB data.\n$_error',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: textSecondary),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => _loadInvoice(forceRefresh: true),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (_matchedItems.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.receipt_outlined, color: textSecondary.withValues(alpha: 0.6), size: 40),
                    const SizedBox(height: 10),
                    Text(
                      'No line items found in Grocery_DB for "${widget.invoiceText}".',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Make sure the Bill No in Grocery_DB matches this invoice reference.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11.5, color: textSecondary),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: () => _loadInvoice(forceRefresh: true),
                      icon: const Icon(Icons.cloud_download_outlined, size: 16),
                      label: const Text('Sync Grocery_DB'),
                    ),
                  ],
                ),
              )
            else ...[
              // Invoice Meta Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.storefront_rounded, size: 16, color: accent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            first!.shopName.isNotEmpty ? first.shopName : 'Merchant',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '₹${IndianCurrency.format(grandTotal)}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Bill No: ${first.billNo}',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                        Text(
                          'Date: ${DateFormat('dd MMM yyyy').format(first.billDate)}',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                        Text(
                          '${_matchedItems.length} ${_matchedItems.length == 1 ? 'item' : 'items'}',
                          style: TextStyle(fontSize: 11.5, color: textSecondary),
                        ),
                        if (recipients.isNotEmpty)
                          Text(
                            'For: ${recipients.join(', ')}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Itemized list header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: Text(
                        'ITEM',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: textSecondary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 58,
                      child: Text(
                        'QTY × RATE',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: textSecondary,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        'TOTAL',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: textSecondary,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),

              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _matchedItems.length,
                  separatorBuilder: (_, _) => Divider(
                    height: 1,
                    color: borderColor.withValues(alpha: 0.6),
                  ),
                  itemBuilder: (context, index) {
                    final item = _matchedItems[index];
                    final hasRecipient = item.recipient.trim().isNotEmpty &&
                        item.recipient.trim().toLowerCase() != 'self';
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.itemName.isNotEmpty ? item.itemName : 'Unnamed Item',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: textPrimary,
                                  ),
                                ),
                                if (hasRecipient)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      'For: ${item.recipient}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: accent,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 72,
                            child: Text(
                              '${_formatQty(item.quantity)} × ₹${IndianCurrency.format(item.price)}',
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 11.5, color: textSecondary),
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 72,
                            child: Text(
                              '₹${IndianCurrency.format(item.total)}',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () {
                      final lines = <String>[
                        '${first.shopName} (${first.billNo})',
                        'Date: ${DateFormat('dd MMM yyyy').format(first.billDate)}',
                        ..._matchedItems.map(
                          (it) =>
                              '• ${it.itemName}: ${_formatQty(it.quantity)} × ₹${IndianCurrency.format(it.price)} = ₹${IndianCurrency.format(it.total)}',
                        ),
                        'Grand Total: ₹${IndianCurrency.format(grandTotal)}',
                      ];
                      Clipboard.setData(ClipboardData(text: lines.join('\n')));
                      TopIslandToast.showSnack(
                        context,
                        const SnackBar(
                          content: Text('Invoice details copied!'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy'),
                  ),
                  const Spacer(),
                  Text(
                    'Total: ₹${IndianCurrency.format(grandTotal)}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class InvoiceBadgePill extends StatelessWidget {
  final String invoiceText;
  final DateTime? transactionDate;

  const InvoiceBadgePill({
    super.key,
    required this.invoiceText,
    this.transactionDate,
  });

  @override
  Widget build(BuildContext context) {
    if (!InvoiceDetailsDialog.hasValidInvoice(invoiceText)) {
      return const SizedBox.shrink();
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => InvoiceDetailsDialog.show(
          context,
          invoiceText: invoiceText,
          transactionDate: transactionDate,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_rounded, size: 12, color: accent),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  invoiceText.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
