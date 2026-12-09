import 'dart:async';
import 'dart:convert';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'secure_session_store.dart';

class DanmakuSource {
  const DanmakuSource({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.token,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String token;

  String get label => name.trim().isEmpty ? baseUrl : name.trim();
  String get apiRoot =>
      '${baseUrl.trim().replaceAll(RegExp(r'/+$'), '')}/${token.trim()}/api/v2';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'token': token,
      };

  factory DanmakuSource.fromJson(Map<String, dynamic> json) => DanmakuSource(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        baseUrl: '${json['baseUrl'] ?? ''}',
        token: '${json['token'] ?? ''}',
      );
}

class MobileBuildConfig {
  const MobileBuildConfig({
    this.tmdbApiKey = '',
    this.tmdbProxyBase = '',
    this.accountApiUrl = '',
    this.publicWebUrl = '',
    this.cmsSitesJson = '',
    this.defaultSelectedIdsJson = '',
    this.danmakuBaseUrl = '',
    this.danmakuToken = '',
    this.danmakuName = '',
  });

  static const fromEnvironment = MobileBuildConfig(
    tmdbApiKey: String.fromEnvironment('TMDB_API_KEY'),
    tmdbProxyBase: String.fromEnvironment('TMDB_PROXY_BASE'),
    accountApiUrl: String.fromEnvironment('BEARTV_API_URL'),
    publicWebUrl: String.fromEnvironment('PUBLIC_WEB_URL'),
    cmsSitesJson: String.fromEnvironment('CMS_SITES_JSON'),
    defaultSelectedIdsJson: String.fromEnvironment('DEFAULT_SELECTED_JSON'),
    danmakuBaseUrl: String.fromEnvironment('DANMAKU_BASE_URL'),
    danmakuToken: String.fromEnvironment('DANMAKU_TOKEN'),
    danmakuName: String.fromEnvironment('DANMAKU_NAME'),
  );

  final String tmdbApiKey;
  final String tmdbProxyBase;
  final String accountApiUrl;
  final String publicWebUrl;
  final String cmsSitesJson;
  final String defaultSelectedIdsJson;
  final String danmakuBaseUrl;
  final String danmakuToken;
  final String danmakuName;
}

/// Mobile-local settings. Storage keys intentionally match TV where the value
/// shape is shared, while cloud/player implementation remains mobile-specific.
class MobileSettingsStore {
  MobileSettingsStore({
    SharedPreferences? preferences,
    SecureSessionStore? secureSessionStore,
    this.buildConfig = MobileBuildConfig.fromEnvironment,
  })  : _override = preferences,
        _secureSession = secureSessionStore ?? SecureSessionStore();

  static const _kApiKey = 'tmdbApiKey';
  static const _kProxyEnabled = 'tmdbProxyEnabled';
  static const _kProxyBase = 'tmdbProxyBase';
  static const _kCmsSites = 'cmsSites';
  static const _kSelectedIds = 'selectedSourceIds';
  static const _kSearchHistory = 'searchHistory';
  static const _kAccountApiUrl = 'accountApiUrl';
  static const _kPublicWebUrl = 'publicWebUrl';
  static const _kAccountToken = 'accountSessionToken';
  static const _kAccountExpiresAt = 'accountSessionExpiresAt';
  static const _kAccountSessionId = 'accountSessionId';
  static const _kAccountSessionBackend = 'accountSessionBackend';
  static const _kAccountUserId = 'accountUserId';
  static const _kAccountUsername = 'accountUsername';
  static const _kDanmakuSources = 'mobileDanmakuSources';
  static const _kDanmakuEnabled = 'mobileDanmakuEnabled';
  static const _kDanmakuFontSize = 'mobileDanmakuFontSize';
  static const _kDanmakuOpacity = 'mobileDanmakuOpacity';
  static const _kDanmakuArea = 'mobileDanmakuArea';
  static const _kDanmakuScrollSeconds = 'mobileDanmakuScrollSeconds';
  static const _kDanmakuDefaultSourceId = 'mobileDanmakuDefaultSourceId';

  final MobileBuildConfig buildConfig;
  final SharedPreferences? _override;
  final SecureSessionStore _secureSession;
  SharedPreferences? _prefs;
  String? _sessionToken;

  Future<void> init() async {
    _prefs = _override ?? await SharedPreferences.getInstance();
    _sessionToken = await _secureSession.read(_p);
    if (_sessionToken!.isEmpty) {
      _sessionToken = _p.getString(_kAccountToken) ?? '';
      if (_sessionToken!.isNotEmpty) {
        await _secureSession.write(_p, _sessionToken!);
        await _p.remove(_kAccountToken);
      }
    }
    await _seedOnce(_kApiKey, buildConfig.tmdbApiKey.trim());
    await _seedOnce(_kProxyBase, buildConfig.tmdbProxyBase.trim());
    await _seedOnce(_kAccountApiUrl, buildConfig.accountApiUrl.trim());
    await _seedOnce(_kPublicWebUrl, buildConfig.publicWebUrl.trim());

    final buildCms = buildConfig.cmsSitesJson.trim();
    if (buildCms.isNotEmpty && !_p.containsKey(_kCmsSites)) {
      try {
        final decoded = jsonDecode(buildCms);
        if (decoded is List) {
          final sites = _parseSites(decoded);
          await _p.setString(
            _kCmsSites,
            jsonEncode([for (final site in sites) site.toJson()]),
          );
          if (!_p.containsKey(_kSelectedIds)) {
            final rawSelected = buildConfig.defaultSelectedIdsJson.trim();
            List<String> selected = const [];
            if (rawSelected.isNotEmpty) {
              final decodedSelected = jsonDecode(rawSelected);
              if (decodedSelected is List) {
                selected = decodedSelected.map((e) => '$e').toList();
              }
            }
            final valid = {for (final site in sites) site.id};
            final requested = selected.where(valid.contains).toList();
            await setSelectedSourceIds(
              requested.isEmpty
                  ? [for (final site in sites) site.id]
                  : requested,
            );
          }
        }
      } on FormatException {
        // Invalid embedded seed leaves the user's saved sources untouched.
      }
    }
    if (!_p.containsKey(_kDanmakuSources) &&
        buildConfig.danmakuBaseUrl.trim().isNotEmpty &&
        buildConfig.danmakuToken.trim().isNotEmpty) {
      await setDanmakuSources([
        DanmakuSource(
          id: 'mobile_danmaku_default',
          name: buildConfig.danmakuName.trim().isEmpty
              ? '默认弹幕源'
              : buildConfig.danmakuName.trim(),
          baseUrl: buildConfig.danmakuBaseUrl.trim(),
          token: buildConfig.danmakuToken.trim(),
        ),
      ]);
    }
  }

  SharedPreferences get _p {
    final value = _prefs;
    if (value == null) {
      throw StateError('MobileSettingsStore.init() not called');
    }
    return value;
  }

  Future<void> _seedOnce(String key, String value) async {
    if (value.isNotEmpty && !_p.containsKey(key)) {
      await _p.setString(key, value);
    }
  }

  String get tmdbApiKey => _p.getString(_kApiKey)?.trim() ?? '';
  Future<void> setTmdbApiKey(String value) =>
      _p.setString(_kApiKey, value.trim());

  bool get proxyEnabled => _p.getBool(_kProxyEnabled) ?? true;
  Future<void> setProxyEnabled(bool value) => _p.setBool(_kProxyEnabled, value);

  String get proxyBase => _p.getString(_kProxyBase)?.trim() ?? '';
  Future<void> setProxyBase(String value) =>
      _p.setString(_kProxyBase, value.trim());

  String get tmdbApiBase {
    final proxy = proxyBase.replaceAll(RegExp(r'/+$'), '');
    return proxyEnabled && proxy.isNotEmpty ? '$proxy/3' : defaultTmdbApiBase;
  }

  String get tmdbImageBase {
    final proxy = proxyBase.replaceAll(RegExp(r'/+$'), '');
    return proxyEnabled && proxy.isNotEmpty
        ? '$proxy/t/p'
        : defaultTmdbImageBase;
  }

  List<String> get searchHistory {
    final raw = _p.getString(_kSearchHistory);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List
          ? decoded.map((e) => '$e').where((e) => e.trim().isNotEmpty).toList()
          : const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> setSearchHistory(List<String> values) =>
      _p.setString(_kSearchHistory, jsonEncode(values.take(20).toList()));

  List<CmsSite> get cmsSites {
    final raw = _p.getString(_kCmsSites);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return _parseSites(decoded);
    } catch (_) {
      return const [];
    }
  }

  Future<void> setCmsSites(List<CmsSite> sites) async {
    await _p.setString(
      _kCmsSites,
      jsonEncode([for (final site in sites) site.toJson()]),
    );
    final valid = {for (final site in sites) site.id};
    await setSelectedSourceIds(
      selectedSourceIds.where(valid.contains).toList(),
    );
  }

  List<String> get selectedSourceIds {
    final raw = _p.getString(_kSelectedIds);
    if (raw == null) return [for (final site in cmsSites) site.id];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.map((e) => '$e').toSet().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> setSelectedSourceIds(List<String> ids) =>
      _p.setString(_kSelectedIds, jsonEncode(ids.toSet().toList()));

  List<CmsSite> get enabledCmsSites {
    final ids = selectedSourceIds.toSet();
    return cmsSites.where((site) => ids.contains(site.id)).toList();
  }

  String get accountApiUrl {
    final raw = _p.getString(_kAccountApiUrl)?.trim() ?? '';
    if (raw.isEmpty) return '';
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty) {
      return raw;
    }
    return uri.origin;
  }

  Future<void> setAccountApiUrl(String value) =>
      _p.setString(_kAccountApiUrl, value.trim());

  String get publicWebUrl {
    final raw = _p.getString(_kPublicWebUrl)?.trim() ?? '';
    if (raw.isEmpty) return '';
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty) {
      return raw;
    }
    return uri.origin;
  }

  Future<void> setPublicWebUrl(String value) async {
    final raw = value.trim();
    if (raw.isEmpty) {
      await _p.setString(_kPublicWebUrl, '');
      return;
    }
    await _p.setString(_kPublicWebUrl, normalizeCloudApiUrl(raw));
  }

  String get accountSessionToken => _sessionToken?.trim() ?? '';
  int get accountSessionExpiresAt =>
      int.tryParse(_p.getString(_kAccountExpiresAt) ?? '') ?? 0;
  String get accountSessionId => _p.getString(_kAccountSessionId) ?? '';
  String get accountSessionBackend =>
      _p.getString(_kAccountSessionBackend) ?? '';
  String get accountUserId => _p.getString(_kAccountUserId) ?? '';
  String get accountUsername => _p.getString(_kAccountUsername) ?? '';

  Future<void> saveAccountSession({
    required String token,
    required int expiresAt,
    required String sessionId,
    required String backend,
    required String userId,
    required String username,
  }) async {
    await _secureSession.write(_p, token);
    _sessionToken = token;
    await _p.setString(_kAccountExpiresAt, '$expiresAt');
    await _p.setString(_kAccountSessionId, sessionId);
    await _p.setString(_kAccountSessionBackend, backend);
    await _p.setString(_kAccountUserId, userId);
    await _p.setString(_kAccountUsername, username);
  }

  Future<void> clearAccountSession() async {
    for (final key in [
      _kAccountExpiresAt,
      _kAccountSessionId,
      _kAccountSessionBackend,
      _kAccountUserId,
      _kAccountUsername,
    ]) {
      await _p.remove(key);
    }
    await _secureSession.delete(_p);
    _sessionToken = '';
  }

  List<DanmakuSource> get danmakuSources {
    final raw = _p.getString(_kDanmakuSources);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List
          ? decoded
              .whereType<Map>()
              .map(
                (row) => DanmakuSource.fromJson(Map<String, dynamic>.from(row)),
              )
              .where(
                (source) =>
                    source.baseUrl.trim().isNotEmpty &&
                    source.token.trim().isNotEmpty,
              )
              .toList()
          : const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> setDanmakuSources(List<DanmakuSource> sources) async {
    await _p.setString(
      _kDanmakuSources,
      jsonEncode([for (final source in sources) source.toJson()]),
    );
    final ids = {for (final source in sources) source.id};
    final selected = _p.getString(_kDanmakuDefaultSourceId);
    if (!ids.contains(selected)) {
      if (sources.isEmpty) {
        await _p.remove(_kDanmakuDefaultSourceId);
      } else {
        await _p.setString(_kDanmakuDefaultSourceId, sources.first.id);
      }
    }
  }

  String get danmakuDefaultSourceId {
    final sources = danmakuSources;
    if (sources.isEmpty) return '';
    final selected = _p.getString(_kDanmakuDefaultSourceId)?.trim() ?? '';
    return sources.any((source) => source.id == selected)
        ? selected
        : sources.first.id;
  }

  Future<void> setDanmakuDefaultSourceId(String id) async {
    final sources = danmakuSources;
    if (sources.any((source) => source.id == id)) {
      await _p.setString(_kDanmakuDefaultSourceId, id);
    } else if (sources.isEmpty) {
      await _p.remove(_kDanmakuDefaultSourceId);
    } else {
      await _p.setString(_kDanmakuDefaultSourceId, sources.first.id);
    }
  }

  bool get danmakuEnabled => _p.getBool(_kDanmakuEnabled) ?? true;
  Future<void> setDanmakuEnabled(bool value) =>
      _p.setBool(_kDanmakuEnabled, value);

  double get danmakuFontSize =>
      (_p.getDouble(_kDanmakuFontSize) ?? 18).clamp(12, 32).toDouble();
  Future<void> setDanmakuFontSize(double value) =>
      _p.setDouble(_kDanmakuFontSize, value.clamp(12, 32).toDouble());

  double get danmakuOpacity =>
      (_p.getDouble(_kDanmakuOpacity) ?? 1).clamp(0.2, 1).toDouble();
  Future<void> setDanmakuOpacity(double value) =>
      _p.setDouble(_kDanmakuOpacity, value.clamp(0.2, 1).toDouble());

  double get danmakuArea =>
      (_p.getDouble(_kDanmakuArea) ?? 0.3).clamp(0.25, 1).toDouble();
  Future<void> setDanmakuArea(double value) =>
      _p.setDouble(_kDanmakuArea, value.clamp(0.25, 1).toDouble());

  double get danmakuScrollSeconds =>
      (_p.getDouble(_kDanmakuScrollSeconds) ?? 12).clamp(6, 15).toDouble();
  Future<void> setDanmakuScrollSeconds(double value) =>
      _p.setDouble(_kDanmakuScrollSeconds, value.clamp(6, 15).toDouble());

  Future<int> importConfig(String rawUrl, {http.Client? client}) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('请输入 http/https 开头的导入地址');
    }
    final owned = client == null;
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient.get(uri, headers: const {
        'Accept': 'application/json'
      }).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw FormatException('导入失败：服务器返回 ${response.statusCode}');
      }
      final outer = jsonDecode(utf8.decode(response.bodyBytes));
      if (outer is! List || outer.length != 1 || outer.first is! String) {
        throw const FormatException('导入内容格式错误');
      }
      final encoded = (outer.first as String)
          .replaceAll(RegExp(r'\s+'), '')
          .replaceAll('-', '+')
          .replaceAll('_', '/');
      final decoded = jsonDecode(
        utf8.decode(base64.decode(base64.normalize(encoded))),
      );
      if (decoded is! Map) throw const FormatException('导入内容格式错误');
      return await applyConfig(Map<String, dynamic>.from(decoded));
    } finally {
      if (owned) httpClient.close();
    }
  }

  Future<int> applyConfig(Map<String, dynamic> data) async {
    String? text(String key) {
      final value = data[key];
      if (value is! String || value.trim().isEmpty) return null;
      return value.trim();
    }

    final apiKey = text('TMDB_API_KEY');
    final proxy = text('TMDB_PROXY_BASE');
    final accountUrl = text('BEARTV_API_URL');
    final publicWebUrl = text('PUBLIC_WEB_URL');
    if (proxy != null) _requireHttpUrl(proxy, 'TMDB_PROXY_BASE');
    if (accountUrl != null) _requireOrigin(accountUrl, 'BEARTV_API_URL');
    if (publicWebUrl != null) _requireOrigin(publicWebUrl, 'PUBLIC_WEB_URL');

    List<CmsSite>? sites;
    List<String>? selected;
    final rawSites = data['CMS_SITES_JSON'];
    if (rawSites != null) {
      final rows = rawSites is String
          ? (rawSites.trim().isEmpty ? <dynamic>[] : jsonDecode(rawSites))
          : rawSites;
      if (rows is! List) throw const FormatException('CMS_SITES_JSON 格式错误');
      sites = _parseSites(rows);
      final rawSelected = data['DEFAULT_SELECTED_JSON'];
      final selectedRows =
          rawSelected is String && rawSelected.trim().isNotEmpty
              ? jsonDecode(rawSelected)
              : rawSelected;
      final validIds = {for (final site in sites) site.id};
      final requested = selectedRows is List
          ? selectedRows.map((e) => '$e').where(validIds.contains).toList()
          : <String>[];
      selected =
          requested.isEmpty ? [for (final site in sites) site.id] : requested;
    }

    final dmBase = text('DANMAKU_BASE_URL');
    final dmToken = text('DANMAKU_TOKEN');
    if ((dmBase == null) != (dmToken == null)) {
      throw const FormatException('DANMAKU_BASE_URL 与 DANMAKU_TOKEN 需同时填写');
    }
    if (dmBase != null) _requireHttpUrl(dmBase, 'DANMAKU_BASE_URL');

    var changed = 0;
    if (apiKey != null) {
      await setTmdbApiKey(apiKey);
      changed++;
    }
    if (proxy != null) {
      await setProxyBase(proxy);
      changed++;
    }
    if (accountUrl != null) {
      await setAccountApiUrl(accountUrl);
      changed++;
    }
    if (publicWebUrl != null) {
      await setPublicWebUrl(publicWebUrl);
      changed++;
    }
    if (sites != null && selected != null) {
      await setCmsSites(sites);
      await setSelectedSourceIds(selected);
      changed++;
    }
    if (dmBase != null && dmToken != null) {
      await setDanmakuSources([
        DanmakuSource(
          id: 'mobile_danmaku_default',
          name: text('DANMAKU_NAME') ?? '默认弹幕源',
          baseUrl: dmBase,
          token: dmToken,
        ),
      ]);
      changed++;
    }
    return changed;
  }
}

String normalizeCmsSourceId(String raw) => raw.trim();

String? cmsSourceIdError(String raw) {
  final id = normalizeCmsSourceId(raw);
  if (id.isEmpty) return '必须填写资源站 ID';
  if (!RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$').hasMatch(id)) {
    return 'ID 只能使用 1-64 位小写字母、数字、下划线或短横线';
  }
  return null;
}

List<CmsSite> _parseSites(List<dynamic> rows) {
  final out = <CmsSite>[];
  final ids = <String>{};
  for (final row in rows) {
    if (row is! Map) continue;
    final site = CmsSite.fromJson(Map<String, dynamic>.from(row));
    final id = normalizeCmsSourceId(site.id);
    if (cmsSourceIdError(id) != null ||
        ids.contains(id) ||
        normalizeCmsApi(site.api) == null) {
      continue;
    }
    ids.add(id);
    out.add(
      CmsSite(
        id: id,
        name: site.name.trim().isEmpty ? id : site.name.trim(),
        api: site.api.trim(),
        detail: site.detail,
        headers: site.headers,
      ),
    );
  }
  return out;
}

void _requireHttpUrl(String value, String field) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    throw FormatException('$field 需为 http/https 地址');
  }
}

void _requireOrigin(String value, String field) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.userInfo.isNotEmpty) {
    throw FormatException('$field 需为 http/https origin');
  }
}
