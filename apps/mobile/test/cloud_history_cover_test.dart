import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:bear_tv_mobile/data/history_store.dart';
import 'package:flutter_test/flutter_test.dart';

const _item = VodItem(
  id: 42,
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

Map<String, dynamic> _webRecord({String cover = ''}) => {
      'id': '42',
      'sourceId': 'demo',
      'sourceName': '示例源',
      'title': '测试剧',
      'cover': cover,
      'lineIndex': 0,
      'episodeIndex': 1,
      'episodeTitle': '第2集',
      'url': 'https://example.com/2.m3u8',
      'currentTime': 12.5,
      'duration': 300,
      'updatedAt': 100,
    };

void main() {
  test('解析其他端扁平记录并标准化协议相对封面', () {
    final entry = HistoryEntry.fromCloudJson(
      _webRecord(cover: '//cdn.example.com/poster.jpg'),
    );

    expect(entry.item.posterUrl, 'https://cdn.example.com/poster.jpg');
    expect(entry.item.cardUrl, 'https://cdn.example.com/poster.jpg');
    expect(entry.item.bgUrl, 'https://cdn.example.com/poster.jpg');
  });

  test('item 快照无图片时使用顶层 cover', () {
    final record = _webRecord(cover: 'https://cdn.example.com/top.jpg');
    record['item'] = _item.toJson();

    final entry = HistoryEntry.fromCloudJson(record);

    expect(entry.item.posterUrl, 'https://cdn.example.com/top.jpg');
    expect(entry.item.cardUrl, 'https://cdn.example.com/top.jpg');
  });

  test('相同更新时间拉取时不覆盖已经补好的封面', () async {
    final store = HistoryStore();
    await store.setCloudMode(true);
    store.replaceCloudState([_webRecord()], const {});
    final before = store.entryForResource('demo', '42')!;
    store.updateMetadata(before.copyWith(
      item: const VodItem(
        id: 42,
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
        bgUrl: 'https://cdn.example.com/repaired.jpg',
        cardUrl: 'https://cdn.example.com/repaired.jpg',
        posterUrl: 'https://cdn.example.com/repaired.jpg',
      ),
    ));

    store.mergeCloudState([_webRecord()], const {});

    expect(
      store.entryForResource('demo', '42')!.item.posterUrl,
      'https://cdn.example.com/repaired.jpg',
    );
  });
}
