import 'package:flutter/widgets.dart';

import 'mobile_app_controller.dart';

class MobileScope extends InheritedNotifier<MobileAppController> {
  const MobileScope({
    super.key,
    required MobileAppController controller,
    required super.child,
  }) : super(notifier: controller);

  static MobileAppController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<MobileScope>();
    assert(scope != null, 'MobileScope not found');
    return scope!.notifier!;
  }
}
