import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:http/http.dart' as http;
import '../models/account_mapping_model.dart';
import 'ai_transaction_service.dart';
import 'storage_service.dart';

class UpiExtractedData {
  final DateTime date;
  final String app;
  final String? name;
  final String? transactionId;
  final String? message;
  final double amount;
  final double charges;
  final String flow; // 'Withdraw', 'Deposit', 'Self Transfer'
  final String paymentType; // 'UPI', 'Credit Card', 'Wallet', 'Bank'
  final String? account;
  final String? purpose;
  final String? reference;
  final String sourceEngine;
  final String? aiError;
  final String rawText;

  const UpiExtractedData({
    required this.date,
    required this.app,
    this.name,
    this.transactionId,
    this.message,
    required this.amount,
    this.charges = 0.0,
    required this.flow,
    required this.paymentType,
    this.account,
    this.purpose,
    this.reference,
    required this.sourceEngine,
    this.aiError,
    this.rawText = '',
  });

  String buildNarration() {
    final parts = <String>[];
    if (app.isNotEmpty && app != 'UPI') {
      parts.add(app);
    }
    if (name != null && name!.trim().isNotEmpty) {
      parts.add(name!.trim());
    }
    if (message != null &&
        message!.trim().isNotEmpty &&
        message!.trim().toLowerCase() != (name ?? '').trim().toLowerCase()) {
      parts.add(message!.trim());
    }
    if (transactionId != null && transactionId!.trim().isNotEmpty) {
      parts.add('UTR: ${transactionId!.trim()}');
    }
    if (reference != null &&
        reference!.trim().isNotEmpty &&
        reference!.trim() != (transactionId ?? '').trim()) {
      parts.add('Ref: ${reference!.trim()}');
    }
    return parts.join(' - ');
  }
}

/// Extracts UPI transaction details by running on-device ML Kit OCR first (in
/// spatial reading order) and feeding ONLY the extracted OCR text to the user's
/// configured AI text models (Groq / OpenRouter / xAI / Gemini), with
/// deterministic regex parsing as an offline fallback.
class UpiImageExtractorService {
  UpiImageExtractorService._();

  static Future<UpiExtractedData> extractFromImage(
    String imagePath, {
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    List<String> knownAccounts = const [],
  }) async {
    final file = File(imagePath);
    if (!await file.exists()) {
      throw Exception('Shared image file not found');
    }

    // 1. Run On-Device ML Kit OCR and preserve spatial row/column reading order.
    final ocrText = await _recognizeSpatialText(imagePath);

    // 2. Feed the extracted OCR text to the configured AI text models.
    if (ocrText.trim().isNotEmpty) {
      final aiResult = await _extractFromOcrTextWithAi(
        ocrText: ocrText,
        accountMappings: accountMappings,
        availablePurposes: availablePurposes,
        knownAccounts: knownAccounts,
      );
      if (aiResult.data != null && aiResult.data!.amount > 0) {
        return aiResult.data!;
      }

      // 3. Offline deterministic fallback if AI keys are missing or AI failed.
      return parseRecognizedText(
        ocrText,
        accountMappings: accountMappings,
        availablePurposes: availablePurposes,
        knownAccounts: knownAccounts,
        aiError: aiResult.error,
      );
    }

    return parseRecognizedText(
      '',
      accountMappings: accountMappings,
      availablePurposes: availablePurposes,
      knownAccounts: knownAccounts,
      aiError: 'No text detected by OCR',
    );
  }

  /// Extracts text via ML Kit and sorts lines by (top Y, left X) so multi-column
  /// UPI receipts stay aligned when fed to the AI text model.
  static Future<String> _recognizeSpatialText(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final recognized = await recognizer.processImage(inputImage);
      final lines = <TextLine>[];
      for (final block in recognized.blocks) {
        lines.addAll(block.lines);
      }
      if (lines.isEmpty) return recognized.text;

      lines.sort((a, b) {
        final ay = a.boundingBox.top;
        final by = b.boundingBox.top;
        if ((ay - by).abs() <= 14) {
          return a.boundingBox.left.compareTo(b.boundingBox.left);
        }
        return ay.compareTo(by);
      });

      final rows = <List<TextLine>>[];
      for (final line in lines) {
        if (rows.isEmpty) {
          rows.add([line]);
        } else {
          final lastY = rows.last.first.boundingBox.top;
          if ((line.boundingBox.top - lastY).abs() <= 14) {
            rows.last.add(line);
          } else {
            rows.add([line]);
          }
        }
      }

      final buffer = StringBuffer();
      for (final row in rows) {
        row.sort((a, b) => a.boundingBox.left.compareTo(b.boundingBox.left));
        final joined = row
            .map((l) => l.text.trim())
            .where((t) => t.isNotEmpty)
            .join(' | ');
        if (joined.isNotEmpty) {
          buffer.writeln(joined);
        }
      }
      final spatial = buffer.toString().trim();
      return spatial.isNotEmpty ? spatial : recognized.text;
    } finally {
      await recognizer.close();
    }
  }

  static List<String> _endpointsForKey(String apiKey) {
    final k = apiKey.trim();
    if (k.startsWith('gsk_')) {
      return const ['https://api.groq.com/openai/v1/chat/completions'];
    }
    if (k.startsWith('sk-or-')) {
      return const ['https://openrouter.ai/api/v1/chat/completions'];
    }
    if (k.startsWith('xai-')) {
      return const ['https://api.x.ai/v1/chat/completions'];
    }
    return const [
      'https://api.groq.com/openai/v1/chat/completions',
      'https://openrouter.ai/api/v1/chat/completions',
      'https://api.x.ai/v1/chat/completions',
    ];
  }

  static Future<({UpiExtractedData? data, String? error})> _extractFromOcrTextWithAi({
    required String ocrText,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    required List<String> knownAccounts,
  }) async {
    final storage = StorageService.instance;
    final grokKey = (await storage.getGrokApiKey())?.trim() ?? '';
    final geminiKey = (await storage.getGeminiApiKey())?.trim() ?? '';

    if (grokKey.isEmpty && geminiKey.isEmpty) {
      return (data: null, error: 'No AI API key configured');
    }

    final prompt = _buildOcrAiPrompt(
      ocrText: ocrText,
      availablePurposes: availablePurposes,
      knownAccounts: knownAccounts,
    );

    final errors = <String>[];

    if (grokKey.isNotEmpty) {
      final selectedGrok = await storage.getSelectedGrokModel();
      final model = (selectedGrok != null && selectedGrok.isNotEmpty)
          ? selectedGrok
          : AiTransactionService.grokModelName;
      final res = await _callOpenAiText(
        apiKey: grokKey,
        model: model,
        prompt: prompt,
        ocrText: ocrText,
        accountMappings: accountMappings,
        availablePurposes: availablePurposes,
        knownAccounts: knownAccounts,
      );
      if (res.data != null) return (data: res.data, error: null);
      if (res.error != null) errors.add(res.error!);
    }

    if (geminiKey.isNotEmpty) {
      final selectedGemini = await storage.getSelectedGeminiModel();
      final candidates = <String>[
        if (selectedGemini != null && selectedGemini.isNotEmpty) selectedGemini,
        'gemini-2.5-flash',
        'gemini-2.0-flash',
        'gemini-3.6-flash',
      ];
      final seen = <String>{};
      for (final model in candidates) {
        if (!seen.add(model)) continue;
        final res = await _callGeminiText(
          apiKey: geminiKey,
          model: model,
          prompt: prompt,
          ocrText: ocrText,
          accountMappings: accountMappings,
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
        );
        if (res.data != null) return (data: res.data, error: null);
        if (res.error != null) errors.add(res.error!);
      }
    }

    return (
      data: null,
      error: errors.isNotEmpty ? errors.first : 'AI extraction returned empty',
    );
  }

  static String _buildOcrAiPrompt({
    required String ocrText,
    required List<String> availablePurposes,
    required List<String> knownAccounts,
  }) {
    final purposeList = availablePurposes.isNotEmpty
        ? availablePurposes.join(', ')
        : 'Food, Travel, Bills, Shopping, Transfer, Others';
    final accountHint = knownAccounts.isNotEmpty
        ? 'Known user accounts: ${knownAccounts.join(', ')}.'
        : '';

    return '''
Extract the UPI / payment receipt details from the following OCR text into STRICT JSON only (no markdown, no explanation).

Allowed JSON keys:
{
  "date": "YYYY-MM-DD",
  "app": "Google Pay | PhonePe | Paytm | CRED | BHIM | Amazon Pay | Navi | UPI",
  "name": "Payee or Payer name (clean, without UPI ID or status words)",
  "utr_id": "12-digit UTR / UPI Ref No / Transaction ID or null",
  "message": "User note / message / remarks if present, else null",
  "amount": 0.0,
  "charges": 0.0,
  "direction": "Withdraw | Deposit | Self Transfer",
  "mode": "UPI | Credit Card | Wallet | Bank",
  "account": "Bank/card name or last 4 digits (e.g. HDFC 4821 or 4821) if visible, else null",
  "category": "Best match from: [$purposeList]",
  "reference": "Order ID / Merchant Ref / Invoice Ref if different from utr_id, else null"
}

Rules:
- "direction": "Withdraw" if paid/sent/debited; "Deposit" if received/credited/refunded; "Self Transfer" if transferred between own accounts.
- "mode": "Credit Card" if paid via RuPay Credit Card / Credit Card / CRED card; otherwise "UPI".
- "charges": Convenience fee / platform fee / surcharge / GST amount if separate from main amount, else 0.0.
- "date": Today is ${DateTime.now().toIso8601String().split('T').first}. Use that if year/date is missing.
$accountHint

OCR TEXT:
"""
$ocrText
"""
''';
  }

  static Future<({UpiExtractedData? data, String? error})> _callOpenAiText({
    required String apiKey,
    required String model,
    required String prompt,
    required String ocrText,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    required List<String> knownAccounts,
  }) async {
    String? lastError;
    for (final endpoint in _endpointsForKey(apiKey)) {
      for (final useJsonFormat in [true, false]) {
        try {
          final bodyMap = <String, dynamic>{
            'model': model,
            'messages': [
              {
                'role': 'system',
                'content': 'You extract structured UPI receipt fields from OCR text into pure JSON only.',
              },
              {'role': 'user', 'content': prompt},
            ],
            'temperature': 0.1,
            if (useJsonFormat) 'response_format': {'type': 'json_object'},
          };

          final res = await http
              .post(
                Uri.parse(endpoint),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $apiKey',
                  if (endpoint.contains('openrouter.ai')) 'HTTP-Referer': 'https://dailyfinance.app',
                  if (endpoint.contains('openrouter.ai')) 'X-Title': 'Daily Finance',
                },
                body: jsonEncode(bodyMap),
              )
              .timeout(const Duration(seconds: 20));

          if (res.statusCode == 200) {
            final data = jsonDecode(res.body);
            final content = data['choices']?[0]?['message']?['content']?.toString() ?? '';
            final mapped = _mapAiJson(
              content,
              ocrText: ocrText,
              accountMappings: accountMappings,
              availablePurposes: availablePurposes,
              knownAccounts: knownAccounts,
              sourceEngine: 'AI ($model)',
            );
            if (mapped != null) return (data: mapped, error: null);
            lastError = '$model returned invalid JSON';
            break;
          } else {
            lastError = '$model HTTP ${res.statusCode}';
            debugPrint('UPI OCR->AI OpenAI ($endpoint / $model) HTTP ${res.statusCode}: ${res.body}');
            // Only retry without response_format if HTTP 400
            if (res.statusCode != 400) break;
          }
        } catch (e) {
          lastError = '$model error: $e';
          debugPrint('UPI OCR->AI OpenAI error ($endpoint): $e');
          break;
        }
      }
    }
    return (data: null, error: lastError);
  }

  static Future<({UpiExtractedData? data, String? error})> _callGeminiText({
    required String apiKey,
    required String model,
    required String prompt,
    required String ocrText,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    required List<String> knownAccounts,
  }) async {
    try {
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
      );
      final res = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': prompt}
                  ]
                }
              ],
              'generationConfig': {
                'temperature': 0.1,
                'responseMimeType': 'application/json',
              },
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final content = data['candidates']?[0]?['content']?['parts']?[0]?['text']?.toString() ?? '';
        final mapped = _mapAiJson(
          content,
          ocrText: ocrText,
          accountMappings: accountMappings,
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
          sourceEngine: 'AI ($model)',
        );
        if (mapped != null) return (data: mapped, error: null);
        return (data: null, error: '$model returned invalid JSON');
      }
      debugPrint('UPI OCR->AI Gemini ($model) HTTP ${res.statusCode}: ${res.body}');
      return (data: null, error: '$model HTTP ${res.statusCode}');
    } catch (e) {
      debugPrint('UPI OCR->AI Gemini error ($model): $e');
      return (data: null, error: '$model error: $e');
    }
  }

  static UpiExtractedData? _mapAiJson(
    String rawContent, {
    required String ocrText,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    required List<String> knownAccounts,
    required String sourceEngine,
  }) {
    if (rawContent.trim().isEmpty) return null;
    try {
      var cleaned = rawContent
          .replaceAll(RegExp(r'^```json\s*', caseSensitive: false), '')
          .replaceAll(RegExp(r'^```\s*'), '')
          .replaceAll(RegExp(r'\s*```$'), '')
          .trim();
      final start = cleaned.indexOf('{');
      final end = cleaned.lastIndexOf('}');
      if (start == -1 || end <= start) return null;
      cleaned = cleaned.substring(start, end + 1);

      final json = jsonDecode(cleaned) as Map<String, dynamic>;
      final amount = (json['amount'] is num)
          ? (json['amount'] as num).toDouble()
          : (double.tryParse(json['amount']?.toString().replaceAll(',', '') ?? '') ?? 0.0);
      if (amount <= 0) return null;

      final charges = (json['charges'] is num)
          ? (json['charges'] as num).toDouble()
          : (double.tryParse(json['charges']?.toString().replaceAll(',', '') ?? '') ?? 0.0);

      final parsedDate = DateTime.tryParse(json['date']?.toString() ?? '') ?? _parseDate(ocrText);

      final rawDir = (json['direction'] ?? json['flow'] ?? '').toString().toLowerCase();
      final flow = rawDir.contains('deposit') || rawDir.contains('credit') || rawDir.contains('receiv')
          ? 'Deposit'
          : (rawDir.contains('self') ? 'Self Transfer' : 'Withdraw');

      final rawMode = (json['mode'] ?? json['payment_type'] ?? '').toString().toLowerCase();
      var paymentType = rawMode.contains('credit') || rawMode.contains('rupay') || rawMode.contains('card')
          ? 'Credit Card'
          : (rawMode.contains('wallet') ? 'Wallet' : (rawMode.contains('bank') ? 'Bank' : 'UPI'));

      final accountHint = json['account']?.toString();
      var resolvedAccount = _resolveAccount(
        '$ocrText ${accountHint ?? ''}',
        accountMappings,
        knownAccounts,
        onPaymentTypeMatched: (pt) => paymentType = pt,
      );
      if ((resolvedAccount == null || resolvedAccount.isEmpty) &&
          accountHint != null &&
          accountHint.trim().isNotEmpty &&
          accountHint.trim().toLowerCase() != 'null') {
        resolvedAccount = accountHint.trim();
      }

      final rawPurpose = json['category']?.toString() ?? json['purpose']?.toString();
      final resolvedPurpose = _matchAvailablePurpose(rawPurpose, availablePurposes) ??
          _inferPurpose('${json['name'] ?? ''} ${json['message'] ?? ''} $ocrText', availablePurposes);

      final utr = _cleanNullable(json['utr_id']?.toString() ?? json['transaction_id']?.toString());
      final ref = _cleanNullable(json['reference']?.toString());
      final msg = _cleanNullable(json['message']?.toString());
      final name = _cleanNullable(json['name']?.toString());
      final app = _cleanNullable(json['app']?.toString()) ?? _detectApp(ocrText);

      return UpiExtractedData(
        date: parsedDate,
        app: app,
        name: name,
        transactionId: utr,
        message: msg,
        amount: amount,
        charges: charges,
        flow: flow,
        paymentType: paymentType,
        account: resolvedAccount,
        purpose: resolvedPurpose,
        reference: ref,
        sourceEngine: sourceEngine,
        rawText: ocrText,
      );
    } catch (e) {
      debugPrint('UPI AI JSON parse error: $e');
      return null;
    }
  }

  static String? _cleanNullable(String? v) {
    if (v == null) return null;
    final t = v.trim();
    if (t.isEmpty || t.toLowerCase() == 'null' || t.toLowerCase() == 'n/a' || t == '-') {
      return null;
    }
    return t;
  }

  static String? _matchAvailablePurpose(String? candidate, List<String> availablePurposes) {
    if (candidate == null || candidate.trim().isEmpty) return null;
    final low = candidate.trim().toLowerCase();
    for (final p in availablePurposes) {
      if (p.toLowerCase() == low) return p;
    }
    for (final p in availablePurposes) {
      if (p.toLowerCase().contains(low) || low.contains(p.toLowerCase())) return p;
    }
    return null;
  }

  /// Deterministic offline fallback parser (also unit-testable).
  static UpiExtractedData parseRecognizedText(
    String rawText, {
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    List<String> knownAccounts = const [],
    String? aiError,
  }) {
    final normalized = rawText.replaceAll('\r', '\n');
    final lines = normalized
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final app = _detectApp(normalized);
    final amount = _extractAmount(normalized);
    final charges = _extractCharges(normalized);
    final flow = _detectFlow(normalized);
    final date = _parseDate(normalized);
    final txnId = _extractTransactionId(normalized);
    final name = _extractName(lines, app);

    var paymentType = RegExp(r'\b(credit\s*card|rupay)\b', caseSensitive: false).hasMatch(normalized)
        ? 'Credit Card'
        : 'UPI';

    final account = _resolveAccount(
      normalized,
      accountMappings,
      knownAccounts,
      onPaymentTypeMatched: (pt) => paymentType = pt,
    );

    final purpose = _inferPurpose('${name ?? ''} $normalized', availablePurposes);

    return UpiExtractedData(
      date: date,
      app: app,
      name: name,
      transactionId: txnId,
      amount: amount,
      charges: charges,
      flow: flow,
      paymentType: paymentType,
      account: account,
      purpose: purpose,
      sourceEngine: 'On-Device OCR',
      aiError: aiError,
      rawText: rawText,
    );
  }

  static String _detectApp(String text) {
    final low = text.toLowerCase();
    if (low.contains('phonepe')) return 'PhonePe';
    if (low.contains('google pay') || low.contains('gpay') || low.contains('@ok')) {
      return 'Google Pay';
    }
    if (low.contains('paytm')) return 'Paytm';
    if (low.contains('cred')) return 'CRED';
    if (low.contains('bhim')) return 'BHIM';
    if (low.contains('amazon pay')) return 'Amazon Pay';
    if (low.contains('navi')) return 'Navi';
    return 'UPI';
  }

  static double _extractAmount(String text) {
    final rupeeMatches = RegExp(r'[₹]\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)').allMatches(text);
    final candidates = <double>[];
    for (final m in rupeeMatches) {
      final val = double.tryParse((m.group(1) ?? '').replaceAll(',', ''));
      if (val != null && val > 0 && val < 10000000) candidates.add(val);
    }
    if (candidates.isNotEmpty) return candidates.first;

    final rsMatches = RegExp(
      r'\b(?:rs\.?|inr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).allMatches(text);
    for (final m in rsMatches) {
      final val = double.tryParse((m.group(1) ?? '').replaceAll(',', ''));
      if (val != null && val > 0 && val < 10000000) return val;
    }
    return 0.0;
  }

  static double _extractCharges(String text) {
    final m = RegExp(
      r'(?:convenience\s*fee|platform\s*fee|charges?|surcharge|fee)\s*[:\-]?\s*[₹rs.\s]*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    if (m != null) {
      return double.tryParse((m.group(1) ?? '').replaceAll(',', '')) ?? 0.0;
    }
    return 0.0;
  }

  static String _detectFlow(String text) {
    final low = text.toLowerCase();
    if (low.contains('received from') ||
        low.contains('credited to') ||
        low.contains('payment received') ||
        low.contains('money received') ||
        low.contains('refund')) {
      return 'Deposit';
    }
    if (low.contains('self transfer') || low.contains('own account')) {
      return 'Self Transfer';
    }
    return 'Withdraw';
  }

  static String? _extractTransactionId(String text) {
    final utr = RegExp(
      r'(?:utr|upi\s*ref(?:\s*no)?|upi\s*transaction\s*id|transaction\s*id|ref\s*(?:id|no))\s*[:\-#]?\s*([A-Z0-9]{8,26})',
      caseSensitive: false,
    ).firstMatch(text);
    if (utr != null) return utr.group(1);

    final twelveDigit = RegExp(r'\b([0-9]{12})\b').firstMatch(text);
    return twelveDigit?.group(1);
  }

  static String? _extractName(List<String> lines, String app) {
    for (int i = 0; i < lines.length; i++) {
      final low = lines[i].toLowerCase();
      if (low == 'paid to' ||
          low == 'sent to' ||
          low == 'received from' ||
          low == 'from' ||
          low == 'to') {
        if (i + 1 < lines.length) {
          final next = lines[i + 1];
          if (!next.contains('@') && !RegExp(r'^[₹0-9]').hasMatch(next)) {
            return next;
          }
        }
      }
      final inline = RegExp(
        r'^(?:paid to|sent to|received from)\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(lines[i]);
      if (inline != null) {
        final candidate = inline.group(1)?.trim();
        if (candidate != null && candidate.isNotEmpty && !candidate.contains('@')) {
          return candidate;
        }
      }
    }

    for (final line in lines) {
      if (line.contains('@')) continue;
      if (line.toLowerCase().contains(app.toLowerCase())) continue;
      if (RegExp(r'^(transaction|payment|completed|successful|debited|credited|utr|upi|[₹0-9])',
              caseSensitive: false)
          .hasMatch(line)) {
        continue;
      }
      if (line.length >= 3 && line.length <= 40) return line;
    }
    return null;
  }

  static DateTime _parseDate(String text) {
    final now = DateTime.now();
    const months = {
      'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
      'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
    };

    final named = RegExp(
      r'\b(\d{1,2})\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s,]*(\d{2,4})?\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (named != null) {
      final day = int.tryParse(named.group(1) ?? '');
      final month = months[(named.group(2) ?? '').toLowerCase()];
      var year = int.tryParse(named.group(3) ?? '') ?? now.year;
      if (year < 100) year += 2000;
      if (day != null && month != null) {
        return DateTime(year, month, day);
      }
    }

    final numeric = RegExp(r'\b(\d{1,2})[/\-](\d{1,2})[/\-](\d{2,4})\b').firstMatch(text);
    if (numeric != null) {
      final day = int.tryParse(numeric.group(1) ?? '');
      final month = int.tryParse(numeric.group(2) ?? '');
      var year = int.tryParse(numeric.group(3) ?? '') ?? now.year;
      if (year < 100) year += 2000;
      if (day != null && month != null && month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return DateTime(year, month, day);
      }
    }
    return now;
  }

  static String? _resolveAccount(
    String text,
    List<AccountNumberMapping> mappings,
    List<String> knownAccounts, {
    required void Function(String paymentType) onPaymentTypeMatched,
  }) {
    final low = text.toLowerCase();
    for (final m in mappings) {
      final pattern = m.pattern.trim().toLowerCase();
      if (pattern.isEmpty) continue;
      if (low.contains(pattern)) {
        if (m.paymentType != null && m.paymentType!.isNotEmpty) {
          onPaymentTypeMatched(m.paymentType!);
        }
        return m.accountName;
      }
    }
    for (final acc in knownAccounts) {
      final a = acc.trim().toLowerCase();
      if (a.isNotEmpty && low.contains(a)) return acc;
    }
    return null;
  }

  static String? _inferPurpose(String text, List<String> availablePurposes) {
    if (availablePurposes.isEmpty) return null;
    final low = text.toLowerCase();
    const keywordMap = <String, List<String>>{
      'Food': ['swiggy', 'zomato', 'restaurant', 'cafe', 'tea', 'coffee', 'food', 'bakery', 'hotel'],
      'Travel': ['uber', 'ola', 'rapido', 'irctc', 'metro', 'fuel', 'petrol', 'diesel', 'flight', 'bus'],
      'Shopping': ['amazon', 'flipkart', 'myntra', 'meesho', 'mart', 'store', 'retail'],
      'Bills': ['electricity', 'recharge', 'airtel', 'jio', 'vi ', 'broadband', 'water', 'gas', 'bill'],
      'Health': ['pharmacy', 'medical', 'hospital', 'clinic', 'apollo', 'medplus'],
      'Entertainment': ['netflix', 'spotify', 'bookmyshow', 'prime', 'hotstar', 'movie'],
    };
    for (final entry in keywordMap.entries) {
      if (entry.value.any((k) => low.contains(k))) {
        final match = availablePurposes.firstWhere(
          (p) => p.toLowerCase() == entry.key.toLowerCase(),
          orElse: () => '',
        );
        if (match.isNotEmpty) return match;
      }
    }
    return null;
  }
}
