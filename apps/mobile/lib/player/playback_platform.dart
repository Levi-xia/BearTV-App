import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bridges background playback, system picture-in-picture and media controls
/// to the iOS and Android native players.
class MobilePlaybackPlatform extends ChangeNotifier {
  MobilePlaybackPlatform({
    MethodChannel channel = const MethodChannel('bear_tv/playback'),
  }) : _channel = channel {
    _channel.setMethodCallHandler(_handleMethod);
  }

  final MethodChannel _channel;
  bool _pipActive = false;
  bool _disposed = false;

  VoidCallback? onTogglePlayback;
  VoidCallback? onNextEpisode;
  VoidCallback? onPreviousEpisode;

  bool get supportsBackgroundPlayback =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid);
  bool get supportsPictureInPicture => !kIsWeb && Platform.isAndroid;
  bool get pipActive => _pipActive;

  Future<void> prepare({
    required String title,
    required String subtitle,
    double? aspectRatio,
    bool autoPictureInPicture = true,
  }) async {
    if (!supportsBackgroundPlayback) return;
    await _invoke('prepare', {
      'title': title,
      'subtitle': subtitle,
      'aspectRatio': aspectRatio,
      'autoPictureInPicture': autoPictureInPicture,
    });
  }

  Future<bool> enterPictureInPicture() async {
    if (!supportsPictureInPicture) return false;
    try {
      return await _channel.invokeMethod<bool>('enterPictureInPicture') ??
          false;
    } catch (error) {
      debugPrint('[playback] unable to enter picture-in-picture: $error');
      return false;
    }
  }

  Future<void> updateSession({
    required bool isPlaying,
    required Duration position,
    required Duration duration,
    String? subtitle,
    double? aspectRatio,
  }) async {
    if (!supportsBackgroundPlayback) return;
    await _invoke('updateSession', {
      'isPlaying': isPlaying,
      'positionMs': position.inMilliseconds,
      'durationMs': duration.inMilliseconds,
      'subtitle': subtitle,
      'aspectRatio': aspectRatio,
    });
  }

  Future<void> stop() async {
    if (!supportsBackgroundPlayback) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (error) {
      debugPrint('[playback] unable to stop native playback session: $error');
    } finally {
      if (_pipActive) {
        _pipActive = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (error) {
      debugPrint('[playback] native $method failed: $error');
    }
  }

  Future<Object?> _handleMethod(MethodCall call) async {
    switch (call.method) {
      case 'onTogglePlayback':
        onTogglePlayback?.call();
        return null;
      case 'onNextEpisode':
        onNextEpisode?.call();
        return null;
      case 'onPreviousEpisode':
        onPreviousEpisode?.call();
        return null;
      case 'onPipStateChanged':
        final arguments = call.arguments is Map
            ? call.arguments as Map
            : const <Object?, Object?>{};
        final active = arguments['active'] == true;
        if (_pipActive != active && !_disposed) {
          _pipActive = active;
          notifyListeners();
        }
        return null;
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _channel.setMethodCallHandler(null);
    unawaited(stop());
    super.dispose();
  }
}
