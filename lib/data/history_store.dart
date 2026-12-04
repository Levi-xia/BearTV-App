import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

import 'models.dart';

/// One watch-history record. Its persisted identity is the exact CMS resource
/// (`sourceId::vodId`), matching BearTV's cloud history key. [item] remains the
/// display snapshot and its [VodItem.key] is retained as metadata for TMDB
/// cards; playback never depends on that TMDB key.
///
/// Holds both the display item (for the rail) and the last CMS playback
/// reference (source/episode/position) so re-entering a title can resume the
/// same resource at the same spot.
class HistoryEntry {
  final VodItem item;
  final String sourceId;
  final String sourceName;
  final String vodId;
  final int lineIndex;
  final int episodeIndex;

  /// Identity of the episode itself (not just its index) so a cached download
  /// can be matched after a line/episode reorder. Old records read as empty.
  final String episodeTitle;
  final String episodeUrl;

  final int positionMs;
  final int durationMs;
  final int updatedAt; // epoch ms
  final bool skipEnabled;
  final int introSec;
  final int endingSec;
  final double speed;

  const HistoryEntry({
    required this.item,
    this.sourceId = '',
    this.sourceName = '',
    this.vodId = '',
    this.lineIndex = 0,
    this.episodeIndex = 0,
    this.episodeTitle = '',
    this.episodeUrl = '',
    this.positionMs = 0,
    this.durationMs = 0,
    this.updatedAt = 0,
    this.skipEnabled = false,
    this.introSec = 0,
    this.endingSec = 0,
    this.speed = 1.0,
  });

  /// TMDB/display identity. This is metadata; [key] drives history persistence.
  String get mediaKey => item.key;

  /// Stable CMS resource identity shared with BearTV's cloud history.
  String? get resourceKey {
    final source = sourceId.trim();
    final id = vodId.trim();
    return source.isEmpty || id.isEmpty ? null : '$source::$id';
  }

  /// The backend/detail key used while resolving the current resource.
  String? get detailKey {
    final source = sourceId.trim();
    final id = vodId.trim();
    return source.isEmpty || id.isEmpty ? null : '$source:$id';
  }

  /// Canonical history key. Legacy records without a resolved resource fall
  /// back to the display key until they are played once and gain a resource.
  String get key => resourceKey ?? mediaKey;

  HistoryEntry copyWith({
    VodItem? item,
    String? sourceId,
    String? sourceName,
    String? vodId,
    int? lineIndex,
    int? episodeIndex,
    String? episodeTitle,
    String? episodeUrl,
    int? positionMs,
    int? durationMs,
    int? updatedAt,
    bool? skipEnabled,
    int? introSec,
    int? endingSec,
    double? speed,
  }) =>
      HistoryEntry(
        item: item ?? this.item,
        sourceId: sourceId ?? this.sourceId,
        sourceName: sourceName ?? this.sourceName,
        vodId: vodId ?? this.vodId,
        lineIndex: lineIndex ?? this.lineIndex,
        episodeIndex: episodeIndex ?? this.episodeIndex,
        episodeTitle: episodeTitle ?? this.episodeTitle,
        episodeUrl: episodeUrl ?? this.episodeUrl,
        positionMs: positionMs ?? this.positionMs,
        durationMs: durationMs ?? this.durationMs,
        updatedAt: updatedAt ?? this.updatedAt,
        skipEnabled: skipEnabled ?? this.skipEnabled,
        introSec: introSec ?? this.introSec,
        endingSec: endingSec ?? this.endingSec,
        speed: speed ?? this.speed,
      );

  Map<String, dynamic> toJson() => {
        'item': item.toJson(),
        'mediaKey': mediaKey,
        'sourceId': sourceId,
        'sourceName': sourceName,
        'vodId': vodId,
        'lineIndex': lineIndex,
        'episodeIndex': episodeIndex,
        'episodeTitle': episodeTitle,
        'episodeUrl': episodeUrl,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'updatedAt': updatedAt,
        'skipEnabled': skipEnabled,
        'introSec': introSec,
        'endingSec': endingSec,
        'speed': speed,
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
        item: VodItem.fromJson(j['item'] as Map<String, dynamic>),
        sourceId: (j['sourceId'] as String?) ?? '',
        sourceName: (j['sourceName'] as String?) ?? '',
        vodId: (j['vodId'] as String?) ?? '',
        lineIndex: (j['lineIndex'] as int?) ?? 0,
        episodeIndex: (j['episodeIndex'] as int?) ?? 0,
        episodeTitle: (j['episodeTitle'] as String?) ?? '',
        episodeUrl: (j['episodeUrl'] as String?) ?? '',
        positionMs: (j['positionMs'] as int?) ?? 0,
        durationMs: (j['durationMs'] as int?) ?? 0,
        updatedAt: (j['updatedAt'] as int?) ?? 0,
        skipEnabled: (j['skipEnabled'] as bool?) ?? false,
        introSec: (j['introSec'] as int?) ?? 0,
        endingSec: (j['endingSec'] as int?) ?? 0,
        speed: (j['speed'] as num?)?.toDouble() ?? 1.0,
      );

  /// Canonical cloud shape shared with BearTv-Web. The extra [item] snapshot
  /// lets TV restore its richer display card while Web ignores the field.
  Map<String, dynamic> toCloudJson() => {
        'id': vodId,
        'sourceId': sourceId,
        'sourceName': sourceName,
        'title': item.title,
        'cover': item.cardUrl.isNotEmpty ? item.cardUrl : item.posterUrl,
        'lineIndex': lineIndex,
        'episodeIndex': episodeIndex,
        'episodeTitle': episodeTitle,
        'url': episodeUrl,
        'currentTime': positionMs / 1000,
        'duration': durationMs / 1000,
        'updatedAt': updatedAt,
        'item': item.toJson(),
        'skipEnabled': skipEnabled,
        'introSec': introSec,
        'endingSec': endingSec,
        'speed': speed,
        'client': 'android-tv',
      };

  factory HistoryEntry.fromCloudJson(Map<String, dynamic> j) {
    final sourceId = (j['sourceId'] as String?)?.trim() ?? '';
    final vodId = '${j['id'] ?? ''}'.trim();
    final title = (j['title'] as String?)?.trim() ?? '';
    final cover =
        (j['cover'] as String?)?.trim() ?? (j['url'] as String?)?.trim() ?? '';
    VodItem? display;
    final rawItem = j['item'];
    if (rawItem is Map) {
      try {
        display = VodItem.fromJson(Map<String, dynamic>.from(rawItem));
      } catch (_) {
        display = null;
      }
    }
    display ??= VodItem(
      id: int.tryParse(vodId) ?? vodId.hashCode,
      mediaType: 'cms:$sourceId',
      title: title,
      en: '',
      genre: (j['sourceName'] as String?) ?? '',
      desc: '',
      year: 0,
      score: '—',
      ep: 0,
      hd: 'HD',
      neu: false,
      bgUrl: cover,
      cardUrl: cover,
      posterUrl: cover,
    );
    final currentTime = (j['currentTime'] as num?)?.toDouble() ?? 0;
    final duration = (j['duration'] as num?)?.toDouble() ?? 0;
    return HistoryEntry(
      item: display,
      sourceId: sourceId,
      sourceName: (j['sourceName'] as String?) ?? '',
      vodId: vodId,
      lineIndex: (j['lineIndex'] as num?)?.toInt() ?? 0,
      episodeIndex: (j['episodeIndex'] as num?)?.toInt() ?? 0,
      episodeTitle: (j['episodeTitle'] as String?) ?? '',
      episodeUrl: (j['url'] as String?) ?? '',
      positionMs: (currentTime * 1000).round(),
      durationMs: (duration * 1000).round(),
      updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
      skipEnabled: j['skipEnabled'] == true,
      introSec: (j['introSec'] as num?)?.toInt() ?? 0,
      endingSec: (j['endingSec'] as num?)?.toInt() ?? 0,
      speed: (j['speed'] as num?)?.toDouble() ?? 1,
    );
  }
}

class CloudPlaybackProgress {
  final double currentTime;
  final double duration;
  final int updatedAt;
  final String sourceId;
  final String vodId;
  final int lineIndex;
  final int episodeIndex;

  const CloudPlaybackProgress({
    required this.currentTime,
    required this.duration,
    required this.updatedAt,
    required this.sourceId,
    required this.vodId,
    required this.lineIndex,
    required this.episodeIndex,
  });

  int get positionMs => (currentTime * 1000).round();

  Map<String, dynamic> toJson() => {
        'currentTime': currentTime,
        'duration': duration,
        'updatedAt': updatedAt,
        'sourceId': sourceId,
        'id': vodId,
        'lineIndex': lineIndex,
        'episodeIndex': episodeIndex,
      };

  factory CloudPlaybackProgress.fromJson(
    String key,
    Map<String, dynamic> j,
  ) {
    final fallback = _parseProgressKey(key);
    return CloudPlaybackProgress(
      currentTime: (j['currentTime'] as num?)?.toDouble() ?? 0,
      duration: (j['duration'] as num?)?.toDouble() ?? 0,
      updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
      sourceId: (j['sourceId'] as String?) ?? fallback.$1,
      vodId: (j['id'] as String?)?.trim() ?? fallback.$2,
      lineIndex: (j['lineIndex'] as num?)?.toInt() ?? fallback.$3,
      episodeIndex: (j['episodeIndex'] as num?)?.toInt() ?? fallback.$4,
    );
  }
}

(String, String, int, int) _parseProgressKey(String key) {
  final parts = key.split('_');
  if (parts.length < 4) return ('', '', 0, 0);
  final episode = int.tryParse(parts.last) ?? 0;
  final line = int.tryParse(parts[parts.length - 2]) ?? 0;
  return (
    parts.first,
    parts.sublist(1, parts.length - 2).join('_'),
    line,
    episode,
  );
}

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
          merged[incoming.key] = incoming;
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
