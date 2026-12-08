import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum MobileNetworkType {
  wifi,
  cellular,
  ethernet,
  none,
  other,
  unknown,
}

class MobileNetworkMonitor extends ChangeNotifier {
  MobileNetworkMonitor({
    MethodChannel methodChannel = const MethodChannel('bear_tv/network'),
    EventChannel eventChannel = const EventChannel('bear_tv/network_events'),
  })  : _methodChannel = methodChannel,
        _eventChannel = eventChannel;

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  StreamSubscription<Object?>? _subscription;
  MobileNetworkType _type = MobileNetworkType.unknown;
  bool _disposed = false;

  MobileNetworkType get type => _type;
  bool get isCellular => _type == MobileNetworkType.cellular;
  bool get isUnmetered =>
      _type == MobileNetworkType.wifi ||
      _type == MobileNetworkType.ethernet ||
      _type == MobileNetworkType.other;

  Future<void> init() async {
    try {
      _update(await _methodChannel.invokeMethod<String>('current'));
    } catch (_) {
      // Unknown is intentionally treated as "not confirmed cellular".
    }
    _subscription ??= _eventChannel.receiveBroadcastStream().listen(
          (event) => _update(event),
          onError: (_) {},
          cancelOnError: false,
        );
  }

  void _update(Object? raw) {
    if (_disposed) return;
    final next = switch ('${raw ?? ''}'.trim().toLowerCase()) {
      'wifi' => MobileNetworkType.wifi,
      'cellular' => MobileNetworkType.cellular,
      'ethernet' => MobileNetworkType.ethernet,
      'none' => MobileNetworkType.none,
      'other' => MobileNetworkType.other,
      _ => MobileNetworkType.unknown,
    };
    if (next == _type) return;
    _type = next;
    notifyListeners();
  }

  @visibleForTesting
  void setTypeForTesting(MobileNetworkType value) {
    if (value == _type) return;
    _type = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.dispose();
  }
}
