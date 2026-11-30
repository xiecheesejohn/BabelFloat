import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:babelfloat/main.dart';
import 'package:babelfloat/models/babel_models.dart';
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

  testWidgets('Phone viewports (360x780 & 390x844) render all tabs with zero overflow',
      (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in const [Size(360, 780), Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final controller = BabelAppController();
      controller.overlayExpanded = true;
      controller.downloadingModels = true;
      controller.downloadProgress = 0.42;
      controller.downloadStatus = '下载中 (3/4) SenseVoice · 98.4/230.0 MB';
      controller.editingProviderId = 'siliconflow';
      controller.hotwordPresets = const [
        HotwordPresetInfo(id: 'ai', nameZh: 'AI 与大模型', terms: 'Gemini, DeepSeek'),
        HotwordPresetInfo(id: 'cs2', nameZh: 'CS2 电竞', terms: 's1mple, donk'),
      ];
      controller.liveSegments.add(
        const SubtitleSegment(
          id: 1,
          sessionId: 's1',
          source: AudioSourceKind.system,
          startMs: 0,
          endMs: 2200,
          detectedLang: 'en',
          targetLang: 'zh',
          sourceText: 'Anthropic and DeepSeek published new benchmarks.',
          translatedText: 'Anthropic 与 DeepSeek 发布了最新评测。',
          status: SubtitleStatus.finalSegment,
        ),
      );
      controller.sessions = [
        SessionInfo(
          id: 's1',
          title: '实时字幕 2026-11-30 测试较长标题防重叠验证',
          createdAt: DateTime(2026, 11, 30, 12, 0),
          durationMs: 125000,
          audioPath: '/tmp/test.wav',
          targetLang: 'zh',
          captureMode: AudioCaptureMode.systemAndMicrophone,
        ),
      ];

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: const TextScaler.linear(1.15),
          ),
          child: BabelFloatApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('历史与导出'));
      await tester.pumpAndSettle();
      expect(find.textContaining('实时字幕 2026-11-30'), findsOneWidget);

      await tester.tap(find.text('模型与设置'));
      await tester.pumpAndSettle();
      final verticalScrollable = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last;
      final pauseFinder = find.text('暂停（保留进度）');
      await tester.scrollUntilVisible(
        pauseFinder,
        250,
        scrollable: verticalScrollable,
      );
      expect(pauseFinder, findsOneWidget);
    }
  });
}
