import 'dart:io';

import 'package:bear_tv_mobile/core/update_controller.dart';
import 'package:bear_tv_mobile/data/updater/release_checker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('version comparison and ABI preference', () {
    expect(compareVersions('0.2.10', '0.2.9'), greaterThan(0));
    expect(compareVersions('v0.2.4+27', '0.2.4'), 0);
    expect(
      pickAbi(const ['x86_64', 'arm64-v8a']),
      'x86_64',
    );
  });

  test('checks mobile pubspec and builds mobile APK URLs', () async {
    final client = MockClient((request) async {
      expect(
        request.url.toString(),
        'https://raw.githubusercontent.com/'
        'Levi-xia/BearTV-App/main/apps/mobile/pubspec.yaml',
      );
      return http.Response('version: 0.2.5+28\n', 200);
    });
    final checker = MobileReleaseChecker(client: client);
    final release = await checker.fetchLatest();

    expect(release.version, '0.2.5+28');
    expect(
      checker.apkDownloadUrls(release, 'arm64-v8a').first,
      'https://github.com/Levi-xia/BearTV-App/releases/download/'
      'v0.2.5/bear-tv-mobile-arm64-v8a-release.apk',
    );
    expect(
      checker.releasePageUrl(release),
      'https://github.com/Levi-xia/BearTV-App/releases/tag/v0.2.5',
    );
  });

  test('Android detects, downloads and installs the matching APK', () async {
    final temp = await Directory.systemTemp.createTemp('mobile_update');
    addTearDown(() => temp.delete(recursive: true));
    final platform = _FakePlatform(temp.path);
    final controller = MobileUpdateController(
      checker: _FakeChecker(const ReleaseInfo(version: '0.2.5+28')),
      platform: platform,
      androidInstallSupported: true,
    );
    addTearDown(controller.dispose);

    await controller.check();
    expect(controller.state, UpdateState.available);
    expect(controller.abi, 'arm64-v8a');

    await controller.download();
    expect(controller.state, UpdateState.downloaded);
    expect(File(controller.apkPath!).readAsBytesSync(), const [1, 2, 3]);

    await controller.install();
    expect(platform.installedPath, controller.apkPath);
  });

  test('iOS detects the update and opens the release page only', () async {
    final platform = _FakePlatform(
      '',
      supportedAbis: const [],
    );
    final controller = MobileUpdateController(
      checker: _FakeChecker(const ReleaseInfo(version: '0.2.5+28')),
      platform: platform,
      androidInstallSupported: false,
    );
    addTearDown(controller.dispose);

    await controller.check();
    expect(controller.state, UpdateState.available);
    expect(controller.abi, isNull);

    await controller.download();
    expect(controller.state, UpdateState.available);
    expect(platform.installedPath, isNull);

    await controller.openReleasePage();
    expect(
      platform.openedUrl,
      'https://github.com/Levi-xia/BearTV-App/releases/tag/v0.2.5',
    );
  });
}

class _FakeChecker extends MobileReleaseChecker {
  _FakeChecker(this.release);

  final ReleaseInfo release;

  @override
  Future<ReleaseInfo> fetchLatest() async => release;

  @override
  Future<int> download(
    ReleaseInfo info,
    String abi,
    File file, {
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(0.5);
    await file.writeAsBytes(const [1, 2, 3]);
    onProgress?.call(1);
    return 3;
  }
}

class _FakePlatform implements MobileUpdaterPlatform {
  _FakePlatform(
    this.downloadDirectory, {
    this.supportedAbis = const ['arm64-v8a', 'armeabi-v7a'],
  });

  final String downloadDirectory;
  final List<String> supportedAbis;
  String? installedPath;
  String? openedUrl;

  @override
  Future<AppVersionInfo> getAppInfo() async => AppVersionInfo(
        versionName: '0.2.4',
        versionCode: 27,
        supportedAbis: supportedAbis,
      );

  @override
  Future<String> getDownloadDir() async => downloadDirectory;

  @override
  Future<void> installApk(String filePath) async {
    installedPath = filePath;
  }

  @override
  Future<void> openReleasePage(String url) async {
    openedUrl = url;
  }
}
