import 'dart:io';

import 'package:flutter/material.dart';

import '../models/babel_models.dart';
import '../state/babel_controller.dart';
import 'oppo_overlay_card.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.controller});

  final BabelAppController controller;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tabIndex = 0;
  ExportSubtitleFormat _exportFormat = ExportSubtitleFormat.srt;
  ExportSubtitleTrack _exportTrack = ExportSubtitleTrack.bilingualTranslatedFirst;
  bool _includeSourceTag = true;

  // Text controllers for editing provider (synced whenever editingProviderId changes)
  String _lastBoundProviderId = '';
  final TextEditingController _baseUrlCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();
  final TextEditingController _asrModelCtrl = TextEditingController();
  final TextEditingController _mtModelCtrl = TextEditingController();
  final TextEditingController _customHotwordsCtrl = TextEditingController();
  bool _hotwordsSynced = false;

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _asrModelCtrl.dispose();
    _mtModelCtrl.dispose();
    _customHotwordsCtrl.dispose();
    super.dispose();
  }

  void _syncProviderControllers(BabelAppController c) {
    final p = c.editingProvider;
    if (_lastBoundProviderId != p.id) {
      _lastBoundProviderId = p.id;
      _baseUrlCtrl.text = p.baseUrl;
      _apiKeyCtrl.text = p.apiKey;
      _asrModelCtrl.text = p.asrModel;
      _mtModelCtrl.text = p.mtModel;
    }
    if (!_hotwordsSynced && c.initialized) {
      _hotwordsSynced = true;
      _customHotwordsCtrl.text = c.customHotwords;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        _syncProviderControllers(c);

        // Standalone desktop floating subtitle bar mode (Windows / Linux / macOS)
        if (c.standaloneOverlayMode && !Platform.isAndroid) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: OppoOverlayCard(
                  controller: c,
                  maxWidth: double.infinity,
                  isStandaloneMode: true,
                ),
              ),
            ),
          );
        }

        final active = c.activeProvider;
        final activeColor = active.isLocalEngine
            ? const Color(0xFF34D399)
            : (active.isLocalEndpoint
                ? const Color(0xFFF59E0B)
                : const Color(0xFF38BDF8));

        return Scaffold(
          backgroundColor: const Color(0xFF0E1014),
          appBar: AppBar(
            backgroundColor: const Color(0xFF14171D),
            elevation: 0,
            title: Row(
              children: [
                const Icon(Icons.subtitles_rounded, color: Color(0xFF38BDF8)),
                const SizedBox(width: 8),
                const Text(
                  'BabelFloat',
                  style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.3),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: activeColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: activeColor.withValues(alpha: 0.38)),
                    ),
                    child: Text(
                      '${c.t('当前：', 'Active: ')}${active.badgeLabelFor(c.isEnglish)} · ${active.localizedName(c.isEnglish)}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: activeColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              // Instant 1-click ZH / EN interface language switcher
              Tooltip(
                message: c.t('切换界面语言 (中文 / English)', 'Switch UI Language (中文 / English)'),
                child: InkWell(
                  key: const Key('ui_language_toggle'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: c.toggleAppLanguage,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.language_rounded,
                            size: 14, color: Color(0xFF38BDF8)),
                        const SizedBox(width: 4),
                        Text(
                          c.isEnglish ? 'EN' : '中文',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (!Platform.isAndroid)
                IconButton(
                  tooltip: c.t('独立置顶悬浮窗模式', 'Floating Overlay Mode'),
                  onPressed: c.toggleStandaloneOverlayMode,
                  icon: const Icon(Icons.picture_in_picture_alt_rounded),
                )
              else
                IconButton(
                  tooltip: c.androidOverlayRunning
                      ? c.t('关闭全局悬浮窗', 'Close Global Overlay')
                      : c.t('开启全局悬浮窗', 'Open Global Overlay'),
                  onPressed: c.toggleAndroidFloatingOverlay,
                  icon: Icon(
                    Icons.picture_in_picture_alt_rounded,
                    color: c.androidOverlayRunning
                        ? const Color(0xFF38BDF8)
                        : Colors.white70,
                  ),
                ),
              const SizedBox(width: 4),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: c.engineRunning
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF22C55E),
                  foregroundColor: Colors.white,
                ),
                onPressed: c.toggleStartStop,
                icon: Icon(c.engineRunning
                    ? Icons.stop_rounded
                    : Icons.play_arrow_rounded),
                label: Text(c.engineRunning
                    ? c.t('停止识别', 'Stop')
                    : c.t('开始实时字幕', 'Start Subtitles')),
              ),
              const SizedBox(width: 12),
            ],
          ),
          body: Column(
            children: [
              if (c.lastNotice != null)
                Container(
                  width: double.infinity,
                  color: const Color(0xFF1E293B),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.lastNotice!,
                          style: const TextStyle(
                              color: Color(0xFF7DD3FC), fontSize: 12),
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          c.lastNotice = null;
                          setState(() {});
                        },
                        child: const Icon(Icons.close,
                            size: 15, color: Colors.white54),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: IndexedStack(
                  index: _tabIndex,
                  children: [
                    _buildLiveTab(context, c),
                    _buildHistoryTab(context, c),
                    _buildSettingsTab(context, c),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            backgroundColor: const Color(0xFF14171D),
            selectedIndex: _tabIndex,
            onDestinationSelected: (i) {
              setState(() => _tabIndex = i);
              if (i == 1) c.refreshSessions();
            },
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.closed_caption_outlined),
                selectedIcon: const Icon(Icons.closed_caption_rounded),
                label: c.t('实时字幕', 'Live'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.history_rounded),
                selectedIcon: const Icon(Icons.history_edu_rounded),
                label: c.t('历史与导出', 'History'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.tune_outlined),
                selectedIcon: const Icon(Icons.tune_rounded),
                label: c.t('模型与设置', 'Settings'),
              ),
            ],
          ),
        );
      },
    );
  }

  // ===========================================================================
  // TAB 1: Live Subtitles & Audio Controls
  // ===========================================================================

  Widget _buildLiveTab(BuildContext context, BabelAppController c) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Center(
          child: OppoOverlayCard(controller: c, maxWidth: 720),
        ),
        const SizedBox(height: 10),
        Center(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: c.liveSegments.isEmpty
                    ? null
                    : () => c.copySegments(c.liveSegments, mode: 'translations'),
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: Text(c.t('复制译文', 'Copy Trans')),
              ),
              OutlinedButton.icon(
                onPressed: c.liveSegments.isEmpty
                    ? null
                    : () => c.copySegments(c.liveSegments, mode: 'bilingual'),
                icon: const Icon(Icons.translate_rounded, size: 15),
                label: Text(c.t('复制双语', 'Copy Bilingual')),
              ),
              OutlinedButton.icon(
                onPressed: c.liveSegments.isEmpty
                    ? null
                    : () => c.copySegments(
                          c.liveSegments,
                          mode: 'formatted',
                          format: _exportFormat,
                          track: _exportTrack,
                          includeSourceTag: _includeSourceTag,
                        ),
                icon: const Icon(Icons.subtitles_outlined, size: 15),
                label: Text(c.t(
                  '复制 ${_exportFormat.ext.toUpperCase()}',
                  'Copy ${_exportFormat.ext.toUpperCase()}',
                )),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SectionCard(
          title: c.t('语种与音频采集源', 'Language & Audio Capture'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Source & Target language selectors
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.t('源语言：', 'Source: '),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13)),
                      DropdownButton<String>(
                        value: c.sourceLang,
                        dropdownColor: const Color(0xFF1B202A),
                        items: [
                          DropdownMenuItem(
                              value: 'auto',
                              child: Text(c.t('自动识别', 'Auto Detect'))),
                          DropdownMenuItem(
                              value: 'en',
                              child: Text(c.t('英语 (EN)', 'English (EN)'))),
                          DropdownMenuItem(
                              value: 'ja',
                              child: Text(c.t('日语 (JA)', 'Japanese (JA)'))),
                          DropdownMenuItem(
                              value: 'ko',
                              child: Text(c.t('韩语 (KO)', 'Korean (KO)'))),
                          DropdownMenuItem(
                              value: 'ru',
                              child: Text(c.t('俄语 (RU)', 'Russian (RU)'))),
                          DropdownMenuItem(
                              value: 'zh',
                              child: Text(c.t('中文 (ZH)', 'Chinese (ZH)'))),
                        ],
                        onChanged: (v) {
                          if (v != null) c.setSourceLang(v);
                        },
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(c.t('目标译文：', 'Target: '),
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13)),
                      DropdownButton<String>(
                        value: c.targetLang,
                        dropdownColor: const Color(0xFF1B202A),
                        items: const [
                          DropdownMenuItem(value: 'zh', child: Text('简体中文')),
                          DropdownMenuItem(value: 'en', child: Text('English')),
                          DropdownMenuItem(value: 'ja', child: Text('日本語')),
                          DropdownMenuItem(value: 'ko', child: Text('한국어')),
                        ],
                        onChanged: (v) {
                          if (v != null) c.setTargetLang(v);
                        },
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              SegmentedButton<AudioCaptureMode>(
                segments: AudioCaptureMode.values
                    .map(
                      (m) => ButtonSegment<AudioCaptureMode>(
                        value: m,
                        label: Text(m.label(c.isEnglish)),
                      ),
                    )
                    .toList(),
                selected: {c.captureMode},
                onSelectionChanged: (set) => c.setCaptureMode(set.first),
              ),
              const SizedBox(height: 14),

              if (!Platform.isAndroid) ...[
                Row(
                  children: [
                    Text(c.t('麦克风设备：', 'Microphone: '),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        isExpanded: true,
                        initialValue: c.selectedMicId,
                        dropdownColor: const Color(0xFF1B202A),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              c.t('跟随系统默认麦克风（推荐）',
                                  'System Default Microphone (Recommended)'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ...c.microphones.map(
                            (m) => DropdownMenuItem<String?>(
                              value: m.id,
                              child: Text(
                                m.isDefault
                                    ? '${m.name} [${c.t('系统默认', 'Default')}]'
                                    : m.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: c.setSelectedMic,
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: c.t('刷新麦克风列表', 'Refresh microphones'),
                      onPressed: c.refreshMicrophones,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],

              Row(
                children: [
                  Expanded(
                    child: _AudioLevelMeter(
                      label: _systemAudioLabel(c),
                      level: c.systemLevel,
                      color: const Color(0xFF38BDF8),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _AudioLevelMeter(
                      label: c.t('麦克风', 'Microphone'),
                      level: c.micLevel,
                      color: const Color(0xFF34D399),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    c.t('同步录制音频（用于导出 WAV 录音）',
                        'Record synchronized WAV audio'),
                    style: const TextStyle(fontSize: 13.5)),
                subtitle: Text(
                  c.t('与字幕共享 16kHz 采样时钟，导出的 SRT 字幕与录音毫秒级对齐',
                      'Shares a 16kHz clock so exported SRT captions align with WAV audio'),
                  style: const TextStyle(fontSize: 11.5, color: Colors.white54),
                ),
                value: c.recordAudio,
                onChanged: c.setRecordAudio,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    c.t('回声消除（防扬声器外放串入麦克风）',
                        'Acoustic Echo Cancellation (AEC)'),
                    style: const TextStyle(fontSize: 13.5)),
                value: c.enableAec,
                onChanged: c.setEnableAec,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _systemAudioLabel(BabelAppController c) {
    final prefix = c.t('系统声音', 'System Audio');
    if (Platform.isWindows) return '$prefix (WASAPI Loopback)';
    if (Platform.isLinux) return '$prefix (PulseAudio/PipeWire)';
    if (Platform.isAndroid) return '$prefix (MediaProjection)';
    return '$prefix (ScreenCaptureKit)';
  }

  // ===========================================================================
  // TAB 2: History, Transcript Preview, Refinement & Export
  // ===========================================================================

  Widget _buildHistoryTab(BuildContext context, BabelAppController c) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        _SectionCard(
          title: c.t('搜索与字幕导出偏好', 'Search & Subtitle Export Preferences'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                decoration: InputDecoration(
                  hintText: c.t('搜索历史字幕内容或会话标题...',
                      'Search session titles or captions...'),
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: c.setHistorySearch,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownButton<ExportSubtitleFormat>(
                    value: _exportFormat,
                    dropdownColor: const Color(0xFF1B202A),
                    items: ExportSubtitleFormat.values
                        .map((f) => DropdownMenuItem(
                            value: f,
                            child: Text(f.localizedLabel(c.isEnglish))))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _exportFormat = v);
                    },
                  ),
                  DropdownButton<ExportSubtitleTrack>(
                    value: _exportTrack,
                    dropdownColor: const Color(0xFF1B202A),
                    items: ExportSubtitleTrack.values
                        .map((t) => DropdownMenuItem(
                            value: t,
                            child: Text(t.localizedLabel(c.isEnglish))))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _exportTrack = v);
                    },
                  ),
                  FilterChip(
                    label: Text(c.t('带音源标记 ([系统]/[我])',
                        'Include source tag ([Sys]/[Me])')),
                    selected: _includeSourceTag,
                    onSelected: (v) => setState(() => _includeSourceTag = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (c.sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.all(40),
            child: Center(
              child: Text(
                c.t('暂无历史会话，开始一次实时字幕后会自动保存在这里',
                    'No sessions yet. Start a live caption session and it will be saved here.'),
                style: const TextStyle(color: Colors.white54),
              ),
            ),
          )
        else
          ...c.sessions.map(
            (s) => Card(
              color: const Color(0xFF161A22),
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                onTap: () => _showSessionDetailDialog(context, c, s),
                title: Text(s.title),
                subtitle: Text(
                  c.t(
                    '${s.captureMode.labelZh} · 时长 ${s.formattedDuration} · 目标语种 ${s.targetLang}',
                    '${s.captureMode.labelEn} · ${s.formattedDuration} · Target ${s.targetLang}',
                  ),
                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                ),
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    IconButton(
                      tooltip: c.t('全文语境润色', 'Refine All with Context'),
                      onPressed: c.refiningSession
                          ? null
                          : () => c.refineSessionTranslations(s.id),
                      icon: const Icon(Icons.auto_fix_high_rounded,
                          size: 18, color: Color(0xFF38BDF8)),
                    ),
                    PopupMenuButton<String>(
                      tooltip: c.t('直接复制译文或字幕内容', 'Copy translations or subtitle text'),
                      color: const Color(0xFF1B202A),
                      onSelected: (mode) {
                        final segs = c.loadSessionSegments(s.id);
                        c.copySegments(
                          segs,
                          mode: mode,
                          format: _exportFormat,
                          track: _exportTrack,
                          includeSourceTag: _includeSourceTag,
                        );
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'translations',
                          child: Text(c.t('复制全部译文', 'Copy Translations')),
                        ),
                        PopupMenuItem(
                          value: 'bilingual',
                          child: Text(c.t('复制双语全文', 'Copy Bilingual')),
                        ),
                        PopupMenuItem(
                          value: 'originals',
                          child: Text(c.t('复制全部原文', 'Copy Originals')),
                        ),
                        PopupMenuItem(
                          value: 'formatted',
                          child: Text(c.t(
                            '复制 ${_exportFormat.ext.toUpperCase()} 字幕内容',
                            'Copy ${_exportFormat.ext.toUpperCase()} Subtitle Text',
                          )),
                        ),
                      ],
                      child: OutlinedButton.icon(
                        onPressed: null,
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: Text(c.t('复制', 'Copy')),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => c.exportSubtitles(
                        sessionId: s.id,
                        format: _exportFormat,
                        track: _exportTrack,
                        includeSourceTag: _includeSourceTag,
                      ),
                      icon: const Icon(Icons.subtitles_rounded, size: 15),
                      label: Text(c.t('导出', 'Export')),
                    ),
                    if (s.audioPath != null)
                      IconButton(
                        tooltip: c.t('导出 WAV 录音', 'Export WAV Audio'),
                        onPressed: () => c.exportRecording(s.id),
                        icon: const Icon(Icons.audio_file_rounded,
                            size: 18, color: Color(0xFF34D399)),
                      ),
                    IconButton(
                      tooltip: c.t('删除会话', 'Delete Session'),
                      onPressed: () => c.deleteSession(s.id),
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 18, color: Colors.white54),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  void _showSessionDetailDialog(
    BuildContext context,
    BabelAppController c,
    SessionInfo session,
  ) {
    final segs = c.loadSessionSegments(session.id);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161A22),
        title: Text(session.title),
        content: SizedBox(
          width: 580,
          height: 420,
          child: segs.isEmpty
              ? Center(child: Text(c.t('该会话暂无字幕记录', 'No captions recorded')))
              : ListView.separated(
                  itemCount: segs.length,
                  separatorBuilder: (_, __) =>
                      Divider(color: Colors.white.withValues(alpha: 0.08)),
                  itemBuilder: (_, i) {
                    final seg = segs[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          '[${seg.formattedTime} · ${seg.source.label(c.isEnglish)}] ${seg.sourceText}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white60),
                        ),
                        if (seg.translatedText.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: SelectableText(
                              seg.translatedText,
                              style: const TextStyle(
                                  fontSize: 14, color: Colors.white),
                            ),
                          ),
                      ],
                    );
                  },
                ),
        ),
        actions: [
          TextButton.icon(
            onPressed: segs.isEmpty
                ? null
                : () => c.copySegments(segs, mode: 'translations'),
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: Text(c.t('复制译文', 'Copy Trans')),
          ),
          TextButton.icon(
            onPressed: segs.isEmpty
                ? null
                : () => c.copySegments(segs, mode: 'bilingual'),
            icon: const Icon(Icons.translate_rounded, size: 15),
            label: Text(c.t('复制双语', 'Copy Bilingual')),
          ),
          TextButton.icon(
            onPressed: segs.isEmpty
                ? null
                : () => c.copySegments(
                      segs,
                      mode: 'formatted',
                      format: _exportFormat,
                      track: _exportTrack,
                      includeSourceTag: _includeSourceTag,
                    ),
            icon: const Icon(Icons.subtitles_outlined, size: 15),
            label: Text(c.t(
              '复制 ${_exportFormat.ext.toUpperCase()}',
              'Copy ${_exportFormat.ext.toUpperCase()}',
            )),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(c.t('关闭', 'Close')),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 3: Models, Separated Provider Config, Custom OpenAI, Hotwords & Logs
  // ===========================================================================

  Widget _buildSettingsTab(BuildContext context, BabelAppController c) {
    final editing = c.editingProvider;
    final isCurrentlyActive = editing.id == c.activeProviderId;

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        // 0. App Interface Language (ZH / EN)
        _SectionCard(
          title: c.t('界面语言 / Interface Language', 'Interface Language / 界面语言'),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                c.t('切换应用界面与悬浮窗显示语言（实时生效）',
                    'Switch app interface and floating overlay language immediately'),
                style: const TextStyle(fontSize: 12.5, color: Colors.white70),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment<String>(value: 'zh', label: Text('简体中文')),
                  ButtonSegment<String>(value: 'en', label: Text('English')),
                ],
                selected: {c.appLanguage},
                onSelectionChanged: (s) => c.setAppLanguage(s.first),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 1. Separated Provider Configuration & Active Switching
        _SectionCard(
          title: c.t('推理引擎与自定义模型（单击浏览配置，点击「设为当前使用」才切换生效）',
              'Inference Engines & Custom Models (click to edit; click "Activate" to switch)'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...c.providers.map((p) {
                    final selected = p.id == editing.id;
                    final isActive = p.id == c.activeProviderId;
                    final pName = p.localizedName(c.isEnglish);
                    return ChoiceChip(
                      selected: selected,
                      onSelected: (_) => c.selectEditingProvider(p.id),
                      avatar: Icon(
                        isActive
                            ? Icons.check_circle_rounded
                            : (p.isLocalEngine
                                ? Icons.memory_rounded
                                : Icons.cloud_outlined),
                        size: 16,
                        color: isActive
                            ? const Color(0xFF22C55E)
                            : Colors.white70,
                      ),
                      label: Text(
                        isActive
                            ? c.t('$pName（使用中）', '$pName (Active)')
                            : pName,
                      ),
                    );
                  }),
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 16),
                    label: Text(c.t('新增自定义模型', 'Add Custom')),
                    onPressed: () => _showAddCustomProviderDialog(context, c),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF10131A),
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${editing.localizedName(c.isEnglish)} · ${editing.badgeLabelFor(c.isEnglish)}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        const Spacer(),
                        if (!editing.isBuiltIn)
                          IconButton(
                            tooltip: c.t('删除此自定义配置', 'Delete custom provider'),
                            onPressed: () => c.deleteCustomProvider(editing.id),
                            icon: const Icon(Icons.delete_outline_rounded,
                                size: 18, color: Colors.redAccent),
                          ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: isCurrentlyActive
                                ? const Color(0xFF22C55E)
                                : const Color(0xFF2563EB),
                          ),
                          onPressed: isCurrentlyActive
                              ? null
                              : () => c.activateProvider(editing.id),
                          icon: Icon(isCurrentlyActive
                              ? Icons.check_rounded
                              : Icons.bolt_rounded),
                          label: Text(isCurrentlyActive
                              ? c.t('当前已启用', 'Active Now')
                              : c.t('设为当前使用', 'Activate')),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (editing.isLocalEngine)
                      Text(
                        c.t(
                          '使用本机 Silero VAD + SenseVoice ONNX + HY-MT1.5 / Qwen2.5 GGUF 完全离线推理，无需 API Key。请确保下方本地模型已下载就绪。',
                          'Runs 100% offline with local Silero VAD + SenseVoice ONNX + HY-MT1.5 / Qwen2.5 GGUF. No API key required — ensure local models are downloaded below.',
                        ),
                        style: const TextStyle(
                            fontSize: 12.5, color: Colors.white70),
                      )
                    else ...[
                      TextField(
                        controller: _baseUrlCtrl,
                        decoration: InputDecoration(
                          labelText: c.t('接口地址 (Base URL，OpenAI 兼容)',
                              'Base URL (OpenAI-compatible)'),
                          hintText: 'https://api.siliconflow.cn/v1',
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (v) => c.updateEditingProvider(baseUrl: v),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _apiKeyCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: editing.isLocalEndpoint
                              ? c.t('API Key（本机 Ollama / LM Studio 可留空）',
                                  'API Key (optional for localhost Ollama / LM Studio)')
                              : 'API Key',
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (v) => c.updateEditingProvider(apiKey: v),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _mtModelCtrl,
                              decoration: InputDecoration(
                                labelText: c.t('翻译模型 ID (MT)', 'MT Model ID'),
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (v) =>
                                  c.updateEditingProvider(mtModel: v),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _asrModelCtrl,
                              decoration: InputDecoration(
                                labelText: c.t('语音识别模型 ID (ASR，可留空走本地)',
                                    'ASR Model ID (blank = local ASR)'),
                                isDense: true,
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (v) =>
                                  c.updateEditingProvider(asrModel: v),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 14,
                        children: [
                          FilterChip(
                            label: Text(
                                c.t('使用云端语音识别 (ASR)', 'Use Cloud ASR')),
                            selected: editing.useCloudAsr,
                            onSelected: (v) =>
                                c.updateEditingProvider(useCloudAsr: v),
                          ),
                          FilterChip(
                            label: Text(c.t('超时自动降级本地引擎',
                                'Auto-fallback to local on timeout')),
                            selected: editing.fallbackToLocal,
                            onSelected: (v) =>
                                c.updateEditingProvider(fallbackToLocal: v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed:
                                c.testingCloud ? null : c.testEditingProvider,
                            icon: const Icon(Icons.network_check_rounded,
                                size: 16),
                            label: Text(c.testingCloud
                                ? c.t('测试中...', 'Testing...')
                                : c.t('测试连通性与延迟', 'Test Connection')),
                          ),
                          const SizedBox(width: 12),
                          if (c.cloudTestStatus != null)
                            Expanded(
                              child: Text(
                                c.cloudTestStatus!,
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFF7DD3FC)),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. Lightweight On-Demand Local Model Manager
        _SectionCard(
          title: c.t('本地离线模型管理（按需下载 · 云端模式可跳过）',
              'Local Offline Models (On-Demand Download · Optional for Cloud Mode)'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ModelStatusRow(
                name: c.t('Silero VAD v5 (静音检测)', 'Silero VAD v5 (Voice Activity)'),
                ready: c.hasVadModel,
                isEn: c.isEnglish,
                detail: 'silero_vad.onnx (~0.6 MB)',
              ),
              _ModelStatusRow(
                name: c.t('SenseVoice-Small int8 (中英日韩多语种本地 ASR)',
                    'SenseVoice-Small int8 (Multilingual Local ASR)'),
                ready: c.hasAsrModel,
                isEn: c.isEnglish,
                detail: 'sense-voice/model.int8.onnx (~230 MB)',
              ),
              _ModelStatusRow(
                name: c.t('腾讯 HY-MT1.5-1.8B (本地离线翻译 GGUF)',
                    'Tencent HY-MT1.5-1.8B (Local Offline MT GGUF)'),
                ready: c.hasMtModel,
                isEn: c.isEnglish,
                detail: 'translator/HY-MT1.5-1.8B-Q4_K_M.gguf (~1.1 GB)',
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    c.t('使用国内加速镜像（hf-mirror.com）',
                        'Use China acceleration mirror (hf-mirror.com)'),
                    style: const TextStyle(fontSize: 13)),
                value: c.useMirrorDownload,
                onChanged: c.downloadingModels ? null : c.setUseMirrorDownload,
              ),
              if (c.downloadingModels) ...[
                LinearProgressIndicator(value: c.downloadProgress),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.downloadStatus,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF7DD3FC)),
                      ),
                    ),
                    TextButton(
                      onPressed: c.cancelModelDownload,
                      child: Text(c.t('取消', 'Cancel')),
                    ),
                  ],
                ),
              ] else ...[
                if (c.downloadStatus.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      c.downloadStatus,
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF7DD3FC)),
                    ),
                  ),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () =>
                          c.downloadLocalModels(includeMtModel: false),
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: Text(c.t('仅下载本地识别模型 (~230MB，配云端翻译)',
                          'Download Local ASR Only (~230 MB, pair with Cloud MT)')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          c.downloadLocalModels(includeMtModel: true),
                      icon: const Icon(Icons.cloud_download_rounded, size: 16),
                      label: Text(c.t('下载全套离线识别+翻译 (~1.3GB)',
                          'Download Full Offline ASR + MT (~1.3 GB)')),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '${c.t('模型目录：', 'Models directory: ')}${c.modelsDir}',
                style: const TextStyle(fontSize: 11, color: Colors.white38),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. Domain Hotwords & Translation Terminology Packs
        _SectionCard(
          title: c.t('专业词库与直播热梗翻译术语（单击勾选即生效）',
              'Domain Hotwords & Livestream Glossary Packs (click to toggle)'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: c.hotwordPresets.map((preset) {
                  final on = c.enabledHotwordPresets.contains(preset.id);
                  return FilterChip(
                    label: Text(preset.displayName(c.isEnglish)),
                    tooltip: preset.terms,
                    selected: on,
                    onSelected: (_) => c.toggleHotwordPreset(preset.id),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _customHotwordsCtrl,
                decoration: InputDecoration(
                  labelText: c.t('自定义热词（逗号分隔，提升专有名词与人名识别）',
                      'Custom Hotwords (comma-separated, boosts proper nouns)'),
                  hintText: c.t('例如：BabelFloat, SiliconFlow, 鹿儿岛',
                      'e.g. BabelFloat, SiliconFlow, Kagoshima'),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: c.setCustomHotwords,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 4. Floating Overlay Appearance & Context Lines
        _SectionCard(
          title: c.t('悬浮窗外观与上下文行数', 'Floating Overlay Appearance & Context Lines'),
          child: Column(
            children: [
              Row(
                children: [
                  Text(c.t('同时显示句数（${c.subtitleContextLines} 句）',
                      'Context lines (${c.subtitleContextLines})')),
                  Expanded(
                    child: Slider(
                      value: c.subtitleContextLines.toDouble(),
                      min: 1,
                      max: 6,
                      divisions: 5,
                      label: c.t('${c.subtitleContextLines}句',
                          '${c.subtitleContextLines}L'),
                      onChanged: (v) => c.setSubtitleContextLines(v.round()),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Text(c.t('字体大小（${c.fontSize.round()} pt）',
                      'Font size (${c.fontSize.round()} pt)')),
                  Expanded(
                    child: Slider(
                      value: c.fontSize,
                      min: 12,
                      max: 24,
                      divisions: 12,
                      label: '${c.fontSize.round()}',
                      onChanged: c.setFontSize,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Text(c.t('背景不透明度（${(c.overlayOpacity * 100).round()}%）',
                      'Background opacity (${(c.overlayOpacity * 100).round()}%)')),
                  Expanded(
                    child: Slider(
                      value: c.overlayOpacity,
                      min: 0.35,
                      max: 0.96,
                      onChanged: c.setOverlayOpacity,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 5. Diagnostic Logging Card
        _SectionCard(
          title: c.t('运行诊断日志（延迟排查）', 'Diagnostic Log (Latency Profiling)'),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  c.logFilePath ?? '${c.dataDir}/logs/babelfloat.log',
                  style: const TextStyle(fontSize: 11.5, color: Colors.white54),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final tail = await c.readDiagnosticLogTail();
                  if (!context.mounted) return;
                  showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: const Color(0xFF14171D),
                      title: Text(c.t('最近诊断日志 (babelfloat.log)',
                          'Recent Diagnostic Log (babelfloat.log)')),
                      content: SizedBox(
                        width: 640,
                        height: 400,
                        child: SingleChildScrollView(
                          child: SelectableText(
                            tail,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: Text(c.t('关闭', 'Close')),
                        ),
                      ],
                    ),
                  );
                },
                icon: const Icon(Icons.article_outlined, size: 16),
                label: Text(c.t('查看最新日志', 'View Log')),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showAddCustomProviderDialog(
      BuildContext context, BabelAppController c) {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController(text: 'https://api.openai.com/v1');
    final keyCtrl = TextEditingController();
    final mtCtrl = TextEditingController(text: 'gpt-4o-mini');
    final asrCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161A22),
        title: Text(c.t('新增自定义 OpenAI 兼容模型',
            'Add Custom OpenAI-Compatible Provider')),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: c.t('配置名称（如：公司网关 / OpenRouter / LM Studio）',
                      'Name (e.g. OpenRouter / LM Studio / Gateway)'),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: keyCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: c.t('API Key（本机地址可留空）',
                      'API Key (optional for localhost)'),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: mtCtrl,
                decoration: InputDecoration(
                  labelText: c.t('翻译模型 ID (MT)', 'Translation Model ID (MT)'),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: asrCtrl,
                decoration: InputDecoration(
                  labelText: c.t('语音识别模型 ID (ASR，可选，留空走本地)',
                      'ASR Model ID (optional, blank = local)'),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(c.t('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () {
              c.addCustomProvider(
                name: nameCtrl.text,
                baseUrl: urlCtrl.text,
                apiKey: keyCtrl.text,
                mtModel: mtCtrl.text,
                asrModel: asrCtrl.text,
              );
              Navigator.of(ctx).pop();
            },
            child: Text(c.t('添加', 'Add')),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF161A22),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _AudioLevelMeter extends StatelessWidget {
  const _AudioLevelMeter({
    required this.label,
    required this.level,
    required this.color,
  });

  final String label;
  final double level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.white60)),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (level * 4).clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: Colors.white10,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _ModelStatusRow extends StatelessWidget {
  const _ModelStatusRow({
    required this.name,
    required this.ready,
    required this.isEn,
    required this.detail,
  });

  final String name;
  final bool ready;
  final bool isEn;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        ready ? Icons.check_circle_rounded : Icons.downloading_rounded,
        color: ready ? const Color(0xFF22C55E) : Colors.amber,
      ),
      title: Text(name, style: const TextStyle(fontSize: 13)),
      subtitle:
          Text(detail, style: const TextStyle(fontSize: 11, color: Colors.white54)),
      trailing: Text(
        ready ? (isEn ? 'Ready' : '已就绪') : (isEn ? 'Missing' : '未下载'),
        style: TextStyle(
          fontSize: 12,
          color: ready ? const Color(0xFF22C55E) : Colors.amber,
        ),
      ),
    );
  }
}
