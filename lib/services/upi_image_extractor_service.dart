import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/account_mapping_model.dart';
import '../models/purpose_mapping_model.dart';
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

  /// Formats description as:
  /// "Paid to <name> - <message>" (or "Received from <name> - <message>").
  String buildNarration() {
    final prefix = flow == 'Deposit' ? 'Received from' : 'Paid to';
    final cleanName = name?.trim() ?? '';
    final cleanMsg = message?.trim() ?? '';

    if (cleanName.isNotEmpty &&
        cleanMsg.isNotEmpty &&
        cleanMsg.toLowerCase() != cleanName.toLowerCase()) {
      return '$prefix $cleanName - $cleanMsg';
    }
    if (cleanName.isNotEmpty) {
      return '$prefix $cleanName';
    }
    if (cleanMsg.isNotEmpty) {
      return '$prefix - $cleanMsg';
    }
    return app.isNotEmpty && app != 'UPI' ? '$prefix $app' : prefix;
  }
}

/// Extracts Indian UPI & bill payment receipt details using the proven
/// `upi_extractor` pipeline:
/// 1. Primary: Vision AI (Gemini / Groq / OpenRouter / xAI) directly on the
///    compressed image, while spatial ML Kit OCR runs in parallel.
/// 2. Fallback 1: Feed the extracted OCR text to the user's configured AI text model.
/// 3. Fallback 2: Deterministic multi-tier `upi_extractor` parser with suffix-based
///    account mapping and rich English/Telugu category keyword matching.
class UpiImageExtractorService {
  UpiImageExtractorService._();

  static UpiExtractedData _applyPurposeMapping(
    UpiExtractedData data,
    List<PurposeMapping> purposeMappings,
    List<String> availablePurposes,
  ) {
    if (purposeMappings.isEmpty) return data;
    final matched = PurposeMapping.resolve(
      data.message ?? '',
      purposeMappings,
      name: data.name ?? '',
    );
    if (matched == null || matched.trim().isEmpty) return data;
    final resolved = _matchAvailablePurpose(matched, availablePurposes) ?? matched;
    return UpiExtractedData(
      date: data.date,
      app: data.app,
      name: data.name,
      transactionId: data.transactionId,
      message: data.message,
      amount: data.amount,
      charges: data.charges,
      flow: data.flow,
      paymentType: data.paymentType,
      account: data.account,
      purpose: resolved,
      reference: data.reference,
      sourceEngine: data.sourceEngine,
      aiError: data.aiError,
      rawText: data.rawText,
    );
  }

  static Future<UpiExtractedData> extractFromImage(
    String imagePath, {
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    List<PurposeMapping> purposeMappings = const [],
    List<String> knownAccounts = const [],
    void Function(String modelName)? onModelChange,
  }) async {
    final file = File(imagePath);
    if (!await file.exists()) {
      throw Exception('Shared image file not found');
    }

    final bytes = await file.readAsBytes();
    final mimeType = _detectImageMimeType(bytes, imagePath);
    final base64Image = base64Encode(bytes);

    // Run ML Kit OCR in parallel so text-model / fallback has zero extra delay.
    final ocrFuture = _recognizeSpatialText(imagePath).catchError((_) => '');

    final storage = StorageService.instance;
    final activePurposeMappings =
        purposeMappings.isNotEmpty ? purposeMappings : await storage.getPurposeMappings();
    final grokKey = (await storage.getGrokApiKey())?.trim() ?? '';
    final geminiKey = (await storage.getGeminiApiKey())?.trim() ?? '';
    final savedGrokModel = (await storage.getSelectedGrokModel())?.trim() ?? '';
    final savedGeminiModel = (await storage.getSelectedGeminiModel())?.trim() ?? '';

    String? lastError;

    // 1. Primary: User-selected Grok/Groq/OpenAI-compatible model ONLY.
    if (grokKey.isNotEmpty) {
      final grokModel = savedGrokModel.isNotEmpty
          ? savedGrokModel
          : AiTransactionService.grokModelName;
      onModelChange?.call(grokModel);

      if (_isLikelyVisionModel(grokModel)) {
        final prompt = _buildExtractionPrompt(
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
        );
        final res = await _callOpenAiVision(
          apiKey: grokKey,
          model: grokModel,
          prompt: prompt,
          base64Image: base64Image,
          mimeType: mimeType,
          accountMappings: accountMappings,
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
        );
        if (res.data != null && res.data!.amount > 0) {
          return _applyPurposeMapping(res.data!, activePurposeMappings, availablePurposes);
        }
        lastError = res.error;
      }

      // If selected model is text-only (e.g. qwen/qwen3-32b) or vision didn't succeed,
      // feed the parallel OCR text to the exact user-selected model.
      final ocrText = await ocrFuture;
      if (ocrText.trim().isNotEmpty) {
        final prompt = _buildExtractionPrompt(
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
          ocrText: ocrText,
        );
        final res = await _callOpenAiText(
          apiKey: grokKey,
          model: grokModel,
          prompt: prompt,
          ocrText: ocrText,
          accountMappings: accountMappings,
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
        );
        if (res.data != null && res.data!.amount > 0) {
          return _applyPurposeMapping(res.data!, activePurposeMappings, availablePurposes);
        }
        lastError = res.error ?? lastError;
      }
    }

    // 2. Fallback 1: User-selected Gemini model ONLY (no hardcoded override).
    if (geminiKey.isNotEmpty) {
      final geminiModel = savedGeminiModel.isNotEmpty
          ? savedGeminiModel
          : AiTransactionService.geminiModelName;
      onModelChange?.call(geminiModel);

      final prompt = _buildExtractionPrompt(
        availablePurposes: availablePurposes,
        knownAccounts: knownAccounts,
      );
      final res = await _callGeminiVision(
        apiKey: geminiKey,
        model: geminiModel,
        prompt: prompt,
        base64Image: base64Image,
        mimeType: mimeType,
        accountMappings: accountMappings,
        availablePurposes: availablePurposes,
        knownAccounts: knownAccounts,
      );
      if (res.data != null && res.data!.amount > 0) {
        return _applyPurposeMapping(res.data!, activePurposeMappings, availablePurposes);
      }
      lastError ??= res.error;
    }

    // 3. Fallback 2: Deterministic on-device OCR parser.
    onModelChange?.call('On-Device OCR');
    final ocrText = await ocrFuture;
    return parseRecognizedText(
      ocrText,
      accountMappings: accountMappings,
      availablePurposes: availablePurposes,
      purposeMappings: activePurposeMappings,
      knownAccounts: knownAccounts,
      aiError: lastError ?? (grokKey.isEmpty && geminiKey.isEmpty ? 'No AI API key configured' : null),
    );
  }

  static String _detectImageMimeType(Uint8List bytes, String path) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (path.toLowerCase().endsWith('.png')) return 'image/png';
    return 'image/jpeg';
  }

  static bool _isLikelyVisionModel(String model) {
    final m = model.toLowerCase();
    return m.contains('vision') ||
        m.contains('-vl') ||
        m.contains('vl-') ||
        m.contains('llama-4') ||
        m.contains('gemini') ||
        m.contains('gpt-4o') ||
        m.contains('gpt-4.1') ||
        m.contains('claude-3') ||
        m.contains('claude-sonnet-4');
  }

  static List<String> _visionModelsForOpenAi(String apiKey, String? selectedModel) {
    final k = apiKey.trim();
    final models = <String>[];
    if (selectedModel != null && selectedModel.isNotEmpty && _isLikelyVisionModel(selectedModel)) {
      models.add(selectedModel);
    }
    if (k.startsWith('gsk_')) {
      models.add('meta-llama/llama-4-scout-17b-16e-instruct');
    } else if (k.startsWith('sk-or-')) {
      models.add('google/gemini-2.0-flash-001');
    } else if (k.startsWith('xai-')) {
      models.add('grok-2-vision-1212');
    } else {
      models.add('meta-llama/llama-4-scout-17b-16e-instruct');
    }
    final seen = <String>{};
    return models.where((m) => seen.add(m)).toList();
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

  /// Prompt modeled directly after `upi_extractor`'s GroqService & GeminiService
  /// with explicit base-amount vs charges separation and category matching.
  static String _buildExtractionPrompt({
    required List<String> availablePurposes,
    required List<String> knownAccounts,
    String? ocrText,
  }) {
    final purposeList = availablePurposes.isNotEmpty
        ? availablePurposes.join(', ')
        : 'Food, Travel, Bills, Shopping, Transfer, Others';
    final accountHint = knownAccounts.isNotEmpty
        ? 'Known user accounts: ${knownAccounts.join(', ')}.'
        : '';

    final ocrSection = ocrText != null
        ? '''

IMPORTANT OCR RULE:
On-device OCR frequently misreads the Indian Rupee symbol '₹' as a leading digit '7' (for example, '₹50' becomes '750', '₹200' becomes '7200', '₹63.70' becomes '763.70').
Never treat a misread '₹' as the digit 7! Cross-check the header amount, itemized breakdown (Base + Fees = Total), and debited account line; if one line shows '₹50' or '50' and another shows '750', the true amount is 50.

OCR TEXT:
"""
$ocrText
"""'''
        : '';

    return '''
You are an expert Indian UPI receipt data extractor for PhonePe, Google Pay, Paytm, CRED, BHIM, Amazon Pay, etc.
Extract the transaction details into STRICT JSON only (no markdown, no explanation):
{
  "date": "Date formatted strictly as dd/MMM/yyyy (e.g. 03/Dec/2026)",
  "app": "UPI app name (PhonePe, Google Pay, Paytm, CRED, BHIM, Amazon Pay, Navi, UPI)",
  "name": "Full Payee / Recipient or Sender name (without UPI ID or consumer number)",
  "id": "12-digit UTR or Transaction ID or null",
  "msg": "Payment message, bill title, or note (e.g. 'Electricity bill paid', 'advance salary') or null",
  "amount": 0.0,
  "charges": 0.0,
  "direction": "OUT" if paid/debited else "IN",
  "mode": "UPI | Credit Card | Wallet | Bank",
  "account_digits": "last 2 to 4 digits (or bank/card name) of debited/credited account, e.g. 9989 or 49",
  "category": "Best match from [$purposeList] based primarily on msg and name"
}

Rules:
- "amount": Pure numeric base purchase/bill/recharge amount ONLY (no ₹, \$, commas). If itemized (e.g. Bill Amount ₹5,864 + Convenience fee ₹123.14 = Total ₹5,987.14), set amount = 5864.0 and charges = 123.14. Otherwise set amount = total debited/credited amount and charges = 0.0.
- "charges": Numeric sum of all extra fees/charges (Service fee + Convenience fee + GST), or 0.0 if none.
- "mode": "Credit Card" if paid via Credit Card / RuPay Credit Card / CRED; otherwise "UPI".
- "date": Today is ${DateFormat('dd/MMM/yyyy').format(DateTime.now())}.
$accountHint$ocrSection
''';
  }

  static Future<({UpiExtractedData? data, String? error})> _extractWithVisionAi({
    required String base64Image,
    required String mimeType,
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

    final prompt = _buildExtractionPrompt(
      availablePurposes: availablePurposes,
      knownAccounts: knownAccounts,
    );
    final errors = <String>[];

    // Try Gemini Vision first if configured.
    if (geminiKey.isNotEmpty) {
      final selectedGemini = await storage.getSelectedGeminiModel();
      final primaryModel = (selectedGemini != null && selectedGemini.isNotEmpty)
          ? selectedGemini
          : 'gemini-2.5-flash';
      final res = await _callGeminiVision(
        apiKey: geminiKey,
        model: primaryModel,
        prompt: prompt,
        base64Image: base64Image,
        mimeType: mimeType,
        accountMappings: accountMappings,
        availablePurposes: availablePurposes,
        knownAccounts: knownAccounts,
      );
      if (res.data != null) return (data: res.data, error: null);
      if (res.error != null) errors.add(res.error!);

      // If user's selected model returned 404 (e.g. preview model), try gemini-2.5-flash once.
      if (primaryModel != 'gemini-2.5-flash' &&
          (res.error?.contains('404') == true || res.error?.contains('400') == true)) {
        final fallbackRes = await _callGeminiVision(
          apiKey: geminiKey,
          model: 'gemini-2.5-flash',
          prompt: prompt,
          base64Image: base64Image,
          mimeType: mimeType,
          accountMappings: accountMappings,
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
        );
        if (fallbackRes.data != null) return (data: fallbackRes.data, error: null);
        if (fallbackRes.error != null) errors.add(fallbackRes.error!);
      }
    }

    // Try OpenAI-compatible Vision model (Groq / OpenRouter / xAI).
    if (grokKey.isNotEmpty) {
      final selectedGrok = await storage.getSelectedGrokModel();
      final visionModels = _visionModelsForOpenAi(grokKey, selectedGrok);
      if (visionModels.isNotEmpty) {
        final res = await _callOpenAiVision(
          apiKey: grokKey,
          model: visionModels.first,
          prompt: prompt,
          base64Image: base64Image,
          mimeType: mimeType,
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
      error: errors.isNotEmpty ? errors.first : 'Vision AI failed',
    );
  }

  static Future<({UpiExtractedData? data, String? error})> _callGeminiVision({
    required String apiKey,
    required String model,
    required String prompt,
    required String base64Image,
    required String mimeType,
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
                    {'text': prompt},
                    {
                      'inline_data': {
                        'mime_type': mimeType,
                        'data': base64Image,
                      }
                    }
                  ]
                }
              ],
              'generationConfig': {
                'temperature': 0.1,
                'responseMimeType': 'application/json',
              },
            }),
          )
          .timeout(const Duration(seconds: 18));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final content = data['candidates']?[0]?['content']?['parts']?[0]?['text']?.toString() ?? '';
        final mapped = _mapAiJson(
          content,
          ocrText: '',
          accountMappings: accountMappings,
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
          sourceEngine: 'Vision ($model)',
        );
        if (mapped != null) return (data: mapped, error: null);
        return (data: null, error: '$model returned invalid JSON');
      }
      debugPrint('UPI Vision Gemini ($model) HTTP ${res.statusCode}: ${res.body}');
      return (data: null, error: '$model HTTP ${res.statusCode}');
    } catch (e) {
      debugPrint('UPI Vision Gemini error ($model): $e');
      return (data: null, error: '$model error: $e');
    }
  }

  static Future<({UpiExtractedData? data, String? error})> _callOpenAiVision({
    required String apiKey,
    required String model,
    required String prompt,
    required String base64Image,
    required String mimeType,
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    required List<String> knownAccounts,
  }) async {
    String? lastError;
    for (final endpoint in _endpointsForKey(apiKey)) {
      try {
        final res = await http
            .post(
              Uri.parse(endpoint),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $apiKey',
                if (endpoint.contains('openrouter.ai')) 'HTTP-Referer': 'https://dailyfinance.app',
                if (endpoint.contains('openrouter.ai')) 'X-Title': 'Daily Finance',
              },
              body: jsonEncode({
                'model': model,
                'messages': [
                  {
                    'role': 'user',
                    'content': [
                      {'type': 'text', 'text': prompt},
                      {
                        'type': 'image_url',
                        'image_url': {'url': 'data:$mimeType;base64,$base64Image'},
                      },
                    ],
                  }
                ],
                'temperature': 0.1,
                if (!endpoint.contains('openrouter.ai')) 'response_format': {'type': 'json_object'},
              }),
            )
            .timeout(const Duration(seconds: 18));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final content = data['choices']?[0]?['message']?['content']?.toString() ?? '';
          final mapped = _mapAiJson(
            content,
            ocrText: '',
            accountMappings: accountMappings,
            availablePurposes: availablePurposes,
            knownAccounts: knownAccounts,
            sourceEngine: 'Vision ($model)',
          );
          if (mapped != null) return (data: mapped, error: null);
          lastError = '$model returned invalid JSON';
        } else {
          lastError = '$model HTTP ${res.statusCode}';
          debugPrint('UPI Vision OpenAI ($endpoint / $model) HTTP ${res.statusCode}: ${res.body}');
        }
      } catch (e) {
        lastError = '$model error: $e';
        debugPrint('UPI Vision OpenAI error ($endpoint / $model): $e');
      }
    }
    return (data: null, error: lastError);
  }

  /// Extracts text via ML Kit and sorts lines by (top Y, left X) so multi-column
  /// UPI receipts stay aligned when fed to the AI text fallback.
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
            .join(' ');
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

    final prompt = _buildExtractionPrompt(
      availablePurposes: availablePurposes,
      knownAccounts: knownAccounts,
      ocrText: ocrText,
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
      final model = (selectedGemini != null && selectedGemini.isNotEmpty)
          ? selectedGemini
          : 'gemini-2.5-flash';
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

    return (
      data: null,
      error: errors.isNotEmpty ? errors.first : 'AI text fallback failed',
    );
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
      try {
        final res = await http
            .post(
              Uri.parse(endpoint),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $apiKey',
                if (endpoint.contains('openrouter.ai')) 'HTTP-Referer': 'https://dailyfinance.app',
                if (endpoint.contains('openrouter.ai')) 'X-Title': 'Daily Finance',
              },
              body: jsonEncode({
                'model': model,
                'messages': [
                  {
                    'role': 'system',
                    'content': 'Extract structured UPI receipt fields into pure JSON only.',
                  },
                  {'role': 'user', 'content': prompt},
                ],
                'temperature': 0.1,
                if (!endpoint.contains('openrouter.ai')) 'response_format': {'type': 'json_object'},
              }),
            )
            .timeout(const Duration(seconds: 18));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final content = data['choices']?[0]?['message']?['content']?.toString() ?? '';
          final mapped = _mapAiJson(
            content,
            ocrText: ocrText,
            accountMappings: accountMappings,
            availablePurposes: availablePurposes,
            knownAccounts: knownAccounts,
            sourceEngine: 'OCR+AI ($model)',
          );
          if (mapped != null) return (data: mapped, error: null);
          lastError = '$model returned invalid JSON';
        } else {
          lastError = '$model HTTP ${res.statusCode}';
        }
      } catch (e) {
        lastError = '$model error: $e';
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
          .timeout(const Duration(seconds: 18));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final content = data['candidates']?[0]?['content']?['parts']?[0]?['text']?.toString() ?? '';
        final mapped = _mapAiJson(
          content,
          ocrText: ocrText,
          accountMappings: accountMappings,
          availablePurposes: availablePurposes,
          knownAccounts: knownAccounts,
          sourceEngine: 'OCR+AI ($model)',
        );
        if (mapped != null) return (data: mapped, error: null);
        return (data: null, error: '$model returned invalid JSON');
      }
      return (data: null, error: '$model HTTP ${res.statusCode}');
    } catch (e) {
      return (data: null, error: '$model error: $e');
    }
  }

  static double _parseCleanAmount(dynamic raw) {
    if (raw == null) return 0.0;
    if (raw is num) return raw.toDouble();
    final cleaned = raw
        .toString()
        .replaceAll(RegExp(r'[₹\$€£¥,\s+]'), '')
        .replaceAll(RegExp(r'\b(?:rs\.?|inr|usd)\b', caseSensitive: false), '')
        .trim();
    return double.tryParse(cleaned) ?? 0.0;
  }

  static DateTime? _tryParseFlexibleDate(String input) {
    final s = input.trim();
    if (s.isEmpty) return null;
    const formats = [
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
      'yyyy-MM-dd',
      'yyyy/MM/dd',
    ];
    for (final fmt in formats) {
      try {
        return DateFormat(fmt).parseLoose(s);
      } catch (_) {}
    }
    return DateTime.tryParse(s);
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
      var baseAmount = _parseCleanAmount(json['amount'] ?? json['base_amount']);
      final charges = _parseCleanAmount(json['charges']);
      final totalAmount = _parseCleanAmount(json['total_amount']);

      if (baseAmount <= 0 && totalAmount > 0) {
        baseAmount = (charges > 0 && totalAmount > charges)
            ? double.parse((totalAmount - charges).toStringAsFixed(2))
            : totalAmount;
      } else if (charges > 0 &&
          totalAmount > 0 &&
          (baseAmount - totalAmount).abs() < 0.05 &&
          totalAmount > charges) {
        baseAmount = double.parse((totalAmount - charges).toStringAsFixed(2));
      }

      if (baseAmount <= 0) return null;

      if (ocrText.isNotEmpty) {
        baseAmount = _reconcileLeadingSevenWithOcr(baseAmount, ocrText);
        if (charges > 0 &&
            totalAmount > 0 &&
            (baseAmount + charges - totalAmount).abs() > 0.05) {
          final strippedBase = _stripLeadingSevenIfMatches(baseAmount);
          if (strippedBase != null && (strippedBase + charges - totalAmount).abs() <= 0.05) {
            baseAmount = strippedBase;
          }
        }
      }

      final parsedDate =
          _tryParseFlexibleDate(json['date']?.toString() ?? '') ?? _parseDate(ocrText);

      final rawDir = (json['direction'] ?? json['flow'] ?? '').toString().toLowerCase();
      final flow = rawDir.contains('in') ||
              rawDir.contains('deposit') ||
              rawDir.contains('credit') ||
              rawDir.contains('receiv')
          ? 'Deposit'
          : (rawDir.contains('self') ? 'Self Transfer' : 'Withdraw');

      final rawMode = (json['mode'] ?? json['payment_type'] ?? '').toString().toLowerCase();
      var paymentType = rawMode.contains('credit') || rawMode.contains('rupay') || rawMode.contains('card')
          ? 'Credit Card'
          : (rawMode.contains('wallet') ? 'Wallet' : (rawMode.contains('bank') ? 'Bank' : 'UPI'));

      final accountHint = json['account_digits']?.toString() ?? json['account']?.toString();
      var resolvedAccount = _resolveAccount(
        '$ocrText ${accountHint ?? ''}',
        accountMappings,
        knownAccounts,
        extractedDigits: accountHint ?? '',
        onPaymentTypeMatched: (pt) => paymentType = pt,
      );
      if ((resolvedAccount == null || resolvedAccount.isEmpty) &&
          accountHint != null &&
          accountHint.trim().isNotEmpty &&
          accountHint.trim().toLowerCase() != 'null') {
        resolvedAccount = accountHint.trim();
      }

      final msg = _cleanNullable(json['msg']?.toString() ?? json['message']?.toString());
      final name = _cleanNullable(json['name']?.toString());
      final rawPurpose = json['category']?.toString() ?? json['purpose']?.toString();

      final resolvedPurpose = _inferPurpose(msg ?? '', availablePurposes) ??
          _matchAvailablePurpose(rawPurpose, availablePurposes) ??
          _inferPurpose('${name ?? ''} $ocrText', availablePurposes);

      final utr = _cleanNullable(
        json['id']?.toString() ?? json['utr_id']?.toString() ?? json['transaction_id']?.toString(),
      );
      final app = _cleanNullable(json['app']?.toString()) ?? _detectApp(ocrText);

      return UpiExtractedData(
        date: parsedDate,
        app: app,
        name: name,
        transactionId: utr,
        message: msg,
        amount: baseAmount,
        charges: charges,
        flow: flow,
        paymentType: paymentType,
        account: resolvedAccount,
        purpose: resolvedPurpose,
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

  /// Cleans spaces inside comma-formatted OCR numbers (e.g. "5, 987.14" -> "5,987.14").
  /// Does NOT blindly strip leading '7' digits so real amounts like 734 are preserved.
  static String sanitizeOcrCurrencyArtifacts(String text) {
    return text.replaceAllMapped(
      RegExp(r'(\d),\s+(\d{3})'),
      (m) => '${m.group(1)},${m.group(2)}',
    );
  }

  static double? _stripLeadingSevenIfMatches(double value) {
    final s = value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString();
    if (s.startsWith('7') && s.length >= 2) {
      return double.tryParse(s.substring(1));
    }
    return null;
  }

  /// If [value] starts with '7' (e.g. 750) AND [ocrText] contains the stripped
  /// value (e.g. 50) preceded by a currency symbol (₹, INR, Rs, F, ?, *, =, ~),
  /// return the stripped value because OCR misread '₹' as '7' on another line.
  static double _reconcileLeadingSevenWithOcr(double value, String ocrText) {
    final stripped = _stripLeadingSevenIfMatches(value);
    if (stripped == null || stripped <= 0) return value;

    final currencyRegex = RegExp(
      r'(?:[₹\$\u20B9]|INR|Rs\.?|Re\.?|[F\?\*=\~])\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    );
    for (final m in currencyRegex.allMatches(ocrText)) {
      final candidate = _parseCleanAmount(m.group(1));
      if ((candidate - stripped).abs() < 0.01) {
        return stripped;
      }
    }
    return value;
  }

  /// Deterministic offline fallback parser modeled after `upi_extractor`'s
  /// `UpiExtractorService.parseRecognizedText`.
  static UpiExtractedData parseRecognizedText(
    String rawText, {
    required List<AccountNumberMapping> accountMappings,
    required List<String> availablePurposes,
    List<PurposeMapping> purposeMappings = const [],
    List<String> knownAccounts = const [],
    String? aiError,
  }) {
    final normalized = sanitizeOcrCurrencyArtifacts(rawText.replaceAll('\r', '\n'));
    final lines = normalized
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final app = _detectApp(normalized);
    final flow = _detectFlow(normalized);

    // Extract masked account digits first (needed for Tier 1 amount extraction & suffix mapping).
    String extractedAccDigits = '';
    final maskedMatch = RegExp(r'[xX*]{2,}(\d{2,4})').firstMatch(normalized);
    if (maskedMatch != null) {
      extractedAccDigits = maskedMatch.group(1)!;
    } else {
      final debitIdx = lines.indexWhere((l) => l.toLowerCase().contains('debited from'));
      if (debitIdx != -1 && debitIdx + 1 < lines.length) {
        final numMatch = RegExp(r'(\d{2,4})').firstMatch(lines[debitIdx + 1]);
        if (numMatch != null) extractedAccDigits = numMatch.group(1)!;
      }
    }

    var charges = _extractCharges(normalized, lines);
    var billAmt = _extractLabeledAmount(
      normalized,
      r'(?:recharge\s*amount|bill\s*amount|order\s*amount|base\s*amount)',
    );
    var totalAmt = _extractLabeledAmount(normalized, r'total\s*amount') ??
        _extractAmountMultiTier(lines, normalized, extractedAccDigits);

    // Reconcile OCR '₹'-as-'7' misreads using itemized math: Bill + Charges == Total
    if (billAmt != null && totalAmt > 0 && (billAmt + charges - totalAmt).abs() > 0.05) {
      final sBill = _stripLeadingSevenIfMatches(billAmt);
      final sTotal = _stripLeadingSevenIfMatches(totalAmt);
      final sCharges = charges > 0 ? _stripLeadingSevenIfMatches(charges) : null;

      if (sBill != null && (sBill + charges - totalAmt).abs() <= 0.05) {
        billAmt = sBill;
      } else if (sTotal != null && (billAmt + charges - sTotal).abs() <= 0.05) {
        totalAmt = sTotal;
      } else if (sCharges != null && (billAmt + sCharges - totalAmt).abs() <= 0.05) {
        charges = sCharges;
      }
    }

    var amount = billAmt ?? totalAmt;
    if (billAmt == null && charges > 0 && totalAmt > charges) {
      amount = double.parse((totalAmt - charges).toStringAsFixed(2));
    }

    final date = _parseDate(normalized);
    final txnId = _extractTransactionId(normalized);
    final message = _extractMessage(lines, normalized);
    final name = _extractNameMultiPriority(lines, normalized, app, message);

    var paymentType = RegExp(r'\b(credit\s*card|rupay)\b', caseSensitive: false).hasMatch(normalized)
        ? 'Credit Card'
        : 'UPI';

    final account = _resolveAccount(
      normalized,
      accountMappings,
      knownAccounts,
      extractedDigits: extractedAccDigits,
      onPaymentTypeMatched: (pt) => paymentType = pt,
    );

    final mappedPurpose = PurposeMapping.resolve(
      message ?? '',
      purposeMappings,
      name: name ?? '',
    );
    final purpose = (mappedPurpose != null
            ? (_matchAvailablePurpose(mappedPurpose, availablePurposes) ?? mappedPurpose)
            : null) ??
        _inferPurpose(message ?? '', availablePurposes) ??
        _inferPurpose('${name ?? ''} $normalized', availablePurposes);

    return UpiExtractedData(
      date: date,
      app: app,
      name: name,
      transactionId: txnId,
      message: message,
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
    if (low.contains('phonepe') || low.contains('@ybl') || low.contains('@ibl')) return 'PhonePe';
    if (low.contains('google pay') || low.contains('gpay') || low.contains('@ok')) {
      return 'Google Pay';
    }
    if (low.contains('paytm')) return 'Paytm';
    if (low.contains('cred')) return 'CRED';
    if (low.contains('bhim')) return 'BHIM';
    if (low.contains('amazon pay') || low.contains('@apl')) return 'Amazon Pay';
    if (low.contains('navi')) return 'Navi';
    return 'UPI';
  }

  static double? _extractLabeledAmount(String text, String labelPattern) {
    final m = RegExp(
      '$labelPattern\\s*[:\\-]?\\s*[+₹\\\$rs.\\s]*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    if (m == null) return null;
    final val = _parseCleanAmount(m.group(1));
    return val > 0 ? val : null;
  }

  /// Multi-tier resilient amount extractor from `upi_extractor_service.dart`.
  static double _extractAmountMultiTier(List<String> lines, String rawText, String accDigits) {
    // Tier 1: Look for currency symbols (including common OCR misreads of ₹: F, ?, *, =, ~)
    // and pick the most frequent amount across the receipt.
    final currencyRegex = RegExp(
      r'(?:[₹\$\u20B9]|INR|Rs\.?|Re\.?|[F\?\*=\~])\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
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
        final val = _parseCleanAmount(m.group(1));
        if (val > 0 && val < 10000000) {
          candidateAmounts.add(val);
        }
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

    // Tier 2: Look for amount on the "Debited from" / masked account line.
    final debitLineIdx = lines.indexWhere((l) =>
        l.contains('XXXXXX') ||
        l.contains('xxxxxx') ||
        (accDigits.isNotEmpty && l.contains(accDigits) && (l.contains('X') || l.contains('x') || l.contains('*'))));
    if (debitLineIdx != -1) {
      for (int i = debitLineIdx; i <= debitLineIdx + 1 && i < lines.length; i++) {
        var cleaned = lines[i];
        if (accDigits.isNotEmpty) cleaned = cleaned.replaceAll(accDigits, '');
        cleaned = cleaned.replaceAll(RegExp(r'[xX*]{2,}'), '');
        for (final m in RegExp(r'([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)').allMatches(cleaned)) {
          final val = _parseCleanAmount(m.group(1));
          if (val > 0 && val < 10000000) return val;
        }
      }
    }

    // Tier 3: Standalone numbers on non-status lines.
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
        final val = _parseCleanAmount(str);
        if (val > 0) return val;
      }
    }
    return 0.0;
  }

  static double _extractCharges(String text, List<String> lines) {
    final m = RegExp(
      r'(?:convenience\s*fee(?:\s*\([^)]*\))?|platform\s*fee|service\s*(?:fee|charge)|charges?|surcharge|fee)\s*[:\-]?\s*[+₹\$rs.\s]*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);
    if (m != null) {
      return _parseCleanAmount(m.group(1));
    }
    return 0.0;
  }

  static String _detectFlow(String text) {
    final low = text.toLowerCase();
    if (low.contains('received from') ||
        low.contains('credited to') ||
        low.contains('received successfully') ||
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
      r'(?:utr|upi\s*ref(?:\s*no)?)\s*[:\-#]?\s*([A-Z0-9]{8,26})',
      caseSensitive: false,
    ).firstMatch(text);
    if (utr != null) return utr.group(1);

    final txn = RegExp(
      r'(?:upi\s*transaction\s*id|transaction\s*id|ref\s*(?:id|no))\s*[:\-#]?\s*([A-Z0-9]{8,26})',
      caseSensitive: false,
    ).firstMatch(text);
    if (txn != null) return txn.group(1);

    final twelveDigit = RegExp(r'\b([0-9]{12})\b').firstMatch(text);
    return twelveDigit?.group(1);
  }

  static String? _extractMessage(List<String> lines, String fullText) {
    final billLine = RegExp(
      r'\b([A-Za-z][A-Za-z\s]{2,35}\bbill\s+paid)\b',
      caseSensitive: false,
    ).firstMatch(fullText);
    if (billLine != null) {
      return billLine.group(1)?.trim();
    }
    for (int i = 0; i < lines.length; i++) {
      final low = lines[i].toLowerCase();
      if (low == 'message' || low == 'note' || low == 'remarks') {
        if (i + 1 < lines.length) {
          final cand = lines[i + 1];
          if (!cand.toLowerCase().contains('transaction') &&
              !cand.toLowerCase().contains('debited') &&
              !cand.toLowerCase().contains('paid to')) {
            return cand;
          }
        }
      }
      final m = RegExp(r'^(?:message|note|remarks?)\s*[:\-]\s*(.+)$', caseSensitive: false)
          .firstMatch(lines[i]);
      if (m != null) return m.group(1)?.trim();
    }
    if (fullText.toLowerCase().contains('recharge')) {
      return 'Mobile Recharge';
    }
    return null;
  }

  static String _cleanNameCandidate(String line) {
    var text = line.trim();
    text = text.replaceAll(RegExp(r'[₹\$\u20B9INRrs\.\s0-9,]+$'), '').trim();
    final parts = text.split(' ');
    if (parts.length > 1 && parts.first.length <= 2 && parts.first == parts.first.toUpperCase()) {
      text = parts.sublist(1).join(' ').trim();
    }
    return text;
  }

  static bool _isValidPersonName(String candidate) {
    final lower = candidate.toLowerCase().trim();
    if (lower.length < 3 || lower.length > 100) return false;
    if (lower.contains('@') || lower.contains('₹') || lower.contains('\$')) return false;
    if (lower.contains('am') || lower.contains('pm') || lower.contains(':')) return false;
    if (RegExp(r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|202\d|203\d)\b').hasMatch(lower)) {
      return false;
    }
    if (RegExp(
      r'\b(transaction|successful|failed|transfer|details|paid to|received from|debited|credited|message|view|history|split|share|receipt|bill amount|total amount|convenience fee|bharat connect)\b',
    ).hasMatch(lower)) {
      return false;
    }
    final digitCount = candidate.replaceAll(RegExp(r'[^0-9]'), '').length;
    if (digitCount > 3) return false;
    return true;
  }

  static String? _extractNameMultiPriority(
    List<String> lines,
    String rawText,
    String app,
    String? message,
  ) {
    // Priority A: Mobile Recharged / Recharge For / Bill Paid To
    final rechargeIdx = lines.indexWhere((l) =>
        l.toLowerCase().contains('mobile recharged') ||
        l.toLowerCase().contains('recharge for') ||
        l.toLowerCase().contains('bill paid to'));
    if (rechargeIdx != -1 && rechargeIdx + 1 < lines.length) {
      final cand = _cleanNameCandidate(lines[rechargeIdx + 1]);
      if (cand.isNotEmpty && _isValidPersonName(cand)) return cand;
    }

    // Priority B: Official Banking Name
    final bnMatch = RegExp(r'Banking Name\s*[:\-]?\s*([A-Za-z\s\.\-_]+)', caseSensitive: false)
        .firstMatch(rawText);
    if (bnMatch != null) {
      final bn = bnMatch.group(1)!.trim();
      if (_isValidPersonName(bn)) return bn;
    }

    // Priority C: Paid to / Sent to / Received from
    for (int i = 0; i < lines.length; i++) {
      final low = lines[i].toLowerCase();
      if (low == 'paid to' || low == 'sent to' || low == 'received from' || low == 'transfer to') {
        for (int j = i + 1; j < lines.length && j <= i + 3; j++) {
          final cand = _cleanNameCandidate(lines[j]);
          if (_isValidPersonName(cand)) return cand;
        }
      }
      final inline = RegExp(
        r'^(?:paid to|sent to|received from)\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(lines[i]);
      if (inline != null) {
        final cand = _cleanNameCandidate(inline.group(1) ?? '');
        if (_isValidPersonName(cand)) return cand;
      }
    }

    // Priority D: Line right above UPI ID (@)
    final upiIdx = lines.indexWhere((l) => l.contains('@'));
    if (upiIdx > 0) {
      final cand = _cleanNameCandidate(lines[upiIdx - 1]);
      if (_isValidPersonName(cand)) return cand;
    }

    // Priority E: First clean descriptive line
    for (final line in lines) {
      if (line.toLowerCase().contains(app.toLowerCase())) continue;
      if (message != null && line.toLowerCase() == message.toLowerCase()) continue;
      if (_isValidPersonName(line)) return line;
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

  /// Suffix-first account resolution modeled after `MappingService.matchAccount`.
  static String? _resolveAccount(
    String text,
    List<AccountNumberMapping> mappings,
    List<String> knownAccounts, {
    String extractedDigits = '',
    required void Function(String paymentType) onPaymentTypeMatched,
  }) {
    final low = text.toLowerCase();
    final cleanDigits = extractedDigits.replaceAll(RegExp(r'[^0-9]'), '');

    // 1. Exact pattern match or suffix match on extracted digits (longest first)
    final sortedMappings = List<AccountNumberMapping>.from(mappings)
      ..sort((a, b) => b.pattern.trim().length.compareTo(a.pattern.trim().length));

    for (final m in sortedMappings) {
      final pattern = m.pattern.trim().toLowerCase();
      if (pattern.isEmpty) continue;
      if (cleanDigits.isNotEmpty && (cleanDigits == pattern || cleanDigits.endsWith(pattern))) {
        if (m.paymentType != null && m.paymentType!.isNotEmpty) {
          onPaymentTypeMatched(m.paymentType!);
        }
        return m.accountName;
      }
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

  /// Categorizes based on `upi_extractor`'s `CategoryMappingService` English + Telugu
  /// keyword dictionary and maps to the closest entry in `availablePurposes`.
  static String? _inferPurpose(String text, List<String> availablePurposes) {
    if (availablePurposes.isEmpty || text.trim().isEmpty) return null;
    final low = text.toLowerCase();

    // Direct match against user's configured purpose names first.
    for (final p in availablePurposes) {
      final pLow = p.trim().toLowerCase();
      if (pLow.isNotEmpty && pLow != 'other' && pLow != 'others' && low.contains(pLow)) {
        return p;
      }
    }

    const keywordGroups = <List<String>, List<String>>{
      ['Bills', 'Bills & Utilities', 'Utilities', 'Electricity', 'Recharge']: [
        'electricity', 'power', 'apcpdcl', 'apspdcl', 'bescom', 'tsspdcl', 'tneb',
        'water', 'gas', 'cylinder', 'recharge', 'prepaid', 'postpaid', 'airtel',
        'jio', 'vi ', 'bsnl', 'broadband', 'wifi', 'dth', 'mobile', 'bill',
      ],
      ['Food', 'Food & Dining', 'Dining', 'Vegetables', 'Fruits', 'Dairy', 'Groceries']: [
        'swiggy', 'zomato', 'restaurant', 'restuarant', 'cafe', 'hotel', 'bakery',
        'sweets', 'mithai', 'biryani', 'tiffin', 'mess', 'canteen', 'pizza', 'burger',
        'dhaba', 'tea', 'chai', 'coffee', 'juice', 'shawarma', 'food', 'dinner', 'lunch',
        'milk', 'paalu', 'curd', 'perugu', 'paneer', 'ghee', 'neyyi', 'dairy', 'amul',
        'heritage', 'vijaya', 'nandini', 'tomato', 'tamata', 'onion', 'ullipaya',
        'potato', 'aloo', 'brinjal', 'vankaya', 'palak', 'mirchi', 'vegetable', 'sabzi',
        'rythu bazar', 'fruit', 'banana', 'ariti', 'mango', 'mamidi', 'apple', 'lemon',
      ],
      ['Travel', 'Fuel & Transportation', 'Fuel', 'Transport']: [
        'petrol', 'diesel', 'fuel', 'cng', 'hpcl', 'bpcl', 'iocl', 'indian oil',
        'bharat petroleum', 'hindustan petroleum', 'shell', 'uber', 'ola', 'rapido',
        'metro', 'fastag', 'toll', 'parking', 'auto', 'irctc', 'redbus', 'flight', 'bus', 'cab',
      ],
      ['Shopping', 'Groceries']: [
        'amazon', 'flipkart', 'myntra', 'meesho', 'mart', 'store', 'retail', 'grocery', 'groceries',
      ],
      ['Health', 'Health & Medical', 'Medical']: [
        'pharmacy', 'medical', 'hospital', 'clinic', 'apollo', 'medplus', 'medicine', 'doctor',
      ],
      ['Entertainment']: [
        'netflix', 'prime', 'hotstar', 'spotify', 'youtube', 'cinema', 'movies', 'theatre',
        'pvr', 'inox', 'bookmyshow', 'game',
      ],
      ['Rent']: ['rent', 'house rent', 'flat'],
    };

    for (final entry in keywordGroups.entries) {
      if (entry.value.any((k) => low.contains(k))) {
        for (final targetName in entry.key) {
          final match = availablePurposes.firstWhere(
            (p) => p.toLowerCase() == targetName.toLowerCase() ||
                p.toLowerCase().contains(targetName.toLowerCase()),
            orElse: () => '',
          );
          if (match.isNotEmpty) return match;
        }
      }
    }
    return null;
  }
}
