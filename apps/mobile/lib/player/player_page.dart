import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../core/mobile_app_controller.dart';
import '../core/mobile_scope.dart';
import '../core/theme.dart';
import '../data/danmaku.dart';
import '../data/downloads/download_models.dart';
import '../features/downloads/downloads_page.dart';
import '../features/watch_room/watch_room_widgets.dart';
import '../watch_room/watch_room_controller.dart';
import '../widgets/app_toast.dart';
import '../widgets/danmaku_overlay.dart';
import 'mobile_player_controller.dart';
import 'player_lock_policy.dart';

Future<void> openVod(
  BuildContext context,
  VodItem item,
) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PlayerPage(tvItem: item),
    ));

Future<void> openCmsHit(
  BuildContext context,
  SearchHit hit,
) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PlayerPage(cmsHit: hit),
    ));

Future<void> openHistory(
  BuildContext context,
  HistoryEntry entry,
) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PlayerPage(historyEntry: entry),
    ));

Future<void> openRoomPlayback(
  BuildContext context,
  WatchRoomContent content,
) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PlayerPage(roomContent: content),
    ));

class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    this.tvItem,
    this.cmsHit,
    this.historyEntry,
    this.roomContent,
  }) : assert(
          tvItem != null ||
              cmsHit != null ||
              historyEntry != null ||
              roomContent != null,
        );

  final VodItem? tvItem;
  final SearchHit? cmsHit;
  final HistoryEntry? historyEntry;
  final WatchRoomContent? roomContent;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> with WidgetsBindingObserver {
  MobilePlaybackController? playback;
  MobileDanmakuController? danmaku;
  bool controlsVisible = true;
  Timer? controlsTimer;
  String _danmakuKey = '';
  Duration? _dragStartPosition;
  Duration _dragAccumulated = Duration.zero;
  Duration? _seekPreview;
  bool _resumeAfterScrub = false;
  double _brightness = 1;
  double _volume = 1;
  String? _gestureLabel;
  Timer? _gestureTimer;
  bool _fullscreen = false;
  bool _isLocked = false;
  bool _lockUiVisible = false;
  bool _isTablet = false;
  bool _descriptionExpanded = false;
  String _structureSignature = '';
  bool _wasLoading = true;
  bool _wasPlayingBeforeBackground = false;
  WatchRoomController? _watchRoom;
  StreamSubscription<PlaybackControlEvent>? _roomControlSubscription;
  Timer? _roomFollowTimer;
  int _lastRoomHostAdvanceAt = 0;
  int _lastRoomHostReanchorAt = 0;
  double _lastRoomHostPosition = -1;
  bool _lastRoomHostBuffering = false;
  bool _switchingRoomContent = false;
  int _nextRoomContentRetryAt = 0;
  bool _lastRoomConnected = false;

  _PlaybackPreviewData get _previewData {
    final controller = playback;
    final item = controller?.item ?? widget.tvItem ?? widget.historyEntry?.item;
    final detail = controller?.detail;
    final hit = widget.cmsHit;
    final room = widget.roomContent;
    final title = detail?.title.isNotEmpty == true
        ? detail!.title
        : item?.title.isNotEmpty == true
            ? item!.title
            : hit?.title.isNotEmpty == true
                ? hit!.title
                : room?.title ?? '正在打开播放页';
    final image = item?.bgUrl.isNotEmpty == true
        ? item!.bgUrl
        : item?.cardUrl.isNotEmpty == true
            ? item!.cardUrl
            : item?.posterUrl.isNotEmpty == true
                ? item!.posterUrl
                : hit?.cover.isNotEmpty == true
                    ? hit!.cover
                    : detail?.cover ?? '';
    final poster = item?.posterUrl.isNotEmpty == true
        ? item!.posterUrl
        : item?.cardUrl.isNotEmpty == true
            ? item!.cardUrl
            : hit?.cover.isNotEmpty == true
                ? hit!.cover
                : detail?.cover ?? image;
    final meta = <String>[
      if (item?.en.isNotEmpty == true) item!.en,
      if (item?.genre.isNotEmpty == true) item!.genre,
      if ((item?.year ?? 0) > 0) '${item!.year}',
      if (item?.score.isNotEmpty == true && item!.score != '—')
        '评分 ${item.score}',
      if (hit?.year.isNotEmpty == true) hit!.year,
      if (hit?.sourceName.isNotEmpty == true) hit!.sourceName,
      if (hit?.remarks.isNotEmpty == true) hit!.remarks,
      if (room?.sourceName.isNotEmpty == true) room!.sourceName,
      if (room?.episodeLabel.isNotEmpty == true) room!.episodeLabel,
    ];
    final description = detail?.desc.isNotEmpty == true
        ? detail!.desc
        : item?.desc.isNotEmpty == true
            ? item!.desc
            : hit?.remarks ?? '';
    return _PlaybackPreviewData(
      title: title,
      imageUrl: image,
      posterUrl: poster,
      meta: meta,
      description: description,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (playback != null) return;
    final app = MobileScope.of(context);
    _isTablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    final watchRoom = app.watchRoom;
    _watchRoom = watchRoom;
    final value = MobilePlaybackController(
      app: app,
      tmdbItem: widget.tvItem,
      cmsHit: widget.cmsHit,
      historyEntry: widget.historyEntry,
      roomContent: widget.roomContent,
      initialRoomPlayback: watchRoom.state?.playback,
      initialRoomClockOffsetMs: watchRoom.clockOffsetMs,
    );
    danmaku = MobileDanmakuController(settings: app.settings);
    playback = value;
    value.addListener(_changed);
    watchRoom.addListener(_roomChanged);
    _roomControlSubscription = value.controlEvents.listen(_publishRoomControl);
    _roomFollowTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_followRoomPlayback()),
    );
    value.setRoomState(
        active: watchRoom.active, follower: watchRoom.isFollower);
    unawaited(value.start());
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(_lockInlineOrientation());
    _showControls();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final value = playback;
    if (value == null) return;
    if (state == AppLifecycleState.inactive) {
      _wasPlayingBeforeBackground = value.value?.isPlaying == true;
    } else if (state == AppLifecycleState.paused) {
      unawaited(
        value
            .handleAppPaused(
              resumePlayback: _wasPlayingBeforeBackground,
            )
            .then((_) => value.app.account.syncNow()),
      );
      _wasPlayingBeforeBackground = false;
    } else if (state == AppLifecycleState.resumed) {
      _wasPlayingBeforeBackground = false;
      value.handleAppResumed();
    }
  }

  void _changed() {
    if (!mounted) return;
    _trackRoomHostProgress();
    final controller = playback;
    final wasLoading = _wasLoading;
    _wasLoading = controller?.loading ?? false;
    if (wasLoading && !_wasLoading) _showControls();
    final data = controller?.detail;
    final episode = controller?.currentEpisode;
    if (data != null && episode != null) {
      final key = '${data.sourceId}:${data.vodId}:${controller!.episodeIndex}:'
          '${controller.lineIndex}';
      if (key != _danmakuKey) {
        _danmakuKey = key;
        unawaited(danmaku?.load(
          title: controller.item?.title ?? data.title,
          detailTitle: data.title,
          episodeIndex: controller.episodeIndex,
        ));
      }
    }
    final signature = [
      controller?.loading,
      controller?.changingEpisode,
      controller?.error,
      controller?.item?.key,
      data?.sourceId,
      data?.vodId,
      data?.title,
      data?.episodeCount,
      controller?.lineIndex,
      controller?.episodeIndex,
      controller?.cellularPlaybackConfirmationPending,
      controller?.playbackPlatform.pipActive,
    ].join('|');
    if (signature != _structureSignature) {
      _structureSignature = signature;
      setState(() {});
    }
  }

  void _roomChanged() {
    if (!mounted) return;
    final room = _watchRoom;
    final controller = playback;
    if (room == null || controller == null) return;
    controller.setRoomState(active: room.active, follower: room.isFollower);
    if (room.state != null) {
      if (room.active &&
          room.connected &&
          !_lastRoomConnected &&
          room.isLeader &&
          controller.roomContentSnapshot() == room.state?.content &&
          controller.value?.isInitialized == true) {
        room.publishPlayback(
          controller.value?.isPlaying == true ? 'play' : 'pause',
          controller.roomPlaybackSnapshot(),
        );
        _lastRoomHostReanchorAt = DateTime.now().millisecondsSinceEpoch;
      }
      _lastRoomConnected = room.connected;
    }
    if (!room.active) {
      _lastRoomHostAdvanceAt = 0;
      _lastRoomHostReanchorAt = 0;
      _lastRoomHostPosition = -1;
      _lastRoomHostBuffering = false;
      _lastRoomConnected = false;
    }
    setState(() {});
    unawaited(_followRoomPlayback());
  }

  void _publishRoomControl(PlaybackControlEvent event) {
    final room = _watchRoom;
    final roomState = room?.state;
    if (room == null ||
        roomState == null ||
        !room.connected ||
        !room.isLeader) {
      return;
    }
    if (event.content != null && event.type == 'change_episode') {
      room.publishEpisode(event.content!, event.playback);
    } else {
      room.publishPlayback(event.type, event.playback);
    }
    _lastRoomHostReanchorAt = DateTime.now().millisecondsSinceEpoch;
  }

  void _trackRoomHostProgress() {
    final room = _watchRoom;
    final controller = playback;
    final value = controller?.value;
    if (room == null ||
        !room.connected ||
        !room.isLeader ||
        value == null ||
        controller?.roomContentSnapshot() != room.state?.content) {
      _lastRoomHostAdvanceAt = 0;
      _lastRoomHostReanchorAt = 0;
      _lastRoomHostPosition = -1;
      _lastRoomHostBuffering = false;
      return;
    }
    final position = value.position.inMilliseconds / 1000;
    final now = DateTime.now().millisecondsSinceEpoch;
    final resumedFromStall = value.isPlaying &&
        !value.isBuffering &&
        _lastRoomHostBuffering &&
        _lastRoomHostAdvanceAt > 0 &&
        now - _lastRoomHostAdvanceAt > 1500;
    if (resumedFromStall) {
      room.publishPlayback('play', controller!.roomPlaybackSnapshot());
      _lastRoomHostReanchorAt = now;
    }
    if (value.isPlaying && position != _lastRoomHostPosition) {
      _lastRoomHostAdvanceAt = now;
    }
    _lastRoomHostPosition = position;
    _lastRoomHostBuffering = value.isBuffering;
  }

  Future<void> _followRoomPlayback({bool force = false}) async {
    final room = _watchRoom;
    final controller = playback;
    final roomState = room?.state;
    if (room == null ||
        controller == null ||
        roomState == null ||
        !room.connected) {
      return;
    }
    if (room.isLeader) {
      _maybeReanchorRoomHost(room, controller, roomState.playback);
      return;
    }
    if (!room.isFollower ||
        controller.loading ||
        controller.changingEpisode ||
        _switchingRoomContent) {
      return;
    }
    if (controller.roomContentSnapshot() != roomState.content) {
      if (DateTime.now().millisecondsSinceEpoch < _nextRoomContentRetryAt) {
        return;
      }
      _switchingRoomContent = true;
      try {
        final switched = await controller.switchToRoomContent(
          roomState.content,
          roomState.playback,
          clockOffsetMs: room.clockOffsetMs,
        );
        _nextRoomContentRetryAt = switched
            ? 0
            : DateTime.now()
                .add(const Duration(seconds: 5))
                .millisecondsSinceEpoch;
      } finally {
        _switchingRoomContent = false;
      }
      return;
    }
    await controller.followRoomPlayback(
      roomState.playback,
      clockOffsetMs: room.clockOffsetMs,
      force: force,
    );
  }

  Future<void> _manualRoomSync() async {
    final room = _watchRoom;
    if (room == null || !room.active) return;
    room.manualSync();
    if (room.isFollower) {
      await _followRoomPlayback(force: true);
    }
    if (mounted) showAppToast(context, '正在同步房间进度');
  }

  void _maybeReanchorRoomHost(
    WatchRoomController room,
    MobilePlaybackController controller,
    WatchRoomPlayback playback,
  ) {
    final value = controller.value;
    if (value == null ||
        !value.isInitialized ||
        controller.roomContentSnapshot() != room.state?.content) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastRoomHostReanchorAt < 4000) return;
    final target = computeRoomTargetPosition(
      playback,
      now,
      clockOffsetMs: room.clockOffsetMs,
    );
    final current = value.position.inMilliseconds / 1000;
    final stalled = value.isBuffering ||
        isRoomHostStalled(
          paused: !value.isPlaying,
          lastAdvanceAt: _lastRoomHostAdvanceAt,
          now: now,
        );
    if (shouldReanchorRoom(
      driftSeconds: target - current,
      effectiveAt: playback.effectiveAt,
      now: now,
      stalled: stalled,
      clockOffsetMs: room.clockOffsetMs,
    )) {
      room.publishPlayback(
        value.isPlaying ? 'play' : 'pause',
        controller.roomPlaybackSnapshot(),
      );
      _lastRoomHostReanchorAt = now;
    }
  }

  Future<void> _openRoomAction() async {
    final app = MobileScope.of(context);
    final room = app.watchRoom;
    if (room.active) {
      await showWatchRoomManagement(
        context,
        room,
        fromSmallPlayer: !_fullscreen,
      );
      return;
    }
    if (!await ensureWatchRoomLogin(context, app.account) || !mounted) return;
    final controller = playback;
    final content = controller?.roomContentSnapshot();
    if (controller == null || content == null) {
      showAppToast(context, '当前内容尚未准备好，暂时无法创建房间');
      return;
    }
    await showWatchRoomPanel(
      context,
      room,
      createContent: content,
      createPlayback: controller.roomPlaybackSnapshot(),
      fromSmallPlayer: !_fullscreen,
    );
  }

  void _showControls() {
    controlsTimer?.cancel();
    if (_isLocked) {
      if (!_lockUiVisible) setState(() => _lockUiVisible = true);
      controlsTimer = Timer(const Duration(seconds: 5), () {
        if (mounted && _isLocked) {
          setState(() => _lockUiVisible = false);
        }
      });
      return;
    }
    if (!controlsVisible) setState(() => controlsVisible = true);
    controlsTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && !_isLocked) {
        setState(() => controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    if (_isLocked) {
      if (_lockUiVisible) {
        controlsTimer?.cancel();
        setState(() => _lockUiVisible = false);
      } else {
        _showControls();
      }
      return;
    }
    controlsTimer?.cancel();
    setState(() => controlsVisible = !controlsVisible);
    if (controlsVisible) _showControls();
  }

  void _setLocked(bool value) {
    controlsTimer?.cancel();
    _dragStartPosition = null;
    _dragAccumulated = Duration.zero;
    _seekPreview = null;
    _resumeAfterScrub = false;
    setState(() {
      _isLocked = value;
      _lockUiVisible = value;
      if (!value) controlsVisible = true;
    });
    _showControls();
  }

  Future<void> _lockInlineOrientation() => _isTablet
      ? SystemChrome.setPreferredOrientations(DeviceOrientation.values)
      : SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);

  Future<void> _setFullscreen(bool value) async {
    if (_fullscreen == value) return;
    controlsTimer?.cancel();
    setState(() {
      _fullscreen = value;
      controlsVisible = !_isLocked;
      if (_isLocked) _lockUiVisible = !value;
    });
    if (value) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.immersiveSticky,
      );
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await _lockInlineOrientation();
    }
    if (mounted) _showControls();
  }

  @override
  void dispose() {
    controlsTimer?.cancel();
    _gestureTimer?.cancel();
    _roomFollowTimer?.cancel();
    unawaited(_roomControlSubscription?.cancel());
    _watchRoom?.removeListener(_roomChanged);
    WidgetsBinding.instance.removeObserver(this);
    playback?.removeListener(_changed);
    playback?.dispose();
    danmaku?.dispose();
    unawaited(
      SystemChrome.setPreferredOrientations(DeviceOrientation.values),
    );
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = playback;
    if (controller == null) return const SizedBox.shrink();
    return PopScope(
      canPop: !_fullscreen && !_isLocked,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          unawaited(controller.saveProgress());
        } else if (_isLocked) {
          setState(() => _lockUiVisible = true);
        } else if (_fullscreen) {
          unawaited(_setFullscreen(false));
        }
      },
      child: controller.playbackPlatform.pipActive || _fullscreen
          ? _buildFullscreen(context, controller)
          : _buildInlinePage(context, controller),
    );
  }

  Widget _buildInlinePage(
    BuildContext context,
    MobilePlaybackController controller,
  ) {
    final media = MediaQuery.sizeOf(context);
    final videoHeight = media.width * 9 / 16;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              height: videoHeight,
              child: ColoredBox(
                color: Colors.black,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1280),
                    child: _buildVideoSurface(
                      context,
                      controller,
                      fullscreen: false,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: _buildProgrammeDetails(context, controller)),
          ],
        ),
      ),
    );
  }

  Widget _buildFullscreen(
    BuildContext context,
    MobilePlaybackController controller,
  ) =>
      Scaffold(
        backgroundColor: Colors.black,
        body: _buildVideoSurface(context, controller, fullscreen: true),
      );

  Widget _buildVideoSurface(
    BuildContext context,
    MobilePlaybackController controller, {
    required bool fullscreen,
  }) {
    final raw = controller.video.raw;
    final settings = controller.app.settings;
    final playbackBusy = controller.loading || controller.changingEpisode;
    final networkBlocked = controller.cellularPlaybackConfirmationPending;
    final pipActive = controller.playbackPlatform.pipActive;
    final controlsInteractive = controlsVisible &&
        !playbackBusy &&
        !networkBlocked &&
        !pipActive &&
        !_isLocked;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      onDoubleTap: () {
        if (_isLocked || controller.roomFollower) return;
        unawaited(controller.togglePlay());
        _showControls();
      },
      onHorizontalDragStart: (details) {
        if (_isLocked || controller.roomFollower) return;
        _dragStartPosition = controller.value?.position ?? Duration.zero;
        _dragAccumulated = Duration.zero;
        _seekPreview = _dragStartPosition;
        _resumeAfterScrub = controller.value?.isPlaying == true;
      },
      onHorizontalDragUpdate: (details) {
        if (_isLocked) return;
        final start = _dragStartPosition;
        if (start == null) return;
        final duration = controller.value?.duration ?? Duration.zero;
        final width = math.max(1.0, MediaQuery.sizeOf(context).width);
        final deltaMs =
            ((details.primaryDelta ?? 0) / width * duration.inMilliseconds)
                .round();
        _dragAccumulated += Duration(milliseconds: deltaMs);
        final target = start + _dragAccumulated;
        _seekPreview = target < Duration.zero
            ? Duration.zero
            : target > duration
                ? duration
                : target;
        setState(() {});
      },
      onHorizontalDragEnd: (details) {
        if (_isLocked) {
          _dragStartPosition = null;
          _dragAccumulated = Duration.zero;
          _seekPreview = null;
          _resumeAfterScrub = false;
          return;
        }
        final preview = _seekPreview;
        final resumeAfter = _resumeAfterScrub;
        _dragStartPosition = null;
        _dragAccumulated = Duration.zero;
        _seekPreview = null;
        _resumeAfterScrub = false;
        setState(() {});
        if (preview != null) {
          unawaited(
            controller.seekTo(preview, resumeAfter: resumeAfter),
          );
        }
      },
      onHorizontalDragCancel: () {
        if (_isLocked) return;
        _dragStartPosition = null;
        _dragAccumulated = Duration.zero;
        _seekPreview = null;
        _resumeAfterScrub = false;
        setState(() {});
      },
      onVerticalDragUpdate: (details) {
        if (_isLocked) return;
        final width = MediaQuery.sizeOf(context).width;
        final delta = -(details.primaryDelta ?? 0) / 220;
        if (details.localPosition.dx < width / 2) {
          _brightness = (_brightness + delta).clamp(0.15, 1);
          _showGesture('亮度 ${(_brightness * 100).round()}%');
        } else {
          _volume = (_volume + delta).clamp(0, 1);
          unawaited(controller.video.setVolume(_volume));
          _showGesture('音量 ${(_volume * 100).round()}%');
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (raw != null && raw.value.isInitialized)
            Center(
              child: AspectRatio(
                aspectRatio: raw.value.aspectRatio,
                child: IgnorePointer(child: VideoPlayer(raw)),
              ),
            )
          else
            _PlaybackPreviewSurface(
              controller: controller,
              preview: _previewData,
              fullscreen: fullscreen,
              onRetry: controller.start,
            ),
          IgnorePointer(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 1 - _brightness),
            ),
          ),
          if (settings.danmakuEnabled &&
              raw != null &&
              raw.value.isInitialized &&
              (danmaku?.items.isNotEmpty ?? false))
            DanmakuOverlay(
              playback: controller,
              danmaku: danmaku!,
              fontSize: settings.danmakuFontSize *
                  (fullscreen ? 1 : math.min(0.88, videoSizeRatio(context))),
              opacity: settings.danmakuOpacity,
              heightFactor: settings.danmakuArea,
              scrollSeconds: settings.danmakuScrollSeconds,
            ),
          if (_gestureLabel != null)
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  child: Text(
                    _gestureLabel!,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          if (_seekPreview != null)
            _SeekGesturePreview(
              position: _seekPreview!,
              duration: controller.value?.duration ?? Duration.zero,
            ),
          Positioned.fill(
            child: AnimatedBuilder(
              animation: controller,
              builder: (context, _) => controller.seeking
                  ? const AbsorbPointer(
                      child: _PlaybackBusyOverlay(label: '正在跳转…'),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          AnimatedBuilder(
            animation: controller,
            builder: (context, _) => IgnorePointer(
              ignoring: !controlsInteractive,
              child: AnimatedOpacity(
                opacity: controlsInteractive ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: fullscreen
                    ? _FullscreenControls(
                        controller: controller,
                        onBack: () => _setFullscreen(false),
                        onInteract: _showControls,
                        onDanmakuSettings: _showDanmakuSettings,
                        onSpeedSettings: _showSpeedSettings,
                        onEpisodes: _showEpisodesSettings,
                        onWatchRoom: () => unawaited(_openRoomAction()),
                        onManualSync: _watchRoom?.isFollower == true
                            ? () => unawaited(_manualRoomSync())
                            : null,
                      )
                    : _InlineVideoControls(
                        controller: controller,
                        onBack: () => Navigator.of(context).pop(),
                        onInteract: _showControls,
                        onFullscreen: () => _setFullscreen(true),
                        onWatchRoom: () => unawaited(_openRoomAction()),
                        onManualSync: _watchRoom?.isFollower == true
                            ? () => unawaited(_manualRoomSync())
                            : null,
                      ),
              ),
            ),
          ),
          if (!playbackBusy &&
              !pipActive &&
              shouldShowPlayerLockButton(
                locked: _isLocked,
                controlsVisible: controlsVisible,
                lockUiVisible: _lockUiVisible,
              ))
            Positioned.fill(
              child: SafeArea(
                minimum: EdgeInsets.only(
                  left: fullscreen ? 12 : 8,
                  right: fullscreen ? 12 : 8,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _PlayerLockButton(
                    locked: _isLocked,
                    onPressed: () => _setLocked(!_isLocked),
                  ),
                ),
              ),
            ),
          if (!playbackBusy &&
              !pipActive &&
              shouldShowPlayerLockedProgress(
                locked: _isLocked,
                lockUiVisible: _lockUiVisible,
              ))
            Positioned(
              left: fullscreen ? 16 : 10,
              right: fullscreen ? 16 : 10,
              bottom: fullscreen ? 10 : 4,
              child: SafeArea(
                top: false,
                child: _PlayerLockedProgress(controller: controller),
              ),
            ),
          if (_watchRoom?.active == true)
            Positioned.fill(
              child: WatchRoomChatBubbles(
                room: _watchRoom!,
                controlsVisible: controlsVisible,
                bottomInset: fullscreen ? 130 : 110,
              ),
            ),
          if (_watchRoom?.active == true &&
              !_isLocked &&
              (controlsVisible || _watchRoom!.unreadCount > 0))
            Positioned(
              right: fullscreen ? 14 : 8,
              bottom: fullscreen ? 74 : 54,
              child: SafeArea(
                child: WatchRoomChatButton(room: _watchRoom!),
              ),
            ),
          if (networkBlocked)
            Positioned.fill(
              child: _CellularPlaybackGate(
                onContinue: () {
                  unawaited(controller.continueOnlinePlayback());
                },
              ),
            ),
          if (playbackBusy || networkBlocked)
            Positioned(
              left: 0,
              top: 0,
              child: SafeArea(
                child: IconButton(
                  tooltip: fullscreen ? '退出全屏' : '返回',
                  onPressed: fullscreen
                      ? () => _setFullscreen(false)
                      : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
            ),
        ],
      ),
    );
  }

  double videoSizeRatio(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    return media.width < 600 ? 0.9 : 1;
  }

  Widget _buildProgrammeDetails(
    BuildContext context,
    MobilePlaybackController controller,
  ) {
    final detail = controller.detail;
    if (detail == null) {
      return _PlaybackPreparationDetails(
        controller: controller,
        preview: _previewData,
        onRetry: controller.start,
      );
    }
    final item = controller.item;
    final title = item?.title.isNotEmpty == true ? item!.title : detail.title;
    final desc = detail.desc.isNotEmpty
        ? detail.desc
        : item?.desc.isNotEmpty == true
            ? item!.desc
            : '暂无简介';
    final episodes = detail.playLines[controller.lineIndex].episodes;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF07101E), AppColors.bg],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth >= 1000 ? 960.0 : 720.0;
          final columns = constraints.maxWidth >= 900
              ? 8
              : constraints.maxWidth >= 600
                  ? 6
                  : 4;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        [
                          controller.currentEpisode?.title ?? '',
                          detail.sourceName,
                          detail.remarks,
                        ].where((value) => value.trim().isNotEmpty).join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textDim,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 18),
                      _DetailSection(
                        title: '简介',
                        child: _ExpandableSynopsis(
                          text: desc,
                          expanded: _descriptionExpanded,
                          onToggle: () => setState(
                            () => _descriptionExpanded = !_descriptionExpanded,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: _CompactAction(
                              icon: Icons.download_rounded,
                              label: '下载',
                              onTap: () => _showDownloads(context),
                              highlighted: true,
                            ),
                          ),
                          Expanded(
                            child: _CompactAction(
                              icon: Icons.alt_route_rounded,
                              label: '线路',
                              enabled: !controller.roomFollower,
                              onTap: () => _showLines(context),
                            ),
                          ),
                          Expanded(
                            child: _CompactAction(
                              icon: Icons.swap_horiz_rounded,
                              label: '换源',
                              enabled: !controller.roomFollower,
                              onTap: () => _showResources(context),
                            ),
                          ),
                          Expanded(
                            child: _CompactAction(
                              icon: Icons.tune_rounded,
                              label: '设置',
                              enabled: !controller.roomFollower,
                              onTap: () => _showPlaybackSettings(context),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _DetailSection(
                        title: '选集',
                        trailing: Text(
                          '共 ${episodes.length} 集',
                          style: const TextStyle(
                            color: AppColors.textDim,
                            fontSize: 13,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: episodes.length,
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                childAspectRatio: 1.75,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                              ),
                              itemBuilder: (context, index) {
                                final selected =
                                    index == controller.episodeIndex;
                                return _EpisodeChoiceTile(
                                  label: episodeLabel(
                                    episodes[index].title,
                                    index,
                                  ),
                                  selected: selected,
                                  enabled: !controller.roomFollower,
                                  onTap: () => controller.selectEpisode(index),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showDanmakuSettings() async {
    final controller = playback;
    final dm = danmaku;
    if (controller == null || dm == null) return;
    await _showRightPanel(
      (dialogContext) => _DanmakuSettingsPanel(
        controller: controller,
        danmaku: dm,
        onClose: () => Navigator.pop(dialogContext),
        onChanged: () {
          if (mounted) setState(() {});
        },
      ),
    );
  }

  Future<void> _showSpeedSettings() {
    final controller = playback;
    if (controller == null) return Future<void>.value();
    return _showRightPanel(
      (dialogContext) => _SpeedSettingsPanel(
        controller: controller,
        onClose: () => Navigator.pop(dialogContext),
      ),
    );
  }

  Future<void> _showEpisodesSettings() {
    final controller = playback;
    if (controller?.detail == null) return Future<void>.value();
    return _showRightPanel(
      (dialogContext) => _EpisodesPanel(
        controller: controller!,
        onClose: () => Navigator.pop(dialogContext),
      ),
    );
  }

  Future<void> _showRightPanel(WidgetBuilder builder) async {
    controlsTimer?.cancel();
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭浮层',
      barrierColor: const Color(0x88000000),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final size = MediaQuery.sizeOf(dialogContext);
        final width = math.min(
          470.0,
          size.width * (size.width >= 700 ? 0.46 : 0.88),
        );
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            elevation: 18,
            color: const Color(0xF70B1020),
            shadowColor: Colors.black,
            child: ClipRRect(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(24),
              ),
              child: SizedBox(
                width: width,
                height: double.infinity,
                child: builder(dialogContext),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final offset = Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        );
        return SlideTransition(position: offset, child: child);
      },
    );
    if (mounted) _showControls();
  }

  void _showLines(BuildContext context) {
    final controller = playback;
    final lines = controller?.detail?.playLines ?? const <PlayLine>[];
    if (controller == null || lines.isEmpty) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const ListTile(title: Text('播放线路')),
          for (var i = 0; i < lines.length; i++)
            ListTile(
              leading: Icon(
                i == controller.lineIndex
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
              ),
              title: Text(lines[i].name),
              subtitle: Text('${lines[i].episodes.length} 集'),
              onTap: () {
                Navigator.pop(sheetContext);
                unawaited(controller.selectLine(i));
              },
            ),
        ],
      ),
    );
  }

  void _showResources(BuildContext context) {
    final controller = playback;
    final detail = controller?.detail;
    if (controller == null || detail == null) return;
    final title = controller.item?.title ?? detail.title;
    final stream = controller.app.vod.watchResourceOptions(
      title,
      controller.app.settings.enabledCmsSites,
      current: detail,
    );
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * 0.68,
        child: StreamBuilder<List<ResourceOption>>(
          stream: stream,
          builder: (context, snapshot) {
            final options = snapshot.data ?? const <ResourceOption>[];
            if (options.isEmpty && !snapshot.hasError) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView.builder(
              itemCount: options.length,
              itemBuilder: (_, index) {
                final option = options[index];
                return ListTile(
                  enabled: option.available,
                  leading: Icon(
                    option.isCurrent
                        ? Icons.play_circle_fill_rounded
                        : Icons.video_library_outlined,
                  ),
                  title: Text(option.sourceName),
                  subtitle: Text(
                    option.available
                        ? '${option.episodeCount} 集'
                        : option.error ?? '不可用',
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(controller.playResource(option));
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }

  Future<void> _showDownloads(BuildContext context) async {
    final controller = playback;
    final detail = controller?.detail;
    final item = controller?.item;
    if (controller == null || detail == null || item == null) return;
    final count = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _DownloadSheet(
        controller: controller,
        item: item,
        detail: detail,
        lineIndex: controller.lineIndex,
        initialEpisode: controller.episodeIndex,
      ),
    );
    if (!context.mounted || count == null) return;
    showAppToast(
      context,
      count > 0
          ? controller.app.downloads.networkBlocksDownloads
              ? '已加入 $count 集下载任务，将在WIFI环境下载'
              : '已加入 $count 集下载任务'
          : '所选剧集已在下载任务中',
    );
  }

  void _showPlaybackSettings(BuildContext context) {
    final controller = playback;
    if (controller == null) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _PlaybackSettingsSheet(controller: controller),
    );
  }

  void _showGesture(String value) {
    _gestureTimer?.cancel();
    setState(() => _gestureLabel = value);
    _gestureTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _gestureLabel = null);
    });
  }
}

class _PlaybackPreviewData {
  const _PlaybackPreviewData({
    required this.title,
    required this.imageUrl,
    required this.posterUrl,
    required this.meta,
    required this.description,
  });

  final String title;
  final String imageUrl;
  final String posterUrl;
  final List<String> meta;
  final String description;
}

class _PlaybackPreviewSurface extends StatelessWidget {
  const _PlaybackPreviewSurface({
    required this.controller,
    required this.preview,
    required this.fullscreen,
    required this.onRetry,
  });

  final MobilePlaybackController controller;
  final _PlaybackPreviewData preview;
  final bool fullscreen;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    if (controller.cellularPlaybackConfirmationPending) {
      return const SizedBox.shrink();
    }
    final busy = controller.loading || controller.changingEpisode;
    final failed = !busy && controller.error.isNotEmpty;
    final matching = controller.detail == null;
    final status = controller.changingEpisode
        ? '正在加载剧集'
        : matching
            ? '正在匹配可播放资源'
            : '已找到剧集，正在准备播放';
    return Stack(
      fit: StackFit.expand,
      children: [
        if (preview.imageUrl.isNotEmpty)
          Opacity(
            opacity: .44,
            child: _PreviewArtwork(
              url: preview.imageUrl,
              fit: BoxFit.cover,
              iconSize: 54,
            ),
          )
        else
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF111D32), AppColors.bg],
              ),
            ),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x99000000),
                Color(0x4404070D),
                Color(0xF204070D),
              ],
              stops: [0, .42, 1],
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: fullscreen ? 90 : 28,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (failed)
                  Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      color: Color(0x26FF6B6B),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.error_outline_rounded,
                      color: Color(0xFFFF9A9A),
                    ),
                  )
                else
                  const SizedBox.square(
                    dimension: 42,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: AppColors.accent2,
                    ),
                  ),
                const SizedBox(height: 16),
                Text(
                  failed
                      ? (controller.error.isEmpty
                          ? '播放器尚未就绪'
                          : controller.error)
                      : status,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: fullscreen ? 17 : 15,
                    fontWeight: FontWeight.w800,
                    height: 1.4,
                  ),
                ),
                if (failed) ...[
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () => unawaited(onRetry()),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(112, 38),
                    ),
                    child: const Text('重新尝试'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PlaybackPreparationDetails extends StatelessWidget {
  const _PlaybackPreparationDetails({
    required this.controller,
    required this.preview,
    required this.onRetry,
  });

  final MobilePlaybackController controller;
  final _PlaybackPreviewData preview;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final failed = !controller.loading && controller.error.isNotEmpty;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF07101E), AppColors.bg],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 76,
                  height: 106,
                  child: _PreviewArtwork(
                    url: preview.posterUrl,
                    fit: BoxFit.cover,
                    iconSize: 28,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preview.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                        height: 1.2,
                      ),
                    ),
                    if (preview.meta.isNotEmpty) ...[
                      const SizedBox(height: 7),
                      Text(
                        preview.meta.join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textDim,
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ],
                    if (preview.description.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        preview.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textDim,
                          fontSize: 12,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (failed) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  color: Color(0xFFFF9A9A),
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    controller.error.isEmpty ? '暂时无法开始播放' : controller.error,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFFFC4C4),
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => unawaited(onRetry()),
                  child: const Text('重试'),
                ),
              ],
            ),
          ],
          if (!failed) ...[
            const SizedBox(height: 18),
            const Text(
              '选集准备',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 8,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                childAspectRatio: 1.75,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemBuilder: (context, index) => Container(
                decoration: BoxDecoration(
                  color: AppColors.glass,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 34,
                  height: 9,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PreviewArtwork extends StatelessWidget {
  const _PreviewArtwork({
    required this.url,
    required this.fit,
    required this.iconSize,
  });

  final String url;
  final BoxFit fit;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return const ColoredBox(
        color: AppColors.cardBg,
        child: Center(
          child: Icon(
            Icons.movie_filter_rounded,
            color: AppColors.textDim,
            size: 32,
          ),
        ),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      placeholder: (context, value) =>
          const ColoredBox(color: AppColors.cardBg),
      errorWidget: (context, value, error) => ColoredBox(
        color: AppColors.cardBg,
        child: Center(
          child: Icon(
            Icons.movie_filter_rounded,
            color: AppColors.textDim,
            size: iconSize,
          ),
        ),
      ),
    );
  }
}

class _CellularPlaybackGate extends StatelessWidget {
  const _CellularPlaybackGate({required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
            constraints: const BoxConstraints(maxWidth: 300),
            decoration: BoxDecoration(
              color: const Color(0xD4383B40),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0x33FFFFFF)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Flexible(
                  child: Text(
                    '当前非WIFI环境，继续播放将消耗数据流量',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Color(0xFFE9E9E9),
                      fontSize: 12,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onContinue,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: const Color(0x26FFFFFF),
                    minimumSize: const Size(62, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                      side: const BorderSide(color: Color(0x3DFFFFFF)),
                    ),
                  ),
                  child: const Text(
                    '继续播放',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _SeekGesturePreview extends StatelessWidget {
  const _SeekGesturePreview({
    required this.position,
    required this.duration,
  });

  final Duration position;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xD9101828),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.glassBorder),
              boxShadow: const [
                BoxShadow(color: Color(0x77000000), blurRadius: 18),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.fast_forward_rounded, size: 21),
                  const SizedBox(width: 9),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '预计播放位置',
                        style: TextStyle(
                          color: AppColors.textDim,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_playerTime(position)} / ${_playerTime(duration)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaybackBusyOverlay extends StatelessWidget {
  const _PlaybackBusyOverlay({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: const Color(0x33000000),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xD9101828),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.glassBorder),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text(label),
                ],
              ),
            ),
          ),
        ),
      );
}

class _PlaybackCacheBadge extends StatelessWidget {
  const _PlaybackCacheBadge({required this.controller});

  final MobilePlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final fallback = controller.cacheFallbackMessage.isNotEmpty;
    if (!controller.playingFromCache &&
        !controller.playingPartial &&
        !fallback) {
      return const SizedBox.shrink();
    }
    final partial = controller.playingPartial;
    final label = fallback
        ? '在线 · 缓存失败'
        : partial
            ? '边下边播'
            : '缓存';
    final description = fallback
        ? controller.cacheFallbackMessage
        : partial
            ? '边下边播，已缓存 ${_playerTime(Duration(milliseconds: controller.partialPlayableMs))}'
            : '正在播放缓存内容';
    return Tooltip(
      message: description,
      child: Container(
        margin: const EdgeInsets.only(left: 8),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xA6000000),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: fallback
                ? const Color(0x66FF6B6B)
                : partial
                    ? const Color(0x66FFCE4D)
                    : const Color(0x6648E08A),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              fallback
                  ? Icons.cloud_off_outlined
                  : partial
                      ? Icons.downloading_rounded
                      : Icons.offline_pin_rounded,
              size: 14,
              color: fallback
                  ? const Color(0xFFFF8B8B)
                  : partial
                      ? AppColors.gold
                      : AppColors.live,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PictureInPictureButton extends StatelessWidget {
  const _PictureInPictureButton({required this.controller});

  final MobilePlaybackController controller;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: '画中画播放',
        visualDensity: VisualDensity.compact,
        onPressed: () async {
          final opened = await controller.enterPictureInPicture();
          if (!opened && context.mounted) {
            showAppToast(context, '当前设备或系统设置不支持画中画');
          }
        },
        icon: Icon(
          controller.playbackPlatform.pipActive
              ? Icons.picture_in_picture_alt_rounded
              : Icons.picture_in_picture_alt_outlined,
          size: 20,
        ),
      );
}

class _PlayerLockButton extends StatelessWidget {
  const _PlayerLockButton({required this.locked, required this.onPressed});

  final bool locked;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: locked ? '解锁屏幕' : '锁定屏幕',
        child: Tooltip(
          message: locked ? '解锁屏幕' : '锁定屏幕',
          child: IconButton(
            onPressed: onPressed,
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.black.withValues(alpha: 0.48),
              minimumSize: const Size.square(44),
              maximumSize: const Size.square(44),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: const BorderSide(color: Color(0x33FFFFFF)),
              ),
            ),
            icon: Icon(
              locked ? Icons.lock_rounded : Icons.lock_open_rounded,
              size: 21,
            ),
          ),
        ),
      );
}

class _PlayerLockedProgress extends StatelessWidget {
  const _PlayerLockedProgress({required this.controller});

  final MobilePlaybackController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final value = controller.value;
          final duration = value?.duration ?? Duration.zero;
          final current = controller.seeking
              ? controller.seekTarget
              : value?.position ?? Duration.zero;
          final totalMs = duration.inMilliseconds;
          final progress = totalMs <= 0
              ? 0.0
              : (current.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble();
          final buffered = totalMs <= 0
              ? 0.0
              : math.max(progress, _lockedBufferedFraction(value, duration));
          return IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.34),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0x1FFFFFFF)),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 40,
                      child: Text(
                        _playerTime(current),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: SizedBox(
                          height: 4,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const ColoredBox(color: Color(0x33FFFFFF)),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: buffered,
                                  heightFactor: 1,
                                  child: const ColoredBox(
                                      color: Color(0x80FFFFFF)),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: progress,
                                  heightFactor: 1,
                                  child: const DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: AppColors.primaryGradient,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 40,
                      child: Text(
                        _playerTime(duration),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );

  double _lockedBufferedFraction(
    VideoPlayerValue? value,
    Duration duration,
  ) {
    if (value == null || duration.inMilliseconds <= 0) return 0;
    if (value.buffered.isEmpty) return 0;
    var end = value.buffered.last.end;
    for (final range in value.buffered) {
      if (range.start <= value.position && range.end >= value.position) {
        end = range.end;
        break;
      }
    }
    return (end.inMilliseconds / duration.inMilliseconds)
        .clamp(0.0, 1.0)
        .toDouble();
  }
}

class _InlineVideoControls extends StatelessWidget {
  const _InlineVideoControls({
    required this.controller,
    required this.onBack,
    required this.onInteract,
    required this.onFullscreen,
    required this.onWatchRoom,
    this.onManualSync,
  });

  final MobilePlaybackController controller;
  final VoidCallback onBack;
  final VoidCallback onInteract;
  final VoidCallback onFullscreen;
  final VoidCallback onWatchRoom;
  final VoidCallback? onManualSync;

  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x99000000),
            Colors.transparent,
            Colors.transparent,
            Color(0xCC000000),
          ],
          stops: [0, 0.28, 0.58, 1],
        ),
      ),
      child: SafeArea(
        child: Stack(
          children: [
            Positioned(
              left: 8,
              right: 12,
              top: 4,
              child: Row(
                children: [
                  IconButton(
                    onPressed: onBack,
                    tooltip: '返回',
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      '${controller.item?.title ?? controller.detail?.title ?? ''}'
                      '${controller.currentEpisode == null ? '' : ' · ${controller.currentEpisode!.title}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        shadows: [Shadow(color: Colors.black, blurRadius: 6)],
                      ),
                    ),
                  ),
                  if (controller.roomActive)
                    _RoomRoleBadge(follower: controller.roomFollower),
                  if (controller.playbackPlatform.supportsPictureInPicture)
                    _PictureInPictureButton(controller: controller),
                  IconButton(
                    tooltip: controller.roomActive ? '房间管理' : '一起看',
                    onPressed: onWatchRoom,
                    icon: Icon(
                      controller.roomActive
                          ? Icons.groups_2_rounded
                          : Icons.groups_rounded,
                    ),
                  ),
                  if (onManualSync != null)
                    IconButton(
                      tooltip: '同步房间进度',
                      onPressed: onManualSync,
                      icon: const Icon(Icons.sync_rounded),
                    ),
                  _PlaybackCacheBadge(controller: controller),
                ],
              ),
            ),
            Center(
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.48),
                  foregroundColor: Colors.white,
                ),
                iconSize: 32,
                onPressed: controller.roomFollower
                    ? null
                    : () {
                        onInteract();
                        unawaited(controller.togglePlay());
                      },
                icon: Icon(
                  value?.isPlaying == true
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 8,
              bottom: 6,
              child: _PlayerSeekBar(
                controller: controller,
                onInteract: onInteract,
                compact: true,
                trailing: IconButton(
                  tooltip: '全屏',
                  onPressed: onFullscreen,
                  icon: const Icon(Icons.fullscreen_rounded),
                ),
              ),
            ),
            if (controller.error.isNotEmpty)
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    controller.error,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FullscreenControls extends StatelessWidget {
  const _FullscreenControls({
    required this.controller,
    required this.onBack,
    required this.onInteract,
    required this.onDanmakuSettings,
    required this.onSpeedSettings,
    required this.onEpisodes,
    required this.onWatchRoom,
    this.onManualSync,
  });

  final MobilePlaybackController controller;
  final VoidCallback onBack;
  final VoidCallback onInteract;
  final VoidCallback onDanmakuSettings;
  final VoidCallback onSpeedSettings;
  final VoidCallback onEpisodes;
  final VoidCallback onWatchRoom;
  final VoidCallback? onManualSync;

  @override
  Widget build(BuildContext context) {
    final value = controller.value;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xA6000000),
            Colors.transparent,
            Colors.transparent,
            Color(0xD9000000),
          ],
          stops: [0, 0.3, 0.58, 1],
        ),
      ),
      child: SafeArea(
        child: Stack(
          children: [
            Positioned(
              left: 14,
              right: 14,
              top: 6,
              child: Row(
                children: [
                  IconButton(
                    onPressed: onBack,
                    tooltip: '退出全屏',
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${controller.item?.title ?? controller.detail?.title ?? ''}'
                      '${controller.currentEpisode == null ? '' : ' · ${controller.currentEpisode!.title}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        shadows: [Shadow(color: Colors.black, blurRadius: 8)],
                      ),
                    ),
                  ),
                  if (controller.roomActive)
                    _RoomRoleBadge(follower: controller.roomFollower),
                  if (controller.playbackPlatform.supportsPictureInPicture)
                    _PictureInPictureButton(controller: controller),
                  _PlaybackCacheBadge(controller: controller),
                ],
              ),
            ),
            if (controller.error.isNotEmpty)
              Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 420),
                  margin: const EdgeInsets.symmetric(horizontal: 80),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xCC5F1820),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    controller.error,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 8,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PlayerSeekBar(
                    controller: controller,
                    onInteract: onInteract,
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      _HorizontalControl(
                        icon: value?.isPlaying == true
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        label: value?.isPlaying == true ? '暂停' : '播放',
                        onTap: () {
                          if (!controller.roomFollower) {
                            onInteract();
                            unawaited(controller.togglePlay());
                          }
                        },
                      ),
                      const SizedBox(width: 4),
                      _HorizontalControl(
                        icon: Icons.skip_next_rounded,
                        label: '下一集',
                        onTap: controller.hasNext && !controller.roomFollower
                            ? () => unawaited(
                                  controller.selectEpisode(
                                    controller.episodeIndex + 1,
                                  ),
                                )
                            : null,
                      ),
                      const Spacer(),
                      _HorizontalControl(
                        icon: Icons.groups_rounded,
                        label: controller.roomActive ? '房间管理' : '一起看',
                        onTap: onWatchRoom,
                      ),
                      if (onManualSync != null) ...[
                        const SizedBox(width: 4),
                        _HorizontalControl(
                          icon: Icons.sync_rounded,
                          label: '同步房间进度',
                          onTap: onManualSync,
                        ),
                      ],
                      const SizedBox(width: 4),
                      _HorizontalControl(
                        icon: controller.app.settings.danmakuEnabled
                            ? Icons.subtitles_rounded
                            : Icons.subtitles_off_rounded,
                        label: '弹幕设置',
                        onTap: onDanmakuSettings,
                      ),
                      const SizedBox(width: 4),
                      _HorizontalControl(
                        icon: Icons.speed_rounded,
                        label: controller.speed == 1
                            ? '倍速'
                            : '${_trimRate(controller.speed)}x',
                        onTap: controller.roomFollower ? null : onSpeedSettings,
                      ),
                      const SizedBox(width: 4),
                      _HorizontalControl(
                        icon: Icons.format_list_numbered_rounded,
                        label: '选集',
                        onTap: controller.roomFollower ? null : onEpisodes,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HorizontalControl extends StatelessWidget {
  const _HorizontalControl({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: IconButton(
          onPressed: onTap,
          style: IconButton.styleFrom(
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white38,
            backgroundColor: Colors.black.withValues(alpha: 0.28),
            disabledBackgroundColor: Colors.black.withValues(alpha: 0.14),
            minimumSize: const Size.square(42),
            maximumSize: const Size.square(42),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Color(0x24FFFFFF)),
            ),
          ),
          icon: Icon(icon, size: 22),
        ),
      );
}

class _RoomRoleBadge extends StatelessWidget {
  const _RoomRoleBadge({required this.follower});

  final bool follower;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 5),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: follower
              ? Colors.black.withValues(alpha: .45)
              : AppColors.accent.withValues(alpha: .9),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: Text(
          follower ? '跟随' : '房主',
          style: TextStyle(
            color: follower ? AppColors.textDim : AppColors.focusInk,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
}

class _PlayerSeekBar extends StatefulWidget {
  const _PlayerSeekBar({
    required this.controller,
    required this.onInteract,
    this.compact = false,
    this.trailing,
  });

  final MobilePlaybackController controller;
  final VoidCallback onInteract;
  final bool compact;
  final Widget? trailing;

  @override
  State<_PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<_PlayerSeekBar> {
  Duration? _dragPosition;
  int _dragGeneration = 0;
  bool _resumeAfterScrub = false;

  @override
  Widget build(BuildContext context) {
    final value = widget.controller.value;
    final duration = value?.duration ?? Duration.zero;
    final current = _dragPosition ??
        (widget.controller.seeking
            ? widget.controller.seekTarget
            : value?.position ?? Duration.zero);
    final maxMilliseconds = duration.inMilliseconds;
    final canSeek = maxMilliseconds > 0 && !widget.controller.roomFollower;
    final valueMilliseconds = maxMilliseconds <= 0
        ? 0.0
        : current.inMilliseconds.clamp(0, maxMilliseconds).toDouble();
    final progress =
        maxMilliseconds <= 0 ? 0.0 : valueMilliseconds / maxMilliseconds;
    final buffered = math.max(
      progress,
      _bufferedFraction(value, duration),
    );
    return Row(
      children: [
        SizedBox(
          width: widget.compact ? 38 : 44,
          child: Text(
            _playerTime(current),
            style: TextStyle(
              fontSize: widget.compact ? 11 : 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: widget.compact ? 24 : 28,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 14,
                  right: 14,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: widget.compact ? 4 : 5,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const ColoredBox(color: Color(0x33FFFFFF)),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: buffered,
                              heightFactor: 1,
                              child: const ColoredBox(color: Color(0x80FFFFFF)),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: progress,
                              heightFactor: 1,
                              child: const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: AppColors.primaryGradient,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 0,
                    activeTrackColor: Colors.transparent,
                    inactiveTrackColor: Colors.transparent,
                    disabledActiveTrackColor: Colors.transparent,
                    disabledInactiveTrackColor: Colors.transparent,
                    thumbColor: Colors.white,
                    disabledThumbColor: Colors.white38,
                    thumbShape: RoundSliderThumbShape(
                      enabledThumbRadius: widget.compact ? 5 : 6,
                    ),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 14),
                  ),
                  child: Slider(
                    value: valueMilliseconds,
                    max: maxMilliseconds <= 0 ? 1 : maxMilliseconds.toDouble(),
                    onChangeStart: !canSeek
                        ? null
                        : (value) {
                            widget.onInteract();
                            _dragGeneration++;
                            _resumeAfterScrub =
                                widget.controller.value?.isPlaying == true;
                            setState(() {
                              _dragPosition =
                                  Duration(milliseconds: value.round());
                            });
                          },
                    onChanged: !canSeek
                        ? null
                        : (value) {
                            setState(() {
                              _dragPosition =
                                  Duration(milliseconds: value.round());
                            });
                          },
                    onChangeEnd: !canSeek
                        ? null
                        : (value) {
                            final generation = ++_dragGeneration;
                            final target =
                                Duration(milliseconds: value.round());
                            final resumeAfter = _resumeAfterScrub;
                            _resumeAfterScrub = false;
                            setState(() => _dragPosition = target);
                            unawaited(
                              _commitSeek(
                                target,
                                generation,
                                resumeAfter: resumeAfter,
                              ),
                            );
                          },
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: widget.compact ? 38 : 44,
          child: Text(
            _playerTime(duration),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: widget.compact ? 11 : 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (widget.trailing != null) widget.trailing!,
      ],
    );
  }

  Future<void> _commitSeek(
    Duration target,
    int generation, {
    required bool resumeAfter,
  }) async {
    await widget.controller.seekTo(target, resumeAfter: resumeAfter);
    if (!mounted || generation != _dragGeneration) return;
    setState(() => _dragPosition = null);
  }

  double _bufferedFraction(VideoPlayerValue? value, Duration duration) {
    if (value == null || duration.inMilliseconds <= 0) return 0;
    final ranges = value.buffered;
    if (ranges.isEmpty) return 0;
    var end = ranges.last.end;
    for (final range in ranges) {
      if (range.start <= value.position && range.end >= value.position) {
        end = range.end;
        break;
      }
    }
    return (end.inMilliseconds / duration.inMilliseconds)
        .clamp(0.0, 1.0)
        .toDouble();
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.cardBg.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 3,
                    height: 18,
                    decoration: const BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.all(Radius.circular(3)),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      );
}

class _CompactAction extends StatelessWidget {
  const _CompactAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Center(
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(13),
          child: Opacity(
            opacity: enabled ? 1 : .45,
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: highlighted
                    ? AppColors.accent.withValues(alpha: 0.2)
                    : AppColors.glass,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: highlighted
                      ? AppColors.accent.withValues(alpha: 0.5)
                      : AppColors.glassBorder,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 19,
                    color: highlighted ? AppColors.accent2 : AppColors.text,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpandableSynopsis extends StatefulWidget {
  const _ExpandableSynopsis({
    required this.text,
    required this.expanded,
    required this.onToggle,
  });

  final String text;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  State<_ExpandableSynopsis> createState() => _ExpandableSynopsisState();
}

class _ExpandableSynopsisState extends State<_ExpandableSynopsis> {
  static const _collapsedLines = 3;
  static const _style = TextStyle(
    color: AppColors.textDim,
    fontSize: 14,
    height: 1.6,
  );

  late final TapGestureRecognizer _toggleRecognizer = TapGestureRecognizer()
    ..onTap = widget.onToggle;

  @override
  void didUpdateWidget(covariant _ExpandableSynopsis oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onToggle != widget.onToggle) {
      _toggleRecognizer.onTap = widget.onToggle;
    }
  }

  @override
  void dispose() {
    _toggleRecognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final text = widget.text.trim().isEmpty ? '暂无简介' : widget.text;
          final direction = Directionality.of(context);
          final scaler = MediaQuery.textScalerOf(context);
          if (!_overflows(text, constraints.maxWidth, direction, scaler)) {
            return Text(text, style: _style);
          }
          if (widget.expanded) {
            return Text.rich(
              TextSpan(
                style: _style,
                children: [
                  TextSpan(text: text),
                  TextSpan(
                    text: '  收起',
                    style: const TextStyle(
                      color: AppColors.accent2,
                      fontWeight: FontWeight.w700,
                    ),
                    recognizer: _toggleRecognizer,
                  ),
                ],
              ),
            );
          }
          final prefix = _prefixThatFits(
            text,
            constraints.maxWidth,
            direction,
            scaler,
          );
          return Text.rich(
            TextSpan(
              style: _style,
              children: [
                TextSpan(text: '$prefix…'),
                TextSpan(
                  text: '  展开',
                  style: const TextStyle(
                    color: AppColors.accent2,
                    fontWeight: FontWeight.w700,
                  ),
                  recognizer: _toggleRecognizer,
                ),
              ],
            ),
          );
        },
      );

  bool _overflows(
    String text,
    double width,
    TextDirection direction,
    TextScaler scaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: _collapsedLines,
    )..layout(maxWidth: width);
    return painter.didExceedMaxLines;
  }

  String _prefixThatFits(
    String text,
    double width,
    TextDirection direction,
    TextScaler scaler,
  ) {
    final runes = text.runes.toList(growable: false);
    var low = 0;
    var high = runes.length;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      final candidate = '${String.fromCharCodes(runes.take(middle))}…';
      final painter = TextPainter(
        text: TextSpan(
          style: _style,
          children: [
            TextSpan(text: candidate),
            const TextSpan(
              text: '  展开',
              style: TextStyle(
                color: AppColors.accent2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        textDirection: direction,
        textScaler: scaler,
        maxLines: _collapsedLines,
      )..layout(maxWidth: width);
      if (painter.didExceedMaxLines) {
        high = middle - 1;
      } else {
        low = middle;
      }
    }
    return String.fromCharCodes(runes.take(low)).trimRight();
  }
}

String _playerTime(Duration value) {
  final total = value.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  return h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
      : '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

String _trimRate(double value) => value == value.roundToDouble()
    ? '${value.toInt()}'
    : value.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');

class _PlaybackSettingsSheet extends StatelessWidget {
  const _PlaybackSettingsSheet({required this.controller});
  final MobilePlaybackController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '剧集播放设置',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('自动播放下一集'),
                  value: controller.autoNext,
                  onChanged: controller.setAutoNext,
                ),
                const Text('倍速'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final speed in kMobilePlaybackRates)
                      ChoiceChip(
                        label: Text('${speed}x'),
                        selected: controller.speed == speed,
                        onSelected: (_) => controller.setSpeed(speed),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('启用片头片尾跳过'),
                  value: controller.skipEnabled,
                  onChanged: controller.setSkipEnabled,
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: controller.skipEnabled
                      ? Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: _SecondValue(
                                  label: '片头跳过',
                                  value: controller.introSec,
                                  onChanged: (value) =>
                                      controller.setSkipSeconds(intro: value),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _SecondValue(
                                  label: '片尾跳过',
                                  value: controller.endingSec,
                                  onChanged: (value) =>
                                      controller.setSkipSeconds(ending: value),
                                ),
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      );
}

class _SecondValue extends StatelessWidget {
  const _SecondValue({
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x24FFFFFF)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$label\n$value 秒',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => onChanged((value - 5).clamp(0, 600)),
                icon: const Icon(Icons.remove),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => onChanged((value + 5).clamp(0, 600)),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
      );
}

class _SpeedSettingsPanel extends StatelessWidget {
  const _SpeedSettingsPanel({
    required this.controller,
    required this.onClose,
  });

  final MobilePlaybackController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => SafeArea(
          left: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SidePanelHeader(
                title: '播放倍速',
                subtitle: '选择后立即应用到当前剧集',
                onClose: onClose,
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisExtent: 58,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: kMobilePlaybackRates.length,
                  itemBuilder: (context, index) {
                    final speed = kMobilePlaybackRates[index];
                    final selected = speed == controller.speed;
                    return Material(
                      color: selected
                          ? AppColors.accent.withValues(alpha: 0.22)
                          : AppColors.glass,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: selected
                              ? AppColors.accent2
                              : AppColors.glassBorder,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () async {
                          Navigator.pop(context);
                          await controller.setSpeed(speed);
                        },
                        child: Stack(
                          children: [
                            Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${_trimRate(speed)}x',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: selected
                                          ? FontWeight.w900
                                          : FontWeight.w700,
                                      color: selected
                                          ? AppColors.text
                                          : AppColors.textDim,
                                    ),
                                  ),
                                  if (speed == 1) ...[
                                    const SizedBox(height: 1),
                                    Text(
                                      '正常',
                                      style: TextStyle(
                                        color: selected
                                            ? AppColors.accent2
                                            : AppColors.textDim,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (selected)
                              const Positioned(
                                top: 7,
                                right: 8,
                                child: Icon(
                                  Icons.check_circle_rounded,
                                  size: 16,
                                  color: AppColors.accent2,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
}

class _EpisodesPanel extends StatelessWidget {
  const _EpisodesPanel({
    required this.controller,
    required this.onClose,
  });

  final MobilePlaybackController controller;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final detail = controller.detail;
          final episodes =
              detail?.playLines[controller.lineIndex].episodes ?? const [];
          return SafeArea(
            left: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SidePanelHeader(
                  title: '选集',
                  subtitle: detail?.playLines[controller.lineIndex].name,
                  onClose: onClose,
                ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      childAspectRatio: 1.65,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                    ),
                    itemCount: episodes.length,
                    itemBuilder: (context, index) => _EpisodeChoiceTile(
                      label: episodeLabel(episodes[index].title, index),
                      selected: index == controller.episodeIndex,
                      enabled: true,
                      onTap: () {
                        Navigator.pop(context);
                        unawaited(controller.selectEpisode(index));
                      },
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
}

class _SidePanelHeader extends StatelessWidget {
  const _SidePanelHeader({
    required this.title,
    required this.onClose,
    this.subtitle,
    this.horizontalPadding = 20,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onClose;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          12,
          10,
          14,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (subtitle?.trim().isNotEmpty == true) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textDim,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              onPressed: onClose,
              tooltip: '关闭',
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      );
}

class _EpisodeChoiceTile extends StatelessWidget {
  const _EpisodeChoiceTile({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: selected || !enabled ? null : onTap,
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                gradient: selected ? AppColors.primaryGradient : null,
                color: selected ? null : AppColors.glass,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? AppColors.accent2 : AppColors.glassBorder,
                ),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? AppColors.focusInk : AppColors.text,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      );
}

class _DanmakuSettingsPanel extends StatefulWidget {
  const _DanmakuSettingsPanel({
    required this.controller,
    required this.danmaku,
    required this.onClose,
    required this.onChanged,
  });

  final MobilePlaybackController controller;
  final MobileDanmakuController danmaku;
  final VoidCallback onClose;
  final VoidCallback onChanged;

  @override
  State<_DanmakuSettingsPanel> createState() => _DanmakuSettingsPanelState();
}

class _DanmakuSettingsPanelState extends State<_DanmakuSettingsPanel> {
  late final TextEditingController _query = TextEditingController(
    text:
        '${cleanDanmakuTitle(widget.controller.item?.title ?? widget.controller.detail?.title ?? '')} '
        'S01E${(widget.controller.episodeIndex + 1).toString().padLeft(2, '0')}',
  );

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.danmaku,
        builder: (context, child) {
          final settings = widget.controller.app.settings;
          return ColoredBox(
            color: const Color(0xF20B1020),
            child: SafeArea(
              left: false,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  28 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                children: [
                  _SidePanelHeader(
                    title: '弹幕设置',
                    subtitle: '显示、匹配与滚动效果',
                    onClose: widget.onClose,
                    horizontalPadding: 0,
                  ),
                  const SizedBox(height: 2),
                  _PanelCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _DanmakuToggleRow(
                          value: settings.danmakuEnabled,
                          onChanged: _setEnabled,
                        ),
                        const SizedBox(height: 10),
                        _DanmakuStatusBox(danmaku: widget.danmaku),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const _PanelLabel('手动匹配'),
                  TextField(
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) {
                      if (!widget.danmaku.loading) {
                        unawaited(widget.danmaku.searchMatches(_query.text));
                      }
                    },
                    decoration: InputDecoration(
                      labelText: '手动匹配名称',
                      suffixIcon: IconButton(
                        tooltip: '搜索',
                        onPressed: widget.danmaku.loading
                            ? null
                            : () {
                                unawaited(
                                  widget.danmaku.searchMatches(_query.text),
                                );
                              },
                        icon: const Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  if (widget.danmaku.loading) const LinearProgressIndicator(),
                  if (widget.danmaku.matches.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _PanelCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 8, bottom: 2),
                            child: Text(
                              '匹配结果',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          for (final match in widget.danmaku.matches.take(8))
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(match.label),
                              subtitle: Text('episodeId ${match.episodeId}'),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () {
                                unawaited(
                                  widget.danmaku.useMatch(match).then((_) {
                                    if (mounted) widget.onChanged();
                                  }),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (settings.danmakuEnabled) ...[
                    const SizedBox(height: 20),
                    const _PanelLabel('显示效果'),
                    _PanelCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _DanmakuSlider(
                            title: '字号',
                            valueLabel: '${settings.danmakuFontSize.round()}',
                            value: settings.danmakuFontSize,
                            min: 12,
                            max: 32,
                            divisions: 20,
                            onChanged: (value) {
                              unawaited(
                                settings.setDanmakuFontSize(value),
                              );
                              setState(() {});
                              widget.onChanged();
                            },
                          ),
                          _DanmakuSpeedPicker(
                            value: settings.danmakuScrollSeconds,
                            onChanged: (value) {
                              unawaited(
                                settings.setDanmakuScrollSeconds(value),
                              );
                              setState(() {});
                              widget.onChanged();
                            },
                          ),
                          _DanmakuSlider(
                            title: '透明度',
                            valueLabel:
                                '${(settings.danmakuOpacity * 100).round()}%',
                            value: settings.danmakuOpacity,
                            min: 0.2,
                            max: 1,
                            divisions: 16,
                            onChanged: (value) {
                              unawaited(
                                settings.setDanmakuOpacity(value),
                              );
                              setState(() {});
                              widget.onChanged();
                            },
                          ),
                          _DanmakuSlider(
                            title: '显示区域',
                            valueLabel:
                                '${(settings.danmakuArea * 100).round()}%',
                            value: settings.danmakuArea,
                            min: 0.25,
                            max: 1,
                            divisions: 15,
                            onChanged: (value) {
                              unawaited(settings.setDanmakuArea(value));
                              setState(() {});
                              widget.onChanged();
                            },
                          ),
                          const SizedBox(height: 2),
                          const Divider(height: 20),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              onPressed: _reset,
                              icon: const Icon(Icons.restart_alt_rounded),
                              label: const Text('恢复默认'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      );

  Future<void> _setEnabled(bool value) async {
    final settings = widget.controller.app.settings;
    await settings.setDanmakuEnabled(value);
    if (value) {
      await widget.danmaku.load(
        title: widget.controller.item?.title ??
            widget.controller.detail?.title ??
            '',
        detailTitle: widget.controller.detail?.title,
        episodeIndex: widget.controller.episodeIndex,
      );
    } else {
      widget.danmaku.clear();
    }
    if (mounted) setState(() {});
    widget.onChanged();
  }

  Future<void> _reset() async {
    final settings = widget.controller.app.settings;
    await Future.wait([
      settings.setDanmakuFontSize(18),
      settings.setDanmakuOpacity(1),
      settings.setDanmakuArea(0.25),
      settings.setDanmakuScrollSeconds(12),
    ]);
    if (mounted) setState(() {});
    widget.onChanged();
  }
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.glass,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Padding(padding: padding, child: child),
      );
}

class _DanmakuToggleRow extends StatelessWidget {
  const _DanmakuToggleRow({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          const Icon(
            Icons.subtitles_rounded,
            size: 20,
            color: AppColors.accent2,
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              '显示弹幕',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Switch(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            value: value,
            onChanged: onChanged,
          ),
        ],
      );
}

class _DanmakuStatusBox extends StatelessWidget {
  const _DanmakuStatusBox({required this.danmaku});

  final MobileDanmakuController danmaku;

  @override
  Widget build(BuildContext context) {
    final source = danmaku.activeSource?.label;
    final status = danmaku.status.isEmpty ? '自动按片名和集数匹配弹幕' : danmaku.status;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0x14FFFFFF)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.auto_awesome_rounded,
              size: 15,
              color: AppColors.textDim,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              [if (source != null) source, status].join(' · '),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textDim,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _kMobileDanmakuSpeeds = <double>[12, 9, 6];
const _kMobileDanmakuSpeedLabels = <String>['慢', '中', '快'];

class _DanmakuSpeedPicker extends StatelessWidget {
  const _DanmakuSpeedPicker({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final selectedIndex = _kMobileDanmakuSpeeds.indexWhere(
      (speed) => (speed - value).abs() < 0.01,
    );
    final selectedLabel = selectedIndex < 0
        ? '${value.round()} 秒'
        : _kMobileDanmakuSpeedLabels[selectedIndex];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '速度',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                selectedLabel,
                style: const TextStyle(
                  color: AppColors.textDim,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              for (var i = 0; i < _kMobileDanmakuSpeeds.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _DanmakuSpeedChoice(
                    label: _kMobileDanmakuSpeedLabels[i],
                    seconds: _kMobileDanmakuSpeeds[i],
                    selected: i == selectedIndex,
                    onTap: () => onChanged(_kMobileDanmakuSpeeds[i]),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _DanmakuSpeedChoice extends StatelessWidget {
  const _DanmakuSpeedChoice({
    required this.label,
    required this.seconds,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final double seconds;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: '$label，${seconds.round()} 秒滚动',
        child: Material(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.24)
              : Colors.black.withValues(alpha: 0.14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: selected ? AppColors.accent2 : AppColors.glassBorder,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 38,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (selected) ...[
                    const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: AppColors.accent2,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? AppColors.text : AppColors.textDim,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _PanelLabel extends StatelessWidget {
  const _PanelLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: const TextStyle(
            color: AppColors.accent2,
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
      );
}

class _DanmakuSlider extends StatelessWidget {
  const _DanmakuSlider({
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  valueLabel,
                  style: const TextStyle(
                    color: AppColors.textDim,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            Slider(
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ],
        ),
      );
}

class _DownloadSheet extends StatefulWidget {
  const _DownloadSheet({
    required this.controller,
    required this.item,
    required this.detail,
    required this.lineIndex,
    required this.initialEpisode,
  });

  final MobilePlaybackController controller;
  final VodItem item;
  final VodDetail detail;
  final int lineIndex;
  final int initialEpisode;

  @override
  State<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<_DownloadSheet> {
  late final Set<int> selected;
  bool submitting = false;

  @override
  void initState() {
    super.initState();
    final episode = widget
        .detail.playLines[widget.lineIndex].episodes[widget.initialEpisode];
    final task = widget.controller.app.downloads.taskForEpisode(
      sourceId: widget.detail.sourceId,
      vodId: widget.detail.vodId,
      episodeUrl: episode.url,
      episodeTitle: episode.title,
      episodeIndex: widget.initialEpisode,
    );
    selected = {if (task?.isComplete != true) widget.initialEpisode};
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.detail.playLines[widget.lineIndex].episodes;
    final downloads = widget.controller.app.downloads;
    final selectable = [
      for (var i = 0; i < episodes.length; i++)
        if (downloads
                .taskForEpisode(
                  sourceId: widget.detail.sourceId,
                  vodId: widget.detail.vodId,
                  episodeUrl: episodes[i].url,
                  episodeTitle: episodes[i].title,
                  episodeIndex: i,
                )
                ?.isComplete !=
            true)
          i,
    ];
    final allSelected =
        selectable.isNotEmpty && selectable.every(selected.contains);

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '下载选集',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final navigator = Navigator.of(context);
                      navigator.pop();
                      navigator.push(
                        MaterialPageRoute<void>(
                          builder: (_) => const DownloadsPage(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.download_for_offline_outlined),
                    label: const Text('下载管理'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 16, 12),
              child: Row(
                children: [
                  Text(
                    '已选 ${selected.length} 集',
                    style: const TextStyle(
                      color: AppColors.textDim,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() {
                      if (allSelected) {
                        selected.removeAll(selectable);
                      } else {
                        selected.addAll(selectable);
                      }
                    }),
                    child: Text(allSelected ? '取消全选' : '全选'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 700 ? 6 : 4;
                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      childAspectRatio: 1.55,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                    ),
                    itemCount: episodes.length,
                    itemBuilder: (context, index) {
                      final task = downloads.taskForEpisode(
                        sourceId: widget.detail.sourceId,
                        vodId: widget.detail.vodId,
                        episodeUrl: episodes[index].url,
                        episodeTitle: episodes[index].title,
                        episodeIndex: index,
                      );
                      final completed = task?.isComplete == true;
                      final status = task == null
                          ? ''
                          : switch (task.status) {
                              DownloadStatus.completed => '已下载',
                              DownloadStatus.downloading =>
                                '${(task.progress * 100).round()}%',
                              DownloadStatus.queued => '等待',
                              DownloadStatus.waitingForWifi => '等待WIFI',
                              DownloadStatus.paused => '暂停',
                              DownloadStatus.failed => '失败',
                            };
                      return _DownloadEpisodeTile(
                        label: episodeLabel(episodes[index].title, index),
                        selected: completed || selected.contains(index),
                        completed: completed,
                        status: status,
                        onTap: completed
                            ? null
                            : () => setState(() {
                                  selected.contains(index)
                                      ? selected.remove(index)
                                      : selected.add(index);
                                }),
                      );
                    },
                  );
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                16 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: FilledButton.icon(
                onPressed: submitting || selected.isEmpty ? null : _submit,
                icon: submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_rounded),
                label: Text('下载 ${selected.length} 集'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    setState(() => submitting = true);
    try {
      CmsSite? source;
      for (final item in widget.controller.app.settings.cmsSites) {
        if (item.id == widget.detail.sourceId) {
          source = item;
          break;
        }
      }
      final count = await widget.controller.app.downloads.enqueue(
        DownloadRequest(
          item: widget.item,
          detail: widget.detail,
          lineIndex: widget.lineIndex,
          episodeIndices: selected.toList()..sort(),
          headers: source?.headers ?? const {},
        ),
      );
      if (!mounted) return;
      Navigator.pop(context, count);
    } catch (_) {
      if (!mounted) return;
      setState(() => submitting = false);
      showAppToast(
        context,
        '下载任务创建失败，请检查网络或存储',
        error: true,
      );
    }
  }
}

class _DownloadEpisodeTile extends StatelessWidget {
  const _DownloadEpisodeTile({
    required this.label,
    required this.selected,
    required this.completed,
    required this.status,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool completed;
  final String status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: onTap != null,
        selected: selected,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                gradient:
                    selected && !completed ? AppColors.primaryGradient : null,
                color: selected && !completed
                    ? null
                    : completed
                        ? AppColors.live.withValues(alpha: 0.12)
                        : AppColors.glass,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected && !completed
                      ? AppColors.accent2
                      : completed
                          ? AppColors.live.withValues(alpha: 0.45)
                          : AppColors.glassBorder,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: selected && !completed
                          ? AppColors.focusInk
                          : AppColors.text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (status.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      status,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: completed
                            ? AppColors.live
                            : selected
                                ? AppColors.focusInk.withValues(alpha: 0.75)
                                : AppColors.textDim,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}
