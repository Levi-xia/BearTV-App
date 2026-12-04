import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mobile consumes shared media and CMS models', () {
    const item = VodItem(
      id: 7,
      mediaType: 'movie',
      title: '测试影片',
      en: 'Example',
      genre: '剧情',
      desc: '简介',
      year: 2026,
      score: '8.0',
      ep: 0,
      hd: 'HD',
      neu: false,
      bgUrl: '',
      cardUrl: '',
      posterUrl: '',
    );
    const site = CmsSite(
      id: 'demo',
      name: '示例源',
      api: 'https://example.com/api.php/provide/vod',
    );

    expect(item.key, 'movie:7');
    expect(site.id, 'demo');
    expect(
      normalizeCloudApiUrl('https://api.example.com/'),
      'https://api.example.com',
    );
  });
}
