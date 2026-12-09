import 'package:bear_tv_mobile/app.dart';
import 'package:bear_tv_mobile/core/account_controller.dart';
import 'package:bear_tv_mobile/core/mobile_app_controller.dart';
import 'package:bear_tv_mobile/data/history_store.dart';
import 'package:bear_tv_mobile/data/settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<MobileAppController> _controller() async {
  SharedPreferences.setMockInitialValues({});
  final settings = MobileSettingsStore();
  final history = HistoryStore();
  final account = CloudAccountController(settings: settings, history: history);
  final controller = MobileAppController(
    settings: settings,
    history: history,
    account: account,
  );
  await controller.init();
  return controller;
}

void main() {
  test('account changes propagate to the mobile app controller', () async {
    final controller = await _controller();
    addTearDown(controller.dispose);
    var notifications = 0;
    controller.addListener(() => notifications++);

    await controller.account.setApiUrl('https://api.example.com');

    expect(notifications, greaterThan(0));
    expect(controller.settings.accountApiUrl, 'https://api.example.com');
  });

  testWidgets('mobile navigation starts on 首页', (tester) async {
    final controller = await _controller();
    addTearDown(controller.dispose);
    await tester.pumpWidget(BearTvMobileApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('首页'), findsOneWidget);
    expect(find.text('搜索'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.text('熊熊TV'), findsOneWidget);
  });

  testWidgets('bottom navigation switches to search', (tester) async {
    final controller = await _controller();
    addTearDown(controller.dispose);
    await tester.pumpWidget(BearTvMobileApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();

    expect(find.text('TMDB'), findsOneWidget);
    expect(find.text('资源直搜'), findsOneWidget);
  });

  testWidgets('bottom navigation switches to 我的 and settings opens',
      (tester) async {
    final controller = await _controller();
    addTearDown(controller.dispose);
    await tester.pumpWidget(BearTvMobileApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text('一起看'), findsOneWidget);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('TMDB'), findsOneWidget);
    expect(find.text('配置导入'), findsOneWidget);
  });

  testWidgets('iPad width uses the adaptive navigation rail', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final controller = await _controller();
    addTearDown(controller.dispose);
    await tester.pumpWidget(BearTvMobileApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('首页'), findsOneWidget);
  });
}
