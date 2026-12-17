import 'dart:convert';

import 'package:bear_tv_core/bear_tv_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'settings_store.dart';

class DanmakuItem {
  const DanmakuItem({
    required this.time,
    required this.text,
    this.mode = 0,
    this.color = 0xFFFFFF,
  });

  final double time;
  final String text;
  final int mode;
  final int color;
}

class DanmakuMatch {
  const DanmakuMatch({
    required this.episodeId,
    this.animeTitle = '',
    this.episodeTitle = '',
  });

  final int episodeId;
  final String animeTitle;
  final String episodeTitle;

  String get label =>
      [animeTitle, episodeTitle].where((e) => e.trim().isNotEmpty).join(' · ');
}

class DanmakuException implements Exception {
  const DanmakuException(this.message);
  final String message;
  @override
  String toString() => message;
}

class DanmakuClient {
  DanmakuClient({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Future<List<DanmakuMatch>> match(
    DanmakuSource source,
    String fileName,
  ) async {
    final response = await _client
        .post(
          Uri.parse('${source.apiRoot}/match'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'fileName': fileName}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw DanmakuException('弹幕匹配失败（HTTP ${response.statusCode}）');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['success'] != true) {
      throw const DanmakuException('弹幕服务拒绝请求');
    }
    final rows = decoded['matches'];
    if (rows is! List) return const [];
    final out = <DanmakuMatch>[];
    for (final row in rows) {
      if (row is! Map) continue;
      final id = int.tryParse('${row['episodeId'] ?? ''}') ?? 0;
      if (id == 0) continue;
      out.add(DanmakuMatch(
        episodeId: id,
        animeTitle: '${row['animeTitle'] ?? ''}',
        episodeTitle: '${row['episodeTitle'] ?? ''}',
      ));
    }
    return out;
  }

  Future<List<DanmakuItem>> fetchComments(
    DanmakuSource source,
    int episodeId,
  ) async {
    final response = await _client
        .get(Uri.parse(
          '${source.apiRoot}/comment/$episodeId?format=xml&duration=true',
        ))
        .timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw DanmakuException('获取弹幕失败（HTTP ${response.statusCode}）');
    }
    return parseDanmakuXml(utf8.decode(response.bodyBytes));
  }

  void close() => _client.close();
}

class MobileDanmakuController extends ChangeNotifier {
  MobileDanmakuController({
    required this.settings,
    DanmakuClient? client,
  }) : _client = client ?? DanmakuClient();

  final MobileSettingsStore settings;
  final DanmakuClient _client;
  final Map<String, List<DanmakuItem>> _cache = {};

  List<DanmakuItem> items = const [];
  List<DanmakuMatch> matches = const [];
  bool loading = false;
  String status = '';
  String _loadedKey = '';
  DanmakuSource? _matchesSource;
  int _loadGeneration = 0;
  int _searchGeneration = 0;

  DanmakuSource? get activeSource {
    final sources = settings.danmakuSources;
    if (sources.isEmpty) return null;
    final id = settings.danmakuDefaultSourceId;
    for (final source in sources) {
      if (source.id == id) return source;
    }
    return sources.first;
  }

  void refreshSource() {
    _loadGeneration++;
    _searchGeneration++;
    _loadedKey = '';
    _matchesSource = null;
    items = const [];
    matches = const [];
    loading = false;
    status = '';
    notifyListeners();
  }

  Future<void> load({
    required String title,
    required int episodeIndex,
    String? detailTitle,
  }) async {
    if (!settings.danmakuEnabled) {
      _loadGeneration++;
      items = const [];
      loading = false;
      status = '';
      notifyListeners();
      return;
    }
    final source = activeSource;
    if (source == null) {
      _loadGeneration++;
      items = const [];
      loading = false;
      status = '未配置弹幕源';
      notifyListeners();
      return;
    }
    final generation = ++_loadGeneration;
    final clean = cleanDanmakuTitle(
        detailTitle?.isNotEmpty == true ? detailTitle! : title);
    final query = '$clean S01E${(episodeIndex + 1).toString().padLeft(2, '0')}';
    final key = '${source.id}|$query';
    if (_loadedKey == key) return;
    _loadedKey = key;
    final cached = _cache[key];
    if (cached != null) {
      items = cached;
      status = '已加载 ${cached.length} 条弹幕';
      notifyListeners();
      return;
    }
    loading = true;
    status = '正在匹配弹幕…';
    items = const [];
    notifyListeners();
    try {
      final matches = await _client.match(source, query);
      if (generation != _loadGeneration) return;
      if (matches.isEmpty) {
        loading = false;
        status = '未找到弹幕';
        notifyListeners();
        return;
      }
      final fetched =
          await _client.fetchComments(source, matches.first.episodeId);
      if (generation != _loadGeneration) return;
      final sampled = fetched.length > 12000
          ? [
              for (var i = 0; i < fetched.length; i += 3) fetched[i],
            ]
          : fetched;
      _cache[key] = sampled;
      while (_cache.length > 12) {
        _cache.remove(_cache.keys.first);
      }
      items = sampled;
      status = sampled.isEmpty ? '该集暂无弹幕' : '已加载 ${sampled.length} 条弹幕';
    } catch (error) {
      if (generation != _loadGeneration) return;
      status = error is DanmakuException
          ? error.message
          : friendlyNetworkErrorMessage(
              error,
              fallback: '弹幕加载失败，请稍后重试',
            );
      items = const [];
    } finally {
      if (generation == _loadGeneration) {
        loading = false;
        notifyListeners();
      }
    }
  }

  void clear() {
    _loadGeneration++;
    _searchGeneration++;
    _loadedKey = '';
    _matchesSource = null;
    items = const [];
    matches = const [];
    loading = false;
    status = '';
    notifyListeners();
  }

  Future<void> searchMatches(String query) async {
    final source = activeSource;
    if (source == null) {
      status = '未配置弹幕源';
      notifyListeners();
      return;
    }
    final value = query.trim();
    if (value.isEmpty) return;
    final generation = ++_searchGeneration;
    _matchesSource = source;
    loading = true;
    status = '正在搜索弹幕…';
    matches = const [];
    notifyListeners();
    try {
      final result = await _client.match(source, value);
      if (generation != _searchGeneration) return;
      matches = result;
      status = matches.isEmpty ? '没有匹配结果' : '找到 ${matches.length} 个匹配';
    } catch (error) {
      if (generation != _searchGeneration) return;
      status = error is DanmakuException
          ? error.message
          : friendlyNetworkErrorMessage(
              error,
              fallback: '弹幕搜索失败，请稍后重试',
            );
    } finally {
      if (generation == _searchGeneration) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> useMatch(DanmakuMatch match) async {
    final source = _matchesSource ?? activeSource;
    if (source == null) return;
    final generation = ++_loadGeneration;
    loading = true;
    status = '正在加载弹幕…';
    notifyListeners();
    try {
      final result = await _client.fetchComments(source, match.episodeId);
      if (generation != _loadGeneration) return;
      items = result;
      status = items.isEmpty ? '该集暂无弹幕' : '已加载 ${items.length} 条弹幕';
      _loadedKey = '${source.id}|manual:${match.episodeId}';
    } catch (error) {
      if (generation != _loadGeneration) return;
      status = error is DanmakuException
          ? error.message
          : friendlyNetworkErrorMessage(
              error,
              fallback: '弹幕加载失败，请稍后重试',
            );
    } finally {
      if (generation == _loadGeneration) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
}

final RegExp _dTag = RegExp(
  '<d\\s+p="([^"]*)"[^>]*>(.*?)</d>',
  dotAll: true,
);

List<DanmakuItem> parseDanmakuXml(String xml) {
  final out = <DanmakuItem>[];
  for (final match in _dTag.allMatches(xml)) {
    final fields = (match.group(1) ?? '').split(',');
    if (fields.length < 4) continue;
    final text = _unescapeXml((match.group(2) ?? '').trim());
    if (text.isEmpty) continue;
    final modeRaw = int.tryParse(fields[1]) ?? 1;
    out.add(DanmakuItem(
      time: double.tryParse(fields[0]) ?? 0,
      text: text,
      mode: modeRaw == 5 ? 1 : (modeRaw == 4 ? 2 : 0),
      color: (int.tryParse(fields[3]) ?? 0xFFFFFF) & 0xFFFFFF,
    ));
  }
  out.sort((a, b) => a.time.compareTo(b.time));
  return out;
}

String cleanDanmakuTitle(String title) => title
    .trim()
    .replaceAll(RegExp(r'\s*第\s*\d+\s*[集期].*'), '')
    .replaceAll(RegExp(r'\s*[sS]\d+[eE]\d+.*'), '')
    .replaceAll(RegExp(r'\s*\(\d{4}\).*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _unescapeXml(String input) => input
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
