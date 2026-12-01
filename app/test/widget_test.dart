import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:babelfloat/main.dart';
import 'package:babelfloat/models/babel_models.dart';
import 'package:babelfloat/services/app_updater.dart';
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

  testWidgets(
      'Phone viewports (360x780 & OnePlus 15 412x915) clear status bar/cutout and have zero overflow',
      (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final cases = <({Size size, EdgeInsets viewPadding, double nativeTop, double nativeBottom})>[
      (
        size: const Size(360, 780),
        viewPadding: const EdgeInsets.only(top: 44, bottom: 24),
        nativeTop: 0,
        nativeBottom: 0,
      ),
      (
        size: const Size(412, 915),
        // Simulate OEM Android 16 reporting 0 Flutter viewPadding while native inset bridge supplies 48dp
        viewPadding: EdgeInsets.zero,
        nativeTop: 48,
        nativeBottom: 24,
      ),
    ];

    for (final tc in cases) {
      tester.view.physicalSize = tc.size;
      tester.view.devicePixelRatio = 1.0;

      final controller = BabelAppController();
      controller.androidTopInsetDp = tc.nativeTop;
      controller.androidBottomInsetDp = tc.nativeBottom;
      controller.availableUpdate = const AppUpdateInfo(
        tagName: 'v0.2.1',
        version: '0.2.1',
        releaseNotes: '- Fix Android 16KB page-size\n- Add in-app update',
        htmlUrl: 'https://github.com/xiecheesejohn/BabelFloat/releases/tag/v0.2.1',
        assetName: 'BabelFloat-v0.2.1-android-arm64-v8a.apk',
        assetUrl: 'https://example.com/BabelFloat-v0.2.1-android-arm64-v8a.apk',
        assetSize: 48413788,
      );
      controller.lastNotice =
          '未加载到 libbabel_bridge 动态库 [libbabel_bridge.so: dlopen failed: program alignment (4096) cannot be smaller than system page size (16384) '
          '— long diagnostic message repeated to verify bounded scrollable notice banner on narrow Android viewports]';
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
          key: ValueKey('mq_${tc.size.width}x${tc.size.height}'),
          data: MediaQueryData(
            size: tc.size,
            viewPadding: tc.viewPadding,
            padding: tc.viewPadding,
            textScaler: const TextScaler.linear(1.25),
          ),
          child: BabelFloatApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      // Verify top header strictly clears status bar / punch-hole cutout and buttons don't overlap title
      final expectedTop = tc.viewPadding.top > tc.nativeTop
          ? tc.viewPadding.top
          : tc.nativeTop;
      final headerRowRect =
          tester.getRect(find.byKey(const Key('main_header_row')));
      final titleRect = tester.getRect(find.text('BabelFloat'));
      final langRect =
          tester.getRect(find.byKey(const Key('ui_language_toggle')));
      final startRect =
          tester.getRect(find.byKey(const Key('main_start_button')));
      expect(headerRowRect.top, greaterThanOrEqualTo(expectedTop));
      expect(titleRect.top, greaterThanOrEqualTo(expectedTop));
      expect(startRect.top, greaterThanOrEqualTo(expectedTop));
      expect(titleRect.overlaps(langRect), isFalse);
      expect(titleRect.overlaps(startRect), isFalse);
      expect(langRect.overlaps(startRect), isFalse);

      await tester.tap(find.text('历史与导出'));
      await tester.pumpAndSettle();
      expect(find.textContaining('实时字幕 2026-11-30'), findsOneWidget);

      await tester.tap(find.text('模型与设置'));
      await tester.pumpAndSettle();
      final settingsScrollable = find
          .descendant(
            of: find.byKey(const Key('settings_list_view')),
            matching: find.byType(Scrollable),
          )
          .first;
      final pauseFinder = find.text('暂停（保留进度）');
      await tester.scrollUntilVisible(
        pauseFinder,
        180,
        scrollable: settingsScrollable,
      );
      expect(pauseFinder, findsOneWidget);
    }
  });
}
