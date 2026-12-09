class WatchRoomInvite {
  const WatchRoomInvite({
    required this.roomId,
    required this.inviteToken,
  });

  final String roomId;
  final String inviteToken;
}

WatchRoomInvite parseWatchRoomInvite(String raw) {
  final text = raw.trim();
  if (text.isEmpty) throw const FormatException('请输入邀请链接');

  final direct = RegExp(
    r'^([a-f0-9]{32})(?:#([A-Za-z0-9_-]{8,}))?$',
    caseSensitive: false,
  ).firstMatch(text);
  if (direct != null) {
    final token = direct.group(2) ?? '';
    if (token.isEmpty) throw const FormatException('邀请链接缺少邀请令牌');
    return WatchRoomInvite(
      roomId: direct.group(1)!.toLowerCase(),
      inviteToken: token,
    );
  }

  final uri = Uri.tryParse(text);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    throw const FormatException('邀请链接格式不正确');
  }
  final match = RegExp(r'/watch-room/([a-f0-9]{32})/?$', caseSensitive: false)
      .firstMatch(uri.path);
  if (match == null) throw const FormatException('邀请链接中缺少房间 ID');
  final fragment =
      uri.fragment.startsWith('#') ? uri.fragment.substring(1) : uri.fragment;
  final token =
      fragment.isNotEmpty ? fragment : (uri.queryParameters['invite'] ?? '');
  if (token.isEmpty) throw const FormatException('邀请链接缺少邀请令牌');
  return WatchRoomInvite(
    roomId: match.group(1)!.toLowerCase(),
    inviteToken: token,
  );
}

String buildWatchRoomInviteLink({
  required String publicWebUrl,
  required String roomId,
  required String inviteToken,
}) {
  final uri = Uri.tryParse(publicWebUrl.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty) {
    return '';
  }
  return '${uri.origin}/watch-room/$roomId#$inviteToken';
}
