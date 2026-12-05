import 'dart:convert';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:hive_flutter/hive_flutter.dart';

export 'package:bear_tv_core/bear_tv_core.dart'
    show CloudPlaybackProgress, HistoryEntry;

/// Watch history + resume progress + per-resource skip/speed memory, persisted in
/// a [Hive] box (`playback`). Each record is stored as a JSON string keyed by
/// [HistoryEntry.key], so nested display maps round-trip without Hive type-cast
/// friction. Supersedes the old `RecentStore` (which only stored the display
/// list). All IO is best-effort so it still works in-memory under
/// `flutter test` (where the Hive/path_provider channels are absent).
class HistoryStore {
  HistoryStore({this.max = 40});

  final int max;

  static const _boxName = 'playback';
  static bool _hiveReady = false;

  Box<String>? _box;
  bool _cloudMode = false;
  final Map<String, CloudPlaybackProgress> _cloudProgress = {};
  final Set<String> _dirtyHistory = {};
  final Set<String> _dirtyProgress = {};
  final Set<String> _dirtyDeletes = {};
  void Function()? onChanged;

  bool get isCloudMode => _cloudMode;
  static String progressKey(
    String sourceId,
    String vodId,
    int lineIndex,
    int episodeIndex,
  ) =>
      '${sourceId.trim()}_${vodId.trim()}_${lineIndex}_$episodeIndex';

  /// Most-recent first, deduped by canonical resource key.
  final List<HistoryEntry> _entries = [];
  List<HistoryEntry> _localEntries = [];

  List<HistoryEntry> get entries => List.unmodifiable(_entries);

  /// Display list for the 最近播放 / 继续观看 rails.
  List<VodItem> get items => [for (final e in _entries) e.item];

  /// Finds a record by canonical resource key. Display and detail keys remain
  /// accepted for callers that are resolving a title before it has a resource.
  HistoryEntry? entryFor(String key) {
    for (final e in _entries) {
      if (e.key == key) return e;
    }
    for (final e in _entries) {
      if (e.detailKey == key || e.mediaKey == key) return e;
    }
    return null;
  }

  HistoryEntry? entryForResource(String sourceId, String vodId) {
    final key = '${sourceId.trim()}::${vodId.trim()}';
    for (final e in _entries) {
      if (e.key == key) return e;
    }
    return null;
  }

  Future<void> init() async {
    try {
      if (!_hiveReady) {
        await Hive.initFlutter();
        _hiveReady = true;
      }
      _box = await Hive.openBox<String>(_boxName);
      await _loadLocalEntries();
    } catch (_) {
      // No Hive channel (tests / unsupported host): start empty, in-memory.
      _box = null;
    }
  }

  Future<void> _loadLocalEntries() async {
    final box = _box;
    if (box == null) {
      _entries
        ..clear()
        ..addAll(_localEntries);
      return;
    }
    final parsed = <HistoryEntry>[];
    for (final raw in box.values) {
      try {
        parsed.add(
            HistoryEntry.fromJson(jsonDecode(raw) as Map<String, dynamic>));
      } catch (_) {
        // Skip a corrupt record rather than failing the whole load.
      }
    }
    // Box iteration order isn't guaranteed; present most-recent first.
    parsed.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _entries
      ..clear()
      ..addAll(parsed.take(max));
    _localEntries = List<HistoryEntry>.from(_entries);
  }

  Future<void> setCloudMode(bool enabled) async {
    if (_cloudMode == enabled) return;
    _cloudMode = enabled;
    _dirtyHistory.clear();
    _dirtyProgress.clear();
    _dirtyDeletes.clear();
    _cloudProgress.clear();
    if (enabled) {
      _entries.clear();
    } else {
      await _loadLocalEntries();
    }
  }

  void replaceCloudState(
    List<dynamic> history,
    Map<String, dynamic> progress,
  ) {
    final parsed = <HistoryEntry>[];
    for (final raw in history) {
      if (raw is! Map) continue;
      try {
        final entry =
            HistoryEntry.fromCloudJson(Map<String, dynamic>.from(raw));
        if (entry.sourceId.isNotEmpty && entry.vodId.isNotEmpty) {
          parsed.add(entry);
        }
      } catch (_) {
        // Ignore one corrupt cloud record.
      }
    }
    parsed.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _entries
      ..clear()
      ..addAll(parsed.take(max));
    _cloudProgress.clear();
    for (final item in parsed) {
      if (item.positionMs > 0) {
        _cloudProgress[progressKey(
          item.sourceId,
          item.vodId,
          item.lineIndex,
          item.episodeIndex,
        )] = CloudPlaybackProgress(
          currentTime: item.positionMs / 1000,
          duration: item.durationMs / 1000,
          updatedAt: item.updatedAt,
          sourceId: item.sourceId,
          vodId: item.vodId,
          lineIndex: item.lineIndex,
          episodeIndex: item.episodeIndex,
        );
      }
    }
    for (final entry in progress.entries) {
      if (entry.value is! Map) continue;
      try {
        _cloudProgress[entry.key] = CloudPlaybackProgress.fromJson(
            entry.key, Map<String, dynamic>.from(entry.value as Map));
      } catch (_) {
        // Ignore one corrupt progress row.
      }
    }
    _dirtyHistory.clear();
    _dirtyProgress.clear();
    _dirtyDeletes.clear();
  }

  void mergeCloudState(
    List<dynamic> history,
    Map<String, dynamic> progress,
  ) {
    final merged = {for (final entry in _entries) entry.key: entry};
    for (final raw in history) {
      if (raw is! Map) continue;
      try {
        final incoming =
            HistoryEntry.fromCloudJson(Map<String, dynamic>.from(raw));
        if (incoming.sourceId.isEmpty || incoming.vodId.isEmpty) continue;
        if (_dirtyDeletes.contains(incoming.key)) continue;
        final current = merged[incoming.key];
        if (current == null || incoming.updatedAt >= current.updatedAt) {
          merged[incoming.key] = current != null &&
                  incoming.updatedAt == current.updatedAt &&
                  !_hasHistoryCover(incoming.item) &&
                  _hasHistoryCover(current.item)
              ? incoming.copyWith(item: current.item)
              : incoming;
        }
      } catch (_) {
        // Ignore one corrupt cloud record.
      }
    }
    _entries
      ..clear()
      ..addAll(merged.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)));
    if (_entries.length > max) _entries.removeRange(max, _entries.length);
    for (final entry in progress.entries) {
      if (entry.value is! Map) continue;
      if (_dirtyDeletes.any((deleted) {
        final base = deleted.replaceFirst('::', '_');
        return entry.key == base || entry.key.startsWith('${base}_');
      })) {
        continue;
      }
      try {
        final incoming = CloudPlaybackProgress.fromJson(
            entry.key, Map<String, dynamic>.from(entry.value as Map));
        final current = _cloudProgress[entry.key];
        if (current == null || incoming.updatedAt >= current.updatedAt) {
          _cloudProgress[entry.key] = incoming;
        }
      } catch (_) {
        // Ignore one corrupt progress row.
      }
    }
  }

  /// Insert or update the entry for [entry.key], moving it to the front.
  void put(HistoryEntry entry) {
    final key = entry.key;
    _entries.removeWhere((e) => e.key == key);
    final stamped =
        entry.copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch);
    _entries.insert(0, stamped);

    final evicted = <String>[];
    if (_entries.length > max) {
      for (final e in _entries.sublist(max)) {
        evicted.add(e.key);
      }
      _entries.removeRange(max, _entries.length);
    }

    // Best-effort persistence; the in-memory copy stays authoritative.
    final box = _box;
    if (!_cloudMode && box != null) {
      box.put(key, jsonEncode(stamped.toJson()));
      for (final k in evicted) {
        box.delete(k);
      }
      _localEntries = List<HistoryEntry>.from(_entries);
    } else if (!_cloudMode) {
      _localEntries = List<HistoryEntry>.from(_entries);
    }
    if (_cloudMode) {
      _dirtyHistory.add(key);
      final pKey = progressKey(stamped.sourceId, stamped.vodId,
          stamped.lineIndex, stamped.episodeIndex);
      _cloudProgress[pKey] = CloudPlaybackProgress(
        currentTime: stamped.positionMs / 1000,
        duration: stamped.durationMs / 1000,
        updatedAt: stamped.updatedAt,
        sourceId: stamped.sourceId,
        vodId: stamped.vodId,
        lineIndex: stamped.lineIndex,
        episodeIndex: stamped.episodeIndex,
      );
      _dirtyProgress.add(pKey);
      onChanged?.call();
    } else {
      onChanged?.call();
    }
  }

  /// Updates display metadata without moving the record or changing its
  /// playback timestamp/progress.
  void updateMetadata(HistoryEntry entry) {
    final index = _entries.indexWhere((value) => value.key == entry.key);
    if (index < 0) return;
    final current = _entries[index];
    final updated = entry.copyWith(updatedAt: current.updatedAt);
    _entries[index] = updated;
    final box = _box;
    if (!_cloudMode) {
      box?.put(updated.key, jsonEncode(updated.toJson()));
      _localEntries = List<HistoryEntry>.from(_entries);
      onChanged?.call();
    } else {
      _dirtyHistory.add(updated.key);
      onChanged?.call();
    }
  }

  /// Delete the record for a canonical resource key.
  /// Returns true when something was removed. Persistence is best-effort; the
  /// in-memory list stays authoritative.
  bool remove(String key) {
    final before = _entries.length;
    _entries.removeWhere((e) => e.key == key);
    if (_entries.length == before) return false;
    if (!_cloudMode) {
      _box?.delete(key);
      _localEntries = List<HistoryEntry>.from(_entries);
      onChanged?.call();
    }
    if (_cloudMode) {
      _dirtyDeletes.add(key);
      _dirtyHistory.remove(key);
      final base = key.replaceFirst('::', '_');
      _cloudProgress.removeWhere(
          (progress, _) => progress == base || progress.startsWith('${base}_'));
      _dirtyProgress.removeWhere(
          (progress) => progress == base || progress.startsWith('${base}_'));
      onChanged?.call();
    }
    return true;
  }

  CloudPlaybackProgress? progressFor(
    String sourceId,
    String vodId,
    int lineIndex,
    int episodeIndex,
  ) =>
      _cloudMode
          ? _cloudProgress[
              progressKey(sourceId, vodId, lineIndex, episodeIndex)]
          : null;

  List<HistoryEntry> pendingHistory({int limit = 15}) => [
        for (final key in _dirtyHistory)
          if (entryFor(key) case final entry?) entry,
      ].take(limit).toList();

  Map<String, CloudPlaybackProgress> pendingProgress({int limit = 15}) {
    final out = <String, CloudPlaybackProgress>{};
    for (final key in _dirtyProgress) {
      final value = _cloudProgress[key];
      if (value != null) out[key] = value;
      if (out.length >= limit) break;
    }
    return out;
  }

  List<String> get pendingDeletes => [
        for (final key in _dirtyDeletes)
          if (!_entries.any((entry) => entry.key == key)) key,
      ];

  bool get hasPendingChanges =>
      _dirtyHistory.isNotEmpty ||
      _dirtyProgress.isNotEmpty ||
      _dirtyDeletes.isNotEmpty;

  void acknowledge({
    Iterable<String> history = const [],
    Iterable<String> progress = const [],
    Iterable<String> deletes = const [],
  }) {
    _dirtyHistory.removeAll(history);
    _dirtyProgress.removeAll(progress);
    _dirtyDeletes.removeAll(deletes);
  }

  List<HistoryEntry> get importableSnapshot =>
      _entries.map((entry) => entry).toList();

  void importLocalEntries(List<HistoryEntry> local) {
    for (final entry in local) {
      if (entry.sourceId.isEmpty || entry.vodId.isEmpty) continue;
      final current = entryFor(entry.key);
      if (current == null || entry.updatedAt > current.updatedAt) {
        _entries.removeWhere((item) => item.key == entry.key);
        _entries.add(entry);
        _dirtyHistory.add(entry.key);
        final key = progressKey(
            entry.sourceId, entry.vodId, entry.lineIndex, entry.episodeIndex);
        _cloudProgress[key] = CloudPlaybackProgress(
          currentTime: entry.positionMs / 1000,
          duration: entry.durationMs / 1000,
          updatedAt: entry.updatedAt,
          sourceId: entry.sourceId,
          vodId: entry.vodId,
          lineIndex: entry.lineIndex,
          episodeIndex: entry.episodeIndex,
        );
        _dirtyProgress.add(key);
      }
    }
    _entries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (_entries.length > max) _entries.removeRange(max, _entries.length);
    onChanged?.call();
  }
}

bool _hasHistoryCover(VodItem item) =>
    item.posterUrl.isNotEmpty ||
    item.cardUrl.isNotEmpty ||
    item.bgUrl.isNotEmpty;
