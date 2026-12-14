import 'package:bear_tv/widgets/on_screen_keyboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('keyboard opened from another dialog receives D-pad input',
      (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () {
                showDialog<void>(
                  context: context,
                  builder: (dialogContext) => Center(
                    child: TextButton(
                      onPressed: () async {
                        result = await showOnScreenKeyboard(
                          dialogContext,
                          title: '输入用户名',
                          useSystemIme: false,
                        );
                      },
                      child: const Text('输入'),
                    ),
                  ),
                );
              },
              child: const Text('登录'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('输入'));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    expect(result, '1');
  });
}
