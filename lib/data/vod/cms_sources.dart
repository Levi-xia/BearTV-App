import 'dart:convert';

import '../../core/env.dart';
import 'cms_models.dart';

final RegExp _cmsSourceIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

/// Stable source identity shared by Flutter, BearTV and cloud playback rows.
String normalizeCmsSourceId(String raw) => raw.trim();

/// Returns a user-facing validation error, or null when [raw] is a valid
/// cross-client source id.
String? cmsSourceIdError(String raw) {
  final id = normalizeCmsSourceId(raw);
  if (id.isEmpty) return '必须填写资源站 ID';
  if (!_cmsSourceIdPattern.hasMatch(id)) {
    return 'ID 只能使用 1-64 位小写字母、数字、下划线或短横线，首字符需为字母或数字';
  }
  return null;
}

class CmsSourceConfigException implements Exception {
  const CmsSourceConfigException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Build-time injected CMS sources (`CMS_SITES_JSON`), parsed once. An empty
/// define yields no sources. From [SettingsStore.init] a non-empty value
/// overwrites the saved source list, so changing `secrets.json` and rebuilding
/// is visible in Settings — exactly like IPTV and danmaku.
List<CmsSite> buildTimeCmsSites() =>
    _buildTimeCmsSites ??= parseCmsSiteList(Env.cmsSitesJson);

List<CmsSite>? _buildTimeCmsSites;

/// Source ids enabled by the build-time `DEFAULT_SELECTED_JSON`. Empty means
/// "every configured source is selected".
List<String> buildTimeSelectedIds() =>
    _buildTimeSelectedIds ??= parseSelectedIds(Env.defaultSelectedJson);

List<String>? _buildTimeSelectedIds;

/// Parse a JSON array string into sources. Malformed entries are skipped rather
/// than crashing startup — a typo in `secrets.json` should not brick the app.
/// Entries without a usable API URL are dropped, duplicate API URLs are
/// collapsed (first wins), and a missing/duplicate id gets a stable generated
/// one. Display names fall back to the API host.
List<CmsSite> parseCmsSiteList(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return const [];
  try {
    final decoded = jsonDecode(text);
    return decoded is List ? parseCmsSiteRows(decoded) : const [];
  } catch (_) {
    return const [];
  }
}

/// Parse already-decoded source rows (accepts both `secrets.json`'s stringified
/// array and a real JSON array, which is what the import payload carries).
List<CmsSite> parseCmsSiteRows(List<dynamic> rows) {
  final out = <CmsSite>[];
  final ids = <String>{};
  final apis = <String>{};
  var index = 0;
  for (final row in rows) {
    index++;
    if (row is! Map) continue;
    final site = CmsSite.fromJson(Map<String, dynamic>.from(row));
    final apiKey = normalizeCmsApi(site.api);
    if (apiKey == null) continue; // missing / non-http api
    var id = site.id;
    if (id.isEmpty || ids.contains(id)) {
      // Keep a stable, unique id: imported selections reference these ids.
      var n = index;
      while (ids.contains('cms_$n')) {
        n++;
      }
      id = 'cms_$n';
    }
    if (!apis.add(apiKey)) continue; // duplicate URL: first one wins
    ids.add(id);
    out.add(CmsSite(
      id: id,
      name: site.name.isEmpty
          ? (Uri.tryParse(site.api)?.host ?? '资源站 $index')
          : site.name,
      api: site.api,
      detail: site.detail,
      headers: site.headers,
    ));
  }
  return out;
}

/// Strict parser for user-facing imports. Every row must have a valid, unique
/// id and a unique CMS API URL. The whole list is rejected on the first error
/// so an import can never be partially accepted.
List<CmsSite> parseCmsSiteRowsStrict(List<dynamic> rows) {
  final out = <CmsSite>[];
  final ids = <String>{};
  final apis = <String>{};
  for (var index = 0; index < rows.length; index++) {
    final row = rows[index];
    if (row is! Map) {
      throw CmsSourceConfigException('第 ${index + 1} 项资源站不是对象');
    }
    final site = CmsSite.fromJson(Map<String, dynamic>.from(row));
    final idError = cmsSourceIdError(site.id);
    if (idError != null) {
      throw CmsSourceConfigException('第 ${index + 1} 项：$idError');
    }
    final id = normalizeCmsSourceId(site.id);
    if (!ids.add(id)) {
      throw CmsSourceConfigException('资源站 ID「$id」重复');
    }
    final apiKey = normalizeCmsApi(site.api);
    if (apiKey == null) {
      throw CmsSourceConfigException('资源站「$id」的 API 地址无效');
    }
    if (!apis.add(apiKey)) {
      throw CmsSourceConfigException('资源站「$id」的 API 地址重复');
    }
    out.add(CmsSite(
      id: id,
      name: site.name.isEmpty
          ? (Uri.tryParse(site.api)?.host ?? '资源站 ${index + 1}')
          : site.name,
      api: site.api,
      detail: site.detail,
      headers: site.headers,
    ));
  }
  return out;
}

/// Parse a JSON array string of selected source ids.
List<String> parseSelectedIds(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return const [];
  try {
    final decoded = jsonDecode(text);
    return decoded is List ? parseSelectedIdRows(decoded) : const [];
  } catch (_) {
    return const [];
  }
}

/// Parse already-decoded selected-id rows, dropping non-strings / blanks.
List<String> parseSelectedIdRows(List<dynamic> rows) => [
      for (final v in rows)
        if (v is String && v.trim().isNotEmpty) v.trim(),
    ];

List<String> parseSelectedIdRowsStrict(List<dynamic> rows) {
  final out = <String>[];
  final seen = <String>{};
  for (var index = 0; index < rows.length; index++) {
    final raw = rows[index];
    if (raw is! String) {
      throw CmsSourceConfigException(
          'DEFAULT_SELECTED_JSON 第 ${index + 1} 项不是字符串');
    }
    final idError = cmsSourceIdError(raw);
    if (idError != null) {
      throw CmsSourceConfigException(
          'DEFAULT_SELECTED_JSON 第 ${index + 1} 项：$idError');
    }
    final id = normalizeCmsSourceId(raw);
    if (!seen.add(id)) {
      throw CmsSourceConfigException('选中资源站 ID「$id」重复');
    }
    out.add(id);
  }
  return out;
}
