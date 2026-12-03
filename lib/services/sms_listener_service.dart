import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class BankSmsMessage {
  final String sender;
  final String body;
  final DateTime timestamp;

  const BankSmsMessage({
    required this.sender,
    required this.body,
    required this.timestamp,
  });

  factory BankSmsMessage.fromMap(Map<dynamic, dynamic> map) {
    final tsMs = (map['timestamp'] is int)
        ? map['timestamp'] as int
        : int.tryParse((map['timestamp'] ?? '0').toString()) ?? 0;
    return BankSmsMessage(
      sender: (map['sender'] ?? 'Bank SMS').toString(),
      body: (map['body'] ?? '').toString(),
      timestamp: DateTime.fromMillisecondsSinceEpoch(tsMs),
    );
  }
}

class SmsListenerService {
  static final SmsListenerService instance = SmsListenerService._internal();
  SmsListenerService._internal();

  static const MethodChannel _channel =
      MethodChannel('com.example.finance.daily_finance_app/sms');
  static const EventChannel _events =
      EventChannel('com.example.finance.daily_finance_app/sms_events');

  final ValueNotifier<BankSmsMessage?> latestIncomingSms = ValueNotifier<BankSmsMessage?>(null);
  StreamSubscription<dynamic>? _sub;

  bool get isSupportedPlatform => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void startListening() {
    if (!isSupportedPlatform || _sub != null) return;
    try {
      _sub = _events.receiveBroadcastStream().listen(
        (event) {
          if (event is Map) {
            latestIncomingSms.value = BankSmsMessage.fromMap(event);
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  Future<bool> hasSmsPermission() async {
    if (!isSupportedPlatform) return false;
    try {
      final res = await _channel.invokeMethod<bool>('hasSmsPermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestSmsPermission() async {
    if (!isSupportedPlatform) return false;
    try {
      final res = await _channel.invokeMethod<bool>('requestSmsPermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<List<BankSmsMessage>> getRecentBankSms() async {
    if (!isSupportedPlatform) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getRecentBankSms');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map(BankSmsMessage.fromMap)
          .where((m) => m.body.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
