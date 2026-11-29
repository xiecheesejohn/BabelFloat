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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    return AnimatedBuilder(
      animation: c,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: const Color(0xFF0E1014),
          appBar: AppBar(
            backgroundColor: const Color(0xFF14171D),
            elevation: 0,
            title: const Row(
              children: [
                Icon(Icons.subtitles_rounded, color: Color(0xFF38BDF8)),
                SizedBox(width: 10),
                Text(
                  'BabelFloat',
                  style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.3),
                ),
                SizedBox(width: 8),
                Text(
                  '本地实时字幕与翻译',
                  style: TextStyle(fontSize: 12, color: Colors.white54),
                ),
              ],
            ),
            actions: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: c.engineRunning
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF22C55E),
                  foregroundColor: Colors.white,
                ),
                onPressed: c.toggleStartStop,
                icon: Icon(c.engineRunning ? Icons.stop_rounded : Icons.play_arrow_rounded),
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
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    c.lastNotice!,
                    style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 12),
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
                icon: Icon(Icons.memory_outlined),
                selectedIcon: Icon(Icons.memory_rounded),
                label: '模型与设置',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLiveTab(BuildContext context, BabelAppController c) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // OPPO-style floating subtitle live card preview
        Center(
          child: OppoOverlayCard(controller: c, maxWidth: 680),
        ),
        const SizedBox(height: 20),

        // Audio source & Microphone selection card
        _SectionCard(
          title: '音频采集源（支持系统声音与麦克风同时采集）',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
              const SizedBox(height: 16),

              // Microphone dropdown (defaults to System Default)
              Row(
                children: [
                  const Text('麦克风设备：', style: TextStyle(color: Colors.white70)),
                  const SizedBox(width: 12),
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
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '刷新麦克风列表',
                    onPressed: c.refreshMicrophones,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Dual live audio level meters
              Row(
                children: [
                  Expanded(
                    child: _AudioLevelMeter(
                      label: '系统声音',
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
              const SizedBox(height: 12),

              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('同步录制音频（用于导出 WAV 录音）'),
                subtitle: const Text(
                  '与字幕共享 16kHz 采样时钟，导出的 SRT 字幕与录音毫秒级对齐',
                  style: TextStyle(fontSize: 12, color: Colors.white54),
                ),
                value: c.recordAudio,
                onChanged: c.setRecordAudio,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryTab(BuildContext context, BabelAppController c) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _SectionCard(
          title: '字幕导出偏好',
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<ExportSubtitleFormat>(
                value: _exportFormat,
                dropdownColor: const Color(0xFF1B202A),
                items: ExportSubtitleFormat.values
                    .map((f) => DropdownMenuItem(value: f, child: Text(f.label)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _exportFormat = v);
                },
              ),
              DropdownButton<ExportSubtitleTrack>(
                value: _exportTrack,
                dropdownColor: const Color(0xFF1B202A),
                items: ExportSubtitleTrack.values
                    .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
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
        ),
        const SizedBox(height: 16),
        if (c.sessions.isEmpty)
          const Padding(
            padding: EdgeInsets.all(40),
            child: Center(
              child: Text('暂无历史会话，开始一次实时字幕后会自动保存在这里',
                  style: TextStyle(color: Colors.white54)),
            ),
          )
        else
          ...c.sessions.map(
            (s) => Card(
              color: const Color(0xFF161A22),
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                title: Text(s.title),
                subtitle: Text(
                  '${s.captureMode.labelZh} · 时长 ${s.formattedDuration} · 目标语种 ${s.targetLang}',
                  style: const TextStyle(fontSize: 12, color: Colors.white54),
                ),
                trailing: Wrap(
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => c.exportSubtitles(
                        sessionId: s.id,
                        format: _exportFormat,
                        track: _exportTrack,
                        includeSourceTag: _includeSourceTag,
                      ),
                      icon: const Icon(Icons.subtitles_rounded, size: 16),
                      label: const Text('导出字幕'),
                    ),
                    if (s.audioPath != null)
                      OutlinedButton.icon(
                        onPressed: () => c.exportRecording(s.id),
                        icon: const Icon(Icons.audio_file_rounded, size: 16),
                        label: const Text('导出录音'),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSettingsTab(BuildContext context, BabelAppController c) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _SectionCard(
          title: '内置本地模型状态（打包随安装包分发）',
          child: Column(
            children: [
              _ModelStatusRow(
                name: 'Silero VAD v5 (静音检测)',
                ready: c.hasVadModel,
                detail: 'silero_vad.onnx (~2 MB)',
              ),
              _ModelStatusRow(
                name: 'SenseVoice-Small int8 (多语种 ASR)',
                ready: c.hasAsrModel,
                detail: 'sense-voice/model.int8.onnx (~230 MB)',
              ),
              _ModelStatusRow(
                name: 'Qwen2.5 GGUF (端侧本地翻译)',
                ready: c.hasMtModel,
                detail: 'translator/qwen2.5-1.5b-instruct-q4_k_m.gguf (~1.0 GB)',
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '模型目录：${c.modelsDir}',
                  style: const TextStyle(fontSize: 11, color: Colors.white38),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: '悬浮窗外观',
          child: Column(
            children: [
              Row(
                children: [
                  const Text('字体大小'),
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
                  const Text('背景不透明度'),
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
      ],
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
      leading: Icon(
        ready ? Icons.check_circle_rounded : Icons.downloading_rounded,
        color: ready ? const Color(0xFF22C55E) : Colors.amber,
      ),
      title: Text(name, style: const TextStyle(fontSize: 13)),
      subtitle: Text(detail, style: const TextStyle(fontSize: 11, color: Colors.white54)),
      trailing: Text(
        ready ? '已就绪' : '待内置',
        style: TextStyle(
          fontSize: 12,
          color: ready ? const Color(0xFF22C55E) : Colors.amber,
        ),
      ),
    );
  }
}
