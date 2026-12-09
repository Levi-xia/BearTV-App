import 'package:bear_tv_core/bear_tv_core.dart';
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

  test('public Web URL is normalized and remains cleared', () async {
    SharedPreferences.setMockInitialValues({});
    const build = MobileBuildConfig(
      publicWebUrl: 'https://seed-web.example.com',
    );
    final settings = MobileSettingsStore(buildConfig: build);
    await settings.init();
    expect(settings.publicWebUrl, 'https://seed-web.example.com');

    await settings.setPublicWebUrl('https://watch.example.com/');
    expect(settings.publicWebUrl, 'https://watch.example.com');
    await settings.setPublicWebUrl('');
    expect(settings.publicWebUrl, isEmpty);

    final restarted = MobileSettingsStore(buildConfig: build);
    await restarted.init();
    expect(restarted.publicWebUrl, isEmpty);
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
    await first.setDanmakuScrollSeconds(9);

    final second = MobileSettingsStore();
    await second.init();

    expect(second.danmakuFontSize, 24);
    expect(second.danmakuOpacity, 0.65);
    expect(second.danmakuArea, 0.8);
    expect(second.danmakuScrollSeconds, 9);
  });

  test(
    'persists the default danmaku source and falls back when removed',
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
    },
  );

  test('build defaults seed once and never overwrite user changes', () async {
    SharedPreferences.setMockInitialValues({});
    const cmsJson =
        '[{"id":"seed","name":"Seed","api":"https://seed.example/api"}]';
    const firstBuild = MobileBuildConfig(
      tmdbApiKey: 'seed-key',
      tmdbProxyBase: 'https://seed-proxy.example',
      accountApiUrl: 'https://seed-api.example',
      publicWebUrl: 'https://seed-web.example',
      cmsSitesJson: cmsJson,
      defaultSelectedIdsJson: '["seed"]',
      danmakuBaseUrl: 'https://seed-danmaku.example',
      danmakuToken: 'seed-token',
      danmakuName: 'Seed danmaku',
    );
    final first = MobileSettingsStore(buildConfig: firstBuild);
    await first.init();

    expect(first.tmdbApiKey, 'seed-key');
    expect(first.accountApiUrl, 'https://seed-api.example');
    expect(first.publicWebUrl, 'https://seed-web.example');
    expect(first.cmsSites.single.id, 'seed');
    expect(first.danmakuSources.single.id, 'mobile_danmaku_default');

    const manualSource = DanmakuSource(
      id: 'manual',
      name: 'Manual',
      baseUrl: 'https://manual-danmaku.example',
      token: 'manual-token',
    );
    await first.setTmdbApiKey('manual-key');
    await first.setProxyBase('https://manual-proxy.example');
    await first.setAccountApiUrl('https://manual-api.example');
    await first.setCmsSites(const [
      CmsSite(id: 'manual', name: 'Manual', api: 'https://manual.example/api'),
    ]);
    await first.setSelectedSourceIds(const ['manual']);
    await first.setDanmakuSources(const [manualSource]);

    const upgradedBuild = MobileBuildConfig(
      tmdbApiKey: 'new-seed-key',
      tmdbProxyBase: 'https://new-proxy.example',
      accountApiUrl: 'https://new-api.example',
      cmsSitesJson:
          '[{"id":"new","name":"New","api":"https://new.example/api"}]',
      defaultSelectedIdsJson: '["new"]',
      danmakuBaseUrl: 'https://new-danmaku.example',
      danmakuToken: 'new-token',
    );
    final restarted = MobileSettingsStore(buildConfig: upgradedBuild);
    await restarted.init();

    expect(restarted.tmdbApiKey, 'manual-key');
    expect(restarted.proxyBase, 'https://manual-proxy.example');
    expect(restarted.accountApiUrl, 'https://manual-api.example');
    expect(restarted.cmsSites.single.id, 'manual');
    expect(restarted.selectedSourceIds, ['manual']);
    expect(restarted.danmakuSources.single.id, 'manual');
  });

  test(
    'an explicitly deleted danmaku list stays empty after restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      const build = MobileBuildConfig(
        danmakuBaseUrl: 'https://seed-danmaku.example',
        danmakuToken: 'seed-token',
      );
      final first = MobileSettingsStore(buildConfig: build);
      await first.init();
      await first.setDanmakuSources(const []);

      final restarted = MobileSettingsStore(buildConfig: build);
      await restarted.init();
      expect(restarted.danmakuSources, isEmpty);
    },
  );

  test('explicitly cleared scalar and CMS settings stay cleared', () async {
    SharedPreferences.setMockInitialValues({});
    const build = MobileBuildConfig(
      tmdbApiKey: 'seed-key',
      accountApiUrl: 'https://seed-api.example',
      cmsSitesJson:
          '[{"id":"seed","name":"Seed","api":"https://seed.example/api"}]',
    );
    final first = MobileSettingsStore(buildConfig: build);
    await first.init();
    await first.setTmdbApiKey('');
    await first.setAccountApiUrl('');
    await first.setCmsSites(const []);
    await first.setSelectedSourceIds(const []);

    final restarted = MobileSettingsStore(buildConfig: build);
    await restarted.init();
    expect(restarted.tmdbApiKey, isEmpty);
    expect(restarted.accountApiUrl, isEmpty);
    expect(restarted.cmsSites, isEmpty);
    expect(restarted.selectedSourceIds, isEmpty);
  });

  test('uses full-opacity top-quarter danmaku defaults', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = MobileSettingsStore();
    await settings.init();

    expect(settings.danmakuOpacity, 1);
    expect(settings.danmakuArea, 0.3);
    expect(settings.danmakuScrollSeconds, 12);
  });
}
