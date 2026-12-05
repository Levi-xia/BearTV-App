import 'package:bear_tv_mobile/data/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('stores CMS sources and keeps unique ids', () async {
    SharedPreferences.setMockInitialValues({
      'cmsSites': '[{"id":"demo","name":"示例","api":"https://example.com/api"},'
          '{"id":"demo","name":"重复","api":"https://example.org/api"}]',
      'selectedSourceIds': '["demo"]',
    });
    final settings = MobileSettingsStore();
    await settings.init();

    expect(settings.cmsSites, hasLength(1));
    expect(settings.cmsSites.single.id, 'demo');
    expect(settings.enabledCmsSites.single.name, '示例');
  });

  test('account URL is normalized to an origin', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = MobileSettingsStore();
    await settings.init();
    await settings.setAccountApiUrl('https://api.example.com/');

    expect(settings.accountApiUrl, 'https://api.example.com');
  });

  test('CMS ids are unique stable keys', () {
    expect(cmsSourceIdError('demo_source-1'), isNull);
    expect(cmsSourceIdError('Demo Source'), isNotNull);
    expect(cmsSourceIdError(''), isNotNull);
  });

  test('session token survives store reinitialization', () async {
    SharedPreferences.setMockInitialValues({});
    final first = MobileSettingsStore();
    await first.init();
    await first.saveAccountSession(
      token: 'secret-token',
      expiresAt: 123,
      sessionId: 'session',
      backend: 'https://api.example.com',
      userId: 'u1',
      username: 'levi',
    );

    final second = MobileSettingsStore();
    await second.init();
    expect(second.accountSessionToken, 'secret-token');
    expect(second.accountUsername, 'levi');
  });

  test('persists danmaku appearance settings', () async {
    SharedPreferences.setMockInitialValues({});
    final first = MobileSettingsStore();
    await first.init();
    await first.setDanmakuFontSize(24);
    await first.setDanmakuOpacity(0.65);
    await first.setDanmakuArea(0.8);

    final second = MobileSettingsStore();
    await second.init();

    expect(second.danmakuFontSize, 24);
    expect(second.danmakuOpacity, 0.65);
    expect(second.danmakuArea, 0.8);
    expect(second.danmakuScrollSeconds, 15);
  });

  test('persists the default danmaku source and falls back when removed',
      () async {
    SharedPreferences.setMockInitialValues({});
    final first = MobileSettingsStore();
    await first.init();
    const sourceA = DanmakuSource(
      id: 'a',
      name: 'A',
      baseUrl: 'https://a.example.com',
      token: 'token-a',
    );
    const sourceB = DanmakuSource(
      id: 'b',
      name: 'B',
      baseUrl: 'https://b.example.com',
      token: 'token-b',
    );
    await first.setDanmakuSources([sourceA, sourceB]);
    await first.setDanmakuDefaultSourceId('b');

    final second = MobileSettingsStore();
    await second.init();
    expect(second.danmakuDefaultSourceId, 'b');

    await second.setDanmakuSources([sourceA]);
    expect(second.danmakuDefaultSourceId, 'a');
  });

  test('uses full-opacity top-quarter danmaku defaults', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = MobileSettingsStore();
    await settings.init();

    expect(settings.danmakuOpacity, 1);
    expect(settings.danmakuArea, 0.3);
    expect(settings.danmakuScrollSeconds, 15);
  });
}
