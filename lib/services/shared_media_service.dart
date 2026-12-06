import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'quick_nav_controller.dart';

/// Listens for images or text shared into Daily Finance via Android
/// ACTION_SEND / ACTION_SEND_MULTIPLE and routes them to the Entry form.
class SharedMediaService {
  SharedMediaService._internal();
  static final SharedMediaService instance = SharedMediaService._internal();

  static const MethodChannel _methodChannel = MethodChannel('com.example.finance.daily_finance_app/share');
  static const EventChannel _eventChannel = EventChannel('com.example.finance.daily_finance_app/share_events');

  StreamSubscription<dynamic>? _subscription;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    _initialized = true;

    _subscription = _eventChannel.receiveBroadcastStream().listen(
      (event) {
        if (event is Map && event['type'] == 'text') {
          final text = (event['text']?.toString() ?? '').trim();
          if (text.isNotEmpty) {
            QuickNavController.instance.openEntryWithSharedText(text);
          }
          return;
        }
        final paths = _coercePaths(event);
        if (paths.isNotEmpty) {
          QuickNavController.instance.openEntryWithSharedImages(paths);
        }
      },
      onError: (e) => debugPrint('SharedMediaService stream error: $e'),
    );

    try {
      final initial = await _methodChannel.invokeMethod<dynamic>('getInitialSharedImages');
      final paths = _coercePaths(initial);
      if (paths.isNotEmpty) {
        QuickNavController.instance.openEntryWithSharedImages(paths);
      }
      final initialText = (await _methodChannel.invokeMethod<String>('getInitialSharedText') ?? '').trim();
      if (initialText.isNotEmpty) {
        QuickNavController.instance.openEntryWithSharedText(initialText);
      }
    } catch (e) {
      debugPrint('SharedMediaService initial check error: $e');
    }
  }

  List<String> _coercePaths(dynamic raw) {
    if (raw is List) {
      return raw.map((e) => e?.toString() ?? '').where((p) => p.isNotEmpty).toList();
    }
    return const [];
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _initialized = false;
  }
}
