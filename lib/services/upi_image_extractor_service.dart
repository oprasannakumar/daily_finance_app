import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/account_mapping_model.dart';
import 'storage_service.dart';

class ExtractedUpiData {
  final DateTime date;
  final String app;
  final String name;
  final String transactionId;
  final String msg;
  final double amount;
  final double charges;
  final String flow; // 'Withdraw' or 'Deposit'
  final String paymentType;
  final String? account;
  final String? purpose;
  final String sourceEngine;

  const ExtractedUpiData({
    required this.date,
    required this.app,
    required this.name,
    required this.transactionId,
    required this.msg,
    required this.amount,
    this.charges = 0.0,
    required this.flow,
    this.paymentType = 'UPI',
    this.account,
    this.purpose,
    this.sourceEngine = 'On-Device OCR',
  });

  String buildNarration() {
    final parts = <String>[];
    final cleanName = name.trim();
    final cleanMsg = msg.trim();
    if (cleanName.isNotEmpty && cleanName.toUpperCase() != 'N/A') {
      parts.add(flow == 'Deposit' ? 'Received from $cleanName' : 'Paid to $cleanName');
    }
    if (cleanMsg.isNotEmpty && cleanMsg.toLowerCase() != 'null') {
      parts.add(cleanMsg);
    }
    if (transactionId.trim().isNotEmpty && transactionId.trim().toUpperCase() != 'N/A') {
      parts.add('Ref: ${transactionId.trim()}');
    } else if (app.trim().isNotEmpty && app.trim() != 'UPI') {
      parts.add('via ${app.trim()}');
    }
    if (parts.isEmpty) return 'UPI Transaction';
    return parts.join(' • ');
  }
}

/// 3-tier UPI screenshot extraction pipeline adapted from upi_extractor:
/// 1. Groq Vision (if configured)
/// 2. Gemini Vision (if configured)
/// 3. On-Device ML Kit OCR + deterministic UPI parser (offline fallback)
class UpiImageExtractorService {
  UpiImageExtractorService._();

  static const String _groqVisionModel = 'meta-llama/llama-4-scout-17b-16e-instruct';
  static const String _defaultGrokTextModel = 'qwen/qwen3.8-27b';
  static const List<String> _geminiFallbackModels = [
    'gemini-2.5-flash',
    'gemini-2.0-flash',
    'gemini-3.6-flash',
  ];

  static List<String> _endpointsForKey(String key) {
    final k = key.trim();
    if (k.startsWith('gsk_')) return const ['https://api.groq.com/openai/v1/chat/completions'];
    if (k.startsWith('sk-or-')) return const ['https://openrouter.ai/api/v1/chat/completions'];
    if (k.startsWith('xai-')) return const ['https://api.x.ai/v1/chat/completions'];
    return const [
      'https://api.groq.com/openai/v1/chat/completions',
      'https://openrouter.ai/api/v1/chat/completions',
      'https://api.x.ai/v1/chat/completions',
    ];
  }

  static Future<ExtractedUpiData> extractFromImage(
    String imagePath, {
    List<AccountNumberMapping> accountMappings = const [],
    List<String> availablePurposes = const [],
    void Function(String status)? onStatus,
  }) async {
    final bytes = await File(imagePath).readAsBytes();
    final mimeType = imagePath.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
    final storage = StorageService.instance;
    final groqKey = (await storage.getGrokApiKey())?.trim() ?? '';
    final geminiKey = (await storage.getGeminiApiKey())?.trim() ?? '';
    final selectedGrokModel = (await storage.getSelectedGrokModel())?.trim();
    final selectedGeminiModel = (await storage.getSelectedGeminiModel())?.trim();

    // 1. Try Groq / OpenRouter / xAI Vision if configured
    if (groqKey.isNotEmpty) {
      final visionModels = <String>{
        if (selectedGrokModel != null &&
            selectedGrokModel.isNotEmpty &&
            (selectedGrokModel.contains('vision') ||
                selectedGrokModel.contains('llama-4') ||
                selectedGrokModel.contains('grok-2-vision')))
          selectedGrokModel,
        _groqVisionModel,
      }.toList();

      for (final endpoint in _endpointsForKey(groqKey)) {
        for (final model in visionModels) {
          try {
            onStatus?.call('Extracting UPI screenshot with AI Vision ($model)...');
            final res = await _extractWithOpenAiVision(
              endpoint: endpoint,
              model: model,
              bytes: bytes,
              mimeType: mimeType,
              apiKey: groqKey,
              accountMappings: accountMappings,
              availablePurposes: availablePurposes,
            );
            if (res != null && res.amount > 0) return res;
          } catch (e) {
            debugPrint('AI Vision ($endpoint / $model) failed: $e');
          }
        }
      }
    }

    // 2. Fallback to Gemini Vision if configured
    if (geminiKey.isNotEmpty) {
      final geminiModels = <String>{
        if (selectedGeminiModel != null && selectedGeminiModel.isNotEmpty) selectedGeminiModel,
        ..._geminiFallbackModels,
      }.toList();

      for (final model in geminiModels) {
        try {
          onStatus?.call('Extracting UPI screenshot with Gemini Vision ($model)...');
          final res = await _extractWithGeminiVision(
            model: model,
            bytes: bytes,
            mimeType: mimeType,
            apiKey: geminiKey,
            accountMappings: accountMappings,
            availablePurposes: availablePurposes,
          );
          if (res != null && res.amount > 0) return res;
        } catch (e) {
          debugPrint('Gemini Vision ($model) failed: $e');
        }
      }
    }

    // 3. Run On-Device ML Kit OCR to get raw text
    onStatus?.call('Running on-device OCR...');
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    String rawText = '';
    try {
      final recognized = await recognizer.processImage(inputImage);
      rawText = recognized.text;
    } finally {
      await recognizer.close();
    }

    // 4. Try AI Text extraction on the OCR text using the user's working text AI model
    if (rawText.trim().isNotEmpty && (groqKey.isNotEmpty || geminiKey.isNotEmpty)) {
      if (groqKey.isNotEmpty) {
        final textModel = (selectedGrokModel != null && selectedGrokModel.isNotEmpty)
            ? selectedGrokModel
            : _defaultGrokTextModel;
        for (final endpoint in _endpointsForKey(groqKey)) {
          try {
            onStatus?.call('Parsing OCR text with AI ($textModel)...');
            final res = await _extractFromOcrTextWithOpenAi(
              endpoint: endpoint,
              model: textModel,
              ocrText: rawText,
              apiKey: groqKey,
              accountMappings: accountMappings,
              availablePurposes: availablePurposes,
            );
            if (res != null && res.amount > 0) return res;
          } catch (e) {
            debugPrint('AI Text OCR ($endpoint / $textModel) failed: $e');
          }
        }
      }

      if (geminiKey.isNotEmpty) {
        final geminiModels = <String>{
          if (selectedGeminiModel != null && selectedGeminiModel.isNotEmpty) selectedGeminiModel,
          ..._geminiFallbackModels,
        }.toList();
        for (final model in geminiModels) {
          try {
            onStatus?.call('Parsing OCR text with Gemini ($model)...');
            final res = await _extractFromOcrTextWithGemini(
              model: model,
              ocrText: rawText,
              apiKey: geminiKey,
              accountMappings: accountMappings,
              availablePurposes: availablePurposes,
            );
            if (res != null && res.amount > 0) return res;
          } catch (e) {
            debugPrint('Gemini Text OCR ($model) failed: $e');
          }
        }
      }
    }

    // 5. Offline deterministic UPI parser fallback
    return parseRecognizedText(
      rawText,
      accountMappings: accountMappings,
      availablePurposes: availablePurposes,
    );
  }

  static String _buildVisionPrompt(List<String> availablePurposes) {
    final purposeList = availablePurposes.isNotEmpty ? availablePurposes.join(', ') : 'Food, Shopping, Travel, Bills, Others';
    return '''
Extract the UPI / bank payment details from this transaction screenshot and return ONLY valid JSON with these exact keys:
{
  "date": "YYYY-MM-DD",
  "app": "PhonePe | Google Pay | Paytm | CRED | BHIM | Amazon Pay | UPI",
  "name": "Payee or sender name",
  "id": "UTR or Transaction ID (empty string if none)",
  "msg": "Payment note/message (empty string if none)",
  "amount": 0.0,
  "charges": 0.0,
  "direction": "OUT or IN",
  "accountDigits": "Last 4 digits of bank/card account if visible (empty string if none)",
  "paymentType": "UPI | Credit Card | Debit Card | Net | Wallets",
  "purpose": "Best match from: [$purposeList]"
}
Rules:
- amount must be the main transaction amount as a number (not fees/charges).
- direction is IN for money received/credited, OUT for paid/debited/sent.
- Return ONLY raw JSON without markdown fences.
''';
  }

  static Future<ExtractedUpiData?> _extractWithOpenAiVision({
    required String endpoint,
    required String model,
    required Uint8List bytes,
    required String mimeType,
    required String apiKey,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
  }) async {
    final b64 = base64Encode(bytes);
    final res = await http
        .post(
          Uri.parse(endpoint),
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': model,
            'temperature': 0.0,
            'messages': [
              {
                'role': 'user',
                'content': [
                  {'type': 'text', 'text': _buildVisionPrompt(availablePurposes)},
                  {
                    'type': 'image_url',
                    'image_url': {'url': 'data:$mimeType;base64,$b64'},
                  },
                ],
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (res.statusCode != 200) {
      debugPrint('OpenAI Vision ($endpoint / $model) HTTP ${res.statusCode}: ${res.body}');
      return null;
    }
    final body = jsonDecode(res.body);
    final raw = body['choices']?[0]?['message']?['content']?.toString() ?? '';
    return _fromAiJson(
      raw,
      sourceEngine: 'AI Vision ($model)',
      accountMappings: accountMappings,
      availablePurposes: availablePurposes,
    );
  }

  static Future<ExtractedUpiData?> _extractWithGeminiVision({
    required String model,
    required Uint8List bytes,
    required String mimeType,
    required String apiKey,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
  }) async {
    final b64 = base64Encode(bytes);
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );
    final res = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': _buildVisionPrompt(availablePurposes)},
                  {
                    'inline_data': {'mime_type': mimeType, 'data': b64},
                  },
                ],
              },
            ],
            'generationConfig': {'temperature': 0.0},
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (res.statusCode != 200) {
      debugPrint('Gemini Vision ($model) HTTP ${res.statusCode}: ${res.body}');
      return null;
    }
    final data = jsonDecode(res.body);
    final raw = data['candidates']?[0]?['content']?['parts']?[0]?['text']?.toString() ?? '';
    return _fromAiJson(
      raw,
      sourceEngine: 'Gemini Vision ($model)',
      accountMappings: accountMappings,
      availablePurposes: availablePurposes,
    );
  }

  static Future<ExtractedUpiData?> _extractFromOcrTextWithOpenAi({
    required String endpoint,
    required String model,
    required String ocrText,
    required String apiKey,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
  }) async {
    final res = await http
        .post(
          Uri.parse(endpoint),
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': model,
            'temperature': 0.0,
            'messages': [
              {
                'role': 'user',
                'content': '${_buildVisionPrompt(availablePurposes)}\n\nOCR TEXT FROM UPI SCREENSHOT:\n$ocrText',
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (res.statusCode != 200) {
      debugPrint('AI OCR Text ($endpoint / $model) HTTP ${res.statusCode}: ${res.body}');
      return null;
    }
    final body = jsonDecode(res.body);
    final raw = body['choices']?[0]?['message']?['content']?.toString() ?? '';
    return _fromAiJson(
      raw,
      sourceEngine: 'AI ($model)',
      accountMappings: accountMappings,
      availablePurposes: availablePurposes,
    );
  }

  static Future<ExtractedUpiData?> _extractFromOcrTextWithGemini({
    required String model,
    required String ocrText,
    required String apiKey,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
    );
    final res = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': '${_buildVisionPrompt(availablePurposes)}\n\nOCR TEXT FROM UPI SCREENSHOT:\n$ocrText'},
                ],
              },
            ],
            'generationConfig': {'temperature': 0.0},
          }),
        )
        .timeout(const Duration(seconds: 25));

    if (res.statusCode != 200) {
      debugPrint('Gemini OCR Text ($model) HTTP ${res.statusCode}: ${res.body}');
      return null;
    }
    final data = jsonDecode(res.body);
    final raw = data['candidates']?[0]?['content']?['parts']?[0]?['text']?.toString() ?? '';
    return _fromAiJson(
      raw,
      sourceEngine: 'Gemini ($model)',
      accountMappings: accountMappings,
      availablePurposes: availablePurposes,
    );
  }

  static ExtractedUpiData? _fromAiJson(
    String raw, {
    required String sourceEngine,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
  }) {
    String clean = raw.trim();
    final match = RegExp(r'\{[\s\S]*\}').firstMatch(clean);
    if (match != null) clean = match.group(0)!;
    final parsed = jsonDecode(clean);
    if (parsed is! Map<String, dynamic>) return null;

    final amount = (parsed['amount'] is num)
        ? (parsed['amount'] as num).toDouble()
        : double.tryParse(parsed['amount']?.toString().replaceAll(',', '') ?? '') ?? 0.0;
    final charges = (parsed['charges'] is num)
        ? (parsed['charges'] as num).toDouble()
        : double.tryParse(parsed['charges']?.toString().replaceAll(',', '') ?? '') ?? 0.0;

    final dir = (parsed['direction']?.toString() ?? 'OUT').toUpperCase();
    final flow = dir.contains('IN') ? 'Deposit' : 'Withdraw';

    DateTime date = DateTime.now();
    final dateStr = parsed['date']?.toString().trim() ?? '';
    if (dateStr.isNotEmpty) {
      date = _tryParseDate(dateStr) ?? DateTime.now();
    }

    final accDigits = parsed['accountDigits']?.toString().trim() ?? '';
    String? resolvedAccount;
    String resolvedType = parsed['paymentType']?.toString().trim() ?? 'UPI';
    if (resolvedType.isEmpty) resolvedType = 'UPI';

    if (accDigits.isNotEmpty && accountMappings.isNotEmpty) {
      final mapped = _matchAccountMapping(accDigits, accountMappings);
      if (mapped != null) {
        resolvedAccount = mapped.accountName;
        if (mapped.paymentType != null && mapped.paymentType!.isNotEmpty) {
          resolvedType = mapped.paymentType!;
        }
      }
    }

    final rawPurpose = parsed['purpose']?.toString().trim() ?? '';
    String? matchedPurpose;
    if (rawPurpose.isNotEmpty && availablePurposes.isNotEmpty) {
      matchedPurpose = availablePurposes.firstWhere(
        (p) => p.toLowerCase() == rawPurpose.toLowerCase(),
        orElse: () => '',
      );
      if (matchedPurpose.isEmpty) matchedPurpose = null;
    }

    return ExtractedUpiData(
      date: date,
      app: parsed['app']?.toString().trim() ?? 'UPI',
      name: parsed['name']?.toString().trim() ?? '',
      transactionId: parsed['id']?.toString().trim() ?? '',
      msg: parsed['msg']?.toString().trim() ?? '',
      amount: amount,
      charges: charges,
      flow: flow,
      paymentType: resolvedType,
      account: resolvedAccount,
      purpose: matchedPurpose,
      sourceEngine: sourceEngine,
    );
  }

  /// Deterministic on-device UPI OCR parser ported from upi_extractor.
  static ExtractedUpiData parseRecognizedText(
    String rawText, {
    List<AccountNumberMapping> accountMappings = const [],
    List<String> availablePurposes = const [],
  }) {
    final lines = rawText
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final lowerText = rawText.toLowerCase();

    String app = 'UPI';
    if (lowerText.contains('phonepe') || lowerText.contains('@ybl') || lowerText.contains('@ibl')) {
      app = 'PhonePe';
    } else if (lowerText.contains('google pay') || lowerText.contains('gpay') || lowerText.contains('@ok')) {
      app = 'Google Pay';
    } else if (lowerText.contains('paytm')) {
      app = 'Paytm';
    } else if (lowerText.contains('cred')) {
      app = 'CRED';
    } else if (lowerText.contains('bhim')) {
      app = 'BHIM';
    } else if (lowerText.contains('amazon pay') || lowerText.contains('@apl')) {
      app = 'Amazon Pay';
    }

    String flow = 'Withdraw';
    if (lowerText.contains('received from') ||
        lowerText.contains('credited to') ||
        lowerText.contains('received successfully')) {
      flow = 'Deposit';
    }

    String extractedAccDigits = '';
    final maskedMatch = RegExp(r'[xX*]{2,}(\d{2,4})').firstMatch(rawText);
    if (maskedMatch != null) {
      extractedAccDigits = maskedMatch.group(1)!;
    } else {
      final debitIndex = lines.indexWhere((l) => l.toLowerCase().contains('debited from'));
      if (debitIndex != -1 && debitIndex + 1 < lines.length) {
        final numMatch = RegExp(r'(\d{2,4})').firstMatch(lines[debitIndex + 1]);
        if (numMatch != null) extractedAccDigits = numMatch.group(1)!;
      }
    }

    double charges = 0.0;
    double baseRechargeAmount = 0.0;
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();
      if (lower.contains('recharge amount') ||
          lower.contains('bill amount') ||
          lower.contains('order amount') ||
          lower.contains('base amount')) {
        final m = RegExp(r'[₹\u20B9\+\s]*([0-9,]+(?:\.[0-9]{1,2})?)').firstMatch(line);
        if (m != null) {
          final val = double.tryParse(m.group(1)!.replaceAll(',', '')) ?? 0;
          if (val > 0) baseRechargeAmount = val;
        }
      }
      if (lower.contains('fee') ||
          lower.contains('convenience') ||
          lower.contains('service charge') ||
          lower.contains('platform fee')) {
        final matches = RegExp(r'(?:[\+\₹\u20B9\s]|^)([0-9]+(?:\.[0-9]{1,2})?)\b').allMatches(line);
        for (final match in matches) {
          final val = double.tryParse(match.group(1)!) ?? 0;
          if (val > 0 && val < 500) {
            charges += val;
            break;
          }
        }
      }
    }

    final amount = baseRechargeAmount > 0
        ? baseRechargeAmount
        : _extractAmount(lines, extractedAccDigits);

    DateTime date = DateTime.now();
    final matchNamed = RegExp(
      r'(\d{1,2}\s+(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{4})',
      caseSensitive: false,
    ).firstMatch(rawText);
    if (matchNamed != null) {
      date = _tryParseDate(matchNamed.group(1)!) ?? date;
    } else {
      final matchNumeric = RegExp(r'(\d{1,2})[-/](\d{1,2})[-/](\d{2,4})').firstMatch(rawText);
      if (matchNumeric != null) {
        final day = matchNumeric.group(1)!.padLeft(2, '0');
        final month = matchNumeric.group(2)!.padLeft(2, '0');
        var year = matchNumeric.group(3)!;
        if (year.length == 2) year = '20$year';
        date = _tryParseDate('$day-$month-$year') ?? date;
      }
    }

    String name = '';
    final bnMatch = RegExp(r'Banking Name\s*[:\-]?\s*([A-Za-z\s\.\-_]+)', caseSensitive: false)
        .firstMatch(rawText);
    if (bnMatch != null) {
      final bn = bnMatch.group(1)!.trim();
      if (_isValidPersonName(bn)) name = bn;
    }
    if (name.isEmpty) {
      int upiIndex = lines.indexWhere((l) => l.contains('@') && !l.contains(' '));
      if (upiIndex == -1) upiIndex = lines.indexWhere((l) => l.contains('@'));
      if (upiIndex > 0) {
        final candidate = _cleanNameCandidate(lines[upiIndex - 1]);
        if (_isValidPersonName(candidate)) name = candidate;
      }
    }
    if (name.isEmpty) {
      final paidToIndex = lines.indexWhere((l) {
        final lower = l.toLowerCase();
        return lower == 'paid to' ||
            lower.startsWith('paid to') ||
            lower == 'transfer to' ||
            lower.startsWith('received from');
      });
      if (paidToIndex != -1) {
        for (int i = paidToIndex + 1; i < lines.length && i <= paidToIndex + 4; i++) {
          final cleaned = _cleanNameCandidate(lines[i]);
          if (_isValidPersonName(cleaned)) {
            name = cleaned;
            break;
          }
        }
      }
    }

    String id = '';
    final phonePeMatch = RegExp(r'((?:NB|T)\d{18,25})').firstMatch(rawText);
    if (phonePeMatch != null) {
      id = phonePeMatch.group(1)!;
    } else {
      final tidIndex = lines.indexWhere((l) => l.toLowerCase().contains('transaction id'));
      if (tidIndex != -1 && tidIndex + 1 < lines.length) {
        final cand = lines[tidIndex + 1].replaceAll(' ', '');
        if (RegExp(r'^[A-Za-z0-9]{12,30}$').hasMatch(cand)) id = cand;
      }
    }
    if (id.isEmpty) {
      final utrMatch = RegExp(r'UTR[:\s]+(\d{12})', caseSensitive: false).firstMatch(rawText);
      if (utrMatch != null) id = utrMatch.group(1)!;
    }

    String msg = '';
    final msgIndex = lines.indexWhere((l) => l.toLowerCase() == 'message' || l.toLowerCase() == 'note');
    if (msgIndex != -1 && msgIndex + 1 < lines.length) {
      final cand = lines[msgIndex + 1];
      if (!cand.toLowerCase().contains('transaction') &&
          !cand.toLowerCase().contains('debited') &&
          !cand.toLowerCase().contains('paid to')) {
        msg = cand;
      }
    }
    if (msg.isEmpty && lowerText.contains('recharge')) {
      msg = 'Mobile Recharge';
    }

    String? account;
    String paymentType = 'UPI';
    if (extractedAccDigits.isNotEmpty && accountMappings.isNotEmpty) {
      final mapped = _matchAccountMapping(extractedAccDigits, accountMappings);
      if (mapped != null) {
        account = mapped.accountName;
        if (mapped.paymentType != null && mapped.paymentType!.isNotEmpty) {
          paymentType = mapped.paymentType!;
        }
      }
    }

    final purpose = _inferPurpose('$msg $name $rawText', availablePurposes);

    return ExtractedUpiData(
      date: date,
      app: app,
      name: name,
      transactionId: id,
      msg: msg,
      amount: amount,
      charges: charges,
      flow: flow,
      paymentType: paymentType,
      account: account,
      purpose: purpose,
      sourceEngine: 'On-Device OCR',
    );
  }

  static AccountNumberMapping? _matchAccountMapping(
    String textOrDigits,
    List<AccountNumberMapping> mappings,
  ) {
    final normalized = textOrDigits.trim();
    return AccountNumberMapping.resolve('$normalized XX$normalized', mappings);
  }

  static String? _inferPurpose(String text, List<String> availablePurposes) {
    if (availablePurposes.isEmpty) return null;
    final lower = text.toLowerCase();
    for (final p in availablePurposes) {
      final pLower = p.toLowerCase();
      if (pLower != 'other' && pLower != 'others' && lower.contains(pLower)) {
        return p;
      }
    }
    const keywordMap = <String, List<String>>{
      'Food': ['swiggy', 'zomato', 'restaurant', 'cafe', 'hotel', 'food', 'bakery', 'chai', 'tea', 'coffee'],
      'Fuel': ['petrol', 'diesel', 'fuel', 'hpcl', 'bpcl', 'iocl', 'indian oil', 'shell'],
      'Groceries': ['mart', 'dmart', 'supermarket', 'grocery', 'kirana', 'zepto', 'blinkit', 'instamart'],
      'Shopping': ['amazon', 'flipkart', 'myntra', 'ajio', 'mall', 'store'],
      'Recharge': ['recharge', 'jio', 'airtel', 'vi ', 'bsnl', 'dth'],
      'Bills': ['electricity', 'water bill', 'gas', 'broadband', 'wifi', 'bill'],
      'Travel': ['uber', 'ola', 'rapido', 'irctc', 'metro', 'bus', 'train', 'flight'],
    };
    for (final entry in keywordMap.entries) {
      if (entry.value.any(lower.contains)) {
        final match = availablePurposes.firstWhere(
          (p) => p.toLowerCase().contains(entry.key.toLowerCase()),
          orElse: () => '',
        );
        if (match.isNotEmpty) return match;
      }
    }
    return null;
  }

  static double _extractAmount(List<String> lines, String accDigits) {
    final debitLineIdx = lines.indexWhere((l) =>
        l.contains('XXXXXX') ||
        l.contains('xxxxxx') ||
        (accDigits.isNotEmpty && l.contains(accDigits) && (l.contains('X') || l.contains('x') || l.contains('*'))));

    if (debitLineIdx != -1) {
      for (int i = debitLineIdx; i <= debitLineIdx + 1 && i < lines.length; i++) {
        String cleaned = lines[i];
        if (accDigits.isNotEmpty) cleaned = cleaned.replaceAll(accDigits, '');
        cleaned = cleaned.replaceAll(RegExp(r'[xX*]{2,}'), '');
        final matches = RegExp(r'([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)')
            .allMatches(cleaned);
        for (final m in matches) {
          final val = double.tryParse(m.group(1)!.replaceAll(',', '')) ?? 0;
          if (val > 0 && val < 10000000) return val;
        }
      }
    }

    final currencyRegex = RegExp(
      r'(?:[₹\u20B9]|INR|Rs\.?|Re\.?|[F\?\*=\~])\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    );
    final candidateAmounts = <double>[];
    for (final line in lines) {
      if (line.contains('KB/s') ||
          line.contains('MB/s') ||
          line.contains('5G') ||
          line.contains('4G') ||
          (line.contains('%') && !line.contains('₹')) ||
          line.contains('VoLTE')) {
        continue;
      }
      for (final m in currencyRegex.allMatches(line)) {
        final val = double.tryParse(m.group(1)!.replaceAll(',', '')) ?? 0;
        if (val > 0 && val < 10000000) candidateAmounts.add(val);
      }
    }
    if (candidateAmounts.isNotEmpty) {
      final freq = <double, int>{};
      for (final a in candidateAmounts) {
        freq[a] = (freq[a] ?? 0) + 1;
      }
      final sorted = freq.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      return sorted.first.key;
    }

    for (final line in lines) {
      if (line.contains('KB/s') ||
          line.contains('MB/s') ||
          line.contains('5G') ||
          line.contains('4G') ||
          line.contains('UTR') ||
          line.contains('ID') ||
          line.contains('PM') ||
          line.contains('AM')) {
        continue;
      }
      for (final m in RegExp(r'\b([0-9]{2,6}(?:\.[0-9]{1,2})?)\b').allMatches(line)) {
        final str = m.group(1)!;
        if (str == accDigits || str == '2024' || str == '2025' || str == '2026' || str == '2027') {
          continue;
        }
        final val = double.tryParse(str) ?? 0;
        if (val > 0) return val;
      }
    }
    return 0.0;
  }

  static String _cleanNameCandidate(String line) {
    String text = line.trim();
    text = text.replaceAll(RegExp(r'[₹\u20B9INRrs\.\s0-9,]+$'), '').trim();
    final parts = text.split(' ');
    if (parts.length > 1 && parts.first.length <= 2 && parts.first == parts.first.toUpperCase()) {
      text = parts.sublist(1).join(' ').trim();
    }
    return text;
  }

  static bool _isValidPersonName(String candidate) {
    final lower = candidate.toLowerCase().trim();
    if (lower.length < 3 || lower.length > 40) return false;
    if (lower.contains('am') || lower.contains('pm') || lower.contains(':')) return false;
    const months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec', '202', '203'];
    if (months.any(lower.contains)) return false;
    const stopWords = [
      'transaction', 'successful', 'failed', 'transfer', 'details', 'paid to',
      'debited', 'credited', 'message', 'view', 'history', 'split', 'share', 'receipt',
    ];
    if (stopWords.any(lower.contains)) return false;
    final digitCount = candidate.replaceAll(RegExp(r'[^0-9]'), '').length;
    return digitCount <= 3;
  }

  static DateTime? _tryParseDate(String input) {
    final s = input.trim();
    if (s.isEmpty) return null;
    const formats = [
      'yyyy-MM-dd',
      'dd/MMM/yyyy',
      'd/MMM/yyyy',
      'dd-MMM-yyyy',
      'd-MMM-yyyy',
      'dd MMM yyyy',
      'd MMM yyyy',
      'dd-MM-yyyy',
      'd-M-yyyy',
      'dd/MM/yyyy',
      'd/M/yyyy',
    ];
    for (final fmt in formats) {
      try {
        return DateFormat(fmt).parseLoose(s);
      } catch (_) {}
    }
    return DateTime.tryParse(s);
  }
}
