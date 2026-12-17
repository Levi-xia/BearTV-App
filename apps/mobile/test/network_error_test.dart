import 'dart:async';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

void main() {
  test('timeout errors are converted into a friendly message', () {
    expect(
      friendlyNetworkErrorMessage(
        TimeoutException('Future not completed'),
      ),
      '请求超时，请检查网络后重试',
    );
    expect(
      friendlyNetworkErrorMessage(
        Exception(
          'TimeoutException after 0:00:08.000000: Future not completed',
        ),
      ),
      '请求超时，请检查网络后重试',
    );
  });

  test('network and certificate errors use user-facing messages', () {
    expect(
      friendlyNetworkErrorMessage(
        Exception('SocketException: Failed host lookup'),
      ),
      '网络连接失败，请检查网络后重试',
    );
    expect(
      friendlyNetworkErrorMessage(
        Exception(
          'HandshakeException: CERTIFICATE_VERIFY_FAILED',
        ),
      ),
      '安全连接失败，请检查设备时间和网络后重试',
    );
  });

  test('TMDB requests do not expose TimeoutException to the UI', () async {
    final client = MockClient(
      (_) async => throw TimeoutException('Future not completed'),
    );
    final api = TmdbApi(
      apiKey: 'test-key',
      base: 'https://api.example',
      client: client,
    );
    addTearDown(api.close);

    await expectLater(
      api.trendingAll(1),
      throwsA(
        isA<TmdbException>().having(
          (error) => error.message,
          'message',
          '请求超时，请检查网络后重试',
        ),
      ),
    );
  });

  test('BearTV backend timeout is wrapped as CloudApiException', () async {
    final client = MockClient(
      (_) async => throw TimeoutException('Future not completed'),
    );
    final api = CloudAccountApiClient(
      baseUrl: 'https://api.example',
      client: client,
    );
    addTearDown(api.close);

    await expectLater(
      api.login('levi', 'password'),
      throwsA(
        isA<CloudApiException>().having(
          (error) => error.message,
          'message',
          '连接熊熊TV后端超时，请检查网络后重试。',
        ),
      ),
    );
  });
}
