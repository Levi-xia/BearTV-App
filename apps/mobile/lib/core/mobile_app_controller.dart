import 'dart:async';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/foundation.dart';

import '../data/history_store.dart';
import '../data/downloads/download_manager.dart';
import '../data/settings_store.dart';
import 'account_controller.dart';
import 'network_monitor.dart';
import '../watch_room/watch_room_controller.dart';

enum MobileTab { home, search, profile }

enum FeedStatus { idle, loading, loadingMore, ready, error, ended }

class HomeCategory {
  const HomeCategory(this.tabIndex, this.label);
  final int tabIndex;
  final String label;
}

const kHomeCategories = [
  HomeCategory(1, '推荐'),
  HomeCategory(2, '电影'),
  HomeCategory(3, '电视剧'),
  HomeCategory(4, '美剧'),
  HomeCategory(5, '动漫'),
  HomeCategory(6, '综艺'),
  HomeCategory(7, '纪录片'),
];

const kHomeFilters = ['热门', '高分', '最新', '经典', '中国'];
const kMobilePlaybackRates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0];

Duration homeFeedTtlForTab(int tabIndex) =>
    tabIndex == 1 ? const Duration(minutes: 30) : const Duration(minutes: 60);

bool homeFeedIsStale({
  required int tabIndex,
  required DateTime? updatedAt,
  required DateTime now,
}) =>
    updatedAt == null ||
    now.difference(updatedAt) >= homeFeedTtlForTab(tabIndex);

class MobileTabFeed {
  const MobileTabFeed({
    this.items = const [],
    this.bannerItems = const [],
    this.page = 0,
    this.hasMore = true,
    this.status = FeedStatus.idle,
    this.error = '',
    this.sort = 0,
    this.updatedAt,
    this.refreshing = false,
  });

  final List<VodItem> items;
  final List<VodItem> bannerItems;
  final int page;
  final bool hasMore;
  final FeedStatus status;
  final String error;
  final int sort;
  final DateTime? updatedAt;
  final bool refreshing;

  MobileTabFeed copyWith({
    List<VodItem>? items,
    List<VodItem>? bannerItems,
    int? page,
    bool? hasMore,
    FeedStatus? status,
    String? error,
    int? sort,
    DateTime? updatedAt,
    bool? refreshing,
  }) =>
      MobileTabFeed(
        items: items ?? this.items,
        bannerItems: bannerItems ?? this.bannerItems,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        status: status ?? this.status,
        error: error ?? this.error,
        sort: sort ?? this.sort,
        updatedAt: updatedAt ?? this.updatedAt,
        refreshing: refreshing ?? this.refreshing,
      );
}

/// Mobile composition root and session-wide state. It intentionally contains
/// far less behavior than TV's AppController; page-specific state lives with
/// the corresponding mobile feature.
class MobileAppController extends ChangeNotifier {
  MobileAppController({
    required this.settings,
    required this.history,
    required this.account,
    DownloadManager? downloads,
    MobileNetworkMonitor? networkMonitor,
    DateTime Function()? clock,
    ContentRepository? feedRepository,
  })  : downloads = downloads ?? DownloadManager(),
        networkMonitor = networkMonitor ?? MobileNetworkMonitor(),
        _clock = clock ?? DateTime.now,
        _feedRepository = feedRepository,
        watchRoom = WatchRoomController(account: account, settings: settings) {
    account.addListener(_accountChanged);
    this.networkMonitor.addListener(_networkChanged);
  }

  final MobileSettingsStore settings;
  final HistoryStore history;
  final CloudAccountController account;
  final DownloadManager downloads;
  final MobileNetworkMonitor networkMonitor;
  final WatchRoomController watchRoom;
  final VodRepository vod = VodRepository();
  final DateTime Function() _clock;
  final ContentRepository? _feedRepository;

  MobileTab tab = MobileTab.home;
  int categoryIndex = 0;
  int searchGeneration = 0;
  int searchFocusRequest = 0;

  final Map<int, MobileTabFeed> _feeds = {};
  final Map<int, int> _feedGenerations = {};
  final Set<String> _coverRepairs = {};
  final Map<int, Timer> _filterDebounces = {};
  List<VodItem> tmdbSearchResults = const [];
  List<SearchHit> cmsSearchResults = const [];
  int tmdbSearchPage = 0;
  bool tmdbSearchHasMore = false;
  bool searchLoading = false;
  String searchError = '';

  TmdbRepository? _tmdb;
  String _tmdbSignature = '';
  bool initialized = false;

  MobileTabFeed get activeFeed =>
      _feeds[kHomeCategories[categoryIndex].tabIndex] ?? const MobileTabFeed();

  MobileTabFeed feedFor(int tabIndex) =>
      _feeds[tabIndex] ?? const MobileTabFeed();

  ContentRepository? get tmdb {
    if (_feedRepository != null) return _feedRepository;
    final signature =
        '${settings.tmdbApiKey}|${settings.tmdbApiBase}|${settings.tmdbImageBase}';
    if (signature == _tmdbSignature && _tmdb != null) return _tmdb;
    _tmdb?.close();
    _tmdbSignature = signature;
    if (settings.tmdbApiKey.isEmpty) {
      _tmdb = null;
      return null;
    }
    _tmdb = TmdbRepository(
      apiKey: settings.tmdbApiKey,
      apiBase: settings.tmdbApiBase,
      imageBase: settings.tmdbImageBase,
    );
    return _tmdb;
  }

  Future<void> init() async {
    await settings.init();
    await history.init();
    await networkMonitor.init();
    await downloads.setNetworkType(networkMonitor.type);
    downloads.addListener(_downloadsChanged);
    await downloads.init();
    final cloudHistoryChanged = account.history.onChanged;
    account.history.onChanged = () {
      cloudHistoryChanged?.call();
      notifyListeners();
    };
    await account.init();
    initialized = true;
    notifyListeners();
    await loadHome(force: true);
  }

  void selectTab(MobileTab value) {
    if (value == MobileTab.search && tab != MobileTab.search) {
      searchFocusRequest++;
    }
    if (tab == value) return;
    tab = value;
    notifyListeners();
  }

  Future<void> selectCategory(int index) async {
    if (index < 0 || index >= kHomeCategories.length) return;
    categoryIndex = index;
    notifyListeners();
    await loadHome();
  }

  Future<void> loadHome({bool force = false}) =>
      _loadHomeCategory(kHomeCategories[categoryIndex], force: force);

  Future<void> refreshHomeIfStale() async {
    if (tab != MobileTab.home) return;
    final category = kHomeCategories[categoryIndex];
    final existing = _feeds[category.tabIndex];
    if (existing == null ||
        existing.refreshing ||
        existing.status == FeedStatus.loading ||
        existing.status == FeedStatus.loadingMore) {
      return;
    }
    if (homeFeedIsStale(
      tabIndex: category.tabIndex,
      updatedAt: existing.updatedAt,
      now: _clock(),
    )) {
      await _loadHomeCategory(category, force: true, preserveLoaded: true);
    }
  }

  Future<void> _loadHomeCategory(
    HomeCategory category, {
    bool force = false,
    bool preserveLoaded = false,
  }) async {
    final existing = _feeds[category.tabIndex];
    if (existing != null &&
        (existing.refreshing ||
            (!force && existing.status == FeedStatus.loading) ||
            existing.status == FeedStatus.loadingMore)) {
      return;
    }
    if (!force && existing != null && existing.status == FeedStatus.ready) {
      if (homeFeedIsStale(
        tabIndex: category.tabIndex,
        updatedAt: existing.updatedAt,
        now: _clock(),
      )) {
        unawaited(
          _loadHomeCategory(category, force: true, preserveLoaded: true),
        );
      }
      return;
    }
    final repo = tmdb;
    if (repo == null) {
      _feeds[category.tabIndex] = MobileTabFeed(
        bannerItems: existing?.bannerItems ?? const [],
        status: FeedStatus.error,
        error: '请先在设置中填写 TMDB API Key',
        sort: existing?.sort ?? 0,
      );
      notifyListeners();
      return;
    }
    final sort = existing?.sort ?? 0;
    final background = preserveLoaded && (existing?.items.isNotEmpty ?? false);
    final generation = (_feedGenerations[category.tabIndex] ?? 0) + 1;
    _feedGenerations[category.tabIndex] = generation;
    _feeds[category.tabIndex] = (existing ?? const MobileTabFeed()).copyWith(
      status: background ? existing!.status : FeedStatus.loading,
      error: '',
      sort: sort,
      refreshing: true,
    );
    notifyListeners();
    try {
      final page = await repo.loadFeed(category.tabIndex, 1, sort: sort);
      if (_feedGenerations[category.tabIndex] != generation) return;
      final previousItems = existing?.items ?? const <VodItem>[];
      late final List<VodItem> items;
      late final int pageNumber;
      late final bool hasMore;
      if (background) {
        final seen = {for (final item in page.items) item.key};
        items = [
          ...page.items,
          ...previousItems.where((item) => seen.add(item.key)),
        ];
        pageNumber = (existing?.page ?? 0) > 1 ? existing!.page : page.page;
        hasMore = (existing?.page ?? 0) > 1 ? existing!.hasMore : page.hasMore;
      } else {
        items = page.items;
        pageNumber = page.page;
        hasMore = page.hasMore;
      }
      final next = MobileTabFeed(
        items: items,
        bannerItems: sort == 0
            ? page.items.take(5).toList(growable: false)
            : existing?.bannerItems ?? const [],
        page: pageNumber,
        hasMore: hasMore,
        status: hasMore ? FeedStatus.ready : FeedStatus.ended,
        sort: sort,
        updatedAt: _clock(),
        refreshing: false,
      );
      _feeds[category.tabIndex] = next;
    } on TmdbException catch (error) {
      if (_feedGenerations[category.tabIndex] != generation) return;
      _feeds[category.tabIndex] = (existing ?? const MobileTabFeed()).copyWith(
        status: background ? existing?.status : FeedStatus.error,
        error: error.message,
        sort: sort,
        refreshing: false,
      );
    } catch (error) {
      if (_feedGenerations[category.tabIndex] != generation) return;
      _feeds[category.tabIndex] = (existing ?? const MobileTabFeed()).copyWith(
        status: background ? existing?.status : FeedStatus.error,
        error: friendlyNetworkErrorMessage(
          error,
          fallback: '加载失败，请稍后重试',
        ),
        sort: sort,
        refreshing: false,
      );
    }
    notifyListeners();
  }

  Future<void> loadMoreHome({int? tabIndex}) async {
    final category = tabIndex == null
        ? kHomeCategories[categoryIndex]
        : kHomeCategories.firstWhere(
            (value) => value.tabIndex == tabIndex,
            orElse: () => kHomeCategories[categoryIndex],
          );
    final feed = _feeds[category.tabIndex];
    final repo = tmdb;
    if (repo == null ||
        feed == null ||
        feed.refreshing ||
        feed.status == FeedStatus.loadingMore ||
        !feed.hasMore) {
      return;
    }
    _feeds[category.tabIndex] = feed.copyWith(
      status: FeedStatus.loadingMore,
      error: '',
    );
    final generation = _feedGenerations[category.tabIndex] ?? 0;
    notifyListeners();
    try {
      final page = await repo.loadFeed(
        category.tabIndex,
        feed.page + 1,
        sort: feed.sort,
      );
      if (_feedGenerations[category.tabIndex] != generation) return;
      final seen = {for (final item in feed.items) item.key};
      final merged = [
        ...feed.items,
        ...page.items.where((item) => seen.add(item.key)),
      ];
      final next = feed.copyWith(
        items: merged,
        page: page.page,
        hasMore: page.hasMore,
        status: page.hasMore ? FeedStatus.ready : FeedStatus.ended,
      );
      _feeds[category.tabIndex] = next;
    } catch (error) {
      if (_feedGenerations[category.tabIndex] != generation) return;
      _feeds[category.tabIndex] = feed.copyWith(
        status: FeedStatus.error,
        error: error is TmdbException
            ? error.message
            : friendlyNetworkErrorMessage(
                error,
                fallback: '加载更多失败，请稍后重试',
              ),
      );
    }
    notifyListeners();
  }

  void setHomeFilter(int index) {
    final category = kHomeCategories[categoryIndex];
    final current = _feeds[category.tabIndex] ?? const MobileTabFeed();
    if (current.sort == index && current.status != FeedStatus.error) return;
    _filterDebounces.remove(category.tabIndex)?.cancel();
    _feedGenerations[category.tabIndex] =
        (_feedGenerations[category.tabIndex] ?? 0) + 1;
    _feeds[category.tabIndex] = MobileTabFeed(
      bannerItems: current.bannerItems,
      sort: index,
      status: FeedStatus.loading,
    );
    notifyListeners();
    _filterDebounces[category.tabIndex] = Timer(
      const Duration(milliseconds: 120),
      () {
        _filterDebounces.remove(category.tabIndex);
        final queued = _feeds[category.tabIndex];
        if (queued?.sort != index || queued?.status != FeedStatus.loading) {
          return;
        }
        unawaited(_loadHomeCategory(category, force: true));
      },
    );
  }

  Future<void> searchTmdb(String query, {bool append = false}) async {
    final q = query.trim();
    if (append && (searchLoading || !tmdbSearchHasMore)) return;
    final token = ++searchGeneration;
    if (q.isEmpty) {
      tmdbSearchResults = const [];
      tmdbSearchPage = 0;
      tmdbSearchHasMore = false;
      searchLoading = false;
      searchError = '';
      notifyListeners();
      return;
    }
    final repo = tmdb;
    if (repo == null) {
      searchError = '请先在设置中填写 TMDB API Key';
      notifyListeners();
      return;
    }
    searchLoading = true;
    searchError = '';
    if (!append) tmdbSearchResults = const [];
    final targetPage = append ? tmdbSearchPage + 1 : 1;
    notifyListeners();
    try {
      final page = await repo.search(q, targetPage);
      if (token != searchGeneration) return;
      final seen = append
          ? {for (final item in tmdbSearchResults) item.key}
          : <String>{};
      tmdbSearchResults = [
        ...tmdbSearchResults,
        ...page.items.where((item) => seen.add(item.key)),
      ];
      tmdbSearchPage = page.page;
      tmdbSearchHasMore = page.hasMore;
    } catch (error) {
      if (token != searchGeneration) return;
      searchError = error is TmdbException
          ? error.message
          : friendlyNetworkErrorMessage(
              error,
              fallback: '搜索失败，请稍后重试',
            );
    } finally {
      if (token == searchGeneration) {
        searchLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> searchCms(String query) async {
    final q = query.trim();
    final token = ++searchGeneration;
    cmsSearchResults = const [];
    searchError = '';
    if (q.isEmpty) {
      searchLoading = false;
      notifyListeners();
      return;
    }
    final sites = settings.enabledCmsSites;
    if (sites.isEmpty) {
      searchError = '请先在设置中配置并启用资源站';
      searchLoading = false;
      notifyListeners();
      return;
    }
    searchLoading = true;
    notifyListeners();
    try {
      final rows = await vod.searchAll(q, sites);
      if (token != searchGeneration) return;
      cmsSearchResults = rows;
    } catch (error) {
      if (token != searchGeneration) return;
      searchError = friendlyNetworkErrorMessage(
        error,
        fallback: '资源搜索失败，请稍后重试',
      );
    } finally {
      if (token == searchGeneration) {
        searchLoading = false;
        notifyListeners();
      }
    }
  }

  void clearSearch() {
    searchGeneration++;
    tmdbSearchResults = const [];
    cmsSearchResults = const [];
    tmdbSearchPage = 0;
    tmdbSearchHasMore = false;
    searchLoading = false;
    searchError = '';
    notifyListeners();
  }

  Future<VodDetail?> resolveByTitle(String title) async {
    final sites = settings.enabledCmsSites;
    if (sites.isEmpty) return null;
    return vod.resolveByTitle(title, sites);
  }

  Future<VodDetail?> detailForHit(SearchHit hit) async {
    CmsSite? site;
    for (final value in settings.cmsSites) {
      if (value.id == hit.sourceId) {
        site = value;
        break;
      }
    }
    if (site == null) return null;
    return vod.detail(site, hit.vodId);
  }

  Future<void> reloadAfterSettingsChanged() async {
    for (final timer in _filterDebounces.values) {
      timer.cancel();
    }
    _filterDebounces.clear();
    _tmdb?.close();
    _tmdb = null;
    _tmdbSignature = '';
    _feeds.clear();
    notifyListeners();
    await loadHome(force: true);
  }

  Future<void> repairHistoryCover(
    HistoryEntry entry, {
    bool force = false,
  }) async {
    final hasImage = entry.item.posterUrl.isNotEmpty ||
        entry.item.cardUrl.isNotEmpty ||
        entry.item.bgUrl.isNotEmpty;
    if (hasImage && !force) return;
    final jobKey = '${entry.key}:${force ? 'force' : 'fill'}';
    if (!_coverRepairs.add(jobKey)) return;
    try {
      String cover = '';
      final existingCover = _preferredHistoryCover(entry.item);
      CmsSite? source;
      for (final site in settings.cmsSites) {
        if (site.id == entry.sourceId) {
          source = site;
          break;
        }
      }
      if (source != null) {
        try {
          final detail = await vod.detail(source, entry.vodId);
          final candidate = _normalizeHistoryCover(
            detail?.cover,
            baseUrl: source.api,
          );
          final failedCover = _normalizeHistoryCover(
            existingCover,
            baseUrl: source.api,
          );
          if (!force || candidate != failedCover) cover = candidate;
        } catch (_) {
          // A dead CMS must not prevent the TMDB cover fallback below.
        }
      }
      if (cover.isEmpty) {
        final repo = tmdb;
        final title = entry.item.title.trim();
        if (repo != null && title.isNotEmpty) {
          try {
            final result = await repo.search(title, 1);
            VodItem? match;
            for (final item in result.items) {
              if (item.title.trim() == title) {
                match = item;
                break;
              }
            }
            match ??= result.items.isEmpty ? null : result.items.first;
            if (match != null) {
              cover = _preferredHistoryCover(match);
            }
          } catch (_) {
            // Keep the placeholder without blocking access to the record.
          }
        }
      }
      if (cover.isEmpty) return;
      final current = history.entryFor(entry.key);
      if (current == null) return;
      final normalized = _normalizeHistoryCover(cover);
      if (normalized.isEmpty) return;
      final item = current.item;
      history.updateMetadata(
        current.copyWith(item: _historyItemWithCover(item, normalized)),
      );
    } catch (_) {
      // A missing cover must never block access to the history record.
    } finally {
      _coverRepairs.remove(jobKey);
    }
  }

  Future<void> refreshAccount() async {
    downloads.handleAppForegrounded();
    await account.handleAppForegrounded();
    await watchRoom.handleAppForegrounded();
    notifyListeners();
  }

  Future<void> appBackgrounded() async {
    downloads.handleAppBackgrounded();
    await account.handleAppBackgrounded();
  }

  @override
  void dispose() {
    for (final timer in _filterDebounces.values) {
      timer.cancel();
    }
    _filterDebounces.clear();
    account.removeListener(_accountChanged);
    watchRoom.dispose();
    account.dispose();
    networkMonitor.removeListener(_networkChanged);
    networkMonitor.dispose();
    downloads.removeListener(_downloadsChanged);
    downloads.dispose();
    vod.close();
    _tmdb?.close();
    super.dispose();
  }

  void _downloadsChanged() => notifyListeners();

  void _accountChanged() {
    if (!account.signedIn && watchRoom.active) {
      unawaited(watchRoom.leave());
    }
    notifyListeners();
  }

  void _networkChanged() {
    unawaited(
      downloads.setNetworkType(networkMonitor.type).catchError((
        Object error,
        StackTrace stack,
      ) {
        debugPrint('[network] failed to apply network policy: $error');
      }),
    );
    notifyListeners();
  }
}

String _preferredHistoryCover(VodItem item) => item.posterUrl.isNotEmpty
    ? item.posterUrl
    : item.cardUrl.isNotEmpty
        ? item.cardUrl
        : item.bgUrl;

String _normalizeHistoryCover(String? raw, {String? baseUrl}) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return '';
  if (value.startsWith('//')) {
    final scheme = Uri.tryParse(baseUrl?.trim() ?? '')?.scheme == 'http'
        ? 'http'
        : 'https';
    return '$scheme:$value';
  }
  final uri = Uri.tryParse(value);
  if (uri != null &&
      uri.host.isNotEmpty &&
      (uri.scheme == 'http' || uri.scheme == 'https')) {
    return value;
  }
  final base = Uri.tryParse(baseUrl?.trim() ?? '');
  if (base == null ||
      base.host.isEmpty ||
      (base.scheme != 'http' && base.scheme != 'https')) {
    return '';
  }
  try {
    final resolved = base.resolve(value);
    return resolved.host.isNotEmpty &&
            (resolved.scheme == 'http' || resolved.scheme == 'https')
        ? resolved.toString()
        : '';
  } on FormatException {
    return '';
  }
}

VodItem _historyItemWithCover(VodItem item, String cover) => VodItem(
      id: item.id,
      mediaType: item.mediaType,
      title: item.title,
      en: item.en,
      genre: item.genre,
      desc: item.desc,
      year: item.year,
      score: item.score,
      ep: item.ep,
      hd: item.hd,
      neu: item.neu,
      bgUrl: cover,
      cardUrl: cover,
      posterUrl: cover,
    );
