import 'dart:convert';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:bear_tv_mobile/core/account_controller.dart';
import 'package:bear_tv_mobile/data/history_store.dart';
import 'package:bear_tv_mobile/data/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _item = VodItem(
  id: 1,
  mediaType: 'cms:demo',
  title: '测试剧',
  en: '',
  genre: '示例源',
  desc: '',
  year: 2024,
  score: '8',
  ep: 12,
  hd: 'HD',
  neu: false,
  bgUrl: '',
  cardUrl: '',
  posterUrl: '',
);

http.Response _ok(Map<String, dynamic> data) => http.Response(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {'content-type': 'application/json'},
    );

void main() {
  test('login switches cloud history without overwriting guest history',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = MobileSettingsStore();
    await settings.init();
    await settings.setAccountApiUrl('https://api.example');
    final history = HistoryStore();
    await history.init();
    history.put(const HistoryEntry(
      item: _item,
      sourceId: 'demo',
      vodId: '42',
      episodeIndex: 1,
      positionMs: 1000,
      durationMs: 10000,
      updatedAt: 1,
    ));

    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/login')) {
        return _ok({
          'token': List.filled(43, 'a').join(),
          'expiresAt': DateTime.now()
              .add(const Duration(days: 7))
              .millisecondsSinceEpoch,
          'sessionId': 'session-1',
          'user': {'id': 'u1', 'username': 'levi', 'role': 'user'},
          'state': {'history': [], 'progress': {}},
        });
      }
      return _ok({});
    });
    final account = CloudAccountController(
      settings: settings,
      history: history,
      httpClient: client,
    );
    addTearDown(account.dispose);

    expect(await account.login('levi', 'password'), isTrue);
    expect(history.isCloudMode, isTrue);
    expect(history.entryFor('demo::42'), isNull);
    expect(account.localImportAvailable, isTrue);

    await account.logout();
    expect(history.isCloudMode, isFalse);
    expect(history.entryFor('demo::42'), isNotNull);
  });
}
