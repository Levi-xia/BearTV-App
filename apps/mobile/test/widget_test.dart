import 'package:bear_tv_mobile/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mobile scaffold starts on the home tab', (tester) async {
    await tester.pumpWidget(const BearTvMobileApp());

    expect(find.text('手机端初始化完成'), findsOneWidget);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('搜索'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
  });

  testWidgets('bottom navigation switches to search', (tester) async {
    await tester.pumpWidget(const BearTvMobileApp());

    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();

    expect(find.text('搜索页'), findsOneWidget);
  });
}
