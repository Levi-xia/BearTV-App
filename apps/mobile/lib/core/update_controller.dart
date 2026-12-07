import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/updater/release_checker.dart';

class AppVersionInfo {
  const AppVersionInfo({
    required this.versionName,
    required this.versionCode,
    this.supportedAbis = const [],
  });

  final String versionName;
  final int versionCode;
  final List<String> supportedAbis;
}

abstract class MobileUpdaterPlatform {
  Future<AppVersionInfo> getAppInfo();
  Future<String> getDownloadDir();
  Future<void> installApk(String filePath);
  Future<void> openReleasePage(String url);
}

class MethodChannelMobileUpdaterPlatform implements MobileUpdaterPlatform {
  const MethodChannelMobileUpdaterPlatform();

  static const _channel = MethodChannel('bear_tv/mobile_updater');

  @override
  Future<AppVersionInfo> getAppInfo() async {
    final map =
        (await _channel.invokeMethod<Map<Object?, Object?>>('getAppInfo')) ??
            const <Object?, Object?>{};
    return AppVersionInfo(
      versionName: (map['versionName'] as String?) ?? '',
      versionCode: (map['versionCode'] as num?)?.toInt() ?? 0,
      supportedAbis: [
        for (final abi in (map['supportedAbis'] as List?) ?? const [])
          if (abi is String) abi,
      ],
    );
  }

  @override
  Future<String> getDownloadDir() async =>
      (await _channel.invokeMethod<String>('getDownloadDir')) ?? '';

  @override
  Future<void> installApk(String filePath) =>
      _channel.invokeMethod<void>('installApk', {'path': filePath});

  @override
  Future<void> openReleasePage(String url) =>
      _channel.invokeMethod<void>('openReleasePage', {'url': url});
}

enum UpdateState {
  idle,
  checking,
  available,
  downloading,
  downloaded,
  upToDate,
  failed,
}

class MobileUpdateController extends ChangeNotifier {
  MobileUpdateController({
    MobileReleaseChecker? checker,
    MobileUpdaterPlatform? platform,
    bool? androidInstallSupported,
  })  : _checker = checker ?? MobileReleaseChecker(),
        _platform = platform ?? const MethodChannelMobileUpdaterPlatform(),
        _androidInstallSupported = androidInstallSupported ??
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  final MobileReleaseChecker _checker;
  final MobileUpdaterPlatform _platform;
  final bool _androidInstallSupported;

  bool get androidInstallSupported => _androidInstallSupported;

  UpdateState _state = UpdateState.idle;
  UpdateState get state => _state;

  AppVersionInfo? _appInfo;
  AppVersionInfo? get appInfo => _appInfo;

  ReleaseInfo? _release;
  ReleaseInfo? get release => _release;

  String? _abi;
  String? get abi => _abi;

  double _progress = 0;
  double get progress => _progress;

  String? _apkPath;
  String? get apkPath => _apkPath;

  int _apkSize = 0;
  int get apkSize => _apkSize;

  String? _error;
  String? get error => _error;

  Future<void> check() async {
    if (_state == UpdateState.checking || _state == UpdateState.downloading) {
      return;
    }
    try {
      _appInfo ??= await _platform.getAppInfo();
      _error = null;
      _state = UpdateState.checking;
      notifyListeners();
      final latest = await _checker.fetchLatest();
      if (compareVersions(latest.version, _appInfo!.versionName) <= 0) {
        _state = UpdateState.upToDate;
      } else {
        _release = latest;
        _abi =
            _androidInstallSupported ? pickAbi(_appInfo!.supportedAbis) : null;
        _state = UpdateState.available;
      }
    } catch (error) {
      _error = _friendly(error);
      _state = UpdateState.failed;
    }
    notifyListeners();
  }

  Future<void> download() async {
    final release = _release;
    final abi = _abi;
    if (!_androidInstallSupported || release == null || abi == null) return;
    _state = UpdateState.downloading;
    _progress = 0;
    _error = null;
    notifyListeners();
    try {
      final directory = Directory(await _platform.getDownloadDir());
      await directory.create(recursive: true);
      final file = File(
        '${directory.path}/bear_tv_mobile_${release.tagName}_$abi.apk',
      );
      final size = await _checker.download(
        release,
        abi,
        file,
        onProgress: (progress) {
          _progress = progress;
          notifyListeners();
        },
      );
      _apkPath = file.path;
      _apkSize = size;
      _state = UpdateState.downloaded;
    } catch (error) {
      _error = _friendly(error);
      _state = UpdateState.failed;
    }
    notifyListeners();
  }

  Future<void> install() async {
    final path = _apkPath;
    if (!_androidInstallSupported || path == null) return;
    try {
      await _platform.installApk(path);
    } catch (error) {
      _error = _friendly(error);
      _state = UpdateState.failed;
      notifyListeners();
    }
  }

  Future<void> openReleasePage() async {
    final release = _release;
    if (release == null) return;
    try {
      await _platform.openReleasePage(_checker.releasePageUrl(release));
    } catch (error) {
      _error = _friendly(error);
      _state = UpdateState.failed;
      notifyListeners();
    }
  }

  Future<void> retry() async {
    if (_state == UpdateState.failed) _state = UpdateState.idle;
    await check();
  }

  static String _friendly(Object error) {
    if (error is ReleaseCheckException) return error.message;
    if (error is PlatformException && error.code == 'install_blocked') {
      final message = error.message?.trim();
      if (message != null && message.isNotEmpty) return message;
    }
    if (error is MissingPluginException || error is PlatformException) {
      return '当前设备不支持此操作';
    }
    return '操作失败，请重试';
  }

  @override
  void dispose() {
    _checker.close();
    super.dispose();
  }
}
