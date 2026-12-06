import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'quick_nav_controller.dart';

/// Listens for images shared into Daily Finance via Android ACTION_SEND / ACTION_SEND_MULTIPLE
/// and dispatches them to [QuickNavController.pendingSharedUpiImages].
class SharedMediaService {
  SharedMediaService._internal();
  static final SharedMediaService instance = SharedMediaService._internal();

  static const MethodChannel _methodChannel =
      MethodChannel('com.example.finance.daily_finance_app/share');
  static const EventChannel _eventChannel =
      EventChannel('com.example.finance.daily_finance_app/share_events');

  StreamSubscription<dynamic>? _subscription;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized || kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _initialized = true;

    _subscription = _eventChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        final paths = _normalizePaths(event);
        if (paths.isNotEmpty) {
          QuickNavController.instance.openEntryWithSharedImages(paths);
        }
      },
      onError: (_) {},
    );

    try {
      final initial = await _methodChannel.invokeMethod<dynamic>('getInitialSharedImages');
      final paths = _normalizePaths(initial);
      if (paths.isNotEmpty) {
        QuickNavController.instance.openEntryWithSharedImages(paths);
      }
    } catch (_) {
      // Safe no-op on platforms/tests without native channel
    }
  }

  List<String> _normalizePaths(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map((e) => e?.toString().trim() ?? '')
        .where((p) => p.isNotEmpty)
        .toList();
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
