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
                      '当前：${active.badgeLabel} · ${active.name}',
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
              if (!Platform.isAndroid)
                IconButton(
                  tooltip: '独立置顶悬浮窗模式',
                  onPressed: c.toggleStandaloneOverlayMode,
                  icon: const Icon(Icons.picture_in_picture_alt_rounded),
                )
              else
                IconButton(
                  tooltip: c.androidOverlayRunning ? '关闭全局悬浮窗' : '开启全局悬浮窗',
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
                label: Text(c.engineRunning ? '停止识别' : '开始实时字幕'),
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
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.closed_caption_outlined),
                selectedIcon: Icon(Icons.closed_caption_rounded),
                label: '实时字幕',
              ),
              NavigationDestination(
                icon: Icon(Icons.history_rounded),
                selectedIcon: Icon(Icons.history_edu_rounded),
                label: '历史与导出',
              ),
              NavigationDestination(
                icon: Icon(Icons.tune_outlined),
                selectedIcon: Icon(Icons.tune_rounded),
                label: '模型与设置',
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
        const SizedBox(height: 18),
        _SectionCard(
          title: '语种与音频采集源',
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
                      const Text('源语言：',
                          style: TextStyle(color: Colors.white70, fontSize: 13)),
                      DropdownButton<String>(
                        value: c.sourceLang,
                        dropdownColor: const Color(0xFF1B202A),
                        items: const [
                          DropdownMenuItem(value: 'auto', child: Text('自动识别')),
                          DropdownMenuItem(value: 'en', child: Text('英语 (EN)')),
                          DropdownMenuItem(value: 'ja', child: Text('日语 (JA)')),
                          DropdownMenuItem(value: 'ko', child: Text('韩语 (KO)')),
                          DropdownMenuItem(value: 'zh', child: Text('中文 (ZH)')),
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
                      const Text('目标译文：',
                          style: TextStyle(color: Colors.white70, fontSize: 13)),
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
                        label: Text(m.labelZh),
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
                    const Text('麦克风设备：',
                        style: TextStyle(color: Colors.white70, fontSize: 13)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        initialValue: c.selectedMicId,
                        dropdownColor: const Color(0xFF1B202A),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('跟随系统默认麦克风（推荐）'),
                          ),
                          ...c.microphones.map(
                            (m) => DropdownMenuItem<String?>(
                              value: m.id,
                              child: Text(
                                m.isDefault ? '${m.name} [系统默认]' : m.name,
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
                      tooltip: '刷新麦克风列表',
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
                      label: _systemAudioLabel(),
                      level: c.systemLevel,
                      color: const Color(0xFF38BDF8),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _AudioLevelMeter(
                      label: '麦克风',
                      level: c.micLevel,
                      color: const Color(0xFF34D399),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('同步录制音频（用于导出 WAV 录音）',
                    style: TextStyle(fontSize: 13.5)),
                subtitle: const Text(
                  '与字幕共享 16kHz 采样时钟，导出的 SRT 字幕与录音毫秒级对齐',
                  style: TextStyle(fontSize: 11.5, color: Colors.white54),
                ),
                value: c.recordAudio,
                onChanged: c.setRecordAudio,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('回声消除（防扬声器外放串入麦克风）',
                    style: TextStyle(fontSize: 13.5)),
                value: c.enableAec,
                onChanged: c.setEnableAec,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _systemAudioLabel() {
    if (Platform.isWindows) return '系统声音 (WASAPI Loopback)';
    if (Platform.isLinux) return '系统声音 (PulseAudio/PipeWire)';
    if (Platform.isAndroid) return '系统声音 (MediaProjection)';
    return '系统声音 (ScreenCaptureKit)';
  }

  // ===========================================================================
  // TAB 2: History, Transcript Preview, Refinement & Export
  // ===========================================================================

  Widget _buildHistoryTab(BuildContext context, BabelAppController c) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        _SectionCard(
          title: '搜索与字幕导出偏好',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: '搜索历史字幕内容或会话标题...',
                  prefixIcon: Icon(Icons.search_rounded),
                  isDense: true,
                  border: OutlineInputBorder(),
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
                        .map((f) =>
                            DropdownMenuItem(value: f, child: Text(f.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _exportFormat = v);
                    },
                  ),
                  DropdownButton<ExportSubtitleTrack>(
                    value: _exportTrack,
                    dropdownColor: const Color(0xFF1B202A),
                    items: ExportSubtitleTrack.values
                        .map((t) =>
                            DropdownMenuItem(value: t, child: Text(t.label)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _exportTrack = v);
                    },
                  ),
                  FilterChip(
                    label: const Text('带音源标记 ([系统]/[我])'),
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
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(
              child: Text(
                '暂无历史会话，开始一次实时字幕后会自动保存在这里',
                style: TextStyle(color: Colors.white54),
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
                  '${s.captureMode.labelZh} · 时长 ${s.formattedDuration} · 目标语种 ${s.targetLang}',
                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                ),
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    IconButton(
                      tooltip: '全文语境润色',
                      onPressed: c.refiningSession
                          ? null
                          : () => c.refineSessionTranslations(s.id),
                      icon: const Icon(Icons.auto_fix_high_rounded,
                          size: 18, color: Color(0xFF38BDF8)),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => c.exportSubtitles(
                        sessionId: s.id,
                        format: _exportFormat,
                        track: _exportTrack,
                        includeSourceTag: _includeSourceTag,
                      ),
                      icon: const Icon(Icons.subtitles_rounded, size: 15),
                      label: const Text('导出'),
                    ),
                    if (s.audioPath != null)
                      IconButton(
                        tooltip: '导出 WAV 录音',
                        onPressed: () => c.exportRecording(s.id),
                        icon: const Icon(Icons.audio_file_rounded,
                            size: 18, color: Color(0xFF34D399)),
                      ),
                    IconButton(
                      tooltip: '删除会话',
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
              ? const Center(child: Text('该会话暂无字幕记录'))
              : ListView.separated(
                  itemCount: segs.length,
                  separatorBuilder: (_, __) =>
                      Divider(color: Colors.white.withValues(alpha: 0.08)),
                  itemBuilder: (_, i) {
                    final seg = segs[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '[${seg.formattedTime} · ${seg.source.labelZh}] ${seg.sourceText}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white60),
                        ),
                        if (seg.translatedText.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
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
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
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
        // 1. Separated Provider Configuration & Active Switching
        _SectionCard(
          title: '推理引擎与自定义模型（单击浏览配置，点击「设为当前使用」才切换生效）',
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
                        isActive ? '${p.name}（使用中）' : p.name,
                      ),
                    );
                  }),
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('新增自定义模型'),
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
                          '${editing.name} · ${editing.badgeLabel}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        const Spacer(),
                        if (!editing.isBuiltIn)
                          IconButton(
                            tooltip: '删除此自定义配置',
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
                          label: Text(isCurrentlyActive ? '当前已启用' : '设为当前使用'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (editing.isLocalEngine)
                      const Text(
                        '使用本机 Silero VAD + SenseVoice ONNX + HY-MT1.5 / Qwen2.5 GGUF 完全离线推理，无需 API Key。请确保下方本地模型已下载就绪。',
                        style: TextStyle(fontSize: 12.5, color: Colors.white70),
                      )
                    else ...[
                      TextField(
                        controller: _baseUrlCtrl,
                        decoration: const InputDecoration(
                          labelText: '接口地址 (Base URL，OpenAI 兼容)',
                          hintText: 'https://api.siliconflow.cn/v1',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) => c.updateEditingProvider(baseUrl: v),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _apiKeyCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: editing.isLocalEndpoint
                              ? 'API Key（本机 Ollama / LM Studio 可留空）'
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
                              decoration: const InputDecoration(
                                labelText: '翻译模型 ID (MT)',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) =>
                                  c.updateEditingProvider(mtModel: v),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _asrModelCtrl,
                              decoration: const InputDecoration(
                                labelText: '语音识别模型 ID (ASR，可留空走本地)',
                                isDense: true,
                                border: OutlineInputBorder(),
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
                            label: const Text('使用云端语音识别 (ASR)'),
                            selected: editing.useCloudAsr,
                            onSelected: (v) =>
                                c.updateEditingProvider(useCloudAsr: v),
                          ),
                          FilterChip(
                            label: const Text('超时自动降级本地引擎'),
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
                            label: Text(c.testingCloud ? '测试中...' : '测试连通性与延迟'),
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
          title: '本地离线模型管理（按需下载 · 云端模式可跳过）',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ModelStatusRow(
                name: 'Silero VAD v5 (静音检测)',
                ready: c.hasVadModel,
                detail: 'silero_vad.onnx (~0.6 MB)',
              ),
              _ModelStatusRow(
                name: 'SenseVoice-Small int8 (中英日韩多语种本地 ASR)',
                ready: c.hasAsrModel,
                detail: 'sense-voice/model.int8.onnx (~230 MB)',
              ),
              _ModelStatusRow(
                name: '腾讯 HY-MT1.5-1.8B (本地离线翻译 GGUF)',
                ready: c.hasMtModel,
                detail: 'translator/HY-MT1.5-1.8B-Q4_K_M.gguf (~1.1 GB)',
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('使用国内加速镜像（hf-mirror.com）',
                    style: TextStyle(fontSize: 13)),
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
                      child: const Text('取消'),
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
                      label: const Text('仅下载本地识别模型 (~230MB，配云端翻译)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          c.downloadLocalModels(includeMtModel: true),
                      icon: const Icon(Icons.cloud_download_rounded, size: 16),
                      label: const Text('下载全套离线识别+翻译 (~1.3GB)'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '模型目录：${c.modelsDir}',
                style: const TextStyle(fontSize: 11, color: Colors.white38),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 3. Domain Hotwords & Translation Terminology Packs
        _SectionCard(
          title: '专业词库与直播热梗翻译术语（单击勾选即生效）',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: c.hotwordPresets.map((preset) {
                  final on = c.enabledHotwordPresets.contains(preset.id);
                  return FilterChip(
                    label: Text(preset.nameZh),
                    tooltip: preset.terms,
                    selected: on,
                    onSelected: (_) => c.toggleHotwordPreset(preset.id),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _customHotwordsCtrl,
                decoration: const InputDecoration(
                  labelText: '自定义热词（逗号分隔，提升专有名词与人名识别）',
                  hintText: '例如：BabelFloat, SiliconFlow, 鹿儿岛',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: c.setCustomHotwords,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 4. Floating Overlay Appearance & Context Lines
        _SectionCard(
          title: '悬浮窗外观与上下文行数',
          child: Column(
            children: [
              Row(
                children: [
                  Text('同时显示句数（${c.subtitleContextLines} 句）'),
                  Expanded(
                    child: Slider(
                      value: c.subtitleContextLines.toDouble(),
                      min: 1,
                      max: 6,
                      divisions: 5,
                      label: '${c.subtitleContextLines}句',
                      onChanged: (v) => c.setSubtitleContextLines(v.round()),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Text('字体大小（${c.fontSize.round()} pt）'),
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
                  Text('背景不透明度（${(c.overlayOpacity * 100).round()}%）'),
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
          title: '运行诊断日志（延迟排查）',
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
                      title: const Text('最近诊断日志 (babelfloat.log)'),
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
                          child: const Text('关闭'),
                        ),
                      ],
                    ),
                  );
                },
                icon: const Icon(Icons.article_outlined, size: 16),
                label: const Text('查看最新日志'),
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
        title: const Text('新增自定义 OpenAI 兼容模型'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '配置名称（如：公司网关 / OpenRouter / LM Studio）',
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
                decoration: const InputDecoration(
                  labelText: 'API Key（本机地址可留空）',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: mtCtrl,
                decoration: const InputDecoration(
                  labelText: '翻译模型 ID (MT)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: asrCtrl,
                decoration: const InputDecoration(
                  labelText: '语音识别模型 ID (ASR，可选，留空走本地)',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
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
            child: const Text('添加'),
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
    required this.detail,
  });

  final String name;
  final bool ready;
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
        ready ? '已就绪' : '未下载',
        style: TextStyle(
          fontSize: 12,
          color: ready ? const Color(0xFF22C55E) : Colors.amber,
        ),
      ),
    );
  }
}
