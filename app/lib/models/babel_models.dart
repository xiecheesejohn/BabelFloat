enum AudioSourceKind {
  system,
  microphone;

  static AudioSourceKind fromJson(String v) =>
      v == 'microphone' ? AudioSourceKind.microphone : AudioSourceKind.system;

  String get labelZh => this == AudioSourceKind.system ? '系统' : '我';
  String label(bool isEn) =>
      isEn ? (this == AudioSourceKind.system ? 'Sys' : 'Me') : labelZh;
}

enum AudioCaptureMode {
  systemOnly('system_only', '仅系统声音', 'System Only'),
  microphoneOnly('microphone_only', '仅麦克风', 'Mic Only'),
  systemAndMicrophone('system_and_microphone', '系统 + 麦克风', 'System + Mic');

  const AudioCaptureMode(this.wire, this.labelZh, this.labelEn);
  final String wire;
  final String labelZh;
  final String labelEn;

  String label(bool isEn) => isEn ? labelEn : labelZh;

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
  srt('srt', 'SRT 字幕 (.srt)', 'SRT Subtitles (.srt)', 'srt'),
  vtt('vtt', 'WebVTT (.vtt)', 'WebVTT (.vtt)', 'vtt'),
  markdown('markdown', 'Markdown 纪要 (.md)', 'Markdown Notes (.md)', 'md'),
  txt('txt', '纯文本 (.txt)', 'Plain Text (.txt)', 'txt');

  const ExportSubtitleFormat(this.wire, this.labelZh, this.labelEn, this.ext);
  final String wire;
  final String labelZh;
  final String labelEn;
  final String ext;

  String get label => labelZh;
  String localizedLabel(bool isEn) => isEn ? labelEn : labelZh;
}

enum ExportSubtitleTrack {
  bilingualTranslatedFirst(
      'bilingual_translated_first', '双语（译文在上）', 'Bilingual (Trans. top)'),
  bilingualSourceFirst(
      'bilingual_source_first', '双语（原文在上）', 'Bilingual (Orig. top)'),
  translatedOnly('translated_only', '仅译文', 'Translation Only'),
  sourceOnly('source_only', '仅原文', 'Original Only');

  const ExportSubtitleTrack(this.wire, this.labelZh, this.labelEn);
  final String wire;
  final String labelZh;
  final String labelEn;

  String get label => labelZh;
  String localizedLabel(bool isEn) => isEn ? labelEn : labelZh;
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

class HotwordPresetInfo {
  const HotwordPresetInfo({
    required this.id,
    required this.nameZh,
    required this.terms,
  });

  final String id;
  final String nameZh;
  final String terms;

  static const Map<String, String> _enNames = {
    'livestream_memes': 'Livestream Memes & Slang',
    'cs2': 'CS2 Esports, Pros & Callouts',
    'gaming': 'Gaming & Esports',
    'vtuber_acg': 'ACG & VTuber Streams',
    'geo_resources': 'Geography & Natural Resources',
    'world_places': 'World Countries & Places',
    'internet': 'Streaming & Web Platforms',
    'it': 'IT & Software Engineering',
    'ai': 'AI & Large Language Models',
    'finance': 'Finance & Investing',
    'pro': 'Business & Professional',
  };

  String displayName(bool isEn) {
    if (!isEn) return nameZh;
    return _enNames[id] ?? nameZh;
  }

  factory HotwordPresetInfo.fromJson(Map<String, dynamic> j) =>
      HotwordPresetInfo(
        id: j['id'] as String? ?? '',
        nameZh: j['name_zh'] as String? ?? '',
        terms: j['terms'] as String? ?? '',
      );
}

/// Configurable inference provider (Local offline, SiliconFlow, Groq, DeepSeek,
/// keyless local Ollama/LM Studio, or user-added custom OpenAI-compatible API).
class ProviderProfile {
  ProviderProfile({
    required this.id,
    required this.name,
    required this.providerWire,
    required this.isLocalEngine,
    required this.isBuiltIn,
    required this.baseUrl,
    required this.apiKey,
    required this.asrModel,
    required this.mtModel,
    required this.useCloudAsr,
    required this.useCloudMt,
    this.fallbackToLocal = true,
  });

  final String id;
  String name;
  String providerWire;
  final bool isLocalEngine;
  final bool isBuiltIn;
  String baseUrl;
  String apiKey;
  String asrModel;
  String mtModel;
  bool useCloudAsr;
  bool useCloudMt;
  bool fallbackToLocal;

  bool get isLocalEndpoint {
    final lower = baseUrl.trim().toLowerCase();
    return lower.startsWith('http://127.0.0.1') ||
        lower.startsWith('http://localhost') ||
        lower.startsWith('http://[::1]') ||
        lower.startsWith('http://0.0.0.0') ||
        lower.startsWith('http://192.168.') ||
        lower.startsWith('http://10.');
  }

  bool get isConfigured {
    if (isLocalEngine) return true;
    if (baseUrl.trim().isEmpty || mtModel.trim().isEmpty) return false;
    return isLocalEndpoint || apiKey.trim().isNotEmpty;
  }

  String get badgeLabel => badgeLabelFor(false);

  String badgeLabelFor(bool isEn) {
    if (isLocalEngine) return isEn ? 'Local' : '本地离线';
    if (isLocalEndpoint) return isEn ? 'Self-Hosted' : '本机服务';
    return isEn ? 'Cloud API' : '云端 API';
  }

  String localizedName(bool isEn) {
    if (!isEn) return name;
    switch (id) {
      case 'local':
        return 'Local Offline';
      case 'siliconflow':
        return 'SiliconFlow';
      case 'groq':
        return 'Groq Fast';
      case 'deepseek':
        return 'DeepSeek';
      case 'ollama':
        return 'Local Ollama';
      default:
        return name;
    }
  }

  Map<String, dynamic> toRustCloudJson() {
    if (isLocalEngine) {
      return const {'enabled': false};
    }
    return {
      'enabled': true,
      'provider': providerWire,
      'base_url': baseUrl.trim(),
      'api_key': apiKey.trim(),
      'asr_model': asrModel.trim(),
      'mt_model': mtModel.trim(),
      'use_cloud_asr': useCloudAsr && asrModel.trim().isNotEmpty,
      'use_cloud_mt': useCloudMt && mtModel.trim().isNotEmpty,
      'fallback_to_local': fallbackToLocal,
    };
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'provider_wire': providerWire,
        'is_local_engine': isLocalEngine,
        'is_built_in': isBuiltIn,
        'base_url': baseUrl,
        'api_key': apiKey,
        'asr_model': asrModel,
        'mt_model': mtModel,
        'use_cloud_asr': useCloudAsr,
        'use_cloud_mt': useCloudMt,
        'fallback_to_local': fallbackToLocal,
      };

  factory ProviderProfile.fromJson(Map<String, dynamic> j) => ProviderProfile(
        id: j['id'] as String? ?? 'custom',
        name: j['name'] as String? ?? '自定义模型',
        providerWire: j['provider_wire'] as String? ?? 'custom',
        isLocalEngine: j['is_local_engine'] as bool? ?? false,
        isBuiltIn: j['is_built_in'] as bool? ?? false,
        baseUrl: j['base_url'] as String? ?? '',
        apiKey: j['api_key'] as String? ?? '',
        asrModel: j['asr_model'] as String? ?? '',
        mtModel: j['mt_model'] as String? ?? '',
        useCloudAsr: j['use_cloud_asr'] as bool? ?? false,
        useCloudMt: j['use_cloud_mt'] as bool? ?? true,
        fallbackToLocal: j['fallback_to_local'] as bool? ?? true,
      );

  static List<ProviderProfile> defaults() => [
        ProviderProfile(
          id: 'local',
          name: '本地离线',
          providerWire: 'local',
          isLocalEngine: true,
          isBuiltIn: true,
          baseUrl: '',
          apiKey: '',
          asrModel: 'SenseVoice-Small (ONNX)',
          mtModel: 'HY-MT1.5-1.8B (GGUF)',
          useCloudAsr: false,
          useCloudMt: false,
        ),
        ProviderProfile(
          id: 'siliconflow',
          name: '硅基流动',
          providerWire: 'siliconflow',
          isLocalEngine: false,
          isBuiltIn: true,
          baseUrl: 'https://api.siliconflow.cn/v1',
          apiKey: '',
          asrModel: 'FunAudioLLM/SenseVoiceSmall',
          mtModel: 'Qwen/Qwen2.5-7B-Instruct',
          useCloudAsr: true,
          useCloudMt: true,
        ),
        ProviderProfile(
          id: 'groq',
          name: 'Groq 极速',
          providerWire: 'groq',
          isLocalEngine: false,
          isBuiltIn: true,
          baseUrl: 'https://api.groq.com/openai/v1',
          apiKey: '',
          asrModel: 'whisper-large-v3-turbo',
          mtModel: 'qwen/qwen3-32b',
          useCloudAsr: true,
          useCloudMt: true,
        ),
        ProviderProfile(
          id: 'deepseek',
          name: 'DeepSeek',
          providerWire: 'custom',
          isLocalEngine: false,
          isBuiltIn: true,
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: '',
          asrModel: '',
          mtModel: 'deepseek-chat',
          useCloudAsr: false,
          useCloudMt: true,
        ),
        ProviderProfile(
          id: 'ollama',
          name: 'Ollama 本机',
          providerWire: 'custom',
          isLocalEngine: false,
          isBuiltIn: true,
          baseUrl: 'http://127.0.0.1:11434/v1',
          apiKey: '',
          asrModel: '',
          mtModel: 'qwen2.5:7b',
          useCloudAsr: false,
          useCloudMt: true,
        ),
      ];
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

class AndroidPermissionsStatus {
  const AndroidPermissionsStatus({
    this.microphone = false,
    this.notifications = false,
    this.overlay = false,
    this.batteryOptimizationIgnored = false,
    this.sdkInt = 34,
  });

  final bool microphone;
  final bool notifications;
  final bool overlay;
  final bool batteryOptimizationIgnored;
  final int sdkInt;

  bool get allCoreGranted => microphone && notifications && overlay;

  int get missingCoreCount =>
      (microphone ? 0 : 1) + (notifications ? 0 : 1) + (overlay ? 0 : 1);

  factory AndroidPermissionsStatus.fromMap(Map<dynamic, dynamic> m) =>
      AndroidPermissionsStatus(
        microphone: m['microphone'] as bool? ?? false,
        notifications: m['notifications'] as bool? ?? true,
        overlay: m['overlay'] as bool? ?? false,
        batteryOptimizationIgnored:
            m['batteryOptimizationIgnored'] as bool? ?? false,
        sdkInt: (m['sdkInt'] as num?)?.toInt() ?? 34,
      );
}
