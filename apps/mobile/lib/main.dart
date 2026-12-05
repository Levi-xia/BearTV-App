import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fvp/fvp.dart' as fvp;

import 'app.dart';
import 'core/account_controller.dart';
import 'core/mobile_app_controller.dart';
import 'data/history_store.dart';
import 'data/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const useFvp = bool.fromEnvironment('MOBILE_USE_FVP');
  if (!kIsWeb && useFvp) {
    try {
      fvp.registerWith(options: {
        'maxWidth': 1920,
        'maxHeight': 1080,
        'player': {
          'buffer': '4000+120000',
          'timeout': '10000',
          'demux.buffer.ranges': '32',
          'demux.max_errors': '100',
          'avio.reconnect': '1',
          'avio.reconnect_streamed': '1',
          'avio.reconnect_on_network_error': '1',
          'avio.reconnect_delay_max': '5',
          'avio.reconnect_delay_total_max': '20',
          'avio.rw_timeout': '8000000',
        },
      });
    } catch (error) {
      debugPrint('fvp initialization failed, using platform player: $error');
    }
  }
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
