import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bearer token storage backed by Android Keystore / iOS Keychain. The
/// SharedPreferences fallback only exists for tests and Web preview.
class SecureSessionStore {
  static const _channel = MethodChannel('bear_tv/secure_session');
  static const _fallbackKey = 'secureSessionFallback';

  Future<String> read(SharedPreferences prefs) async {
    try {
      final value = await _channel.invokeMethod<String>('read');
      if (value != null && value.isNotEmpty) return value;
    } on MissingPluginException {
      // Fallback below.
    } on PlatformException {
      // Fallback below.
    }
    return prefs.getString(_fallbackKey) ?? '';
  }

  Future<void> write(SharedPreferences prefs, String token) async {
    try {
      await _channel.invokeMethod<void>('write', {'token': token});
      await prefs.remove(_fallbackKey);
    } on MissingPluginException {
      await prefs.setString(_fallbackKey, token);
    } on PlatformException {
      await prefs.setString(_fallbackKey, token);
    }
  }

  Future<void> delete(SharedPreferences prefs) async {
    try {
      await _channel.invokeMethod<void>('delete');
    } on MissingPluginException {
      // Nothing to delete from the platform.
    } on PlatformException {
      // Fall through and clear the fallback too.
    }
    await prefs.remove(_fallbackKey);
  }
}
