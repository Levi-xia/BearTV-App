import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:bear_tv_mobile/core/account_controller.dart';
import 'package:bear_tv_mobile/core/mobile_app_controller.dart';
import 'package:bear_tv_mobile/data/history_store.dart';
import 'package:bear_tv_mobile/data/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final updatedAt = DateTime(2026, 12, 16, 12);

  test('recommended feed expires after 30 minutes', () {
    expect(
      homeFeedIsStale(
        tabIndex: 1,
        updatedAt: updatedAt,
        now: updatedAt.add(const Duration(minutes: 29)),
      ),
      isFalse,
    );
    expect(
      homeFeedIsStale(
        tabIndex: 1,
        updatedAt: updatedAt,
        now: updatedAt.add(const Duration(minutes: 30)),
      ),
      isTrue,
    );
  });

  test('other home categories expire after 60 minutes', () {
    expect(
      homeFeedIsStale(
        tabIndex: 2,
        updatedAt: updatedAt,
        now: updatedAt.add(const Duration(minutes: 59)),
      ),
      isFalse,
    );
    expect(
      homeFeedIsStale(
        tabIndex: 2,
        updatedAt: updatedAt,
        now: updatedAt.add(const Duration(minutes: 60)),
      ),
      isTrue,
    );
  });

  test(
    'filter switch starts a request while showing the loading state',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = MobileSettingsStore();
      final history = HistoryStore();
      final account = CloudAccountController(
        settings: settings,
        history: history,
      );
      final repo = _FeedRepo();
      final controller = MobileAppController(
        settings: settings,
        history: history,
        account: account,
        feedRepository: repo,
      );
      addTearDown(controller.dispose);

      await controller.loadHome(force: true);
      controller.setHomeFilter(1);
      expect(controller.activeFeed.status, FeedStatus.loading);
      expect(controller.activeFeed.items, isEmpty);
      expect(controller.activeFeed.bannerItems.single.title, 'sort-0');
      await Future<void>.delayed(const Duration(milliseconds: 180));

      expect(repo.calls.last.sort, 1);
      expect(controller.activeFeed.sort, 1);
      expect(controller.activeFeed.status, FeedStatus.ready);
      expect(controller.activeFeed.items.single.title, 'sort-1');
      expect(controller.activeFeed.bannerItems.single.title, 'sort-0');
    },
  );

  test('stale home feed refreshes in the background', () async {
    SharedPreferences.setMockInitialValues({});
    var now = DateTime(2026, 12, 16, 12);
    final settings = MobileSettingsStore();
    final history = HistoryStore();
    final account = CloudAccountController(
      settings: settings,
      history: history,
    );
    final repo = _FeedRepo();
    final controller = MobileAppController(
      settings: settings,
      history: history,
      account: account,
      feedRepository: repo,
      clock: () => now,
    );
    addTearDown(controller.dispose);

    await controller.loadHome(force: true);
    expect(repo.calls.length, 1);

    now = now.add(const Duration(minutes: 31));
    await controller.refreshHomeIfStale();
    expect(repo.calls.length, 2);
    expect(controller.activeFeed.items, isNotEmpty);
  });

  test('main category switches keep each category feed cached', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = MobileSettingsStore();
    final history = HistoryStore();
    final account = CloudAccountController(
      settings: settings,
      history: history,
    );
    final repo = _FeedRepo();
    final controller = MobileAppController(
      settings: settings,
      history: history,
      account: account,
      feedRepository: repo,
    );
    addTearDown(controller.dispose);

    await controller.loadHome(force: true);
    expect(controller.activeFeed.items.single.id, 100);

    await controller.selectCategory(1);
    expect(controller.activeFeed.items.single.id, 200);
    final callsAfterSwitch = repo.calls.length;

    await controller.selectCategory(0);
    expect(repo.calls.length, callsAfterSwitch);
    expect(controller.activeFeed.items.single.id, 100);
  });

  test('filter failure leaves an empty error state', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = MobileSettingsStore();
    final history = HistoryStore();
    final account =
        CloudAccountController(settings: settings, history: history);
    final repo = _FailingFilterRepo();
    final controller = MobileAppController(
      settings: settings,
      history: history,
      account: account,
      feedRepository: repo,
    );
    addTearDown(controller.dispose);

    await controller.loadHome(force: true);
    controller.setHomeFilter(1);
    await Future<void>.delayed(const Duration(milliseconds: 180));

    expect(controller.activeFeed.status, FeedStatus.error);
    expect(controller.activeFeed.items, isEmpty);
    expect(controller.activeFeed.error, 'filter failed');
  });
}

class _FailingFilterRepo extends _FeedRepo {
  @override
  Future<FeedPage> loadFeed(int tabIndex, int page, {int sort = 0}) {
    if (sort == 1) throw TmdbException('filter failed');
    return super.loadFeed(tabIndex, page, sort: sort);
  }
}

class _FeedRepo implements ContentRepository {
  final calls = <({int tab, int page, int sort})>[];

  @override
  Future<FeedPage> loadFeed(int tabIndex, int page, {int sort = 0}) async {
    calls.add((tab: tabIndex, page: page, sort: sort));
    return FeedPage(
      items: [
        VodItem(
          id: tabIndex * 100 + sort,
          title: 'sort-$sort',
          en: '',
          genre: '',
          desc: '',
          year: 2026,
          score: '',
          ep: 1,
          hd: '',
          neu: false,
          bgUrl: '',
          cardUrl: '',
          posterUrl: '',
        ),
      ],
      page: page,
      hasMore: false,
    );
  }

  @override
  Future<VodItem> loadDetail(VodItem item) async => item;

  @override
  Future<String?> resolvePlayUrl(
    VodItem item,
    int episode, {
    String line = '线路一',
  }) async =>
      null;

  @override
  Future<FeedPage> search(String query, int page) async =>
      FeedPage(items: const [], page: page, hasMore: false);
}
