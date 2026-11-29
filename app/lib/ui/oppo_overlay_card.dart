import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/babel_models.dart';
import '../state/babel_controller.dart';

/// OPPO ColorOS "实时字幕" inspired floating subtitle card.
///
/// Features:
/// - Translucent dark frosted rounded capsule/card
/// - Tap/hover to reveal minimal control bar (auto-hides after 3.5s)
/// - Compact 2-3 line live mode <-> expandable scrollable history mode
/// - Dual-source speaker badges ([系统] / [我]) for simultaneous capture
/// - Direct Copy / Export SRT / Export WAV shortcuts when expanded
class OppoOverlayCard extends StatefulWidget {
  const OppoOverlayCard({
    super.key,
    required this.controller,
    this.maxWidth = 560,
  });

  final BabelAppController controller;
  final double maxWidth;

  @override
  State<OppoOverlayCard> createState() => _OppoOverlayCardState();
}

class _OppoOverlayCardState extends State<OppoOverlayCard> {
  bool _showToolbar = true;
  Timer? _hideTimer;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _armAutoHide();
  }

  void _revealToolbar() {
    if (!_showToolbar) {
      setState(() => _showToolbar = true);
    }
    _armAutoHide();
  }

  void _armAutoHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 3500), () {
      if (mounted && widget.controller.engineRunning && !widget.controller.overlayExpanded) {
        setState(() => _showToolbar = false);
      }
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final segments = c.liveSegments;

    if (segments.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }

    return MouseRegion(
      onEnter: (_) => _revealToolbar(),
      onHover: (_) => _revealToolbar(),
      child: GestureDetector(
        onTap: _revealToolbar,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.maxWidth,
            minHeight: c.overlayExpanded ? 260 : 104,
            maxHeight: c.overlayExpanded ? 360 : 168,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: const Color(0xFF14161A).withValues(alpha: c.overlayOpacity),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: c.overlayLocked
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.45)
                        : Colors.white.withValues(alpha: 0.12),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.42),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Auto-hiding OPPO-style mini top control bar
                    AnimatedCrossFade(
                      duration: const Duration(milliseconds: 180),
                      crossFadeState: _showToolbar || c.overlayExpanded || !c.engineRunning
                          ? CrossFadeState.showFirst
                          : CrossFadeState.showSecond,
                      firstChild: _buildTopToolbar(context, c),
                      secondChild: const SizedBox(height: 6),
                    ),

                    // Subtitle viewport
                    Flexible(
                      child: segments.isEmpty
                          ? _buildEmptyState(c)
                          : ListView.builder(
                              controller: _scrollController,
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                              shrinkWrap: !c.overlayExpanded,
                              itemCount: c.overlayExpanded
                                  ? segments.length
                                  : segments.length.clamp(0, 3),
                              itemBuilder: (context, index) {
                                final seg = c.overlayExpanded
                                    ? segments[index]
                                    : segments[segments.length -
                                        segments.length.clamp(0, 3) +
                                        index];
                                return _buildSegmentTile(seg, c);
                              },
                            ),
                    ),

                    // Bottom quick export bar when expanded
                    if (c.overlayExpanded) _buildExpandedFooter(context, c),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopToolbar(BuildContext context, BabelAppController c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      child: Row(
        children: [
          // Live indicator + capture mode badge
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.engineRunning
                  ? (c.paused ? Colors.amber : const Color(0xFF22C55E))
                  : Colors.white30,
            ),
          ),
          const SizedBox(width: 8),
          _MiniPill(
            label: c.captureMode.labelZh,
            icon: Icons.graphic_eq_rounded,
            onTap: () {
              final next = AudioCaptureMode.values[
                  (c.captureMode.index + 1) % AudioCaptureMode.values.length];
              c.setCaptureMode(next);
            },
          ),
          const SizedBox(width: 6),
          _MiniPill(
            label: '自动 → ${_langLabel(c.targetLang)}',
            icon: Icons.translate_rounded,
            onTap: () {
              const langs = ['zh', 'en', 'ja', 'ko'];
              final next = langs[(langs.indexOf(c.targetLang) + 1) % langs.length];
              c.setTargetLang(next);
            },
          ),
          const Spacer(),
          _MiniIconButton(
            tooltip: c.showOriginal ? '隐藏原文（仅译文）' : '显示双语',
            icon: c.showOriginal ? Icons.subtitles_rounded : Icons.subtitles_off_rounded,
            active: c.showOriginal,
            onTap: c.toggleShowOriginal,
          ),
          _MiniIconButton(
            tooltip: c.overlayLocked ? '解除穿透锁定' : '防误触/鼠标穿透锁定',
            icon: c.overlayLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
            active: c.overlayLocked,
            onTap: c.toggleOverlayLock,
          ),
          _MiniIconButton(
            tooltip: c.overlayExpanded ? '收起字幕条' : '展开历史记录与导出',
            icon: c.overlayExpanded
                ? Icons.keyboard_arrow_up_rounded
                : Icons.keyboard_arrow_down_rounded,
            active: c.overlayExpanded,
            onTap: c.toggleExpanded,
          ),
          _MiniIconButton(
            tooltip: c.engineRunning ? (c.paused ? '继续识别' : '暂停识别') : '开始识别',
            icon: c.engineRunning
                ? (c.paused ? Icons.play_arrow_rounded : Icons.pause_rounded)
                : Icons.play_arrow_rounded,
            active: c.engineRunning && !c.paused,
            onTap: () {
              if (c.engineRunning) {
                c.togglePause();
              } else {
                c.startCapture();
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BabelAppController c) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Row(
        children: [
          Icon(
            c.engineRunning ? Icons.hearing_rounded : Icons.closed_caption_rounded,
            size: 18,
            color: Colors.white54,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              c.engineRunning
                  ? '正在本地监听（${c.captureMode.labelZh}），说话或播放声音后实时显示双语字幕...'
                  : '点击播放键开始本地实时字幕（全程离线，自动同步录音）',
              style: TextStyle(
                color: Colors.white60,
                fontSize: c.fontSize - 1,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentTile(SubtitleSegment seg, BabelAppController c) {
    final isDraft = seg.status == SubtitleStatus.draft;
    final hasDistinctTranslation = seg.translatedText.isNotEmpty &&
        seg.translatedText.trim() != seg.sourceText.trim();
    final badgeColor = seg.source == AudioSourceKind.system
        ? const Color(0xFF38BDF8)
        : const Color(0xFF34D399);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c.showOriginal || !hasDistinctTranslation)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 2, right: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    seg.source.labelZh,
                    style: TextStyle(
                      color: badgeColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    seg.sourceText,
                    style: TextStyle(
                      color: hasDistinctTranslation
                          ? (isDraft ? Colors.white54 : Colors.white70)
                          : (isDraft ? Colors.white60 : Colors.white),
                      fontSize: hasDistinctTranslation
                          ? (c.fontSize - 2).clamp(11.0, 20.0)
                          : c.fontSize,
                      fontWeight: hasDistinctTranslation
                          ? FontWeight.normal
                          : FontWeight.w500,
                      fontStyle: isDraft ? FontStyle.italic : FontStyle.normal,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          if (hasDistinctTranslation)
            Padding(
              padding: EdgeInsets.only(top: c.showOriginal ? 2 : 0),
              child: Text(
                seg.translatedText,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: c.fontSize,
                  fontWeight: FontWeight.w500,
                  height: 1.38,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildExpandedFooter(BuildContext context, BabelAppController c) {
    final sid = c.activeSessionId;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
      ),
      child: Row(
        children: [
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: Colors.white70,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: c.liveSegments.isEmpty
                ? null
                : () {
                    final text = c.liveSegments
                        .map((s) => '[${s.source.labelZh}] ${s.sourceText}\n${s.translatedText}')
                        .join('\n\n');
                    Clipboard.setData(ClipboardData(text: text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制当前全部字幕')),
                    );
                  },
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text('复制', style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 4),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF38BDF8),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: sid == null
                ? null
                : () => c.exportSubtitles(
                      sessionId: sid,
                      format: ExportSubtitleFormat.srt,
                      track: ExportSubtitleTrack.bilingualTranslatedFirst,
                    ),
            icon: const Icon(Icons.subtitles_rounded, size: 15),
            label: const Text('导出 SRT', style: TextStyle(fontSize: 12)),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF34D399),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: sid == null ? null : () => c.exportRecording(sid),
            icon: const Icon(Icons.audio_file_rounded, size: 15),
            label: const Text('导出录音', style: TextStyle(fontSize: 12)),
          ),
          const Spacer(),
          IconButton(
            tooltip: '减小字号',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.text_decrease_rounded, size: 16, color: Colors.white60),
            onPressed: () => c.setFontSize(c.fontSize - 1),
          ),
          IconButton(
            tooltip: '增大字号',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.text_increase_rounded, size: 16, color: Colors.white60),
            onPressed: () => c.setFontSize(c.fontSize + 1),
          ),
        ],
      ),
    );
  }

  String _langLabel(String code) {
    switch (code) {
      case 'zh':
        return '中文';
      case 'en':
        return 'EN';
      case 'ja':
        return '日本語';
      case 'ko':
        return '한국어';
      default:
        return code;
    }
  }
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: Colors.white70),
            const SizedBox(width: 4),
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(
            icon,
            size: 16,
            color: active ? const Color(0xFF38BDF8) : Colors.white60,
          ),
        ),
      ),
    );
  }
}
