import 'media.dart';

/// One watch-history record shared by all BearTV clients.
///
/// [item] is a display snapshot. [sourceId] + [vodId] form the stable CMS
/// resource identity used by cloud sync; clients own persistence and playback.
class HistoryEntry {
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

  final VodItem item;
  final String sourceId;
  final String sourceName;
  final String vodId;
  final int lineIndex;
  final int episodeIndex;
  final String episodeTitle;
  final String episodeUrl;
  final int positionMs;
  final int durationMs;

  /// Unix epoch milliseconds.
  final int updatedAt;
  final bool skipEnabled;
  final int introSec;
  final int endingSec;
  final double speed;

  /// Display identity. This is snapshot metadata rather than sync identity.
  String get mediaKey => item.key;

  /// Stable CMS identity shared with BearTv-Web and BearTv-Server.
  String? get resourceKey {
    final source = sourceId.trim();
    final id = vodId.trim();
    return source.isEmpty || id.isEmpty ? null : '$source::$id';
  }

  /// Resource key used by a CMS detail repository.
  String? get detailKey {
    final source = sourceId.trim();
    final id = vodId.trim();
    return source.isEmpty || id.isEmpty ? null : '$source:$id';
  }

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

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
        item: VodItem.fromJson(
          Map<String, dynamic>.from(json['item'] as Map),
        ),
        sourceId: (json['sourceId'] as String?) ?? '',
        sourceName: (json['sourceName'] as String?) ?? '',
        vodId: (json['vodId'] as String?) ?? '',
        lineIndex: (json['lineIndex'] as num?)?.toInt() ?? 0,
        episodeIndex: (json['episodeIndex'] as num?)?.toInt() ?? 0,
        episodeTitle: (json['episodeTitle'] as String?) ?? '',
        episodeUrl: (json['episodeUrl'] as String?) ?? '',
        positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
        skipEnabled: json['skipEnabled'] == true,
        introSec: (json['introSec'] as num?)?.toInt() ?? 0,
        endingSec: (json['endingSec'] as num?)?.toInt() ?? 0,
        speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
      );

  /// Canonical cloud shape. The display snapshot is retained so richer clients
  /// can restore cards without changing the server contract.
  Map<String, dynamic> toCloudJson({
    String client = 'android-tv',
  }) =>
      {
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
        'client': client,
      };

  factory HistoryEntry.fromCloudJson(Map<String, dynamic> json) {
    final sourceId = (json['sourceId'] as String?)?.trim() ?? '';
    final vodId = '${json['id'] ?? ''}'.trim();
    final title = (json['title'] as String?)?.trim() ?? '';
    final cover = (json['cover'] as String?)?.trim() ??
        (json['url'] as String?)?.trim() ??
        '';
    VodItem? display;
    final rawItem = json['item'];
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
      genre: (json['sourceName'] as String?) ?? '',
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
    final currentTime = (json['currentTime'] as num?)?.toDouble() ?? 0;
    final duration = (json['duration'] as num?)?.toDouble() ?? 0;
    return HistoryEntry(
      item: display,
      sourceId: sourceId,
      sourceName: (json['sourceName'] as String?) ?? '',
      vodId: vodId,
      lineIndex: (json['lineIndex'] as num?)?.toInt() ?? 0,
      episodeIndex: (json['episodeIndex'] as num?)?.toInt() ?? 0,
      episodeTitle: (json['episodeTitle'] as String?) ?? '',
      episodeUrl: (json['url'] as String?) ?? '',
      positionMs: (currentTime * 1000).round(),
      durationMs: (duration * 1000).round(),
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      skipEnabled: json['skipEnabled'] == true,
      introSec: (json['introSec'] as num?)?.toInt() ?? 0,
      endingSec: (json['endingSec'] as num?)?.toInt() ?? 0,
      speed: (json['speed'] as num?)?.toDouble() ?? 1,
    );
  }
}

class CloudPlaybackProgress {
  const CloudPlaybackProgress({
    required this.currentTime,
    required this.duration,
    required this.updatedAt,
    required this.sourceId,
    required this.vodId,
    required this.lineIndex,
    required this.episodeIndex,
  });

  final double currentTime;
  final double duration;
  final int updatedAt;
  final String sourceId;
  final String vodId;
  final int lineIndex;
  final int episodeIndex;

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
    Map<String, dynamic> json,
  ) {
    final fallback = _parseProgressKey(key);
    return CloudPlaybackProgress(
      currentTime: (json['currentTime'] as num?)?.toDouble() ?? 0,
      duration: (json['duration'] as num?)?.toDouble() ?? 0,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      sourceId: (json['sourceId'] as String?) ?? fallback.$1,
      vodId: (json['id'] as String?)?.trim() ?? fallback.$2,
      lineIndex: (json['lineIndex'] as num?)?.toInt() ?? fallback.$3,
      episodeIndex: (json['episodeIndex'] as num?)?.toInt() ?? fallback.$4,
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
