import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bear_tv/core/cloud_account_controller.dart';
import 'package:bear_tv/data/account/account_api_client.dart';
import 'package:bear_tv/data/history_store.dart';
import 'package:bear_tv/data/kv_store.dart';
import 'package:bear_tv/data/models.dart';
import 'package:bear_tv/data/settings_store.dart';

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

const _localEntry = HistoryEntry(
  item: _item,
  sourceId: 'demo',
  sourceName: '示例源',
  vodId: '42',
  lineIndex: 0,
  episodeIndex: 2,
  episodeTitle: '第3集',
  episodeUrl: 'https://media.example/3.m3u8',
  positionMs: 90000,
  durationMs: 1800000,
  updatedAt: 1770000000000,
);

http.Response _ok(Map<String, dynamic> data) => http.Response(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {'content-type': 'application/json'},
    );

String _token(String char) => List.filled(43, char).join();

void main() {
  test('API URL is restricted to a public origin', () {
    expect(normalizeCloudApiUrl('https://api.example.com/'),
        'https://api.example.com');
    expect(
        normalizeCloudApiUrl('http://localhost:8787'), 'http://localhost:8787');
    for (final invalid in [
      '',
      'api.example.com',
      'ftp://api.example.com',
      'https://api.example.com/path',
      'https://user:pass@api.example.com',
      'https://api.example.com?q=1',
    ]) {
      expect(() => normalizeCloudApiUrl(invalid), throwsArgumentError,
          reason: invalid);
    }
  });

  test('login and Bearer me use the documented endpoints', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/auth/login')) {
        return _ok({
          'token': _token('a'),
          'expiresAt': 1770604800000,
          'sessionId': 'session-1',
          'user': {'id': 'u1', 'username': 'levi', 'role': 'user'},
          'state': {'history': [], 'progress': {}},
        });
      }
      return _ok({
        'user': {'id': 'u1', 'username': 'levi', 'role': 'user'},
        'expiresAt': 1770604800000,
        'state': {'history': [], 'progress': {}},
      });
    });
    final api =
        CloudAccountApiClient(baseUrl: 'https://api.example', client: client);
    final login = await api.login('levi', 'secret-password');
    expect(login.session.user.username, 'levi');
    final me = await api.me(login.session.token);
    expect(me.user.id, 'u1');
    expect(requests[0].url.toString(), 'https://api.example/api/v1/auth/login');
    expect(requests[1].url.toString(), 'https://api.example/api/v1/auth/me');
    expect(requests[1].headers['Authorization'], 'Bearer ${_token('a')}');
    expect(requests[1].headers['Cookie'], isNull);
    api.close();
  });

  test('cloud history round-trips canonical seconds and TV display metadata',
      () {
    final json = _localEntry.toCloudJson();
    expect(json['id'], '42');
    expect(json['currentTime'], 90.0);
    expect(json['client'], 'android-tv');
    final restored = HistoryEntry.fromCloudJson(json);
    expect(restored.key, 'demo::42');
    expect(restored.positionMs, 90000);
    expect(restored.episodeTitle, '第3集');
    expect(restored.item.title, '测试剧');
  });

  test('login isolates local history, imports only on request and restores it',
      () async {
    final store = MemoryKeyValueStore({
      'accountApiUrl': 'https://api.example',
    });
    final settings = SettingsStore(seedDefaultKey: false, store: store);
    await settings.init();
    final history = HistoryStore();
    await history.init();
    history.put(_localEntry);
    final requests = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/auth/login')) {
        return _ok({
          'token': _token('b'),
          'expiresAt': DateTime.now()
              .add(const Duration(days: 7))
              .millisecondsSinceEpoch,
          'sessionId': 'session-2',
          'user': {'id': 'u1', 'username': 'levi', 'role': 'user'},
          'state': {
            'history': [
              {
                'id': '99',
                'sourceId': 'remote',
                'sourceName': '云来源',
                'title': '云端剧',
                'lineIndex': 0,
                'episodeIndex': 1,
                'updatedAt': 1770000001000,
              },
            ],
            'progress': {
              'remote_99_0_1': {
                'currentTime': 123,
                'duration': 1800,
                'updatedAt': 1770000001000,
              },
            },
          },
        });
      }
      if (request.url.path.endsWith('/playback/sync')) {
        final body = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        requests.add(body);
        return _ok({
          'acceptedHistory': [
            for (final item in body['history'] as List? ?? const [])
              if (item is Map) '${item['sourceId']}::${item['id']}',
          ],
          'acceptedProgress':
              (body['progress'] as Map?)?.keys.toList() ?? const [],
          'acceptedDeletes': body['deletedHistory'] ?? const [],
          'acceptedClearAt': 0,
          'rejected': [],
        });
      }
      if (request.url.path.endsWith('/auth/logout')) return _ok({});
      return _ok({'history': [], 'progress': {}});
    });
    final account = CloudAccountController(
        settings: settings, history: history, httpClient: client);
    addTearDown(account.dispose);
    await account.init();
    expect(account.signedIn, isFalse);
    expect(history.entryFor('demo::42'), isNotNull);

    expect(await account.login('levi', 'password'), isTrue);
    expect(history.isCloudMode, isTrue);
    expect(history.entryFor('demo::42'), isNull);
    expect(history.entryFor('remote::99')!.positionMs, 0);
    expect(history.progressFor('remote', '99', 0, 1)!.positionMs, 123000);
    expect(account.localImportAvailable, isTrue);
    expect(settings.accountSessionToken, _token('b'));
    expect(settings.accountSessionBackend, 'https://api.example');

    expect(await account.importLocalHistory(), isTrue);
    expect(requests, isNotEmpty);
    expect(requests.first['history'], isNotEmpty);
    expect(history.entryFor('demo::42'), isNotNull);

    await account.logout();
    expect(account.signedIn, isFalse);
    expect(history.isCloudMode, isFalse);
    expect(history.entryFor('demo::42'), isNotNull);
    expect(history.entryFor('remote::99'), isNull);
    expect(settings.accountSessionToken, isEmpty);
  });

  test('signed-in account requires logout before changing backend address',
      () async {
    final store = MemoryKeyValueStore({
      'accountApiUrl': 'https://api.example',
    });
    final settings = SettingsStore(seedDefaultKey: false, store: store);
    await settings.init();
    final history = HistoryStore();
    final client = MockClient((request) async => _ok({
          'token': _token('d'),
          'expiresAt': DateTime.now()
              .add(const Duration(days: 7))
              .millisecondsSinceEpoch,
          'sessionId': 'session-4',
          'user': {'id': 'u1', 'username': 'levi', 'role': 'user'},
          'state': {'history': [], 'progress': {}},
        }));
    final account = CloudAccountController(
        settings: settings, history: history, httpClient: client);
    addTearDown(account.dispose);
    expect(await account.login('levi', 'password'), isTrue);
    expect(await account.setApiUrl(''), contains('先退出'));
    expect(await account.setApiUrl('https://other.example'), contains('先退出'));
    expect(account.signedIn, isTrue);
    expect(settings.accountApiUrl, 'https://api.example');
  });

  test('saved token is bound to the configured backend origin', () async {
    final store = MemoryKeyValueStore({
      'accountApiUrl': 'https://new.example/',
      'accountSessionToken': _token('c'),
      'accountSessionExpiresAt':
          '${DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch}',
      'accountSessionBackend': 'https://old.example',
    });
    final settings = SettingsStore(seedDefaultKey: false, store: store);
    await settings.init();
    final history = HistoryStore();
    await history.init();
    final account =
        CloudAccountController(settings: settings, history: history);
    addTearDown(account.dispose);
    await account.init();
    expect(account.signedIn, isFalse);
    expect(settings.accountSessionToken, isEmpty);
    expect(account.accountApiUrl, 'https://new.example');
  });

  test('empty backend address clears config; non-empty requires HTTP(S)',
      () async {
    final settings = SettingsStore(
      seedDefaultKey: false,
      store: MemoryKeyValueStore({'accountApiUrl': 'https://api.example'}),
    );
    final history = HistoryStore();
    final account =
        CloudAccountController(settings: settings, history: history);
    addTearDown(account.dispose);
    expect(await account.setApiUrl('ftp://api.example'), isNotNull);
    expect(settings.accountApiUrl, 'https://api.example');
    expect(await account.setApiUrl('   '), isNull);
    expect(settings.accountApiUrl, isEmpty);
    expect(await account.setApiUrl('http://localhost:8787/'), isNull);
    expect(settings.accountApiUrl, 'http://localhost:8787');
  });
}
