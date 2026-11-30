import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../models/babel_models.dart';
import '../state/babel_controller.dart';

/// OPPO ColorOS "实时字幕" inspired floating subtitle card.
///
/// Features:
/// - Adjustable 1–6 live context lines (defaults to 2, never collapses to 1)
/// - Always-accessible hover/tap control bar (stays visible while pointer hovers)
/// - Active engine indicator badge (云端 API / 本机服务 / 本地离线)
/// - Standalone always-on-top floating mode on Windows/Linux & system overlay on Android
class OppoOverlayCard extends StatefulWidget {
  const OppoOverlayCard({
    super.key,
    required this.controller,
    this.maxWidth = 640,
    this.isStandaloneMode = false,
  });

  final BabelAppController controller;
  final double maxWidth;
  final bool isStandaloneMode;

  @override
  State<OppoOverlayCard> createState() => _OppoOverlayCardState();
}

class _OppoOverlayCardState extends State<OppoOverlayCard> {
  bool _showToolbar = true;
  bool _isHovering = false;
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
      if (mounted &&
          !_isHovering &&
          widget.controller.engineRunning &&
          !widget.controller.overlayExpanded &&
          widget.isStandaloneMode) {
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
    final visibleCount = c.overlayExpanded
        ? segments.length
        : segments.length.clamp(0, c.subtitleContextLines);

    if (segments.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
          );
        }
      });
    }

    final toolbarVisible = _showToolbar ||
        _isHovering ||
        c.overlayExpanded ||
        !c.engineRunning ||
        !widget.isStandaloneMode;

    final double compactMaxHeight =
        (c.subtitleContextLines * (c.showOriginal ? 66.0 : 40.0) + 74.0)
            .clamp(136.0, 440.0);

    return MouseRegion(
      onEnter: (_) {
        _isHovering = true;
        _revealToolbar();
      },
      onHover: (_) {
        _isHovering = true;
        _revealToolbar();
      },
      onExit: (_) {
        _isHovering = false;
        _armAutoHide();
      },
      child: GestureDetector(
        onTap: _revealToolbar,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.maxWidth,
            minHeight: c.overlayExpanded ? 260 : 124,
            maxHeight: c.overlayExpanded ? 420 : compactMaxHeight,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color:
                      const Color(0xFF14161A).withValues(alpha: c.overlayOpacity),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: c.overlayLocked
                        ? const Color(0xFF38BDF8).withValues(alpha: 0.55)
                        : Colors.white.withValues(alpha: 0.14),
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
                    AnimatedCrossFade(
                      duration: const Duration(milliseconds: 160),
                      crossFadeState: toolbarVisible
                          ? CrossFadeState.showFirst
                          : CrossFadeState.showSecond,
                      firstChild: _buildTopToolbar(context, c),
                      secondChild: const SizedBox(height: 6),
                    ),
                    Flexible(
                      child: segments.isEmpty
                          ? _buildEmptyState(c)
                          : ListView.builder(
                              controller: _scrollController,
                              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                              shrinkWrap: !c.overlayExpanded,
                              itemCount: visibleCount,
                              itemBuilder: (context, index) {
                                final seg = c.overlayExpanded
                                    ? segments[index]
                                    : segments[
                                        segments.length - visibleCount + index];
                                final isLatest =
                                    index == visibleCount - 1 && !c.overlayExpanded;
                                return _buildSegmentTile(seg, c,
                                    dimmed: !isLatest &&
                                        !c.overlayExpanded &&
                                        visibleCount > 1);
                              },
                            ),
                    ),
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
    final active = c.activeProvider;
    final engineColor = active.isLocalEngine
        ? const Color(0xFF34D399)
        : (active.isLocalEndpoint
            ? const Color(0xFFF59E0B)
            : const Color(0xFF38BDF8));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 460;
          return Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.engineRunning
                              ? (c.paused
                                  ? Colors.amber
                                  : const Color(0xFF22C55E))
                              : Colors.white30,
                        ),
                      ),
                      const SizedBox(width: 7),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              isNarrow ? constraints.maxWidth * 0.56 : 240,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: engineColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: engineColor.withValues(alpha: 0.35)),
                          ),
                          child: Text(
                            '${active.badgeLabelFor(c.isEnglish)} · ${active.localizedName(c.isEnglish)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: engineColor,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  _MiniPill(
                    label:
                        '${_langLabel(c.sourceLang, c.isEnglish)} → ${_langLabel(c.targetLang, c.isEnglish)}',
                    icon: Icons.translate_rounded,
                    onTap: () {
                      const langs = ['zh', 'en', 'ja', 'ko'];
                      final next = langs[
                          (langs.indexOf(c.targetLang) + 1) % langs.length];
                      c.setTargetLang(next);
                    },
                  ),
                  PopupMenuButton<int>(
                    tooltip: c.t(
                        '调整悬浮窗显示句数（上下文）', 'Adjust visible context lines'),
                    color: const Color(0xFF1B202A),
                    initialValue: c.subtitleContextLines,
                    onSelected: c.setSubtitleContextLines,
                    itemBuilder: (_) => [
                      for (var n = 1; n <= 6; n++)
                        PopupMenuItem(
                          value: n,
                          child: Text(
                            n == 2
                                ? c.t('显示 $n 句（推荐）', '$n lines (Recommended)')
                                : c.t(
                                    '显示 $n 句', n == 1 ? '1 line' : '$n lines'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: n == c.subtitleContextLines
                                  ? FontWeight.w700
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.view_agenda_rounded,
                              size: 12, color: Colors.white70),
                          const SizedBox(width: 4),
                          Text(
                            c.t('${c.subtitleContextLines}句',
                                '${c.subtitleContextLines}L'),
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MiniIconButton(
                    tooltip: c.showOriginal
                        ? c.t('隐藏原文（仅译文）', 'Hide original (translation only)')
                        : c.t('显示双语', 'Show bilingual'),
                    icon: c.showOriginal
                        ? Icons.subtitles_rounded
                        : Icons.subtitles_off_rounded,
                    active: c.showOriginal,
                    onTap: c.toggleShowOriginal,
                  ),
                  if (!Platform.isAndroid)
                    _MiniIconButton(
                      tooltip: c.standaloneOverlayMode
                          ? c.t('返回完整主窗口', 'Return to main window')
                          : c.t('切换为置顶悬浮字幕条', 'Switch to floating overlay bar'),
                      icon: c.standaloneOverlayMode
                          ? Icons.open_in_full_rounded
                          : Icons.picture_in_picture_alt_rounded,
                      active: c.standaloneOverlayMode,
                      onTap: c.toggleStandaloneOverlayMode,
                    )
                  else
                    _MiniIconButton(
                      tooltip: c.androidOverlayRunning
                          ? c.t('关闭全局悬浮窗', 'Close global floating overlay')
                          : c.t('开启全局悬浮窗', 'Open global floating overlay'),
                      icon: Icons.picture_in_picture_alt_rounded,
                      active: c.androidOverlayRunning,
                      onTap: c.toggleAndroidFloatingOverlay,
                    ),
                  if (!Platform.isAndroid)
                    _MiniIconButton(
                      tooltip: c.overlayLocked
                          ? c.t('解除鼠标穿透锁定', 'Unlock click-through')
                          : c.t('开启鼠标穿透（观影/游戏防误触）', 'Enable click-through lock'),
                      icon: c.overlayLocked
                          ? Icons.lock_rounded
                          : Icons.lock_open_rounded,
                      active: c.overlayLocked,
                      onTap: c.toggleOverlayLock,
                    ),
                  _MiniIconButton(
                    tooltip: c.overlayExpanded
                        ? c.t('收起历史列表', 'Collapse history')
                        : c.t('展开历史记录与导出', 'Expand history & export'),
                    icon: c.overlayExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    active: c.overlayExpanded,
                    onTap: c.toggleExpanded,
                  ),
                  _MiniIconButton(
                    tooltip: c.engineRunning
                        ? (c.paused ? c.t('继续识别', 'Resume') : c.t('暂停识别', 'Pause'))
                        : c.t('开始识别', 'Start'),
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
            ],
          );
        },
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
                  ? c.t(
                      '正在监听（${c.captureMode.labelZh}），说话或播放视频后实时显示 ${c.subtitleContextLines} 句上下文双语字幕...',
                      'Listening (${c.captureMode.labelEn}) — up to ${c.subtitleContextLines} live bilingual context lines will appear here...',
                    )
                  : c.t(
                      '点击右上角「开始实时字幕」即可启动（支持系统声音内录与麦克风双轨采集）',
                      'Click "Start Subtitles" at top-right to begin (supports System Audio + Microphone dual capture)',
                    ),
              style: TextStyle(
                color: Colors.white60,
                fontSize: (c.fontSize - 1).clamp(11.0, 20.0),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentTile(
    SubtitleSegment seg,
    BabelAppController c, {
    bool dimmed = false,
  }) {
    final isDraft = seg.status == SubtitleStatus.draft;
    final hasDistinctTranslation = seg.translatedText.isNotEmpty &&
        seg.translatedText.trim() != seg.sourceText.trim();
    final badgeColor = seg.source == AudioSourceKind.system
        ? const Color(0xFF38BDF8)
        : const Color(0xFF34D399);
    final opacityScale = dimmed ? 0.65 : 1.0;

    return Opacity(
      opacity: opacityScale,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (c.showOriginal || !hasDistinctTranslation)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 2, right: 6),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            seg.source.label(c.isEnglish),
                            style: TextStyle(
                              color: badgeColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Expanded(
                          child: SelectableText(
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
                              fontStyle: isDraft
                                  ? FontStyle.italic
                                  : FontStyle.normal,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (hasDistinctTranslation)
                    Padding(
                      padding: EdgeInsets.only(top: c.showOriginal ? 2 : 0),
                      child: SelectableText(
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
            ),
            IconButton(
              tooltip: hasDistinctTranslation
                  ? c.t('复制此条译文', 'Copy translation')
                  : c.t('复制此条字幕', 'Copy caption'),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              iconSize: 14,
              color: Colors.white38,
              hoverColor: Colors.white12,
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final textToCopy =
                    hasDistinctTranslation ? seg.translatedText : seg.sourceText;
                final msg = hasDistinctTranslation
                    ? c.t('已复制该条译文', 'Copied translation')
                    : c.t('已复制该条字幕', 'Copied caption');
                await c.copyText(textToCopy);
                if (!mounted) return;
                messenger.showSnackBar(
                  SnackBar(
                    duration: const Duration(milliseconds: 1400),
                    content: Text(msg),
                  ),
                );
              },
              icon: const Icon(Icons.copy_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandedFooter(BuildContext context, BabelAppController c) {
    final sid = c.activeSessionId;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.08))),
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 2,
            runSpacing: 4,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: c.liveSegments.isEmpty
                    ? null
                    : () async {
                        await c.copySegments(c.liveSegments, mode: 'translations');
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content:
                                Text(c.t('已复制全部译文', 'Copied all translations')),
                          ),
                        );
                      },
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: Text(c.t('复制译文', 'Copy Trans'),
                    style: const TextStyle(fontSize: 12)),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: c.liveSegments.isEmpty
                    ? null
                    : () async {
                        await c.copySegments(
                          c.liveSegments,
                          mode: 'formatted',
                          format: ExportSubtitleFormat.srt,
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(c.t('已复制 SRT 字幕内容', 'Copied SRT text')),
                          ),
                        );
                      },
                icon: const Icon(Icons.subtitles_outlined, size: 15),
                label: Text(c.t('复制 SRT', 'Copy SRT'),
                    style: const TextStyle(fontSize: 12)),
              ),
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
                label: Text(c.t('导出 SRT', 'Export SRT'),
                    style: const TextStyle(fontSize: 12)),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF34D399),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: sid == null ? null : () => c.exportRecording(sid),
                icon: const Icon(Icons.audio_file_rounded, size: 15),
                label: Text(c.t('导出录音', 'Export WAV'),
                    style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: c.t('减小字号', 'Decrease font size'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.text_decrease_rounded,
                    size: 16, color: Colors.white60),
                onPressed: () => c.setFontSize(c.fontSize - 1),
              ),
              IconButton(
                tooltip: c.t('增大字号', 'Increase font size'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.text_increase_rounded,
                    size: 16, color: Colors.white60),
                onPressed: () => c.setFontSize(c.fontSize + 1),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _langLabel(String code, bool isEn) {
    switch (code) {
      case 'auto':
        return isEn ? 'Auto' : '自动';
      case 'zh':
        return isEn ? 'ZH' : '中文';
      case 'en':
        return 'EN';
      case 'ja':
        return isEn ? 'JA' : '日语';
      case 'ko':
        return isEn ? 'KO' : '韩语';
      case 'ru':
        return isEn ? 'RU' : '俄语';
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
