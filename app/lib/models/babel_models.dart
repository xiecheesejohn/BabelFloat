enum AudioSourceKind {
  system,
  microphone;

  static AudioSourceKind fromJson(String v) =>
      v == 'microphone' ? AudioSourceKind.microphone : AudioSourceKind.system;

  String get labelZh => this == AudioSourceKind.system ? '系统' : '我';
}

enum AudioCaptureMode {
  systemOnly('system_only', '仅系统声音'),
  microphoneOnly('microphone_only', '仅麦克风'),
  systemAndMicrophone('system_and_microphone', '系统 + 麦克风');

  const AudioCaptureMode(this.wire, this.labelZh);
  final String wire;
  final String labelZh;

  static AudioCaptureMode fromWire(String v) {
    return AudioCaptureMode.values.firstWhere(
      (e) => e.wire == v,
      orElse: () => AudioCaptureMode.systemAndMicrophone,
    );
  }
}

enum SubtitleStatus { draft, finalSegment }

enum RevisionKind {
  none('none'),
  autoLookback('auto_lookback'),
  manual('manual');

  const RevisionKind(this.wire);
  final String wire;

  static RevisionKind fromWire(String? v) {
    return RevisionKind.values.firstWhere(
      (e) => e.wire == v,
      orElse: () => RevisionKind.none,
    );
  }
}

enum ExportSubtitleFormat {
  srt('srt', 'SRT 字幕 (.srt)', 'srt'),
  vtt('vtt', 'WebVTT (.vtt)', 'vtt'),
  markdown('markdown', 'Markdown 纪要 (.md)', 'md'),
  txt('txt', '纯文本 (.txt)', 'txt');

  const ExportSubtitleFormat(this.wire, this.label, this.ext);
  final String wire;
  final String label;
  final String ext;
}

enum ExportSubtitleTrack {
  bilingualTranslatedFirst('bilingual_translated_first', '双语（译文在上）'),
  bilingualSourceFirst('bilingual_source_first', '双语（原文在上）'),
  translatedOnly('translated_only', '仅译文'),
  sourceOnly('source_only', '仅原文');

  const ExportSubtitleTrack(this.wire, this.label);
  final String wire;
  final String label;
}

class AudioDeviceInfo {
  const AudioDeviceInfo({
    required this.id,
    required this.name,
    required this.isDefault,
  });

  final String id;
  final String name;
  final bool isDefault;

  factory AudioDeviceInfo.fromJson(Map<String, dynamic> j) => AudioDeviceInfo(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? 'Unknown',
        isDefault: j['is_default'] as bool? ?? false,
      );
}

class SubtitleSegment {
  const SubtitleSegment({
    required this.id,
    required this.sessionId,
    required this.source,
    required this.startMs,
    required this.endMs,
    required this.detectedLang,
    required this.targetLang,
    required this.sourceText,
    required this.translatedText,
    required this.status,
    this.prevSourceText,
    this.prevTranslatedText,
    this.revisionCount = 0,
    this.revisionKind = RevisionKind.none,
  });

  final int id;
  final String sessionId;
  final AudioSourceKind source;
  final int startMs;
  final int endMs;
  final String detectedLang;
  final String targetLang;
  final String sourceText;
  final String translatedText;
  final SubtitleStatus status;
  final String? prevSourceText;
  final String? prevTranslatedText;
  final int revisionCount;
  final RevisionKind revisionKind;

  bool get hasRevision =>
      revisionCount > 0 ||
      (prevSourceText != null && prevSourceText != sourceText) ||
      (prevTranslatedText != null && prevTranslatedText != translatedText);

  factory SubtitleSegment.fromJson(Map<String, dynamic> j) => SubtitleSegment(
        id: (j['id'] as num?)?.toInt() ?? 0,
        sessionId: j['session_id'] as String? ?? '',
        source: AudioSourceKind.fromJson(j['source'] as String? ?? 'system'),
        startMs: (j['start_ms'] as num?)?.toInt() ?? 0,
        endMs: (j['end_ms'] as num?)?.toInt() ?? 0,
        detectedLang: j['detected_lang'] as String? ?? 'auto',
        targetLang: j['target_lang'] as String? ?? 'zh',
        sourceText: j['source_text'] as String? ?? '',
        translatedText: j['translated_text'] as String? ?? '',
        status: (j['status'] as String?) == 'draft'
            ? SubtitleStatus.draft
            : SubtitleStatus.finalSegment,
        prevSourceText: j['prev_source_text'] as String?,
        prevTranslatedText: j['prev_translated_text'] as String?,
        revisionCount: (j['revision_count'] as num?)?.toInt() ?? 0,
        revisionKind: RevisionKind.fromWire(j['revision_kind'] as String?),
      );

  String get formattedTime {
    final m = (startMs ~/ 60000).toString().padLeft(2, '0');
    final s = ((startMs % 60000) ~/ 1000).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class SessionInfo {
  const SessionInfo({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.durationMs,
    required this.audioPath,
    required this.targetLang,
    required this.captureMode,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final int durationMs;
  final String? audioPath;
  final String targetLang;
  final AudioCaptureMode captureMode;

  factory SessionInfo.fromJson(Map<String, dynamic> j) => SessionInfo(
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? '未命名会话',
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
        durationMs: (j['duration_ms'] as num?)?.toInt() ?? 0,
        audioPath: j['audio_path'] as String?,
        targetLang: j['target_lang'] as String? ?? 'zh',
        captureMode:
            AudioCaptureMode.fromWire(j['capture_mode'] as String? ?? ''),
      );

  String get formattedDuration {
    final secs = durationMs ~/ 1000;
    final m = (secs ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
