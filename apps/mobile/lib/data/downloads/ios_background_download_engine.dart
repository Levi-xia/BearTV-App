import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'download_engine.dart';
import 'download_models.dart';
import 'download_storage.dart';

/// Bridges the existing download task model to iOS background URLSession and
/// AVAssetDownloadURLSession implementations in Runner/AppDelegate.
class IosBackgroundDownloadEngine implements DownloadEngine {
  static const _methods = MethodChannel('bear_tv/ios_downloads');
  static const _events = EventChannel('bear_tv/ios_download_events');
  static final Map<String, Completer<DownloadResult>> _waiters = {};
  static final Map<String, void Function(DownloadProgress)> _progress = {};
  static StreamSubscription<dynamic>? _subscription;

  static void _ensureEvents() {
    _subscription ??= _events.receiveBroadcastStream().listen((raw) {
      if (raw is! Map) return;
      final event = Map<String, dynamic>.from(raw);
      final id = '${event['id'] ?? ''}';
      final waiter = _waiters[id];
      final status = '${event['status'] ?? ''}';
      if (status == 'progress') {
        final received = (event['received'] as num?)?.toInt() ?? 0;
        final total = (event['total'] as num?)?.toInt() ?? 0;
        final loadedMs = (event['loadedMs'] as num?)?.toInt() ?? 0;
        final expectedMs = (event['expectedMs'] as num?)?.toInt() ?? 0;
        _progress[id]?.call(DownloadProgress(
          receivedBytes: received,
          totalBytes: total,
          playableMs: loadedMs,
          totalMs: expectedMs,
        ));
      } else if (status == 'completed') {
        _waiters.remove(id);
        _progress.remove(id);
        waiter?.complete(DownloadResult(
          relativePath: '${event['relativePath'] ?? ''}',
          isHls: event['isHls'] == true,
          bytes: (event['bytes'] as num?)?.toInt() ?? 0,
          durationMs: (event['durationMs'] as num?)?.toInt() ?? 0,
          totalSegments: 0,
        ));
      } else if (status == 'failed') {
        _waiters.remove(id);
        _progress.remove(id);
        waiter?.completeError(
          DownloadException('${event['error'] ?? 'iOS 后台下载失败'}'),
        );
      } else if (status == 'paused') {
        _waiters.remove(id);
        _progress.remove(id);
        waiter?.completeError(const DownloadCancelled());
      }
    });
  }

  @override
  Future<DownloadResult> run(
    DownloadTask task,
    DownloadStorage storage, {
    required DownloadCancelToken cancel,
    void Function(DownloadProgress progress)? onProgress,
  }) async {
    if (!Platform.isIOS) {
      throw const DownloadException('iOS 后台下载器仅在 iOS 上可用');
    }
    _ensureEvents();
    final directory = await storage.ensureTaskDir(task);
    if (directory == null) {
      throw const DownloadException('无法创建下载目录');
    }
    final completer = Completer<DownloadResult>();
    _waiters[task.id] = completer;
    if (onProgress != null) _progress[task.id] = onProgress;
    final uri = Uri.tryParse(task.episodeUrl);
    try {
      final started = await _methods.invokeMethod<bool>('start', {
        'id': task.id,
        'url': task.episodeUrl,
        'title':
            task.episodeTitle.isEmpty ? task.item.title : task.episodeTitle,
        'directory': directory.path,
        'isHls': task.episodeUrl.toLowerCase().contains('.m3u8'),
        'headers': <String, String>{
          'User-Agent':
              'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148',
          'Accept': '*/*',
          if (uri != null && uri.host.isNotEmpty)
            'Referer': '${uri.scheme}://${uri.host}/',
          ...task.headers,
        },
      });
      if (started != true) {
        throw const DownloadException('iOS 拒绝创建后台下载任务');
      }
      if (cancel.cancelled) {
        // The user may pause while the native start call is still in flight.
        // Retry the pause now that the URLSession task definitely exists.
        await _methods.invokeMethod<void>('pause', {'id': task.id});
        throw const DownloadCancelled();
      }
      final result = await completer.future;
      if (cancel.cancelled) throw const DownloadCancelled();
      return result;
    } finally {
      _waiters.remove(task.id);
      _progress.remove(task.id);
    }
  }

  Future<void> pause(String id) =>
      _methods.invokeMethod<void>('pause', {'id': id});

  Future<void> resume(String id) =>
      _methods.invokeMethod<void>('resume', {'id': id});

  Future<void> remove(String id) =>
      _methods.invokeMethod<void>('remove', {'id': id});

  Future<void> updateLiveActivity({required bool waitingForWifi}) =>
      _methods.invokeMethod<void>('updateLiveActivity', {
        'waiting': waitingForWifi,
      });

  @override
  void dispose() {}
}
