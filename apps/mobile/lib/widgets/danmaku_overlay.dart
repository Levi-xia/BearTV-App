import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../core/theme.dart';
import '../data/danmaku.dart';
import '../player/mobile_player_controller.dart';

class _Flying {
  final int mode;
  final double emitAnimT;
  final int lane;
  final double width;
  final ui.Image image;
  final double imageWidth;
  final double imageHeight;

  const _Flying(
    this.mode,
    this.emitAnimT,
    this.lane,
    this.width,
    this.image,
    this.imageWidth,
    this.imageHeight,
  );
}

class _Raster {
  final ui.Image image;
  final double textWidth;
  final double width;
  final double height;

  const _Raster(this.image, this.textWidth, this.width, this.height);
}

/// GPU-friendly overlay. Comments are pre-rasterized once, then every frame
/// is drawn by one CustomPainter. This avoids rebuilding text widgets and
/// scanning the full comment list at video frame rate.
class DanmakuOverlay extends StatefulWidget {
  const DanmakuOverlay({
    super.key,
    required this.playback,
    required this.danmaku,
    required this.fontSize,
    required this.opacity,
    required this.heightFactor,
    required this.scrollSeconds,
  });

  final MobilePlaybackController playback;
  final MobileDanmakuController danmaku;
  final double fontSize;
  final double opacity;
  final double heightFactor;
  final double scrollSeconds;

  @override
  State<DanmakuOverlay> createState() => _DanmakuOverlayState();
}

class _DanmakuOverlayState extends State<DanmakuOverlay>
    with SingleTickerProviderStateMixin {
  static const int _maxActive = 120;
  static const double _topBottomSeconds = 4;
  static const double _gapPx = 24;
  static const int _rasterCacheLimit = 400;
  static const double _imagePadding = 3;
  static const double _clockSlew = 0.1;
  static const double _maxSlewStep = 0.02;
  static const double _jumpSeconds = 3;

  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);
  final List<_Flying> _active = [];
  final Map<String, _Raster> _rasterCache = {};
  final Paint _imagePaint = Paint()..filterQuality = FilterQuality.low;
  final List<_Flying?> _scrollLanes = [];
  final List<double> _topLaneUntil = [];
  final List<double> _bottomLaneUntil = [];

  double _devicePixelRatio = 1;
  Size _size = Size.zero;
  int _cursor = 0;
  int _itemRevision = -1;
  double _baseTime = 0;
  int _baseWallMs = 0;
  double? _lastReportTime;
  bool _playing = false;
  double _speed = 1;
  double _time = 0;
  double _animationTime = 0;
  double _animationWallMs = 0;
  double _tickerEpochMs = 0;

  double get _topPadding => _size.height < 300 ? 10 : 24;

  @override
  void initState() {
    super.initState();
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isNotEmpty) {
      _devicePixelRatio = views.first.devicePixelRatio;
    }
    widget.playback.addListener(_onPlayback);
    widget.danmaku.addListener(_onDanmaku);
    _itemRevision = identityHashCode(widget.danmaku.items);
    _syncFromPlayback();
    _ticker = createTicker(_onTick);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant DanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final itemsChanged =
        _itemRevision != identityHashCode(widget.danmaku.items);
    final appearanceChanged = oldWidget.fontSize != widget.fontSize ||
        oldWidget.opacity != widget.opacity ||
        oldWidget.heightFactor != widget.heightFactor ||
        oldWidget.scrollSeconds != widget.scrollSeconds;
    if (itemsChanged || appearanceChanged) {
      _itemRevision = identityHashCode(widget.danmaku.items);
      _rasterCache.clear();
      _resetActive();
      _syncFromPlayback();
      _cursor = _seekCursor(_time);
      _repaint.value++;
    }
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker.dispose();
    widget.playback.removeListener(_onPlayback);
    widget.danmaku.removeListener(_onDanmaku);
    _repaint.dispose();
    final images = <ui.Image>{};
    for (final raster in _rasterCache.values) {
      images.add(raster.image);
    }
    for (final flying in _active) {
      images.add(flying.image);
    }
    for (final image in images) {
      image.dispose();
    }
    _rasterCache.clear();
    _active.clear();
    super.dispose();
  }

  void _onPlayback() {
    if (widget.playback.seeking || widget.playback.changingEpisode) return;
    final value = widget.playback.value;
    if (value == null) return;
    final nextTime = value.position.inMilliseconds / 1000;
    final nowMs = _wallMs();
    final predicted = _playing
        ? _baseTime + (nowMs - _baseWallMs) / 1000 * _speed
        : _baseTime;
    final drift = nextTime - predicted;
    final lastReport = _lastReportTime;
    final jumped =
        lastReport == null || (nextTime - lastReport).abs() > _jumpSeconds;
    _lastReportTime = nextTime;

    if (jumped) {
      _resetActive();
      _cursor = _seekCursor(nextTime);
      _baseTime = nextTime;
    } else if (drift.abs() > 1) {
      _baseTime = nextTime;
      final cursor = _seekCursor(nextTime);
      if (cursor > _cursor) _cursor = cursor;
    } else {
      _baseTime =
          predicted + (drift * _clockSlew).clamp(-_maxSlewStep, _maxSlewStep);
    }
    _baseWallMs = nowMs;
    _playing = value.isPlaying;
    _speed = widget.playback.speed <= 0 ? 1 : widget.playback.speed;
    if (!_ticker.isActive) {
      _time = _baseTime;
      _repaint.value++;
    }
    _syncTicker();
  }

  void _onDanmaku() {
    final revision = identityHashCode(widget.danmaku.items);
    if (revision == _itemRevision) return;
    _itemRevision = revision;
    _resetActive();
    _syncFromPlayback();
    _cursor = _seekCursor(_time);
    _repaint.value++;
    _syncTicker();
  }

  void _syncFromPlayback() {
    final value = widget.playback.value;
    if (value == null) return;
    _baseTime = value.position.inMilliseconds / 1000;
    _lastReportTime = _baseTime;
    _baseWallMs = _wallMs();
    _playing = value.isPlaying;
    _speed = widget.playback.speed <= 0 ? 1 : widget.playback.speed;
    _time = _baseTime;
    _cursor = _seekCursor(_time);
  }

  void _syncTicker() {
    final shouldRun = _playing && widget.danmaku.items.isNotEmpty;
    if (shouldRun && !_ticker.isActive) {
      final now = _wallMs().toDouble();
      _baseWallMs = now.toInt();
      _animationWallMs = now;
      _tickerEpochMs = now;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
    }
  }

  int _wallMs() => DateTime.now().millisecondsSinceEpoch;

  int _seekCursor(double time) {
    final items = widget.danmaku.items;
    var low = 0;
    var high = items.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (items[middle].time < time) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  void _resetActive() {
    _active.clear();
    for (var i = 0; i < _scrollLanes.length; i++) {
      _scrollLanes[i] = null;
    }
    for (var i = 0; i < _topLaneUntil.length; i++) {
      _topLaneUntil[i] = -1e9;
    }
    for (var i = 0; i < _bottomLaneUntil.length; i++) {
      _bottomLaneUntil[i] = -1e9;
    }
  }

  void _onTick(Duration elapsed) {
    final nowMs = _tickerEpochMs + elapsed.inMicroseconds / 1000;
    _time = _playing
        ? _baseTime + (nowMs - _baseWallMs) / 1000 * _speed
        : _baseTime;
    if (_playing) _animationTime += (nowMs - _animationWallMs) / 1000;
    _animationWallMs = nowMs;

    final scrollSeconds = widget.scrollSeconds.clamp(5, 15).toDouble();
    _active.removeWhere((flying) => flying.mode == 0
        ? (_animationTime - flying.emitAnimT) > scrollSeconds
        : (_animationTime - flying.emitAnimT) > _topBottomSeconds);

    final items = widget.danmaku.items;
    var spawned = 0;
    while (_cursor < items.length &&
        items[_cursor].time <= _time &&
        _active.length < _maxActive &&
        spawned < 12) {
      final item = items[_cursor++];
      if (_time - item.time > 0.6) continue;
      _spawn(item);
      spawned++;
    }
    _repaint.value++;
  }

  void _spawn(DanmakuItem item) {
    if (_size.width <= 0 || _size.height <= 0) return;
    final fontSize = widget.fontSize.clamp(12, 48).toDouble();
    final laneHeight = fontSize * 1.7;
    final areaHeight =
        (_size.height * widget.heightFactor.clamp(0.25, 1) - _topPadding)
            .clamp(laneHeight, _size.height);
    final laneCount = (areaHeight / laneHeight).floor().clamp(1, 40);
    _ensureLanes(laneCount);
    final raster = _rasterFor(item);
    if (item.mode != 0) {
      final lanes = item.mode == 1 ? _topLaneUntil : _bottomLaneUntil;
      final lane = _pickStaticLane(lanes);
      if (lane < 0) return;
      lanes[lane] = _animationTime;
      _active.add(_Flying(
        item.mode,
        _animationTime,
        lane,
        raster.textWidth,
        raster.image,
        raster.width,
        raster.height,
      ));
      return;
    }
    final lane = _pickScrollLane(raster.textWidth);
    if (lane < 0) return;
    final flying = _Flying(
      0,
      _animationTime,
      lane,
      raster.textWidth,
      raster.image,
      raster.width,
      raster.height,
    );
    _scrollLanes[lane] = flying;
    _active.add(flying);
  }

  void _ensureLanes(int count) {
    if (_scrollLanes.length == count) return;
    _scrollLanes
      ..clear()
      ..addAll(List<_Flying?>.filled(count, null));
    _topLaneUntil
      ..clear()
      ..addAll(List<double>.filled(count, -1e9));
    _bottomLaneUntil
      ..clear()
      ..addAll(List<double>.filled(count, -1e9));
  }

  int _pickScrollLane(double width) {
    final scrollSeconds = widget.scrollSeconds.clamp(5, 15).toDouble();
    for (var i = 0; i < _scrollLanes.length; i++) {
      final last = _scrollLanes[i];
      if (last == null) return i;
      final entered = (_animationTime - last.emitAnimT) /
          scrollSeconds *
          (_size.width + last.width);
      if (entered - last.width - _gapPx >= 0) return i;
    }
    return -1;
  }

  int _pickStaticLane(List<double> until) {
    for (var i = 0; i < until.length; i++) {
      if (_animationTime - until[i] >= _topBottomSeconds) return i;
    }
    return -1;
  }

  _Raster _rasterFor(DanmakuItem item) {
    final opacity = widget.opacity.clamp(0.1, 1).toDouble();
    final fontSize = widget.fontSize.clamp(12, 48).toDouble();
    final key = '${fontSize.toInt()}|${opacity.toStringAsFixed(2)}|'
        '${item.color}|${item.text}';
    final cached = _rasterCache[key];
    if (cached != null) return cached;
    final red = (item.color >> 16) & 0xFF;
    final green = (item.color >> 8) & 0xFF;
    final blue = item.color & 0xFF;
    final painter = TextPainter(
      text: TextSpan(
        text: item.text,
        style: TextStyle(
          fontSize: fontSize,
          height: 1,
          color: Color.fromRGBO(red, green, blue, opacity),
          fontWeight: FontWeight.w600,
          fontFamilyFallback: kMobileFontFallback,
          shadows: const [
            Shadow(
              color: Color(0xCC000000),
              blurRadius: 1,
              offset: Offset(0, 1),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final raster = _rasterize(painter);
    if (_rasterCache.length >= _rasterCacheLimit) {
      _rasterCache.remove(_rasterCache.keys.first);
    }
    _rasterCache[key] = raster;
    return raster;
  }

  _Raster _rasterize(TextPainter painter) {
    final ratio = _devicePixelRatio <= 0 ? 1.0 : _devicePixelRatio;
    final width = painter.width + _imagePadding * 2;
    final height = painter.height + _imagePadding * 2;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    painter.paint(canvas, const Offset(_imagePadding, _imagePadding));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (width * ratio).ceil(),
      (height * ratio).ceil(),
    );
    picture.dispose();
    return _Raster(image, painter.width, width, height);
  }

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    if (ratio > 0 && ratio != _devicePixelRatio) {
      _devicePixelRatio = ratio;
      _rasterCache.clear();
    }
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          _size = constraints.biggest;
          return RepaintBoundary(
            child: CustomPaint(
              size: _size,
              painter: _DanmakuPainter(this),
            ),
          );
        },
      ),
    );
  }
}

class _DanmakuPainter extends CustomPainter {
  _DanmakuPainter(this.state) : super(repaint: state._repaint);

  final _DanmakuOverlayState state;

  @override
  void paint(Canvas canvas, Size size) {
    final fontSize = state.widget.fontSize.clamp(12, 48).toDouble();
    final laneHeight = fontSize * 1.7;
    final scrollSeconds = state.widget.scrollSeconds.clamp(5, 15).toDouble();
    for (final flying in state._active) {
      double x;
      double y;
      if (flying.mode == 0) {
        final progress =
            (state._animationTime - flying.emitAnimT) / scrollSeconds;
        x = size.width - progress * (size.width + flying.width);
        y = state._topPadding + flying.lane * laneHeight;
      } else if (flying.mode == 1) {
        x = (size.width - flying.width) / 2;
        y = state._topPadding + flying.lane * laneHeight;
      } else {
        x = (size.width - flying.width) / 2;
        y = size.height - (flying.lane + 1) * laneHeight;
      }
      final source = Rect.fromLTWH(
        0,
        0,
        flying.image.width.toDouble(),
        flying.image.height.toDouble(),
      );
      final destination = Rect.fromLTWH(
        x - _DanmakuOverlayState._imagePadding,
        y + 2 - _DanmakuOverlayState._imagePadding,
        flying.imageWidth,
        flying.imageHeight,
      );
      canvas.drawImageRect(
        flying.image,
        source,
        destination,
        state._imagePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DanmakuPainter oldDelegate) => false;
}
