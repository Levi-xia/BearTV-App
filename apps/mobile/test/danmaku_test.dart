import 'package:bear_tv_mobile/data/danmaku.dart';
import 'package:bear_tv_mobile/data/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingDanmakuClient extends DanmakuClient {
  final List<String> matchSources = [];
  final List<String> fetchSources = [];

  @override
  Future<List<DanmakuMatch>> match(
    DanmakuSource source,
    String fileName,
  ) async {
    matchSources.add(source.id);
    return const [
      DanmakuMatch(
        episodeId: 7,
        animeTitle: '测试剧',
        episodeTitle: '第1集',
      ),
    ];
  }

  @override
  Future<List<DanmakuItem>> fetchComments(
    DanmakuSource source,
    int episodeId,
  ) async {
    fetchSources.add(source.id);
    return const [DanmakuItem(time: 1, text: '测试弹幕')];
  }
}

void main() {
  test('cleans common episode markers from a danmaku title', () {
    expect(cleanDanmakuTitle(' 庆余年 第03集 4K'), '庆余年');
    expect(cleanDanmakuTitle('Friends S01E02'), 'Friends');
  });

  test('parses and sorts bilibili-style XML comments', () {
    final items = parseDanmakuXml(
      '<i><d p="2,1,25,16777215,x">second</d>'
      '<d p="1,5,25,255,x">first &amp; top</d></i>',
    );
    expect(items, hasLength(2));
    expect(items.first.text, 'first & top');
    expect(items.first.mode, 1);
    expect(items.last.time, 2);
  });

  test('auto match, manual search and manual selection use the default source',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = MobileSettingsStore();
    await settings.init();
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
    await settings.setDanmakuSources([sourceA, sourceB]);
    await settings.setDanmakuDefaultSourceId('b');
    final client = _RecordingDanmakuClient();
    final controller = MobileDanmakuController(
      settings: settings,
      client: client,
    );
    addTearDown(controller.dispose);

    await controller.load(title: '测试剧', episodeIndex: 0);
    await controller.searchMatches('测试剧');
    await controller.useMatch(controller.matches.single);

    expect(client.matchSources, ['b', 'b']);
    expect(client.fetchSources, ['b', 'b']);
    expect(controller.items.single.text, '测试弹幕');
  });
}
