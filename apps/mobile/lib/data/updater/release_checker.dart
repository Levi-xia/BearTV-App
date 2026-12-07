import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class ReleaseInfo {
  const ReleaseInfo({required this.version});

  final String version;

  String get baseVersion {
    final plus = version.indexOf('+');
    return plus >= 0 ? version.substring(0, plus) : version;
  }

  String get tagName => 'v$baseVersion';
}

class ReleaseCheckException implements Exception {
  const ReleaseCheckException(this.message);

  final String message;

  @override
  String toString() => message;
}

const List<String> kKnownAbis = ['arm64-v8a', 'armeabi-v7a', 'x86_64'];

String? pickAbi(List<String> deviceAbis) {
  for (final abi in deviceAbis) {
    if (kKnownAbis.contains(abi)) return abi;
  }
  return null;
}

int compareVersions(String a, String b) {
  List<int> parse(String raw) {
    var value = raw.trim();
    if (value.startsWith('v')) value = value.substring(1);
    final plus = value.indexOf('+');
    if (plus >= 0) value = value.substring(0, plus);
    return [
      for (final part in value.split('.')) int.tryParse(part.trim()) ?? 0,
    ];
  }

  final left = parse(a);
  final right = parse(b);
  final count = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < count; i++) {
    final x = i < left.length ? left[i] : 0;
    final y = i < right.length ? right[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

class MobileReleaseChecker {
  MobileReleaseChecker({
    http.Client? client,
    this.repository = 'Levi-xia/BearTV-App',
    this.branch = 'main',
    this.pubspecPath = 'apps/mobile/pubspec.yaml',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String repository;
  final String branch;
  final String pubspecPath;

  static const String apkAssetPrefix = 'bear-tv-mobile';

  static String apkAssetName(String abi) => '$apkAssetPrefix-$abi-release.apk';

  List<String> get pubspecUrls => [
        'https://raw.githubusercontent.com/$repository/$branch/$pubspecPath',
        'https://cdn.jsdelivr.net/gh/$repository@$branch/$pubspecPath',
      ];

  String releasePageUrl(ReleaseInfo info) =>
      'https://github.com/$repository/releases/tag/${info.tagName}';

  List<String> apkDownloadUrls(ReleaseInfo info, String abi) {
    final direct = 'https://github.com/$repository/releases/download/'
        '${info.tagName}/${apkAssetName(abi)}';
    return [direct, 'https://gh-proxy.com/$direct'];
  }

  static String? parsePubspecVersion(String body) {
    final match =
        RegExp(r'^version:\s*"?(.+?)"?\s*$', multiLine: true).firstMatch(body);
    final value = match?.group(1)?.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  Future<ReleaseInfo> fetchLatest() async {
    String? httpError;
    var sawParseFailure = false;
    var sawNetworkFailure = false;
    for (final url in pubspecUrls) {
      try {
        final response = await _client
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 12));
        if (response.statusCode == 200) {
          final version = parsePubspecVersion(utf8.decode(response.bodyBytes));
          if (version != null) {
            return ReleaseInfo(
              version: version.startsWith('v') ? version.substring(1) : version,
            );
          }
          sawParseFailure = true;
        } else {
          httpError = '${response.statusCode}';
        }
      } on Exception {
        sawNetworkFailure = true;
      }
    }
    if (sawParseFailure) {
      throw const ReleaseCheckException('版本信息无法解析');
    }
    if (httpError != null) {
      throw ReleaseCheckException('检查更新失败（HTTP $httpError）');
    }
    if (sawNetworkFailure) {
      throw const ReleaseCheckException('网络异常，请检查网络后重试');
    }
    throw const ReleaseCheckException('检查更新失败，请重试');
  }

  Future<int> download(
    ReleaseInfo info,
    String abi,
    File file, {
    void Function(double progress)? onProgress,
  }) async {
    String? httpError;
    var sawNetworkFailure = false;
    for (final url in apkDownloadUrls(info, abi)) {
      final http.StreamedResponse response;
      try {
        final request = http.Request('GET', Uri.parse(url));
        response =
            await _client.send(request).timeout(const Duration(seconds: 30));
      } on Exception {
        sawNetworkFailure = true;
        continue;
      }
      if (response.statusCode != 200) {
        httpError = '${response.statusCode}';
        continue;
      }
      final total = response.contentLength ?? 0;
      var received = 0;
      var failed = false;
      final sink = file.openWrite();
      try {
        await for (final chunk
            in response.stream.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0 && onProgress != null) {
            onProgress(received / total);
          }
        }
        await sink.flush();
      } catch (_) {
        failed = true;
        sawNetworkFailure = true;
      } finally {
        await sink.close();
      }
      if (!failed) return received;
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    }
    if (httpError == '404') {
      throw const ReleaseCheckException('该版本尚未发布安装包，请稍后再试');
    }
    if (httpError != null) {
      throw ReleaseCheckException('下载失败（HTTP $httpError）');
    }
    if (sawNetworkFailure) {
      throw const ReleaseCheckException('网络异常，请检查网络后重试');
    }
    throw const ReleaseCheckException('下载失败，请重试');
  }

  void close() => _client.close();
}
