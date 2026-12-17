import 'dart:async';

const String kTimeoutMessage = '请求超时，请检查网络后重试';
const String kNetworkErrorMessage = '网络连接失败，请检查网络后重试';

bool isTimeoutError(Object error) {
  if (error is TimeoutException) return true;
  final text = error.toString().toLowerCase();
  return text.contains('timeoutexception') ||
      text.contains('future not completed') ||
      text.contains('timed out') ||
      text.contains('超时');
}

bool isNetworkError(Object error) {
  final text = error.toString().toLowerCase();
  return isTimeoutError(error) ||
      text.contains('socketexception') ||
      text.contains('clientexception') ||
      text.contains('handshakeexception') ||
      text.contains('certificate_verify_failed') ||
      text.contains('failed host lookup') ||
      text.contains('connection refused') ||
      text.contains('connection reset') ||
      text.contains('network is unreachable') ||
      text.contains('nodename nor servname');
}

/// Converts transport-level exceptions into messages suitable for the UI.
///
/// Domain exceptions that already carry a user-facing message should be
/// handled by the caller before falling back to this helper.
String friendlyNetworkErrorMessage(
  Object error, {
  String fallback = '网络请求失败，请稍后重试',
  String timeoutMessage = kTimeoutMessage,
}) {
  if (isTimeoutError(error)) return timeoutMessage;

  final text = error.toString().toLowerCase();
  if (text.contains('certificate_verify_failed') ||
      text.contains('handshakeexception')) {
    return '安全连接失败，请检查设备时间和网络后重试';
  }
  if (isNetworkError(error)) return kNetworkErrorMessage;
  return fallback;
}
