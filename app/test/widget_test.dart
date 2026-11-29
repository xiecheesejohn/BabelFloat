import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:babelfloat/main.dart';
import 'package:babelfloat/state/babel_controller.dart';

void main() {
  testWidgets('BabelFloatApp renders main tabs and switches ZH/EN cleanly',
      (tester) async {
    final controller = BabelAppController();
    await tester.pumpWidget(BabelFloatApp(controller: controller));

    // Default Simplified Chinese UI + direct copy buttons
    expect(find.text('BabelFloat'), findsOneWidget);
    expect(find.text('实时字幕'), findsOneWidget);
    expect(find.text('历史与导出'), findsOneWidget);
    expect(find.text('模型与设置'), findsOneWidget);
    expect(find.text('复制译文'), findsOneWidget);
    expect(find.text('复制 SRT'), findsOneWidget);

    // 1-click toggle to English UI
    await tester.tap(find.byKey(const Key('ui_language_toggle')));
    await tester.pumpAndSettle();

    expect(controller.isEnglish, isTrue);
    expect(find.text('Live'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Start Subtitles'), findsOneWidget);
    expect(find.text('Copy Trans'), findsOneWidget);
    expect(find.text('Copy SRT'), findsOneWidget);

    // Visit History & Settings tabs in English to ensure zero layout overflow
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Search & Subtitle Export Preferences'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Interface Language / 界面语言'), findsOneWidget);

    // Toggle back to Simplified Chinese UI
    await tester.tap(find.byKey(const Key('ui_language_toggle')));
    await tester.pumpAndSettle();

    expect(controller.isEnglish, isFalse);
    expect(find.text('实时字幕'), findsOneWidget);
  });
}
