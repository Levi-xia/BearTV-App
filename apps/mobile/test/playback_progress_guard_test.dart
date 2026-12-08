import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:bear_tv_mobile/core/account_controller.dart';
import 'package:bear_tv_mobile/core/mobile_app_controller.dart';
import 'package:bear_tv_mobile/core/network_monitor.dart';
import 'package:bear_tv_mobile/data/history_store.dart';
import 'package:bear_tv_mobile/data/downloads/download_manager.dart';
import 'package:bear_tv_mobile/data/downloads/download_models.dart';
import 'package:bear_tv_mobile/data/settings_store.dart';
import 'package:bear_tv_mobile/player/mobile_player_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

const _item = VodItem(
  id: 42,
  mediaType: 'cms:demo',
  title: '测试剧',
  en: '',
  genre: '示例源',
  desc: '',
  year: 2024,
  score: '8',
  ep: 2,
  hd: 'HD',
  neu: false,
  bgUrl: '',
  cardUrl: '',
  posterUrl: '',
);

const _detail = VodDetail(
  sourceId: 'demo',
  sourceName: '示例源',
  vodId: '42',
  title: '测试剧',
  playLines: [
    PlayLine(
      name: '线路一',
      episodes: [
        Episode(title: '第1集', url: 'https://example.com/1.mp4'),
        Episode(title: '第2集', url: 'https://example.com/2.mp4'),
      ],
    ),
  ],
);

const _detailTwoEpisodes = VodDetail(
  sourceId: 'other',
  sourceName: '其他源',
  vodId: '84',
  title: '测试剧',
  playLines: [
    PlayLine(
      name: '线路一',
      episodes: [
        Episode(title: '第1集', url: 'https://other.example.com/1.mp4'),
        Episode(title: '第2集', url: 'https://other.example.com/2.mp4'),
      ],
    ),
  ],
);

class _FakeMobileVideoController extends MobileVideoController {
  _FakeMobileVideoController([Duration initialPosition = Duration.zero]) {
    rawController.value = VideoPlayerValue(
      duration: const Duration(minutes: 30),
      position: initialPosition,
      isInitialized: true,
    );
  }

  final VideoPlayerController rawController =
      VideoPlayerController.networkUrl(Uri.parse('https://example.com/fake'));
  final List<String> openedUrls = [];
  final List<Duration> openedAt = [];
  final List<Map<String, String>> openedHeaders = [];

  @override
  VideoPlayerController? get raw => rawController;

  @override
  Future<void> open(
    String url, {
    Map<String, String> headers = const {},
    Duration startAt = Duration.zero,
  }) async {
    openedUrls.add(url);
    openedAt.add(startAt);
    openedHeaders.add(headers);
    rawController.value = rawController.value.copyWith(
      position: startAt,
      isInitialized: true,
      isPlaying: false,
      isCompleted: false,
    );
    notifyListeners();
  }

  @override
  Future<void> play() async {
    rawController.value = rawController.value.copyWith(isPlaying: true);
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    rawController.value = rawController.value.copyWith(isPlaying: false);
    notifyListeners();
  }

  void setPosition(Duration position) {
    rawController.value =
        rawController.value.copyWith(position: position, isCompleted: false);
    notifyListeners();
  }
}

class _FakePartialDownloads extends DownloadManager {
  _FakePartialDownloads(this.task);

  DownloadTask task;

  @override
  List<String> localUrlsFor({
    required String sourceId,
    required String vodId,
    String? episodeUrl,
    String? episodeTitle,
    int? episodeIndex,
  }) =>
      const [];

  @override
  PartialPlayback? partialFor({
    required String sourceId,
    required String vodId,
    String? episodeUrl,
    String? episodeTitle,
    int? episodeIndex,
  }) =>
      PartialPlayback(
        task: task,
        urls: const ['file:///tmp/mobile-partial.m3u8'],
        playableMs: task.playableMs,
      );

  @override
  DownloadTask? taskById(String id) => task.id == id ? task : null;
}

class _FakeCachedDownloads extends DownloadManager {
  @override
  List<String> localUrlsFor({
    required String sourceId,
    required String vodId,
    String? episodeUrl,
    String? episodeTitle,
    int? episodeIndex,
  }) =>
      const ['file:///tmp/mobile-cache.mp4'];
}

Future<MobileAppController> _app(DownloadManager downloads) async {
  SharedPreferences.setMockInitialValues({});
  final settings = MobileSettingsStore();
  await settings.init();
  final history = HistoryStore();
  await history.init();
  final account = CloudAccountController(settings: settings, history: history);
  return MobileAppController(
    settings: settings,
    history: history,
    account: account,
    downloads: downloads,
  );
}

void main() {
  test('保存进度不会在播放启动前覆盖已有记录', () async {
    final settings = MobileSettingsStore();
    final history = HistoryStore();
    history.put(const HistoryEntry(
      item: _item,
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      episodeIndex: 1,
      episodeTitle: '第2集',
      positionMs: 12345,
      durationMs: 60000,
      updatedAt: 1,
    ));
    final account = CloudAccountController(
      settings: settings,
      history: history,
    );
    final app = MobileAppController(
      settings: settings,
      history: history,
      account: account,
    );
    final controller = MobilePlaybackController(app: app);
    addTearDown(app.dispose);

    controller
      ..item = _item
      ..detail = _detail;
    await controller.saveProgress();
    controller.dispose();

    final saved = history.entryForResource('demo', '42');
    expect(saved, isNotNull);
    expect(saved!.episodeIndex, 1);
    expect(saved.positionMs, 12345);
    expect(saved.durationMs, 60000);
  });

  test('switching resource preserves the current episode and position',
      () async {
    final downloads = DownloadManager();
    final app = await _app(downloads);
    final video = _FakeMobileVideoController(const Duration(seconds: 42));
    final controller = MobilePlaybackController(app: app, video: video);
    addTearDown(app.dispose);
    addTearDown(controller.dispose);
    controller
      ..item = _item
      ..detail = _detail
      ..episodeIndex = 1;

    await controller.playResource(const ResourceOption(
      sourceId: 'other',
      sourceName: '其他源',
      vodId: '84',
      title: '测试剧',
      episodeCount: 2,
      available: true,
      detail: _detailTwoEpisodes,
    ));

    expect(controller.episodeIndex, 1);
    expect(controller.detail?.sourceId, 'other');
    expect(video.openedUrls.single, 'https://other.example.com/2.mp4');
    expect(video.openedAt.single, const Duration(seconds: 42));
  });

  test('partial playback hands over to online near the download frontier',
      () async {
    final task = DownloadTask(
      id: 'partial-task',
      itemKey: _item.key,
      item: _item,
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      episodeTitle: '第1集',
      episodeUrl: 'https://example.com/1.mp4',
      status: DownloadStatus.downloading,
      playableMs: 120000,
      durationMs: 600000,
    );
    final downloads = _FakePartialDownloads(task);
    final app = await _app(downloads);
    final video = _FakeMobileVideoController();
    final controller = MobilePlaybackController(app: app, video: video);
    addTearDown(app.dispose);
    addTearDown(controller.dispose);
    controller.item = _item;

    await controller.playResource(const ResourceOption(
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      title: '测试剧',
      episodeCount: 2,
      available: true,
      detail: _detail,
    ));

    expect(controller.playingPartial, isTrue);
    expect(video.openedUrls.last, 'file:///tmp/mobile-partial.m3u8');

    video.setPosition(const Duration(seconds: 110));
    for (var i = 0; i < 20 && controller.playingPartial; i++) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(controller.playingPartial, isFalse);
    expect(video.openedUrls.last, 'https://example.com/1.mp4');
    expect(video.openedAt.last, const Duration(seconds: 110));
    expect(video.openedHeaders.last, isNotEmpty);
  });

  test('cellular playback waits for confirmation before opening an online URL',
      () async {
    final app = await _app(DownloadManager());
    app.networkMonitor.setTypeForTesting(MobileNetworkType.cellular);
    final video = _FakeMobileVideoController();
    final controller = MobilePlaybackController(app: app, video: video);
    addTearDown(app.dispose);
    addTearDown(controller.dispose);
    controller.item = _item;

    await controller.playResource(const ResourceOption(
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      title: '测试剧',
      episodeCount: 2,
      available: true,
      detail: _detail,
    ));

    expect(controller.cellularPlaybackConfirmationPending, isTrue);
    expect(video.openedUrls, isEmpty);

    await controller.continueOnlinePlayback();

    expect(controller.cellularPlaybackConfirmationPending, isFalse);
    expect(video.openedUrls.single, 'https://example.com/1.mp4');
    expect(video.raw?.value.isPlaying, isTrue);
  });

  test('cellular playback opens completed cache without confirmation',
      () async {
    final app = await _app(_FakeCachedDownloads());
    app.networkMonitor.setTypeForTesting(MobileNetworkType.cellular);
    final video = _FakeMobileVideoController();
    final controller = MobilePlaybackController(app: app, video: video);
    addTearDown(app.dispose);
    addTearDown(controller.dispose);
    controller.item = _item;

    await controller.playResource(const ResourceOption(
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      title: '测试剧',
      episodeCount: 2,
      available: true,
      detail: _detail,
    ));

    expect(controller.cellularPlaybackConfirmationPending, isFalse);
    expect(video.openedUrls.single, 'file:///tmp/mobile-cache.mp4');
  });

  test('cellular playback opens a partial HLS prefix without confirmation',
      () async {
    final task = DownloadTask(
      id: 'partial-waiting-task',
      itemKey: _item.key,
      item: _item,
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      episodeTitle: '第1集',
      episodeUrl: 'https://example.com/1.mp4',
      status: DownloadStatus.waitingForWifi,
      playableMs: 120000,
      durationMs: 600000,
    );
    final app = await _app(_FakePartialDownloads(task));
    app.networkMonitor.setTypeForTesting(MobileNetworkType.cellular);
    final video = _FakeMobileVideoController();
    final controller = MobilePlaybackController(app: app, video: video);
    addTearDown(app.dispose);
    addTearDown(controller.dispose);
    controller.item = _item;

    await controller.playResource(const ResourceOption(
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      title: '测试剧',
      episodeCount: 2,
      available: true,
      detail: _detail,
    ));

    expect(controller.cellularPlaybackConfirmationPending, isFalse);
    expect(video.openedUrls.single, 'file:///tmp/mobile-partial.m3u8');
    expect(controller.playingPartial, isTrue);
  });

  test('switching an online playback from WIFI to cellular pauses for consent',
      () async {
    final app = await _app(DownloadManager());
    app.networkMonitor.setTypeForTesting(MobileNetworkType.wifi);
    final video = _FakeMobileVideoController();
    final controller = MobilePlaybackController(app: app, video: video);
    addTearDown(app.dispose);
    addTearDown(controller.dispose);
    controller.item = _item;

    await controller.playResource(const ResourceOption(
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      title: '测试剧',
      episodeCount: 2,
      available: true,
      detail: _detail,
    ));
    expect(video.raw?.value.isPlaying, isTrue);

    app.networkMonitor.setTypeForTesting(MobileNetworkType.cellular);
    await Future<void>.delayed(Duration.zero);

    expect(controller.cellularPlaybackConfirmationPending, isTrue);
    expect(video.raw?.value.isPlaying, isFalse);

    await controller.continueOnlinePlayback();
    expect(controller.cellularPlaybackConfirmationPending, isFalse);
    expect(video.raw?.value.isPlaying, isTrue);
  });

  test('background pause resumes audio without a modified player plugin',
      () async {
    final app = await _app(DownloadManager());
    app.networkMonitor.setTypeForTesting(MobileNetworkType.wifi);
    final video = _FakeMobileVideoController();
    final controller = MobilePlaybackController(app: app, video: video);
    addTearDown(app.dispose);
    addTearDown(controller.dispose);
    controller.item = _item;

    await controller.playResource(const ResourceOption(
      sourceId: 'demo',
      sourceName: '示例源',
      vodId: '42',
      title: '测试剧',
      episodeCount: 2,
      available: true,
      detail: _detail,
    ));
    await video.pause();
    expect(video.raw?.value.isPlaying, isFalse);

    await controller.handleAppPaused(resumePlayback: true);

    expect(video.raw?.value.isPlaying, isTrue);
  });
}
