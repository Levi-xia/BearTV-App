import 'dart:convert';

import '../core/env.dart';
import 'danmaku/danmaku_models.dart';
import 'iptv/iptv_models.dart';
import 'kv_store.dart';
import 'vod/cms_models.dart';
import 'vod/cms_sources.dart';

/// Locally-persisted app settings, backed by a [KeyValueStore]
/// (`shared_preferences` in production). Holds the TMDB API key plus the
/// playback source configuration. Values are stored as individual scalar keys
/// so a corrupt entry never takes down the rest. All access is best-effort: the
/// backing store degrades to in-memory when persistence is unavailable (e.g.
/// under `flutter test`).
class SettingsStore {
  SettingsStore({
    this.seedDefaultKey = true,
    KeyValueStore? store,
    List<CmsSite> Function()? seededCmsSites,
    List<String> Function()? seededSelectedIds,
    List<IptvSource> Function()? seededIptvSources,
    List<DanmakuHost> Function()? seededDanmakuHosts,
    String? seededTmdbApiKey,
    String? seededProxyBase,
    String? seededAccountApiUrl,
  })  : _store = store ?? SharedPrefsStore(),
        _cmsSeed = seededCmsSites,
        _selectedSeed = seededSelectedIds,
        _iptvSeed = seededIptvSources,
        _danmakuSeed = seededDanmakuHosts,
        _tmdbKeySeed = seededTmdbApiKey,
        _proxyBaseSeed = seededProxyBase,
        _accountApiUrlSeed = seededAccountApiUrl;

  final KeyValueStore _store;

  /// Overrides for the build-time seeds; tests inject them because the
  /// `String.fromEnvironment` defines are empty under `flutter test`.
  final List<CmsSite> Function()? _cmsSeed;
  final List<String> Function()? _selectedSeed;
  final List<IptvSource> Function()? _iptvSeed;
  final List<DanmakuHost> Function()? _danmakuSeed;

  /// Overrides for the TMDB build-time seeds; tests inject them because the
  /// `String.fromEnvironment` defines are empty under `flutter test`.
  final String? _tmdbKeySeed;
  final String? _proxyBaseSeed;
  final String? _accountApiUrlSeed;

  /// When true (production default), an unset key falls back to
  /// [defaultTmdbApiKey], which is the build-time `TMDB_API_KEY` define. An
  /// open-source/CI build leaves it empty, so the app shows the "填写 API Key"
  /// page. Tests pass false to exercise that same state explicitly.
  final bool seedDefaultKey;

  /// TMDB key seeded from the build-time `TMDB_API_KEY` define (see [Env]).
  /// Empty in an open-source/CI build, so the app shows the "填写 API Key" page
  /// until the user enters their own.
  static String get defaultTmdbApiKey => Env.tmdbApiKey;

  /// Default TMDB reverse-proxy origin from the build-time `TMDB_PROXY_BASE`
  /// define. Empty → direct TMDB endpoints.
  static String get defaultProxyBase => Env.tmdbProxyBase;

  /// Instance-level build-time seeds (tests override the `String.fromEnvironment`
  /// values, which are always empty under `flutter test`).
  String get _defaultTmdbApiKey => _tmdbKeySeed ?? defaultTmdbApiKey;
  String get _defaultProxyBase => _proxyBaseSeed ?? defaultProxyBase;

  static const _kApiKey = 'tmdbApiKey';
  static const _kSelectedIds = 'selectedSourceIds';
  static const _kCmsSites = 'cmsSites';
  // Pre-unification key, read once so existing custom sources survive an
  // upgrade. New writes always go to [_kCmsSites].
  static const _kLegacyCustomSites = 'customSites';
  static const _kProxyEnabled = 'tmdbProxyEnabled';
  static const _kProxyBase = 'tmdbProxyBase';
  static const _kSystemIme = 'searchUseSystemIme';
  static const _kSearchHistory = 'searchHistory';
  static const _kDanmakuConfig = 'danmakuConfig';
  static const _kDanmakuOffsets = 'danmakuOffsets';
  static const _kDanmakuHosts = 'danmakuHosts';
  static const _kDanmakuDefaultHostId = 'danmakuDefaultHostId';
  static const _kIptvSources = 'iptvSources';
  static const _kIptvSelectedSourceId = 'iptvSelectedSourceId';
  static const _kAccountApiUrl = 'accountApiUrl';
  static const _kAccountToken = 'accountSessionToken';
  static const _kAccountExpiresAt = 'accountSessionExpiresAt';
  static const _kAccountSessionId = 'accountSessionId';
  static const _kAccountSessionBackend = 'accountSessionBackend';
  static const _kAccountUserId = 'accountUserId';
  static const _kAccountUsername = 'accountUsername';
  static const kSoftwareVideoDecoding = 'softwareVideoDecoding';

  static String get defaultAccountApiUrl => Env.beartvApiUrl.trim();
  String get _defaultAccountApiUrl =>
      (_accountApiUrlSeed ?? defaultAccountApiUrl).trim();

  String get accountApiUrl {
    final stored = _store.getString(_kAccountApiUrl);
    final value = stored == null ? defaultAccountApiUrl : stored.trim();
    final uri = Uri.tryParse(value);
    if (uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        uri.userInfo.isEmpty &&
        (uri.path.isEmpty || uri.path == '/')) {
      return uri.origin;
    }
    return value;
  }

  Future<void> setAccountApiUrl(String value) =>
      _store.setString(_kAccountApiUrl, value.trim());

  String get accountSessionToken =>
      _store.getString(_kAccountToken)?.trim() ?? '';
  int get accountSessionExpiresAt =>
      int.tryParse(_store.getString(_kAccountExpiresAt) ?? '') ?? 0;
  String get accountSessionId => _store.getString(_kAccountSessionId) ?? '';
  String get accountSessionBackend =>
      _store.getString(_kAccountSessionBackend) ?? '';
  String get accountUserId => _store.getString(_kAccountUserId) ?? '';
  String get accountUsername => _store.getString(_kAccountUsername) ?? '';

  Future<void> saveAccountSession({
    required String token,
    required int expiresAt,
    required String sessionId,
    required String backend,
    required String userId,
    required String username,
  }) async {
    await _store.setString(_kAccountToken, token);
    await _store.setString(_kAccountExpiresAt, '$expiresAt');
    await _store.setString(_kAccountSessionId, sessionId);
    await _store.setString(_kAccountSessionBackend, backend);
    await _store.setString(_kAccountUserId, userId);
    await _store.setString(_kAccountUsername, username);
  }

  Future<void> clearAccountSession() async {
    await _store.remove(_kAccountToken);
    await _store.remove(_kAccountExpiresAt);
    await _store.remove(_kAccountSessionId);
    await _store.remove(_kAccountSessionBackend);
    await _store.remove(_kAccountUserId);
    await _store.remove(_kAccountUsername);
  }

  /// Uses FFmpeg software decoding instead of the device's default decoder.
  /// This is read before the player backend is registered, so it takes effect
  /// after restarting the app.
  bool get softwareVideoDecoding =>
      _store.getString(kSoftwareVideoDecoding) == 'true';

  Future<void> setSoftwareVideoDecoding(bool value) =>
      _store.setString(kSoftwareVideoDecoding, value ? 'true' : 'false');

  /// Load the backing store and seed build-time defaults only for keys that
  /// have never been written. Existing values, including explicit empty
  /// strings/lists, always belong to the user and survive restarts and app
  /// upgrades. Config Import remains the explicit way to replace sections.
  Future<void> init() async {
    await _store.init();
    await _seedAccountDefault();
    await _seedTmdbDefaults();
    await _seedCmsDefaults();
    await _seedIptvDefaults();
    await _seedDanmakuDefaults();
  }

  Future<void> _seedAccountDefault() async {
    if (_store.getString(_kAccountApiUrl) != null) return;
    final accountApiUrl = _defaultAccountApiUrl;
    if (accountApiUrl.isNotEmpty) await setAccountApiUrl(accountApiUrl);
  }

  /// Persist the build-time TMDB key/proxy on first sight. Only absent values
  /// are seeded: a value already in the store is the user's (or a previous
  /// build's) and must never be overwritten by a later build.
  Future<void> _seedTmdbDefaults() async {
    if (_store.getString(_kApiKey) == null) {
      final key = seedDefaultKey ? _defaultTmdbApiKey.trim() : '';
      if (key.isNotEmpty) await _store.setString(_kApiKey, key);
    }
    if (_store.getString(_kProxyBase) == null) {
      final base = _defaultProxyBase.trim();
      if (base.isNotEmpty) await _store.setString(_kProxyBase, base);
    }
  }

  Future<void> _seedCmsDefaults() async {
    if (_store.getString(_kCmsSites) != null || _legacyCmsSites().isNotEmpty) {
      return;
    }
    final cms = _defaultCmsSites();
    if (cms.isEmpty) return;
    await setCmsSites(cms);
    if (_store.getString(_kSelectedIds) == null) {
      await setSelectedSourceIds(_defaultSelectedIds(cms));
    }
  }

  Future<void> _seedIptvDefaults() async {
    if (_store.getString(_kIptvSources) != null) return;
    final iptv = _defaultIptvSources();
    if (iptv.isEmpty) return;
    await setIptvSources(iptv);
    if (_store.getString(_kIptvSelectedSourceId) == null) {
      await setIptvSelectedSourceId(iptv.first.id);
    }
  }

  Future<void> _seedDanmakuDefaults() async {
    if (_store.getString(_kDanmakuHosts) != null) return;
    final hosts = _defaultDanmakuHosts();
    if (hosts.isEmpty) return;
    await setDanmakuHosts(hosts);
    if (_store.getString(_kDanmakuDefaultHostId) == null) {
      await setDanmakuDefaultHostId(hosts.first.id);
    }
  }

  // --- Search input method --------------------------------------------------

  /// Whether the search page uses the device's system IME (a native input +
  /// on-screen system keyboard) instead of the built-in offline pinyin
  /// keyboard. Defaults to `true`: most boxes ship a usable IME and it lets
  /// users type with whatever input method they already know.
  bool get searchUseSystemIme {
    final v = _store.getString(_kSystemIme);
    if (v == null) return true;
    return v == 'true';
  }

  Future<void> setSearchUseSystemIme(bool v) =>
      _store.setString(_kSystemIme, v ? 'true' : 'false');

  // --- Search history -------------------------------------------------------

  /// Recent search queries, most-recent-first. Empty when none / unset or the
  /// stored value is corrupt.
  List<String> get searchHistory {
    final raw = _store.getString(_kSearchHistory);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    } catch (_) {
      // Corrupt value: treat as empty.
    }
    return const [];
  }

  Future<void> setSearchHistory(List<String> queries) =>
      _store.setString(_kSearchHistory, jsonEncode(queries));

  // --- TMDB network proxy ---------------------------------------------------

  /// Whether TMDB traffic (API + images) is routed through [proxyBase].
  /// Defaults to `true`: the primary target (mainland-China TV boxes) can't
  /// reach themoviedb.org directly, so the app works out of the box.
  bool get proxyEnabled {
    final v = _store.getString(_kProxyEnabled);
    if (v == null) return true;
    return v == 'true';
  }

  Future<void> setProxyEnabled(bool v) =>
      _store.setString(_kProxyEnabled, v ? 'true' : 'false');

  /// Reverse-proxy origin (e.g. `https://your-proxy.example.com`). Falls back
  /// to [defaultProxyBase] only when the value has never been stored.
  String get proxyBase {
    final v = _store.getString(_kProxyBase)?.trim();
    return v ?? _defaultProxyBase;
  }

  Future<void> setProxyBase(String base) =>
      _store.setString(_kProxyBase, base.trim());

  String get tmdbApiKey {
    final v = _store.getString(_kApiKey);
    if (v == null) return seedDefaultKey ? _defaultTmdbApiKey : '';
    return v.trim(); // present-but-empty means the user explicitly cleared it
  }

  Future<void> setTmdbApiKey(String key) =>
      _store.setString(_kApiKey, key.trim());

  // --- Playback source configuration ---------------------------------------

  /// Every configured CMS source, in display order. Build-time injected,
  /// imported and manually added sources share this one list — there is no
  /// built-in/custom distinction.
  List<CmsSite> get cmsSites {
    final raw = _store.getString(_kCmsSites);
    if (raw == null) {
      final legacy = _legacyCmsSites();
      return legacy.isNotEmpty ? legacy : _defaultCmsSites();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return parseCmsSiteRows(decoded);
    } catch (_) {
      // Corrupt value: fall back to the build-time default (if any).
    }
    return _defaultCmsSites();
  }

  List<CmsSite> _defaultCmsSites() {
    final seeded = _cmsSeed?.call();
    // Normalize seeds too (duplicate URLs / missing names), so an injected
    // list behaves exactly like one parsed from `secrets.json`.
    if (seeded != null) {
      return parseCmsSiteRows([for (final s in seeded) s.toJson()]);
    }
    return buildTimeCmsSites();
  }

  /// Pre-unification user-added sources; read only when [cmsSites] has never
  /// been written.
  List<CmsSite> _legacyCmsSites() {
    final raw = _store.getString(_kLegacyCustomSites);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return parseCmsSiteRows(decoded);
    } catch (_) {
      // Ignore a corrupt legacy value.
    }
    return const [];
  }

  Future<void> setCmsSites(List<CmsSite> sites) => _store.setString(
      _kCmsSites, jsonEncode(sites.map((s) => s.toJson()).toList()));

  /// Enabled CMS source ids. Falls back to the build-time default selection,
  /// or every configured source when that is empty / no longer valid.
  List<String> get selectedSourceIds {
    final raw = _store.getString(_kSelectedIds);
    if (raw == null) return _defaultSelectedIds(cmsSites);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return parseSelectedIdRows(decoded);
    } catch (_) {
      // Corrupt value: fall through to defaults.
    }
    return _defaultSelectedIds(cmsSites);
  }

  List<String> _defaultSelectedIds(List<CmsSite> sites) {
    final configured = _selectedSeed?.call() ?? buildTimeSelectedIds();
    final valid =
        configured.where((id) => sites.any((s) => s.id == id)).toList();
    if (valid.isNotEmpty) return valid;
    return [for (final s in sites) s.id];
  }

  Future<void> setSelectedSourceIds(List<String> ids) =>
      _store.setString(_kSelectedIds, jsonEncode(ids));

  // --- Danmaku (弹幕) --------------------------------------------------------

  /// Rendering config for the danmaku overlay. Falls back to defaults (enabled,
  /// half-screen, medium size/speed) when unset or corrupt.
  DanmakuConfig get danmakuConfig {
    final raw = _store.getString(_kDanmakuConfig);
    if (raw == null) return const DanmakuConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return DanmakuConfig.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // Corrupt value: fall back to defaults.
    }
    return const DanmakuConfig();
  }

  Future<void> setDanmakuConfig(DanmakuConfig c) =>
      _store.setString(_kDanmakuConfig, jsonEncode(c.toJson()));

  Map<String, double> get danmakuOffsets {
    final raw = _store.getString(_kDanmakuOffsets);
    if (raw == null) return const {};
    try {
      final value = jsonDecode(raw);
      if (value is Map) {
        return value.map<String, double>(
            (key, v) => MapEntry(key.toString(), (v as num).toDouble()));
      }
    } catch (_) {}
    return const {};
  }

  Future<void> setDanmakuOffsets(Map<String, double> offsets) =>
      _store.setString(_kDanmakuOffsets, jsonEncode(offsets));

  /// Configured danmaku hosts. Build-time values seed the list only when no
  /// list has ever been saved.
  List<DanmakuHost> get danmakuHosts {
    final raw = _store.getString(_kDanmakuHosts);
    if (raw == null) return _defaultDanmakuHosts();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => DanmakuHost.fromJson(Map<String, dynamic>.from(m)))
            .where(
                (h) => h.baseUrl.trim().isNotEmpty && h.token.trim().isNotEmpty)
            .toList();
      }
    } catch (_) {
      // Corrupt value: fall back to the build-time default (if any).
    }
    return _defaultDanmakuHosts();
  }

  List<DanmakuHost> _defaultDanmakuHosts() {
    if (_danmakuSeed != null) return _danmakuSeed();
    final d = defaultDanmakuHost();
    return d.baseUrl.isEmpty || d.token.isEmpty ? const [] : [d];
  }

  Future<void> setDanmakuHosts(List<DanmakuHost> hosts) => _store.setString(
      _kDanmakuHosts, jsonEncode(hosts.map((h) => h.toJson()).toList()));

  /// The host id used for auto-matching. Null when the user never picked one
  /// (the first configured host is used) or when there are no hosts at all.
  String? get danmakuDefaultHostId {
    final v = _store.getString(_kDanmakuDefaultHostId)?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  Future<void> setDanmakuDefaultHostId(String? id) =>
      _store.setString(_kDanmakuDefaultHostId, id ?? '');

  // --- IPTV (直播) source configuration -------------------------------------

  /// Configured IPTV playlist sources. An injected playlist seeds the list only
  /// when no list has ever been saved.
  List<IptvSource> get iptvSources {
    final raw = _store.getString(_kIptvSources);
    if (raw == null) return _defaultIptvSources();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((m) => IptvSource.fromJson(Map<String, dynamic>.from(m)))
            .where((s) => s.id.isNotEmpty && s.url.isNotEmpty)
            .toList();
      }
    } catch (_) {
      // Corrupt value: fall back to defaults.
    }
    return _defaultIptvSources();
  }

  List<IptvSource> _defaultIptvSources() =>
      _iptvSeed?.call() ?? defaultIptvSources();

  Future<void> setIptvSources(List<IptvSource> sources) => _store.setString(
      _kIptvSources, jsonEncode(sources.map((s) => s.toJson()).toList()));

  /// The last-selected IPTV source id, or null when none is chosen yet.
  String? get iptvSelectedSourceId {
    final v = _store.getString(_kIptvSelectedSourceId)?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  Future<void> setIptvSelectedSourceId(String? id) =>
      _store.setString(_kIptvSelectedSourceId, id ?? '');
}
