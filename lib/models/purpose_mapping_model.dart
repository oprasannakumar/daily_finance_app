import 'dart:convert';

class PurposeMapping {
  final String id;
  final String purpose;
  final String matchType; // 'contains', 'exact', 'starts_with'
  final String pattern; // Supports comma-separated keywords for 'contains'

  const PurposeMapping({
    required this.id,
    required this.purpose,
    required this.matchType,
    required this.pattern,
  });

  static const List<String> supportedMatchTypes = [
    'contains',
    'exact',
    'starts_with',
  ];

  static String labelForMatchType(String type) {
    switch (type) {
      case 'contains':
        return 'Contains (Keywords)';
      case 'exact':
        return 'Exact Match';
      case 'starts_with':
        return 'Starts With';
      default:
        return type;
    }
  }

  List<String> get keywordsList => pattern
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  Map<String, dynamic> toJson() => {
        'id': id,
        'purpose': purpose,
        'matchType': matchType,
        'pattern': pattern,
      };

  factory PurposeMapping.fromJson(Map<String, dynamic> json) {
    return PurposeMapping(
      id: (json['id'] ?? '').toString(),
      purpose: (json['purpose'] ?? '').toString(),
      matchType: (json['matchType'] ?? 'contains').toString(),
      pattern: (json['pattern'] ?? '').toString(),
    );
  }

  static String encodeList(List<PurposeMapping> items) {
    return jsonEncode(items.map((e) => e.toJson()).toList());
  }

  static List<PurposeMapping> decodeList(String raw) {
    if (raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => PurposeMapping.fromJson(Map<String, dynamic>.from(e as Map)))
            .where((m) => m.purpose.trim().isNotEmpty && m.pattern.trim().isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  bool matches(String text) {
    final cleanText = text.trim().toLowerCase();
    if (cleanText.isEmpty) return false;
    final pat = pattern.trim().toLowerCase();
    if (pat.isEmpty) return false;

    switch (matchType) {
      case 'exact':
        return cleanText == pat;
      case 'starts_with':
        return cleanText.startsWith(pat);
      case 'contains':
      default:
        for (final k in keywordsList) {
          if (cleanText.contains(k.toLowerCase())) {
            return true;
          }
        }
        return false;
    }
  }

  /// Resolves the best matching Purpose for a transaction message (and optional payee name).
  /// Checks [message] first, then [name].
  static String? resolve(
    String message,
    List<PurposeMapping> mappings, {
    String name = '',
  }) {
    if (mappings.isEmpty) return null;
    final cleanMsg = message.trim();
    if (cleanMsg.isNotEmpty) {
      for (final m in mappings) {
        if (m.matches(cleanMsg)) return m.purpose;
      }
    }
    final cleanName = name.trim();
    if (cleanName.isNotEmpty) {
      for (final m in mappings) {
        if (m.matches(cleanName)) return m.purpose;
      }
    }
    return null;
  }

  static List<PurposeMapping> defaultMappings() => const [
        PurposeMapping(
          id: 'pm_bills',
          purpose: 'Bills',
          matchType: 'contains',
          pattern: 'electricity, power, apcpdcl, apspdcl, bescom, tsspdcl, tneb, water, gas, cylinder, recharge, prepaid, postpaid, airtel, jio, bsnl, broadband, wifi, dth, mobile, bill',
        ),
        PurposeMapping(
          id: 'pm_vegetables',
          purpose: 'Vegetables',
          matchType: 'contains',
          pattern: 'kothimera, coriander, carrot, beetroot, chamadumpa, keera, cucumber, beerak, bendi, bhindi, okra, capsicum, dosakai, dosakaya, kandha, tomato, tamata, onion, ullipaya, potato, aloo, brinjal, vankaya, palak, mirchi, vegetable, sabzi, rythu bazar',
        ),
        PurposeMapping(
          id: 'pm_fruits',
          purpose: 'Fruits',
          matchType: 'contains',
          pattern: 'lemon, amla, usiri, apple, banana, ariti, mango, mamidi, orange, papaya, grapes, guava, sapota, fruit, watermelon, pomegranate',
        ),
        PurposeMapping(
          id: 'pm_dairy',
          purpose: 'Dairy',
          matchType: 'contains',
          pattern: 'milk, paalu, curd, perugu, paneer, butter, ghee, neyyi, dairy, amul, heritage, vijaya, nandini',
        ),
        PurposeMapping(
          id: 'pm_food',
          purpose: 'Food',
          matchType: 'contains',
          pattern: 'swiggy, zomato, restaurant, cafe, hotel, bakery, sweets, mithai, biryani, tiffin, mess, canteen, pizza, burger, dhaba, tea, chai, coffee, juice, shawarma, food, dinner, lunch, breakfast',
        ),
        PurposeMapping(
          id: 'pm_travel',
          purpose: 'Travel',
          matchType: 'contains',
          pattern: 'petrol, diesel, fuel, cng, hpcl, bpcl, iocl, indian oil, shell, uber, ola, rapido, metro, fastag, toll, parking, auto, irctc, redbus, flight, bus, cab',
        ),
        PurposeMapping(
          id: 'pm_shopping',
          purpose: 'Shopping',
          matchType: 'contains',
          pattern: 'amazon, flipkart, myntra, meesho, supermarket, mart, grocery, groceries, shopping, clothes',
        ),
        PurposeMapping(
          id: 'pm_health',
          purpose: 'Health',
          matchType: 'contains',
          pattern: 'pharmacy, medical, hospital, clinic, apollo, medplus, medicine, doctor, lab, diagnostics',
        ),
        PurposeMapping(
          id: 'pm_entertainment',
          purpose: 'Entertainment',
          matchType: 'contains',
          pattern: 'netflix, prime, hotstar, spotify, youtube, cinema, movies, theatre, pvr, inox, bookmyshow',
        ),
        PurposeMapping(
          id: 'pm_rent',
          purpose: 'Rent',
          matchType: 'contains',
          pattern: 'rent, house rent, room rent, flat, maintenance',
        ),
      ];
}
