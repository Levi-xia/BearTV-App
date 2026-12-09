class WatchRoomContent {
  const WatchRoomContent({
    required this.sourceId,
    required this.sourceName,
    required this.detailId,
    required this.title,
    required this.episodeLabel,
    required this.lineIndex,
    required this.episodeIndex,
  });

  final String sourceId;
  final String sourceName;
  final String detailId;
  final String title;
  final String episodeLabel;
  final int lineIndex;
  final int episodeIndex;

  Map<String, dynamic> toJson() => {
        'sourceId': sourceId,
        'sourceName': sourceName,
        'detailId': detailId,
        'title': title,
        'episodeLabel': episodeLabel,
        'lineIndex': lineIndex,
        'episodeIndex': episodeIndex,
      };

  factory WatchRoomContent.fromJson(Map<String, dynamic> json) =>
      WatchRoomContent(
        sourceId: '${json['sourceId'] ?? ''}',
        sourceName: '${json['sourceName'] ?? ''}',
        detailId: '${json['detailId'] ?? ''}',
        title: '${json['title'] ?? ''}',
        episodeLabel: '${json['episodeLabel'] ?? ''}',
        lineIndex: (json['lineIndex'] as num?)?.toInt() ?? 0,
        episodeIndex: (json['episodeIndex'] as num?)?.toInt() ?? 0,
      );

  @override
  bool operator ==(Object other) =>
      other is WatchRoomContent &&
      other.sourceId == sourceId &&
      other.detailId == detailId &&
      other.lineIndex == lineIndex &&
      other.episodeIndex == episodeIndex;

  @override
  int get hashCode => Object.hash(sourceId, detailId, lineIndex, episodeIndex);
}

class WatchRoomPlayback {
  const WatchRoomPlayback({
    required this.playing,
    required this.positionSeconds,
    required this.playbackRate,
    required this.effectiveAt,
  });

  final bool playing;
  final double positionSeconds;
  final double playbackRate;
  final int effectiveAt;

  String get state => playing ? 'playing' : 'paused';

  Map<String, dynamic> toJson() => {
        'state': state,
        'position': positionSeconds,
        'playbackRate': playbackRate,
      };

  factory WatchRoomPlayback.fromJson(Map<String, dynamic> json) =>
      WatchRoomPlayback(
        playing: json['state'] == 'playing',
        positionSeconds: ((json['position'] as num?)?.toDouble() ?? 0)
            .clamp(0, double.infinity)
            .toDouble(),
        playbackRate: ((json['playbackRate'] as num?)?.toDouble() ?? 1)
            .clamp(.25, 4)
            .toDouble(),
        effectiveAt: (json['effectiveAt'] as num?)?.toInt() ?? 0,
      );
}

class WatchRoomMember {
  const WatchRoomMember({
    required this.id,
    required this.name,
    this.lastSeenAt = 0,
  });

  final String id;
  final String name;
  final int lastSeenAt;

  factory WatchRoomMember.fromJson(Map<String, dynamic> json) =>
      WatchRoomMember(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        lastSeenAt: (json['lastSeenAt'] as num?)?.toInt() ?? 0,
      );
}

class WatchRoomState {
  const WatchRoomState({
    required this.roomId,
    required this.content,
    required this.playback,
    required this.leaderMemberId,
    required this.members,
    required this.memberProfiles,
    required this.stateVersion,
    required this.expiresAt,
    required this.memberId,
    required this.serverAt,
    this.status = 'active',
  });

  final String roomId;
  final WatchRoomContent content;
  final WatchRoomPlayback playback;
  final String leaderMemberId;
  final List<String> members;
  final List<WatchRoomMember> memberProfiles;
  final int stateVersion;
  final int expiresAt;
  final String memberId;
  final int serverAt;
  final String status;

  bool get isLeader => memberId.isNotEmpty && memberId == leaderMemberId;

  factory WatchRoomState.fromJson(Map<String, dynamic> json) {
    final rawProfiles = json['memberProfiles'];
    final profiles = rawProfiles is List
        ? rawProfiles
            .whereType<Map>()
            .map((item) =>
                WatchRoomMember.fromJson(Map<String, dynamic>.from(item)))
            .toList(growable: false)
        : const <WatchRoomMember>[];
    final rawMembers = json['members'];
    final members = rawMembers is List
        ? rawMembers
            .map((item) => '$item')
            .where((id) => id.isNotEmpty)
            .toList()
        : [for (final member in profiles) member.id];
    final rawContent = json['content'];
    final rawPlayback = json['playback'];
    if (rawContent is! Map || rawPlayback is! Map) {
      throw const FormatException('房间状态缺少播放内容');
    }
    return WatchRoomState(
      roomId: '${json['roomId'] ?? ''}',
      content: WatchRoomContent.fromJson(
        Map<String, dynamic>.from(rawContent),
      ),
      playback: WatchRoomPlayback.fromJson(
        Map<String, dynamic>.from(rawPlayback),
      ),
      leaderMemberId: '${json['leaderMemberId'] ?? ''}',
      members: members,
      memberProfiles: profiles,
      stateVersion: (json['stateVersion'] as num?)?.toInt() ?? 0,
      expiresAt: (json['expiresAt'] as num?)?.toInt() ?? 0,
      memberId: '${json['memberId'] ?? ''}',
      serverAt: (json['serverAt'] as num?)?.toInt() ?? 0,
      status: '${json['status'] ?? 'active'}',
    );
  }
}

class WatchRoomTicket {
  const WatchRoomTicket({
    required this.ticket,
    required this.ticketExpiresAt,
  });

  final String ticket;
  final int ticketExpiresAt;

  factory WatchRoomTicket.fromJson(Map<String, dynamic> json) =>
      WatchRoomTicket(
        ticket: '${json['ticket'] ?? ''}',
        ticketExpiresAt: (json['ticketExpiresAt'] as num?)?.toInt() ?? 0,
      );
}

class WatchRoomEntry {
  const WatchRoomEntry({
    required this.roomId,
    required this.inviteToken,
    required this.ticket,
    required this.memberId,
    this.content,
  });

  final String roomId;
  final String inviteToken;
  final WatchRoomTicket ticket;
  final String memberId;
  final WatchRoomContent? content;

  factory WatchRoomEntry.fromJson(Map<String, dynamic> json) {
    final rawContent = json['content'];
    return WatchRoomEntry(
      roomId: '${json['roomId'] ?? ''}',
      inviteToken: '${json['inviteToken'] ?? ''}',
      ticket: WatchRoomTicket.fromJson(json),
      memberId: '${json['memberId'] ?? ''}',
      content: rawContent is Map
          ? WatchRoomContent.fromJson(Map<String, dynamic>.from(rawContent))
          : null,
    );
  }
}

class WatchRoomChatMessage {
  const WatchRoomChatMessage({
    required this.kind,
    required this.text,
    required this.createdAt,
    this.memberId = '',
    this.name = '',
  });

  final String kind;
  final String text;
  final int createdAt;
  final String memberId;
  final String name;

  bool get isSystem => kind == 'system';

  factory WatchRoomChatMessage.fromJson(Map<String, dynamic> json) =>
      WatchRoomChatMessage(
        kind: '${json['kind'] ?? 'chat'}',
        text: '${json['text'] ?? ''}',
        createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
        memberId: '${json['memberId'] ?? ''}',
        name: '${json['name'] ?? ''}',
      );
}

class WatchRoomCapabilities {
  const WatchRoomCapabilities({
    required this.enabled,
    required this.protocolVersion,
    required this.maxMembers,
    required this.ttlSeconds,
  });

  final bool enabled;
  final int protocolVersion;
  final int maxMembers;
  final int ttlSeconds;
}
