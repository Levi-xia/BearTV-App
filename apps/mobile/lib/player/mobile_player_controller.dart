import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../core/mobile_app_controller.dart';
import '../data/downloads/download_models.dart';
import 'playback_platform.dart';

class _PendingOnlineOpen {
  const _PendingOnlineOpen({
    required this.autoplay,
    required this.resumeAt,
    required this.allowPartial,
  });

  final bool autoplay;
  final Duration resumeAt;
  final bool allowPartial;
}

class PlaybackControlEvent {
  const PlaybackControlEvent({
    required this.type,
    required this.playback,
    this.content,
  });

  final String type;
  final WatchRoomPlayback playback;
  final WatchRoomContent? content;
}

class MobileVideoController extends ChangeNotifier {
  VideoPlayerController? _controller;
  bool _completed = false;
  int _generation = 0;
  double _speed = 1;

  VideoPlayerController? get raw => _controller;
  bool get completed => _completed;

  Future<void> open(
    String url, {
    Map<String, String> headers = const {},
    Duration startAt = Duration.zero,
  }) async {
    final generation = ++_generation;
    final uri = Uri.tryParse(url);
    if (uri == null) throw const FormatException('播放地址格式错误');
    final controller = uri.scheme == 'file'
        ? VideoPlayerController.file(File.fromUri(uri))
        : VideoPlayerController.networkUrl(uri, httpHeaders: headers);
    try {
      await controller.initialize().timeout(const Duration(seconds: 45));
      if (generation != _generation) {
        await controller
            .dispose()
            .timeout(const Duration(seconds: 5), onTimeout: () {});
        return;
      }
      final mediaDuration = controller.value.duration;
      final resumeAt = startAt < Duration.zero
          ? Duration.zero
          : mediaDuration > Duration.zero && startAt > mediaDuration
              ? mediaDuration
              : startAt;
      if (resumeAt > Duration.zero) await controller.seekTo(resumeAt);
      if (generation != _generation) {
        await controller
            .dispose()
            .timeout(const Duration(seconds: 5), onTimeout: () {});
        return;
      }
      final previous = _controller;
      previous?.removeListener(_onValue);
      _controller = controller;
      _completed = false;
      controller.addListener(_onValue);
      notifyListeners();
      if (previous != null && !identical(previous, controller)) {
        unawaited(previous
            .dispose()
            .timeout(const Duration(seconds: 5), onTimeout: () {}));
      }
    } catch (_) {
      if (identical(_controller, controller)) _controller = null;
      await controller
          .dispose()
          .timeout(const Duration(seconds: 5), onTimeout: () {});
      rethrow;
    }
  }

  void _onValue() {
    final value = _controller?.value;
    if (value == null) return;
    if (value.isCompleted && !_completed) {
      _completed = true;
    } else if (!value.isCompleted && value.position < value.duration) {
      _completed = false;
    }
    notifyListeners();
  }

  Future<void> play() async {
    final controller = _controller;
    if (controller == null) return;
    await controller.play();
    // Some platform backends reset the requested rate when transitioning from
    // paused to playing, so apply the selected speed after play.
    await controller.setPlaybackSpeed(_speed);
  }

  Future<void> pause() async => _controller?.pause();
  Future<void> toggle() async {
    final value = _controller?.value;
    if (value == null) return;
    value.isPlaying ? await pause() : await play();
  }

  Future<void> seekTo(Duration value) async {
    final target = value < Duration.zero
        ? Duration.zero
        : value > _duration
            ? _duration
            : value;
    await _controller?.seekTo(target);
  }

  Future<void> setSpeed(double value) async {
    _speed = value;
    await _controller?.setPlaybackSpeed(value);
  }

  Future<void> setVolume(double value) async =>
      _controller?.setVolume(value.clamp(0, 1));

  Duration get _duration => _controller?.value.duration ?? Duration.zero;

  Future<void> _disposeController() async {
    final current = _controller;
    _controller = null;
    current?.removeListener(_onValue);
    if (current != null) {
      await current
          .dispose()
          .timeout(const Duration(seconds: 5), onTimeout: () {});
    }
  }

  @override
  void dispose() {
    _generation++;
    unawaited(_disposeController());
    super.dispose();
  }
}

class MobilePlaybackController extends ChangeNotifier {
  MobilePlaybackController({
    required this.app,
    this.tmdbItem,
    this.cmsHit,
    this.historyEntry,
    this.roomContent,
    this.initialRoomPlayback,
    this.initialRoomClockOffsetMs = 0,
    MobileVideoController? video,
    MobilePlaybackPlatform? playbackPlatform,
  })  : video = video ?? MobileVideoController(),
        playbackPlatform = playbackPlatform ?? MobilePlaybackPlatform() {
    this.playbackPlatform.onTogglePlayback = () => unawaited(togglePlay());
    this.playbackPlatform.onNextEpisode = () {
      if (hasNext) unawaited(selectEpisode(episodeIndex + 1));
    };
    this.playbackPlatform.onPreviousEpisode = () {
      if (episodeIndex > 0) unawaited(selectEpisode(episodeIndex - 1));
    };
    this.playbackPlatform.addListener(_handlePlaybackPlatformChanged);
  }

  final MobileAppController app;
  final VodItem? tmdbItem;
  final SearchHit? cmsHit;
  final HistoryEntry? historyEntry;
  WatchRoomContent? roomContent;
  final WatchRoomPlayback? initialRoomPlayback;
  final int initialRoomClockOffsetMs;

  final MobileVideoController video;
  final MobilePlaybackPlatform playbackPlatform;
  bool loading = true;
  bool changingEpisode = false;
  bool seeking = false;
  Duration seekTarget = Duration.zero;
  bool playingFromCache = false;
  bool playingPartial = false;
  bool cellularPlaybackConfirmationPending = false;
  int partialPlayableMs = 0;
  String cacheFallbackMessage = '';
  String error = '';
  VodDetail? detail;
  VodItem? item;
  int lineIndex = 0;
  int episodeIndex = 0;
  double speed = 1;
  bool autoNext = true;
  bool skipEnabled = false;
  int introSec = 0;
  int endingSec = 0;
  bool _lastCompleted = false;
  bool roomActive = false;
  bool roomFollower = false;
  bool _followingRoom = false;
  bool _roomPlaybackBlocked = false;
  int _lastRoomSeekAt = 0;
  bool? _lastObservedPlaying;
  int _suppressPlaybackEventsUntil = 0;
  final StreamController<PlaybackControlEvent> _controlEvents =
      StreamController<PlaybackControlEvent>.broadcast();

  Stream<PlaybackControlEvent> get controlEvents => _controlEvents.stream;

  /// Mirrors TV's persistence gate: only a decoder that reached playback may
  /// write history. Exiting during resolution/open/seek must preserve the
  /// existing record instead of replacing it with episode 0 at 0:00.
  bool _playStarted = false;
  bool _disposed = false;
  int _seekGeneration = 0;
  int _openGeneration = 0;
  int _selectionGeneration = 0;
  bool _videoListenerAttached = false;
  bool _downloadsListenerAttached = false;
  bool _networkListenerAttached = false;
  bool _cellularApprovedForCurrentMedia = false;
  bool _continuingOnlinePlayback = false;
  bool _resumeAfterCellularApproval = false;
  _PendingOnlineOpen? _pendingOnlineOpen;
  int _lastPlatformPositionSecond = -1;
  bool? _lastPlatformPlaying;
  Timer? _saveTimer;
  static const int _partialSwitchLeadMs = 15 * 1000;
  static const int _partialResumeMarginMs = 20 * 1000;
  String? _partialTaskId;
  int _partialNotifyMs = 0;
  bool _leavingPartial = false;

  VideoPlayerValue? get value => video.raw?.value;
  Episode? get currentEpisode {
    final d = detail;
    if (d == null ||
        lineIndex < 0 ||
        lineIndex >= d.playLines.length ||
        episodeIndex < 0 ||
        episodeIndex >= d.playLines[lineIndex].episodes.length) {
      return null;
    }
    return d.playLines[lineIndex].episodes[episodeIndex];
  }

  bool get hasNext {
    final d = detail;
    return d != null &&
        lineIndex < d.playLines.length &&
        episodeIndex + 1 < d.playLines[lineIndex].episodes.length;
  }

  bool get playingOnline =>
      _playStarted && !playingFromCache && !playingPartial && value != null;

  void refresh() => notifyListeners();

  Future<void> start() async {
    if (_disposed) return;
    _attachNetworkListener();
    _playStarted = false;
    loading = true;
    error = '';
    notifyListeners();
    try {
      if (roomContent != null) {
        await _startRoomContent(
          roomContent!,
          initialRoomPlayback,
          clockOffsetMs: initialRoomClockOffsetMs,
        );
        return;
      }
      VodDetail? resolved;
      var explicitSelection = false;
      final hit = cmsHit;
      final saved = historyEntry;
      if (saved != null) {
        item = saved.item;
        resolved = app.downloads.snapshotFor(saved.sourceId, saved.vodId);
        CmsSite? site;
        if (resolved == null) {
          for (final value in app.settings.cmsSites) {
            if (value.id == saved.sourceId) {
              site = value;
              break;
            }
          }
          resolved =
              site == null ? null : await app.vod.detail(site, saved.vodId);
        }
        resolved ??= await app.resolveByTitle(saved.item.title);
        if (resolved != null &&
            resolved.sourceId == saved.sourceId &&
            resolved.vodId == saved.vodId) {
          lineIndex = saved.lineIndex;
          episodeIndex = saved.episodeIndex;
          explicitSelection = true;
        }
      } else if (hit != null) {
        resolved = await app.detailForHit(hit);
        item = VodItem(
          id: int.tryParse(hit.vodId) ?? hit.vodId.hashCode,
          mediaType: 'cms:${hit.sourceId}',
          title: hit.title,
          en: '',
          genre: hit.sourceName,
          desc: '',
          year: int.tryParse(hit.year) ?? 0,
          score: '—',
          ep: 0,
          hd: 'HD',
          neu: false,
          bgUrl: hit.cover,
          cardUrl: hit.cover,
          posterUrl: hit.cover,
        );
      } else {
        final requested = tmdbItem;
        if (requested == null) throw const FormatException('缺少播放内容');
        item = requested;
        resolved = await app.resolveByTitle(requested.title);
      }
      if (_disposed) return;
      if (resolved == null || resolved.firstEpisode == null) {
        error = '没有找到可播放资源。请检查资源配置或切换资源。';
        loading = false;
        notifyListeners();
        return;
      }
      detail = resolved;
      _restoreHistory(preserveSelection: explicitSelection);
      notifyListeners();
      final opened = await _openCurrent(autoplay: true);
      if (!opened) {
        if (cellularPlaybackConfirmationPending) {
          loading = false;
          notifyListeners();
        }
        return;
      }
      if (_disposed) return;
      loading = false;
      notifyListeners();
      _ensurePlaybackRuntime();
    } catch (cause) {
      if (_disposed) return;
      error = '播放准备失败：${_brief(cause)}';
      loading = false;
      notifyListeners();
    }
  }

  Future<void> _startRoomContent(
    WatchRoomContent content,
    WatchRoomPlayback? playback, {
    int clockOffsetMs = 0,
  }) async {
    CmsSite? site;
    for (final value in app.settings.cmsSites) {
      if (value.id == content.sourceId) {
        site = value;
        break;
      }
    }
    if (site == null) {
      throw FormatException('本机未配置房间资源来源：${content.sourceId}');
    }
    final resolved = app.downloads.snapshotFor(
          content.sourceId,
          content.detailId,
        ) ??
        await app.vod.detail(site, content.detailId);
    if (resolved == null || resolved.firstEpisode == null) {
      throw const FormatException('房间内容无法解析出可播放剧集');
    }
    detail = resolved;
    item = _roomVodItem(resolved);
    if (content.lineIndex < 0 ||
        content.lineIndex >= resolved.playLines.length ||
        content.episodeIndex < 0 ||
        content.episodeIndex >=
            resolved.playLines[content.lineIndex].episodes.length) {
      throw const FormatException('房间剧集索引与当前资源不一致');
    }
    lineIndex = content.lineIndex;
    episodeIndex = content.episodeIndex;
    roomContent = content;
    notifyListeners();
    final target = playback == null
        ? Duration.zero
        : Duration(
            milliseconds: (computeRoomTargetPosition(
                      playback,
                      DateTime.now().millisecondsSinceEpoch,
                      clockOffsetMs: clockOffsetMs,
                    ) *
                    1000)
                .round(),
          );
    final opened = await _openCurrent(
      autoplay: playback?.playing ?? false,
      resumeAtOverride: target,
    );
    if (!opened) {
      loading = false;
      notifyListeners();
      return;
    }
    loading = false;
    notifyListeners();
    _ensurePlaybackRuntime();
  }

  VodItem _roomVodItem(VodDetail source) {
    final existing =
        app.history.entryForResource(source.sourceId, source.vodId)?.item;
    if (existing != null) return existing;
    return VodItem(
      id: int.tryParse(source.vodId) ?? source.vodId.hashCode,
      mediaType: 'cms:${source.sourceId}',
      title: source.title,
      en: '',
      genre: source.sourceName,
      desc: source.desc,
      year: 0,
      score: '—',
      ep: source.episodeCount,
      hd: 'HD',
      neu: false,
      bgUrl: source.cover,
      cardUrl: source.cover,
      posterUrl: source.cover,
    );
  }

  void _restoreHistory({bool preserveSelection = false}) {
    final d = detail;
    if (d == null) return;
    speed = 1;
    autoNext = true;
    skipEnabled = false;
    introSec = 0;
    endingSec = 0;
    final entry = app.history.entryForResource(d.sourceId, d.vodId);
    if (entry != null &&
        entry.lineIndex >= 0 &&
        entry.lineIndex < d.playLines.length &&
        entry.episodeIndex >= 0 &&
        entry.episodeIndex < d.playLines[entry.lineIndex].episodes.length) {
      if (!preserveSelection) {
        lineIndex = entry.lineIndex;
        episodeIndex = entry.episodeIndex;
      }
      speed = entry.speed;
      autoNext = entry.autoNext;
      skipEnabled = entry.skipEnabled;
      introSec = entry.introSec;
      endingSec = entry.endingSec;
    }
  }

  Duration get resumePosition {
    final d = detail;
    if (d == null) return Duration.zero;
    final entry = app.history.entryForResource(d.sourceId, d.vodId);
    if (entry == null ||
        entry.lineIndex != lineIndex ||
        entry.episodeIndex != episodeIndex ||
        entry.positionMs < 5000) {
      return Duration.zero;
    }
    return Duration(milliseconds: entry.positionMs);
  }

  Map<String, String> _headers(String? url, String sourceId) {
    CmsSite? site;
    for (final value in app.settings.cmsSites) {
      if (value.id == sourceId) {
        site = value;
        break;
      }
    }
    final headers = <String, String>{
      'User-Agent': 'Mozilla/5.0 (Linux; Android 9; K) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      'Accept': '*/*',
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    };
    final uri = Uri.tryParse(url ?? '');
    if (uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      headers['Referer'] =
          '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}/';
    }
    for (final entry in (site?.headers ?? const <String, String>{}).entries) {
      headers.removeWhere(
        (key, _) => key.toLowerCase() == entry.key.toLowerCase(),
      );
      headers[entry.key] = entry.value;
    }
    return headers;
  }

  Future<bool> _openCurrent({
    bool autoplay = false,
    Duration? resumeAtOverride,
    bool allowPartial = true,
    bool allowCellular = false,
  }) async {
    final openGeneration = ++_openGeneration;
    _seekGeneration++;
    seeking = false;
    _playStarted = false;
    _lastCompleted = false;
    playingFromCache = false;
    playingPartial = false;
    cellularPlaybackConfirmationPending = false;
    _pendingOnlineOpen = null;
    _cellularApprovedForCurrentMedia = allowCellular;
    partialPlayableMs = 0;
    _partialTaskId = null;
    _partialNotifyMs = 0;
    cacheFallbackMessage = '';
    final episode = currentEpisode;
    final d = detail;
    if (episode == null || d == null || episode.url.trim().isEmpty) {
      throw const FormatException('当前集没有播放地址');
    }
    final cached = app.downloads.localUrlsFor(
      sourceId: d.sourceId,
      vodId: d.vodId,
      episodeUrl: episode.url,
      episodeTitle: episode.title,
      episodeIndex: episodeIndex,
    );
    var partial = allowPartial && cached.isEmpty
        ? app.downloads.partialFor(
            sourceId: d.sourceId,
            vodId: d.vodId,
            episodeUrl: episode.url,
            episodeTitle: episode.title,
            episodeIndex: episodeIndex,
          )
        : null;
    final resumeAt = resumeAtOverride ?? resumePosition;
    if (partial != null &&
        resumeAt.inMilliseconds > partial.playableMs - _partialResumeMarginMs) {
      partial = null;
    }
    final candidates = <({
      List<String> urls,
      bool cached,
      bool partial,
      int playableMs,
      String? taskId,
    })>[
      if (cached.isNotEmpty)
        (
          urls: cached,
          cached: true,
          partial: false,
          playableMs: 0,
          taskId: null,
        ),
      if (partial != null)
        (
          urls: partial.urls,
          cached: false,
          partial: true,
          playableMs: partial.playableMs,
          taskId: partial.task.id,
        ),
      (
        urls: [episode.url],
        cached: false,
        partial: false,
        playableMs: 0,
        taskId: null,
      ),
    ];
    final hadLocalCandidate = candidates.length > 1;
    Object? lastError;
    Object? localError;
    for (final candidate in candidates) {
      for (final url in candidate.urls) {
        if (_disposed || openGeneration != _openGeneration) return false;
        final isOnlineCandidate = !candidate.cached && !candidate.partial;
        if (isOnlineCandidate &&
            app.networkMonitor.isCellular &&
            !_cellularApprovedForCurrentMedia) {
          _pendingOnlineOpen = _PendingOnlineOpen(
            autoplay: autoplay,
            resumeAt: resumeAt,
            allowPartial: allowPartial,
          );
          cellularPlaybackConfirmationPending = true;
          _resumeAfterCellularApproval = autoplay;
          unawaited(video.pause());
          notifyListeners();
          return false;
        }
        try {
          await video.open(
            url,
            headers: candidate.cached || candidate.partial
                ? const {}
                : _headers(url, d.sourceId),
            startAt: resumeAt,
          );
          if (_disposed || openGeneration != _openGeneration) return false;
          await video.setSpeed(speed);
          if (_disposed || openGeneration != _openGeneration) return false;
          if (autoplay) await video.play();
          if (_disposed || openGeneration != _openGeneration) return false;
          playingFromCache = candidate.cached;
          playingPartial = candidate.partial;
          partialPlayableMs = candidate.playableMs;
          if (candidate.partial) {
            _partialTaskId = candidate.taskId;
            _partialNotifyMs = candidate.playableMs;
          }
          if (!candidate.cached &&
              !candidate.partial &&
              hadLocalCandidate &&
              localError != null) {
            cacheFallbackMessage = '缓存播放失败，已切换在线播放';
          }
          _playStarted = true;
          _lastCompleted = false;
          unawaited(_prepareNativePlayback());
          notifyListeners();
          return true;
        } catch (error) {
          lastError = error;
          if (candidate.cached || candidate.partial) {
            localError = error;
            final scheme = Uri.tryParse(url)?.scheme ?? 'unknown';
            debugPrint(
              '[playback] local ${candidate.partial ? 'partial' : 'cache'} '
              'open failed ($scheme): ${_brief(error)}',
            );
          }
          _playStarted = false;
        }
      }
    }
    if (_disposed || openGeneration != _openGeneration) return false;
    throw lastError ?? const FormatException('当前集无法播放');
  }

  void _ensurePlaybackRuntime() {
    _attachNetworkListener();
    if (!_videoListenerAttached) {
      video.addListener(_onVideoChanged);
      _videoListenerAttached = true;
    }
    if (!_downloadsListenerAttached) {
      app.downloads.addListener(_onDownloadsChanged);
      _downloadsListenerAttached = true;
    }
    _saveTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(saveProgress());
    });
  }

  void _attachNetworkListener() {
    if (_networkListenerAttached) return;
    app.networkMonitor.addListener(_onNetworkChanged);
    _networkListenerAttached = true;
  }

  void _onNetworkChanged() {
    if (_disposed) return;
    if (app.networkMonitor.isUnmetered) {
      if (cellularPlaybackConfirmationPending) {
        unawaited(continueOnlinePlayback());
      } else {
        notifyListeners();
      }
      return;
    }
    if (cellularPlaybackConfirmationPending || _continuingOnlinePlayback) {
      notifyListeners();
      return;
    }
    if (playingOnline &&
        value?.isPlaying == true &&
        !_cellularApprovedForCurrentMedia) {
      _resumeAfterCellularApproval = true;
      _pendingOnlineOpen = null;
      cellularPlaybackConfirmationPending = true;
      unawaited(video.pause());
      notifyListeners();
    }
  }

  /// Approves online playback for the current episode after the user accepts
  /// the cellular-data warning. A later episode or resource asks again.
  Future<void> continueOnlinePlayback() async {
    if (_disposed ||
        !cellularPlaybackConfirmationPending ||
        _continuingOnlinePlayback) {
      return;
    }
    final pending = _pendingOnlineOpen;
    if (pending == null) {
      _continuingOnlinePlayback = true;
      try {
        _cellularApprovedForCurrentMedia = true;
        cellularPlaybackConfirmationPending = false;
        if (_resumeAfterCellularApproval) await video.play();
      } catch (cause) {
        if (!_disposed) {
          error = '在线播放恢复失败：${_brief(cause)}';
        }
      } finally {
        _continuingOnlinePlayback = false;
        if (!_disposed) notifyListeners();
      }
      return;
    }

    _continuingOnlinePlayback = true;
    final hadPlayableVideo = value?.isInitialized == true;
    if (hadPlayableVideo) {
      changingEpisode = true;
    } else {
      loading = true;
    }
    error = '';
    notifyListeners();
    try {
      final opened = await _openCurrent(
        autoplay: pending.autoplay,
        resumeAtOverride: pending.resumeAt,
        allowPartial: pending.allowPartial,
        allowCellular: true,
      );
      if (!opened || _disposed) return;
      loading = false;
      changingEpisode = false;
      _ensurePlaybackRuntime();
    } catch (cause) {
      if (!_disposed) {
        error = '在线播放启动失败：${_brief(cause)}';
      }
    } finally {
      _continuingOnlinePlayback = false;
      if (!_disposed) {
        loading = false;
        changingEpisode = false;
        notifyListeners();
      }
    }
  }

  void _onDownloadsChanged() {
    if (!_playStarted ||
        !playingPartial ||
        loading ||
        changingEpisode ||
        seeking ||
        _leavingPartial ||
        _disposed) {
      return;
    }
    unawaited(_checkPartialFrontier());
  }

  Future<void> _onVideoChanged() async {
    if (_disposed) return;
    if (!_playStarted || loading || changingEpisode || seeking) {
      notifyListeners();
      return;
    }
    final value = this.value;
    _observePlaybackState(value);
    if (value != null) {
      final position = value.position.inSeconds;
      final intro = introSec;
      final ending = endingSec;
      if (!roomFollower &&
          skipEnabled &&
          intro > 0 &&
          position > 0 &&
          position < intro) {
        await video.seekTo(Duration(seconds: intro));
        _emitControl('seek');
      } else if (!roomFollower &&
          !playingPartial &&
          skipEnabled &&
          ending > 0 &&
          value.duration.inSeconds > ending &&
          position >= value.duration.inSeconds - ending) {
        if (hasNext) {
          await selectEpisode(episodeIndex + 1);
        }
      }
    }

    if (playingPartial) {
      await _checkPartialFrontier();
      if (!_disposed) {
        _syncNativePlaybackProgress();
        notifyListeners();
      }
      return;
    }

    final nextCompleted = video.completed;
    if (nextCompleted && !_lastCompleted) {
      _lastCompleted = true;
      await saveProgress();
      await app.account.syncNow();
      if (!roomFollower && autoNext && hasNext) {
        await selectEpisode(episodeIndex + 1);
      }
    }
    if (!_disposed) notifyListeners();
    _syncNativePlaybackProgress();
  }

  Future<void> _prepareNativePlayback() async {
    final raw = video.raw;
    final data = detail;
    if (raw == null || data == null) return;
    final mediaTitle =
        item?.title.isNotEmpty == true ? item!.title : data.title;
    final episode = currentEpisode;
    await playbackPlatform.prepare(
      title: mediaTitle,
      subtitle: episode?.title ?? '',
      aspectRatio: raw.value.aspectRatio,
    );
    _syncNativePlaybackProgress(force: true);
  }

  void _syncNativePlaybackProgress({bool force = false}) {
    if (_disposed || !playbackPlatform.supportsBackgroundPlayback) return;
    final current = value;
    if (current == null || !current.isInitialized) return;
    final second = current.position.inSeconds;
    if (!force &&
        second == _lastPlatformPositionSecond &&
        current.isPlaying == _lastPlatformPlaying) {
      return;
    }
    _lastPlatformPositionSecond = second;
    _lastPlatformPlaying = current.isPlaying;
    unawaited(playbackPlatform.updateSession(
      isPlaying: current.isPlaying,
      position: current.position,
      duration: current.duration,
      subtitle: currentEpisode?.title,
      aspectRatio: current.aspectRatio,
    ));
  }

  void _handlePlaybackPlatformChanged() {
    if (!_disposed) notifyListeners();
  }

  Future<void> handleAppPaused({bool resumePlayback = false}) async {
    if (_disposed) return;
    if (resumePlayback && !_disposed) {
      // video_player's built-in lifecycle observer pauses on the paused event.
      // With the platform audio mode enabled we resume after that observer has
      // run, keeping audio alive without maintaining a modified player plugin.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (!_disposed && value?.isInitialized == true) {
        try {
          await video.play();
        } catch (cause) {
          error = '后台播放恢复失败：${_brief(cause)}';
        }
      }
    }
    await saveProgress();
    if (resumePlayback && playbackPlatform.supportsPictureInPicture) {
      await playbackPlatform.enterPictureInPicture();
    }
    _syncNativePlaybackProgress(force: true);
  }

  void handleAppResumed() {
    if (_disposed) return;
    _syncNativePlaybackProgress(force: true);
  }

  Future<bool> enterPictureInPicture() =>
      playbackPlatform.enterPictureInPicture();

  int _partialFrontierMs() {
    final id = _partialTaskId;
    final task = id == null ? null : app.downloads.taskById(id);
    final fromTask = task?.playableMs ?? 0;
    return fromTask > partialPlayableMs ? fromTask : partialPlayableMs;
  }

  int _partialTotalMs() {
    final id = _partialTaskId;
    final task = id == null ? null : app.downloads.taskById(id);
    final total = task?.durationMs ?? 0;
    return total > 0 ? total : (value?.duration.inMilliseconds ?? 0);
  }

  Future<void> _checkPartialFrontier() async {
    if (!playingPartial || _leavingPartial || _disposed) return;
    final id = _partialTaskId;
    final task = id == null ? null : app.downloads.taskById(id);
    if (task == null) {
      await _leavePartialToOnline();
      return;
    }
    if (task.status == DownloadStatus.completed) {
      await _leavePartialToCompleted();
      return;
    }
    final frontier = task.playableMs;
    if (frontier <= 0) return;
    if (frontier - _partialNotifyMs >= 10000) {
      _partialNotifyMs = frontier;
      partialPlayableMs = frontier;
      notifyListeners();
    }
    final position = value?.position.inMilliseconds ?? 0;
    if (position >= frontier - _partialSwitchLeadMs) {
      await _leavePartialToOnline();
    }
  }

  Future<void> _leavePartialToOnline({
    int? seekToMs,
    bool? resumeAfter,
  }) async {
    if (_leavingPartial || !playingPartial || _disposed) return;
    _leavingPartial = true;
    final position =
        seekToMs ?? value?.position.inMilliseconds ?? partialPlayableMs;
    final shouldPlay = resumeAfter ?? value?.isPlaying == true;
    try {
      await saveProgress();
      changingEpisode = true;
      playingPartial = false;
      playingFromCache = false;
      partialPlayableMs = 0;
      _partialTaskId = null;
      _partialNotifyMs = 0;
      _seekGeneration++;
      notifyListeners();
      final opened = await _openCurrent(
        autoplay: shouldPlay,
        resumeAtOverride: Duration(milliseconds: position),
        allowPartial: false,
      );
      if (opened && !_disposed) {
        cacheFallbackMessage =
            playingFromCache ? '缓存已就绪，已切换本地播放' : '已追上缓存进度，已切换在线播放';
        _ensurePlaybackRuntime();
      }
    } catch (cause) {
      if (!_disposed) {
        error = '缓存片段已播完，切换在线播放失败：${_brief(cause)}';
      }
    } finally {
      _leavingPartial = false;
      if (!_disposed) {
        changingEpisode = false;
        notifyListeners();
      }
    }
  }

  Future<void> _leavePartialToCompleted() async {
    if (_leavingPartial || !playingPartial || _disposed) return;
    _leavingPartial = true;
    final position = value?.position.inMilliseconds ?? partialPlayableMs;
    final shouldPlay = value?.isPlaying == true;
    try {
      await saveProgress();
      changingEpisode = true;
      playingPartial = false;
      playingFromCache = false;
      partialPlayableMs = 0;
      _partialTaskId = null;
      _partialNotifyMs = 0;
      _seekGeneration++;
      notifyListeners();
      final opened = await _openCurrent(
        autoplay: shouldPlay,
        resumeAtOverride: Duration(milliseconds: position),
        allowPartial: false,
      );
      if (opened && !_disposed) {
        if (playingFromCache) {
          cacheFallbackMessage = '下载完成，已切换本地播放';
        } else if (cacheFallbackMessage.isEmpty) {
          cacheFallbackMessage = '下载完成，已重新打开播放';
        }
        _ensurePlaybackRuntime();
      }
    } catch (cause) {
      if (!_disposed) {
        error = '下载已完成，切换缓存播放失败：${_brief(cause)}';
      }
    } finally {
      _leavingPartial = false;
      if (!_disposed) {
        changingEpisode = false;
        notifyListeners();
      }
    }
  }

  void setRoomState({required bool active, required bool follower}) {
    if (roomActive == active && roomFollower == follower) return;
    roomActive = active;
    roomFollower = follower;
    notifyListeners();
  }

  WatchRoomContent? roomContentSnapshot() {
    final data = detail;
    final episode = currentEpisode;
    if (data == null || episode == null) return null;
    return WatchRoomContent(
      sourceId: data.sourceId,
      sourceName: data.sourceName,
      detailId: data.vodId,
      title: data.title,
      episodeLabel: episode.title,
      lineIndex: lineIndex,
      episodeIndex: episodeIndex,
    );
  }

  WatchRoomPlayback roomPlaybackSnapshot() {
    final current = value;
    return WatchRoomPlayback(
      playing: current?.isPlaying == true,
      positionSeconds: (current?.position.inMilliseconds ?? 0) / 1000,
      playbackRate: speed,
      effectiveAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void _emitControl(String type) {
    final content = roomContentSnapshot();
    if (content == null || _controlEvents.isClosed) return;
    _controlEvents.add(PlaybackControlEvent(
      type: type,
      playback: roomPlaybackSnapshot(),
      content: type == 'change_episode' ? content : null,
    ));
  }

  void _observePlaybackState(VideoPlayerValue? value) {
    if (value == null || !value.isInitialized) return;
    final previous = _lastObservedPlaying;
    _lastObservedPlaying = value.isPlaying;
    if (roomFollower ||
        changingEpisode ||
        seeking ||
        value.isBuffering ||
        DateTime.now().millisecondsSinceEpoch < _suppressPlaybackEventsUntil ||
        previous == null ||
        previous == value.isPlaying) {
      return;
    }
    _emitControl(value.isPlaying ? 'play' : 'pause');
  }

  Future<void> followRoomPlayback(
    WatchRoomPlayback playback, {
    int clockOffsetMs = 0,
    bool force = false,
  }) async {
    if (!roomFollower ||
        !_playStarted ||
        _followingRoom ||
        _disposed ||
        value?.isInitialized != true) {
      return;
    }
    _followingRoom = true;
    if (force) _roomPlaybackBlocked = false;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final targetSeconds = computeRoomTargetPosition(
        playback,
        now,
        clockOffsetMs: clockOffsetMs,
      );
      final durationSeconds = (value?.duration.inMilliseconds ?? 0) / 1000;
      final clamped = durationSeconds > 0
          ? targetSeconds.clamp(0, durationSeconds).toDouble()
          : math.max(0, targetSeconds).toDouble();
      final currentSeconds = (value?.position.inMilliseconds ?? 0) / 1000;
      var drift = clamped - currentSeconds;
      final ready = value?.isInitialized == true && value?.isBuffering != true;
      if (shouldSeekRoom(
        driftSeconds: drift,
        now: now,
        lastSeekAt: _lastRoomSeekAt,
        ready: ready,
        paused: !playback.playing,
        force: force,
      )) {
        _lastRoomSeekAt = now;
        await seekTo(
          Duration(milliseconds: (clamped * 1000).round()),
          resumeAfter: false,
          forRoom: true,
        );
        drift = 0;
      }
      speed = playback.playbackRate;
      final corrected = correctedRoomPlaybackRate(
        playback: playback,
        driftSeconds: drift,
      );
      final currentRate = video.raw?.value.playbackSpeed ?? speed;
      if ((currentRate - corrected).abs() > 0.001) {
        await video.setSpeed(corrected);
      }
      if (!playback.playing && value?.isPlaying == true) {
        await video.pause();
      } else if (playback.playing &&
          value?.isPlaying != true &&
          !cellularPlaybackConfirmationPending &&
          !_roomPlaybackBlocked) {
        try {
          await video.play();
        } catch (_) {
          _roomPlaybackBlocked = true;
          error = '点击“同步房间进度”恢复跟播';
        }
      }
      notifyListeners();
    } catch (cause) {
      error = '跟随房间播放失败：${_brief(cause)}';
      notifyListeners();
    } finally {
      _followingRoom = false;
    }
  }

  Future<bool> switchToRoomContent(
    WatchRoomContent content,
    WatchRoomPlayback playback, {
    int clockOffsetMs = 0,
  }) async {
    if (_disposed || (roomContent == content && detail != null)) {
      await followRoomPlayback(
        playback,
        clockOffsetMs: clockOffsetMs,
        force: true,
      );
      return detail != null;
    }
    CmsSite? site;
    for (final value in app.settings.cmsSites) {
      if (value.id == content.sourceId) {
        site = value;
        break;
      }
    }
    if (site == null) {
      error = '本机未配置房间资源来源：${content.sourceId}';
      notifyListeners();
      return false;
    }
    final selection = ++_selectionGeneration;
    unawaited(saveProgress());
    changingEpisode = true;
    error = '';
    notifyListeners();
    try {
      final next = app.downloads.snapshotFor(
            content.sourceId,
            content.detailId,
          ) ??
          await app.vod.detail(site, content.detailId);
      if (next == null || next.firstEpisode == null) {
        throw const FormatException('房间内容无法解析出可播放剧集');
      }
      if (selection != _selectionGeneration || _disposed) return false;
      if (content.lineIndex < 0 ||
          content.lineIndex >= next.playLines.length ||
          content.episodeIndex < 0 ||
          content.episodeIndex >=
              next.playLines[content.lineIndex].episodes.length) {
        throw const FormatException('房间剧集索引与当前资源不一致');
      }
      detail = next;
      item = _roomVodItem(next);
      lineIndex = content.lineIndex;
      episodeIndex = content.episodeIndex;
      roomContent = content;
      notifyListeners();
      final target = Duration(
        milliseconds: (computeRoomTargetPosition(
                  playback,
                  DateTime.now().millisecondsSinceEpoch,
                  clockOffsetMs: clockOffsetMs,
                ) *
                1000)
            .round(),
      );
      final opened = await _openCurrent(
        autoplay: playback.playing,
        resumeAtOverride: target,
      );
      if (!opened || selection != _selectionGeneration || _disposed) {
        return false;
      }
      loading = false;
      _ensurePlaybackRuntime();
      return true;
    } catch (cause) {
      if (!_disposed && selection == _selectionGeneration) {
        error = '跟随房主切换内容失败：${_brief(cause)}';
      }
      return false;
    } finally {
      if (!_disposed && selection == _selectionGeneration) {
        changingEpisode = false;
        notifyListeners();
      }
    }
  }

  Future<void> togglePlay() async {
    if (roomFollower) return;
    if (cellularPlaybackConfirmationPending) {
      await continueOnlinePlayback();
      return;
    }
    if (playingOnline &&
        app.networkMonitor.isCellular &&
        !_cellularApprovedForCurrentMedia) {
      _resumeAfterCellularApproval = true;
      cellularPlaybackConfirmationPending = true;
      await video.pause();
      notifyListeners();
      return;
    }
    final wasPlaying = value?.isPlaying == true;
    await video.toggle();
    if (wasPlaying) {
      await saveProgress();
      await app.account.syncNow();
    }
    notifyListeners();
  }

  Future<void> resumePlayback() async {
    if (roomFollower) return;
    if (cellularPlaybackConfirmationPending) {
      await continueOnlinePlayback();
      return;
    }
    if (playingOnline &&
        app.networkMonitor.isCellular &&
        !_cellularApprovedForCurrentMedia) {
      _resumeAfterCellularApproval = true;
      cellularPlaybackConfirmationPending = true;
      await video.pause();
      notifyListeners();
      return;
    }
    await video.play();
    notifyListeners();
  }

  Future<void> seekTo(
    Duration target, {
    bool? resumeAfter,
    bool forRoom = false,
  }) async {
    if (roomFollower && !forRoom) return;
    if (!_playStarted || value?.isInitialized != true) return;
    if (playingPartial) {
      final targetMs = target.inMilliseconds;
      final frontier = _partialFrontierMs();
      final total = _partialTotalMs();
      if (targetMs >= frontier - _partialSwitchLeadMs) {
        final clampedMs = targetMs < 0
            ? 0
            : total > 0 && targetMs > total
                ? total
                : targetMs;
        await _leavePartialToOnline(
          seekToMs: clampedMs,
          resumeAfter: resumeAfter ?? value?.isPlaying == true,
        );
        return;
      }
    }
    final duration = value?.duration ?? Duration.zero;
    final clamped = target < Duration.zero
        ? Duration.zero
        : target > duration
            ? duration
            : target;
    final generation = ++_seekGeneration;
    final resumeAfterSeek = resumeAfter ?? value?.isPlaying == true;
    seeking = true;
    seekTarget = clamped;
    error = '';
    var shouldSync = false;
    var positionMatched = false;
    _suppressPlaybackEventsUntil = DateTime.now().millisecondsSinceEpoch + 1000;
    notifyListeners();
    try {
      if (resumeAfterSeek) await video.pause();
      await video.seekTo(clamped).timeout(const Duration(seconds: 12));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      var deadline = DateTime.now().add(const Duration(seconds: 5));
      var retried = false;
      while (!_disposed && generation == _seekGeneration) {
        final current = value;
        if (current == null || !current.isInitialized) break;
        final delta = (current.position - clamped).abs();
        if (!current.isBuffering &&
            delta <= const Duration(milliseconds: 300)) {
          positionMatched = true;
          break;
        }
        if (DateTime.now().isAfter(deadline)) {
          if (retried) break;
          retried = true;
          await video.seekTo(clamped).timeout(const Duration(seconds: 4));
          deadline = DateTime.now().add(const Duration(seconds: 2));
          continue;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (_disposed || generation != _seekGeneration) return;
      if (!positionMatched) {
        error = '播放器未能定位到目标时间，请重试';
        return;
      }
      if (!forRoom) {
        await saveProgress();
      }
      shouldSync = true;
    } catch (cause) {
      if (!_disposed && generation == _seekGeneration) {
        error = '跳转失败：${_brief(cause)}';
      }
    } finally {
      if (!_disposed && generation == _seekGeneration) {
        try {
          if (positionMatched &&
              resumeAfterSeek &&
              !cellularPlaybackConfirmationPending) {
            _suppressPlaybackEventsUntil =
                DateTime.now().millisecondsSinceEpoch + 500;
            await video.play();
          }
        } catch (cause) {
          error = '恢复播放失败：${_brief(cause)}';
        } finally {
          seeking = false;
          notifyListeners();
        }
      }
    }
    if (shouldSync && !forRoom && !_disposed && generation == _seekGeneration) {
      unawaited(app.account.syncNow());
      _emitControl('seek');
    }
  }

  Future<void> seekBy(Duration delta) => seekTo(
        (value?.position ?? Duration.zero) + delta,
      );

  Future<void> setSpeed(double value) async {
    if (roomFollower) return;
    speed = value;
    await video.setSpeed(value);
    await saveProgress();
    notifyListeners();
    _emitControl('rate_change');
  }

  Future<void> setAutoNext(bool value) async {
    autoNext = value;
    await saveProgress();
    notifyListeners();
  }

  Future<void> setSkipEnabled(bool value) async {
    skipEnabled = value;
    await saveProgress();
    notifyListeners();
  }

  Future<void> setSkipSeconds({int? intro, int? ending}) async {
    if (intro != null) introSec = intro.clamp(0, 600);
    if (ending != null) endingSec = ending.clamp(0, 600);
    if (introSec > 0 || endingSec > 0) skipEnabled = true;
    await saveProgress();
    notifyListeners();
  }

  Future<void> selectEpisode(int index) async {
    if (roomFollower) return;
    final d = detail;
    if (d == null ||
        lineIndex >= d.playLines.length ||
        index < 0 ||
        index >= d.playLines[lineIndex].episodes.length) {
      return;
    }
    if (index == episodeIndex) return;
    final selection = ++_selectionGeneration;
    unawaited(saveProgress());
    unawaited(app.account.syncNow());
    changingEpisode = true;
    error = '';
    episodeIndex = index;
    notifyListeners();
    try {
      final opened = await _openCurrent(autoplay: true);
      if (!opened || selection != _selectionGeneration || _disposed) return;
      loading = false;
      _ensurePlaybackRuntime();
    } catch (cause) {
      if (!_disposed && selection == _selectionGeneration) {
        error = '切换剧集失败：${_brief(cause)}';
      }
    } finally {
      if (!_disposed && selection == _selectionGeneration) {
        changingEpisode = false;
        notifyListeners();
      }
    }
    if (!_disposed && selection == _selectionGeneration && !roomFollower) {
      _emitControl('change_episode');
    }
  }

  Future<void> selectLine(int index) async {
    if (roomFollower) return;
    final d = detail;
    if (d == null || index < 0 || index >= d.playLines.length) return;
    if (index == lineIndex) return;
    final selection = ++_selectionGeneration;
    unawaited(saveProgress());
    unawaited(app.account.syncNow());
    lineIndex = index;
    episodeIndex = 0;
    changingEpisode = true;
    notifyListeners();
    try {
      final opened = await _openCurrent(autoplay: true);
      if (!opened || selection != _selectionGeneration || _disposed) return;
      loading = false;
      _ensurePlaybackRuntime();
    } catch (cause) {
      if (!_disposed && selection == _selectionGeneration) {
        error = '切换线路失败：${_brief(cause)}';
      }
    } finally {
      if (!_disposed && selection == _selectionGeneration) {
        changingEpisode = false;
        notifyListeners();
      }
    }
    if (!_disposed && selection == _selectionGeneration && !roomFollower) {
      _emitControl('change_episode');
    }
  }

  Future<void> playResource(ResourceOption option) async {
    if (roomFollower) return;
    final next = option.detail;
    if (next == null || next.firstEpisode == null) return;
    final selection = ++_selectionGeneration;
    final resumeAt = value?.position ?? Duration.zero;
    unawaited(saveProgress());
    unawaited(app.account.syncNow());
    detail = next;
    lineIndex = 0;
    final episodes = next.playLines.isEmpty
        ? const <Episode>[]
        : next.playLines.first.episodes;
    episodeIndex =
        episodes.isEmpty ? 0 : episodeIndex.clamp(0, episodes.length - 1);
    final current = item;
    if (current != null &&
        current.mediaType.startsWith('cms:') &&
        next.sourceName.isNotEmpty) {
      item = current.withGenre(next.sourceName);
    }
    changingEpisode = true;
    notifyListeners();
    try {
      final opened = await _openCurrent(
        autoplay: true,
        resumeAtOverride:
            resumeAt.inMilliseconds > 5000 ? resumeAt : Duration.zero,
      );
      if (!opened || selection != _selectionGeneration || _disposed) return;
      loading = false;
      _ensurePlaybackRuntime();
    } catch (cause) {
      if (!_disposed && selection == _selectionGeneration) {
        error = '切换资源失败：${_brief(cause)}';
      }
    } finally {
      if (!_disposed && selection == _selectionGeneration) {
        changingEpisode = false;
        notifyListeners();
      }
    }
    if (!_disposed && selection == _selectionGeneration && !roomFollower) {
      _emitControl('change_episode');
    }
  }

  Future<void> saveProgress() async {
    if (_disposed || !_playStarted) return;
    final d = detail;
    final media = item;
    final episode = currentEpisode;
    final value = this.value;
    if (d == null || media == null || episode == null) return;
    final position = value?.position ?? Duration.zero;
    final durationMs = playingPartial
        ? _partialTotalMs()
        : value?.duration.inMilliseconds ?? 0;
    app.history.put(HistoryEntry(
      item: media,
      sourceId: d.sourceId,
      sourceName: d.sourceName,
      vodId: d.vodId,
      lineIndex: lineIndex,
      episodeIndex: episodeIndex,
      episodeTitle: episode.title,
      episodeUrl: episode.url,
      positionMs: position.inMilliseconds,
      durationMs: durationMs,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      skipEnabled: skipEnabled,
      introSec: introSec,
      endingSec: endingSec,
      speed: speed,
      autoNext: autoNext,
    ));
  }

  static String _brief(Object error) {
    if (isNetworkError(error)) {
      return friendlyNetworkErrorMessage(
        error,
        fallback: '请求失败，请稍后重试',
      );
    }
    final text = error.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.length <= 180 ? text : '${text.substring(0, 180)}…';
  }

  @override
  void dispose() {
    final persistPlayback = _playStarted;
    _seekGeneration++;
    _openGeneration++;
    _selectionGeneration++;
    _leavingPartial = false;
    _saveTimer?.cancel();
    if (_videoListenerAttached) {
      video.removeListener(_onVideoChanged);
      _videoListenerAttached = false;
    }
    if (_downloadsListenerAttached) {
      app.downloads.removeListener(_onDownloadsChanged);
      _downloadsListenerAttached = false;
    }
    if (_networkListenerAttached) {
      app.networkMonitor.removeListener(_onNetworkChanged);
      _networkListenerAttached = false;
    }
    if (persistPlayback) {
      unawaited(saveProgress().then((_) => app.account.syncNow()));
    }
    _disposed = true;
    playbackPlatform.removeListener(_handlePlaybackPlatformChanged);
    playbackPlatform.dispose();
    video.dispose();
    unawaited(_controlEvents.close());
    super.dispose();
  }
}
