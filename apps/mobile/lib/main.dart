import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'core/account_controller.dart';
import 'core/mobile_app_controller.dart';
import 'data/history_store.dart';
import 'data/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = MobileSettingsStore();
  final history = HistoryStore();
  final account = CloudAccountController(settings: settings, history: history);
  final controller = MobileAppController(
    settings: settings,
    history: history,
    account: account,
  );
  runApp(BearTvMobileApp(controller: controller));
  unawaited(controller.init());
}
