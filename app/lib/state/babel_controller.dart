import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../ffi/babel_ffi.dart';
import '../models/babel_models.dart';
import '../services/app_updater.dart';

/// Central reactive controller bridging Rust (`BabelFfi`) and native platform
/// channels (Windows Win32 overlay, Linux GTK3 overlay, Android ForegroundService
/// + AudioPlaybackCapture, macOS NSPanel + ScreenCaptureKit).
class BabelAppController extends ChangeNotifier {
  static const MethodChannel _platformChannel =
      MethodChannel('com.babelfloat/native');

  BabelFfi? _ffi;
  Timer? _pollTimer;
  Timer? _downloadPollTimer;

  bool initialized = false;
  bool engineRunning = false;
  bool paused = false;
  bool recordAudio = true;
  bool enableAec = true;

  // Android runtime permissions & onboarding state
  AndroidPermissionsStatus androidPermissions = const AndroidPermissionsStatus();
  bool androidOnboardingDone = false;

  // App UI display language ('zh' | 'en')
  String appLanguage = 'zh';
  bool get isEnglish => appLanguage == 'en';
  String t(String zh, String en) => isEnglish ? en : zh;

  void setAppLanguage(String lang) {
    final normalized = lang == 'en' ? 'en' : 'zh';
    if (appLanguage == normalized) return;
    appLanguage = normalized;
    notifyListeners();
    _saveSettings();
  }

  void toggleAppLanguage() => setAppLanguage(isEnglish ? 'zh' : 'en');

  // Audio & Language settings
  AudioCaptureMode captureMode = AudioCaptureMode.systemAndMicrophone;
  String sourceLang = 'auto';
  String targetLang = 'zh';
  String? selectedMicId;
  List<AudioDeviceInfo> microphones = const [];

  double systemLevel = 0.0;
  double micLevel = 0.0;
  final Set<int> _discardedSegmentIds = <int>{};

  // Floating subtitle overlay state
  bool showOriginal = true;
  bool overlayExpanded = false;
  bool overlayLocked = false;
  bool standaloneOverlayMode = false;
  bool androidOverlayRunning = false;
  double androidTopInsetDp = 0.0;
  double androidBottomInsetDp = 0.0;
  double androidLeftInsetDp = 0.0;
  double androidRightInsetDp = 0.0;
  int subtitleContextLines = 2; // Adjustable 1..6 lines, default 2
  double fontSize = 15.0;
  double overlayOpacity = 0.86;

  // Separated Provider Config (`editingProviderId`) vs Active Engine (`activeProviderId`)
  List<ProviderProfile> providers = ProviderProfile.defaults();
  String activeProviderId = 'local';
  String editingProviderId = 'local';
  bool testingCloud = false;
  String? cloudTestStatus;

  // Hotwords & terminology packs (loaded dynamically from Rust `PRESET_HOTWORDS`)
  List<HotwordPresetInfo> hotwordPresets = const [];
  Set<String> enabledHotwordPresets = {
    'livestream_memes',
    'cs2',
    'internet',
    'it',
    'ai',
    'geo_resources',
    'world_places',
  };
  String customHotwords = '';

  // On-demand lightweight model download state
  bool useMirrorDownload = true;
  bool downloadingModels = false;
  bool _cancelDownload = false;
  double downloadProgress = 0.0;
  String downloadStatus = '';

  // Session & History state
  String? activeSessionId;
  final List<SubtitleSegment> liveSegments = [];
  List<SessionInfo> sessions = const [];
  String historySearchQuery = '';
  bool refiningSession = false;

  String dataDir = '';
  String modelsDir = '';
  String? logFilePath;
  String? lastNotice;

  // Cross-platform app version & self-update state
  String appVersion = kAppVersion;
  int appBuildNumber = kAppBuildNumber;
  String appPlatform = Platform.operatingSystem;
  String appArch = detectPlatformArch().arch;
  bool checkingUpdate = false;
  bool downloadingUpdate = false;
  bool _cancelUpdateDownload = false;
  double updateDownloadProgress = 0.0;
  String updateStatus = '';
  AppUpdateInfo? availableUpdate;
  String? downloadedUpdatePath;
  bool updateBannerDismissed = false;

  ProviderProfile get activeProvider => providers.firstWhere(
        (p) => p.id == activeProviderId,
        orElse: () => providers.first,
      );

  ProviderProfile get editingProvider => providers.firstWhere(
        (p) => p.id == editingProviderId,
        orElse: () => providers.first,
      );

  Future<void> init() async {
    final docs = await getApplicationSupportDirectory();
    dataDir = p.join(docs.path, 'babel_data');
    await Directory(dataDir).create(recursive: true);

    await _loadSettings();
    modelsDir = await _resolveWritableModelsDir();
    _ffi = BabelFfi.tryLoad();

    if (_ffi != null) {
      _ffi!.init(dataDir);
      logFilePath = _ffi!.getLogPath();
      _loadHotwordPresets();
      refreshMicrophones();
      refreshSessions();
    } else {
      final err = BabelFfi.lastLoadError;
      final baseNotice = t(
        '未加载到 libbabel_bridge 动态库（请先编译 rust/crates/babel-bridge）',
        'libbabel_bridge dynamic library not found (build rust/crates/babel-bridge first).',
      );
      lastNotice = (err != null && err.isNotEmpty) ? '$baseNotice [$err]' : baseNotice;
    }

    if (Platform.isAndroid) {
      await _loadAndroidVersionInfo();
      await refreshAndroidWindowInsets();
      await refreshAndroidPermissions();
      await syncAndroidDownloadState();
    } else {
      final info = detectPlatformArch();
      appPlatform = info.platform;
      appArch = info.arch;
    }

    initialized = true;
    notifyListeners();

    // Non-blocking silent startup update check
    unawaited(checkForUpdates(silent: true));
  }

  File get _settingsFile => File(p.join(dataDir, 'settings.json'));

  Future<void> _loadSettings() async {
    try {
      if (!_settingsFile.existsSync()) return;
      final raw = await _settingsFile.readAsString();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      appLanguage = (map['app_language'] as String?) == 'en' ? 'en' : 'zh';
      sourceLang = map['source_lang'] as String? ?? 'auto';
      targetLang = map['target_lang'] as String? ?? 'zh';
      captureMode =
          AudioCaptureMode.fromWire(map['capture_mode'] as String? ?? '');
      selectedMicId = map['selected_mic_id'] as String?;
      recordAudio = map['record_audio'] as bool? ?? true;
      enableAec = map['enable_aec'] as bool? ?? true;
      showOriginal = map['show_original'] as bool? ?? true;
      subtitleContextLines =
          ((map['subtitle_context_lines'] as num?)?.toInt() ?? 2).clamp(1, 6);
      fontSize =
          ((map['font_size'] as num?)?.toDouble() ?? 15.0).clamp(12.0, 24.0);
      overlayOpacity =
          ((map['overlay_opacity'] as num?)?.toDouble() ?? 0.86).clamp(0.35, 0.96);
      useMirrorDownload = map['use_mirror_download'] as bool? ?? true;
      androidOnboardingDone = map['android_onboarding_done'] as bool? ?? false;
      customHotwords = map['custom_hotwords'] as String? ?? '';
      if (map['enabled_hotword_presets'] is List) {
        enabledHotwordPresets = (map['enabled_hotword_presets'] as List)
            .map((e) => e.toString())
            .toSet();
      }
      if (map['providers'] is List) {
        final saved = (map['providers'] as List)
            .whereType<Map<String, dynamic>>()
            .map(ProviderProfile.fromJson)
            .toList();
        if (saved.isNotEmpty) {
          // Ensure all built-in defaults exist while preserving saved credentials & custom entries
          final byId = {for (final p in saved) p.id: p};
          final merged = <ProviderProfile>[];
          for (final def in ProviderProfile.defaults()) {
            merged.add(byId.remove(def.id) ?? def);
          }
          merged.addAll(byId.values);
          providers = merged;
        }
      }
      activeProviderId = map['active_provider_id'] as String? ?? 'local';
      editingProviderId =
          map['editing_provider_id'] as String? ?? activeProviderId;
    } catch (_) {}
  }

  Future<void> _saveSettings() async {
    if (dataDir.isEmpty) return;
    try {
      final payload = {
        'app_language': appLanguage,
        'source_lang': sourceLang,
        'target_lang': targetLang,
        'capture_mode': captureMode.wire,
        'selected_mic_id': selectedMicId,
        'record_audio': recordAudio,
        'enable_aec': enableAec,
        'show_original': showOriginal,
        'subtitle_context_lines': subtitleContextLines,
        'font_size': fontSize,
        'overlay_opacity': overlayOpacity,
        'use_mirror_download': useMirrorDownload,
        'android_onboarding_done': androidOnboardingDone,
        'custom_hotwords': customHotwords,
        'enabled_hotword_presets': enabledHotwordPresets.toList(),
        'providers': providers.map((e) => e.toJson()).toList(),
        'active_provider_id': activeProviderId,
        'editing_provider_id': editingProviderId,
      };
      await _settingsFile.writeAsString(jsonEncode(payload));
    } catch (_) {}
  }

  /// Resolves models directory: prefers bundled models if present, otherwise uses
  /// writable `dataDir/models` so on-demand lightweight downloads work on every OS!
  Future<String> _resolveWritableModelsDir() async {
    final bundledCandidates = <String>[];
    if (Platform.isMacOS) {
      bundledCandidates.add(p.join(
        File(Platform.resolvedExecutable).parent.parent.path,
        'Resources',
        'models',
      ));
    } else if (Platform.isWindows || Platform.isLinux) {
      bundledCandidates.add(p.join(
        File(Platform.resolvedExecutable).parent.path,
        'data',
        'models',
      ));
    }
    bundledCandidates
        .add(p.normalize(p.join(Directory.current.path, '..', 'models')));

    for (final dir in bundledCandidates) {
      if (File(p.join(dir, 'silero_vad.onnx')).existsSync()) {
        return dir;
      }
    }

    final userModels = Directory(p.join(dataDir, 'models'));
    await userModels.create(recursive: true);
    return userModels.path;
  }

  bool get hasVadModel =>
      File(p.join(modelsDir, 'silero_vad.onnx')).existsSync();

  bool get hasAsrModel =>
      File(p.join(modelsDir, 'sense-voice', 'model.int8.onnx')).existsSync() &&
      File(p.join(modelsDir, 'sense-voice', 'tokens.txt')).existsSync();

  bool get hasMtModel => File(_resolveMtModelPath()).existsSync();

  String _resolveMtModelPath() {
    final hy = p.join(modelsDir, 'translator', 'HY-MT1.5-1.8B-Q4_K_M.gguf');
    if (File(hy).existsSync()) return hy;
    final q15 =
        p.join(modelsDir, 'translator', 'qwen2.5-1.5b-instruct-q4_k_m.gguf');
    if (File(q15).existsSync()) return q15;
    final q05 =
        p.join(modelsDir, 'translator', 'qwen2.5-0.5b-instruct-q4_k_m.gguf');
    if (File(q05).existsSync()) return q05;
    return hy;
  }

  String? _resolveWhisperModelPath() {
    final w = p.join(modelsDir, 'whisper', 'ggml-large-v3-turbo-q5_0.bin');
    return File(w).existsSync() ? w : null;
  }

  void _loadHotwordPresets() {
    if (_ffi == null) return;
    final res = _ffi!.listHotwordPresets();
    if (res['ok'] == true && res['data'] is List) {
      hotwordPresets = (res['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map(HotwordPresetInfo.fromJson)
          .toList();
    }
  }

  // ---- Provider configuration (separated from active selection!) ----

  void selectEditingProvider(String id) {
    editingProviderId = id;
    cloudTestStatus = null;
    notifyListeners();
    _saveSettings();
  }

  void activateProvider(String id) {
    final target = providers.firstWhere(
      (p) => p.id == id,
      orElse: () => providers.first,
    );
    final label = target.localizedName(isEnglish);
    if (!target.isConfigured) {
      lastNotice = t(
        '「$label」尚未填好接口地址、模型或 API Key，请先配置完成后再启用',
        '"$label" is missing Base URL, model ID, or API Key. Please complete configuration first.',
      );
      editingProviderId = id;
      notifyListeners();
      return;
    }
    activeProviderId = id;
    lastNotice = t(
      '已切换生效引擎：$label（${target.badgeLabelFor(false)}）',
      'Active engine switched to $label (${target.badgeLabelFor(true)})',
    );
    notifyListeners();
    _saveSettings();
  }

  void updateEditingProvider({
    String? name,
    String? baseUrl,
    String? apiKey,
    String? asrModel,
    String? mtModel,
    bool? useCloudAsr,
    bool? useCloudMt,
    bool? fallbackToLocal,
  }) {
    final p = editingProvider;
    if (name != null) p.name = name;
    if (baseUrl != null) p.baseUrl = baseUrl;
    if (apiKey != null) p.apiKey = apiKey;
    if (asrModel != null) p.asrModel = asrModel;
    if (mtModel != null) p.mtModel = mtModel;
    if (useCloudAsr != null) p.useCloudAsr = useCloudAsr;
    if (useCloudMt != null) p.useCloudMt = useCloudMt;
    if (fallbackToLocal != null) p.fallbackToLocal = fallbackToLocal;
    notifyListeners();
    _saveSettings();
  }

  void addCustomProvider({
    required String name,
    required String baseUrl,
    required String mtModel,
    String apiKey = '',
    String asrModel = '',
  }) {
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final profile = ProviderProfile(
      id: id,
      name: name.trim().isEmpty ? t('自定义模型', 'Custom Provider') : name.trim(),
      providerWire: 'custom',
      isLocalEngine: false,
      isBuiltIn: false,
      baseUrl: baseUrl.trim(),
      apiKey: apiKey.trim(),
      asrModel: asrModel.trim(),
      mtModel: mtModel.trim(),
      useCloudAsr: asrModel.trim().isNotEmpty,
      useCloudMt: true,
    );
    providers = [...providers, profile];
    editingProviderId = id;
    notifyListeners();
    _saveSettings();
  }

  void deleteCustomProvider(String id) {
    final target = providers.where((e) => e.id == id).firstOrNull;
    if (target == null || target.isBuiltIn) return;
    providers = providers.where((e) => e.id != id).toList();
    if (activeProviderId == id) activeProviderId = 'local';
    if (editingProviderId == id) editingProviderId = activeProviderId;
    notifyListeners();
    _saveSettings();
  }

  Future<void> testEditingProvider() async {
    if (_ffi == null) return;
    final p = editingProvider;
    if (p.isLocalEngine) {
      cloudTestStatus = hasAsrModel && hasMtModel
          ? t('本地离线模型已全部就绪', 'All local offline models are ready')
          : t('部分本地模型尚未下载，请在下方按需下载', 'Some local models are missing. Download below if needed.');
      notifyListeners();
      return;
    }
    testingCloud = true;
    cloudTestStatus = t('正在测试连通性与首字延迟...', 'Testing connectivity & TTFT latency...');
    notifyListeners();
    try {
      final cfg = p.toRustCloudJson();
      final res = await Future<Map<String, dynamic>>(() => _ffi!.testCloud(cfg));
      if (res['ok'] == true && res['data'] is Map<String, dynamic>) {
        final d = res['data'] as Map<String, dynamic>;
        cloudTestStatus = t(
          '连通成功 · ${d['latency_ms']} ms · 示例译文：${d['sample_output']}',
          'Connected · ${d['latency_ms']} ms · Sample: ${d['sample_output']}',
        );
      } else {
        cloudTestStatus = t('连接失败：${res['error']}', 'Connection failed: ${res['error']}');
      }
    } catch (e) {
      cloudTestStatus = t('测试异常：$e', 'Test error: $e');
    } finally {
      testingCloud = false;
      notifyListeners();
    }
  }

  // ---- Android runtime permissions & diagnostic helpers ----

  void markAndroidOnboardingDone() {
    if (androidOnboardingDone) return;
    androidOnboardingDone = true;
    notifyListeners();
    _saveSettings();
  }

  Future<void> refreshAndroidWindowInsets() async {
    if (!Platform.isAndroid) return;
    try {
      final raw = await _platformChannel
          .invokeMapMethod<dynamic, dynamic>('getSafeWindowInsets');
      if (raw != null) {
        final top = (raw['top'] as num?)?.toDouble() ?? 0.0;
        final bottom = (raw['bottom'] as num?)?.toDouble() ?? 0.0;
        final left = (raw['left'] as num?)?.toDouble() ?? 0.0;
        final right = (raw['right'] as num?)?.toDouble() ?? 0.0;
        if (top != androidTopInsetDp ||
            bottom != androidBottomInsetDp ||
            left != androidLeftInsetDp ||
            right != androidRightInsetDp) {
          androidTopInsetDp = top;
          androidBottomInsetDp = bottom;
          androidLeftInsetDp = left;
          androidRightInsetDp = right;
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  Future<void> refreshAndroidPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      final raw = await _platformChannel
          .invokeMapMethod<dynamic, dynamic>('checkAndroidPermissions');
      if (raw != null) {
        androidPermissions = AndroidPermissionsStatus.fromMap(raw);
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> requestAndroidStartupPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      final raw = await _platformChannel
          .invokeMapMethod<dynamic, dynamic>('requestStartupPermissions');
      if (raw != null) {
        androidPermissions = AndroidPermissionsStatus.fromMap(raw);
      }
    } catch (_) {}
    androidOnboardingDone = true;
    notifyListeners();
    await _saveSettings();
  }

  Future<void> requestAndroidSinglePermission(String kind) async {
    if (!Platform.isAndroid) return;
    try {
      switch (kind) {
        case 'microphone':
          final raw = await _platformChannel
              .invokeMapMethod<dynamic, dynamic>('requestMicrophonePermission');
          if (raw != null) {
            androidPermissions = AndroidPermissionsStatus.fromMap(raw);
          }
          break;
        case 'notifications':
          final wasDenied = !androidPermissions.notifications;
          final raw = await _platformChannel
              .invokeMapMethod<dynamic, dynamic>('requestNotificationPermission');
          if (raw != null) {
            androidPermissions = AndroidPermissionsStatus.fromMap(raw);
          }
          if (wasDenied && !androidPermissions.notifications) {
            await _platformChannel.invokeMethod('openNotificationSettings');
          }
          break;
        case 'overlay':
          await _platformChannel.invokeMethod('requestOverlayPermission');
          break;
        case 'battery':
          await _platformChannel
              .invokeMethod('requestIgnoreBatteryOptimizations');
          break;
        case 'app_settings':
          await _platformChannel.invokeMethod('openAppSettings');
          break;
      }
    } catch (_) {}
    await refreshAndroidPermissions();
  }

  // ---- Lightweight on-demand local model downloader (Resumable HTTP Range) ----

  int get partialDownloadBytes {
    if (modelsDir.isEmpty) return 0;
    var sum = 0;
    for (final rel in [
      'silero_vad.onnx',
      p.join('sense-voice', 'tokens.txt'),
      p.join('sense-voice', 'model.int8.onnx'),
      p.join('translator', 'HY-MT1.5-1.8B-Q4_K_M.gguf'),
    ]) {
      final part = File('${p.join(modelsDir, rel)}.part');
      if (part.existsSync()) {
        sum += part.lengthSync();
      }
    }
    return sum;
  }

  void setUseMirrorDownload(bool v) {
    useMirrorDownload = v;
    notifyListeners();
    _saveSettings();
  }

  Future<void> cancelModelDownload() async {
    _cancelDownload = true;
    if (Platform.isAndroid) {
      try {
        await _platformChannel.invokeMethod('cancelAndroidModelDownload');
      } catch (_) {}
      await syncAndroidDownloadState();
    }
  }

  Future<void> syncAndroidDownloadState() async {
    if (!Platform.isAndroid) return;
    try {
      final raw = await _platformChannel
          .invokeMapMethod<dynamic, dynamic>('getAndroidDownloadStatus');
      if (raw == null) return;
      final isRunning = raw['running'] as bool? ?? false;
      final prog = (raw['progress'] as num?)?.toDouble() ?? 0.0;
      final st = raw['status'] as String? ?? '';
      final completed = raw['completed'] as bool? ?? false;
      final cancelled = raw['cancelled'] as bool? ?? false;
      final err = raw['error'] as String?;

      if (isRunning) {
        downloadingModels = true;
        downloadProgress = prog.clamp(0.0, 1.0);
        if (st.isNotEmpty) downloadStatus = st;
        _startDownloadPollTimer();
        notifyListeners();
      } else {
        final wasDownloading = downloadingModels;
        _downloadPollTimer?.cancel();
        _downloadPollTimer = null;
        if (wasDownloading || completed || cancelled || err != null) {
          downloadingModels = false;
          downloadProgress = completed ? 1.0 : prog.clamp(0.0, 1.0);
          if (st.isNotEmpty) downloadStatus = st;
          if (completed && wasDownloading) {
            lastNotice = t('本地模型已下载就绪', 'Local models ready');
          }
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  void _startDownloadPollTimer() {
    if (_downloadPollTimer != null) return;
    _downloadPollTimer = Timer.periodic(
      const Duration(milliseconds: 300),
      (_) => syncAndroidDownloadState(),
    );
  }

  static Future<(HttpClientResponse, HttpClientRequest)> _openHttpWithRange({
    required HttpClient client,
    required String url,
    required int existingBytes,
  }) async {
    var current = Uri.parse(url);
    for (var hop = 0; hop < 8; hop++) {
      final req = await client.getUrl(current);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'BabelFloat/$kAppVersion');
      if (existingBytes > 0) {
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingBytes-');
      }
      final resp = await req.close();
      if (resp.statusCode == 301 ||
          resp.statusCode == 302 ||
          resp.statusCode == 303 ||
          resp.statusCode == 307 ||
          resp.statusCode == 308) {
        final loc = resp.headers.value(HttpHeaders.locationHeader);
        await resp.drain<void>();
        if (loc == null || loc.isEmpty) {
          throw HttpException('Redirect ${resp.statusCode} without Location', uri: current);
        }
        current = current.resolve(loc);
        continue;
      }
      return (resp, req);
    }
    throw HttpException('Too many redirects for $url', uri: current);
  }

  static int _parseTotalFromContentRange(String? contentRange) {
    if (contentRange == null || contentRange.isEmpty) return -1;
    final slash = contentRange.lastIndexOf('/');
    if (slash < 0 || slash + 1 >= contentRange.length) return -1;
    final tail = contentRange.substring(slash + 1).trim();
    if (tail == '*') return -1;
    return int.tryParse(tail) ?? -1;
  }

  /// Downloads [url] into [destFile] using a `.part` staging file and HTTP `Range`
  /// resumption (`206 Partial Content` / `416` validation). Preserves `.part` on
  /// cancellation or network error so subsequent calls resume where they left off.
  static Future<void> downloadFileResumable({
    required HttpClient client,
    required String url,
    required File destFile,
    required bool Function() isCancelled,
    void Function(int received, int total)? onProgress,
  }) async {
    if (destFile.existsSync() && destFile.lengthSync() > 0) return;
    await destFile.parent.create(recursive: true);
    final part = File('${destFile.path}.part');
    var existingBytes = part.existsSync() ? part.lengthSync() : 0;

    final (resp, _) = await _openHttpWithRange(
      client: client,
      url: url,
      existingBytes: existingBytes,
    );

    final contentRange = resp.headers.value(HttpHeaders.contentRangeHeader);
    if (resp.statusCode == 416) {
      await resp.drain<void>();
      final rangeTotal = _parseTotalFromContentRange(contentRange);
      if (rangeTotal > 0 && existingBytes >= rangeTotal) {
        if (destFile.existsSync()) destFile.deleteSync();
        await part.rename(destFile.path);
        onProgress?.call(rangeTotal, rangeTotal);
        return;
      }
      if (part.existsSync()) part.deleteSync();
      throw HttpException('HTTP 416 range mismatch for $url');
    }

    int total;
    FileMode writeMode;
    if (resp.statusCode == 206) {
      final crTotal = _parseTotalFromContentRange(contentRange);
      total = crTotal > 0
          ? crTotal
          : (resp.contentLength > 0 ? existingBytes + resp.contentLength : -1);
      writeMode = FileMode.append;
    } else if (resp.statusCode == 200) {
      existingBytes = 0;
      total = resp.contentLength;
      writeMode = FileMode.write;
    } else {
      await resp.drain<void>();
      throw HttpException('HTTP ${resp.statusCode} for $url');
    }

    var received = existingBytes;
    final sink = part.openWrite(mode: writeMode);
    var completedCleanly = false;
    try {
      await for (final chunk in resp) {
        if (isCancelled()) {
          await sink.flush();
          await sink.close();
          return;
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      if (total > 0 && received < total) {
        throw HttpException('Incomplete download ($received/$total bytes) for $url');
      }
      completedCleanly = true;
    } finally {
      if (!completedCleanly) {
        try {
          await sink.close();
        } catch (_) {}
      }
    }

    if (destFile.existsSync()) destFile.deleteSync();
    await part.rename(destFile.path);
  }

  Future<void> downloadLocalModels({required bool includeMtModel}) async {
    if (downloadingModels) return;

    final hfHost =
        useMirrorDownload ? 'https://hf-mirror.com' : 'https://huggingface.co';
    final tasks = <(String label, String url, String relPath)>[
      (
        t('Silero VAD v5 (静音检测)', 'Silero VAD v5 (Voice Activity)'),
        'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx',
        'silero_vad.onnx',
      ),
      (
        t('SenseVoice 词表', 'SenseVoice Tokens'),
        '$hfHost/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/tokens.txt',
        p.join('sense-voice', 'tokens.txt'),
      ),
      (
        'SenseVoice-Small int8 ASR (~230 MB)',
        '$hfHost/csukuangfj/sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/resolve/main/model.int8.onnx',
        p.join('sense-voice', 'model.int8.onnx'),
      ),
      if (includeMtModel)
        (
          t('腾讯 HY-MT1.5-1.8B 离线翻译 (~1.1 GB)', 'Tencent HY-MT1.5-1.8B Local MT (~1.1 GB)'),
          '$hfHost/tencent/HY-MT1.5-1.8B-GGUF/resolve/main/HY-MT1.5-1.8B-Q4_K_M.gguf',
          p.join('translator', 'HY-MT1.5-1.8B-Q4_K_M.gguf'),
        ),
    ];

    downloadingModels = true;
    _cancelDownload = false;
    downloadProgress = 0.0;
    downloadStatus = t('准备断点续传下载离线模型...', 'Preparing resumable model download...');
    notifyListeners();

    if (Platform.isAndroid) {
      try {
        final payload = tasks
            .map((task) => {
                  'label': task.$1,
                  'url': task.$2,
                  'destPath': p.join(modelsDir, task.$3),
                })
            .toList();
        await _platformChannel.invokeMethod('startAndroidModelDownload', {
          'tasksJson': jsonEncode(payload),
          'isEnglish': isEnglish,
        });
        _startDownloadPollTimer();
        await syncAndroidDownloadState();
      } catch (e) {
        downloadingModels = false;
        downloadStatus = t(
          '无法启动后台下载服务：$e（请检查通知权限后重试）',
          'Failed to start download service: $e',
        );
        notifyListeners();
      }
      return;
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      for (var idx = 0; idx < tasks.length; idx++) {
        if (_cancelDownload) {
          downloadStatus = t(
            '已暂停下载（已保留断点缓存，下次点击可续传）',
            'Download paused (partial cache preserved for resume)',
          );
          break;
        }
        final (label, url, relPath) = tasks[idx];
        final dst = File(p.join(modelsDir, relPath));
        if (dst.existsSync() && dst.lengthSync() > 0) {
          downloadProgress = (idx + 1) / tasks.length;
          downloadStatus = t('已存在，跳过：$label', 'Already present, skipped: $label');
          notifyListeners();
          continue;
        }
        downloadStatus = t(
          '正在下载 (${idx + 1}/${tasks.length})：$label',
          'Downloading (${idx + 1}/${tasks.length}): $label',
        );
        notifyListeners();

        var lastUiTick = DateTime.now();
        await downloadFileResumable(
          client: client,
          url: url,
          destFile: dst,
          isCancelled: () => _cancelDownload,
          onProgress: (received, total) {
            final now = DateTime.now();
            if (now.difference(lastUiTick).inMilliseconds >= 120) {
              lastUiTick = now;
              final fileFrac =
                  total > 0 ? (received / total).clamp(0.0, 1.0) : 0.5;
              downloadProgress =
                  ((idx + fileFrac) / tasks.length).clamp(0.0, 1.0);
              final mb = (received / (1024 * 1024)).toStringAsFixed(1);
              final totalMb = total > 0
                  ? '/${(total / (1024 * 1024)).toStringAsFixed(1)} MB'
                  : ' MB';
              downloadStatus = t(
                '下载中 (${idx + 1}/${tasks.length}) $label · $mb$totalMb',
                'Downloading (${idx + 1}/${tasks.length}) $label · $mb$totalMb',
              );
              notifyListeners();
            }
          },
        );
        if (_cancelDownload) {
          downloadStatus = t(
            '已暂停下载（已保留断点缓存，下次点击可续传）',
            'Download paused (partial cache preserved for resume)',
          );
          break;
        }
      }
      if (!_cancelDownload) {
        downloadProgress = 1.0;
        downloadStatus = t(
          '模型下载完成，可立即离线使用！',
          'Models downloaded and ready for offline use!',
        );
        lastNotice = t('本地模型已下载就绪', 'Local models ready');
      }
    } catch (e) {
      downloadStatus = t(
        '下载中断：$e（已保留断点进度，切换镜像或重试可续传）',
        'Download failed: $e (partial progress saved; toggle mirror or retry)',
      );
    } finally {
      client.close(force: true);
      downloadingModels = false;
      notifyListeners();
    }
  }

  // ---- Audio, Hotwords & Language controls ----

  void refreshMicrophones() {
    if (_ffi == null) return;
    final res = _ffi!.listMicrophones();
    if (res['ok'] == true && res['data'] is List) {
      microphones = (res['data'] as List)
          .map((e) => AudioDeviceInfo.fromJson(e as Map<String, dynamic>))
          .toList();
      if (selectedMicId != null &&
          !microphones.any((m) => m.id == selectedMicId)) {
        selectedMicId = null;
      }
      notifyListeners();
    }
  }

  void refreshSessions() {
    if (_ffi == null) return;
    final res = historySearchQuery.trim().isEmpty
        ? _ffi!.listSessions()
        : _ffi!.searchSessions(historySearchQuery.trim());
    if (res['ok'] == true && res['data'] is List) {
      sessions = (res['data'] as List)
          .map((e) => SessionInfo.fromJson(e as Map<String, dynamic>))
          .toList();
      notifyListeners();
    }
  }

  void setHistorySearch(String q) {
    historySearchQuery = q;
    refreshSessions();
  }

  Future<void> deleteSession(String sessionId) async {
    if (_ffi == null) return;
    _ffi!.deleteSession(sessionId);
    refreshSessions();
  }

  Future<void> refineSessionTranslations(String sessionId) async {
    if (_ffi == null || refiningSession) return;
    refiningSession = true;
    lastNotice = t('正在结合上下文润色整场会话译文...', 'Refining session translations with context...');
    notifyListeners();
    try {
      final req = {
        'session_id': sessionId,
        'target_lang': targetLang,
        'mt_model_path': _resolveMtModelPath(),
        'cloud': activeProvider.toRustCloudJson(),
      };
      final res =
          await Future<Map<String, dynamic>>(() => _ffi!.refineSessionTranslations(req));
      if (res['ok'] == true && res['data'] is Map<String, dynamic>) {
        final cnt = (res['data'] as Map<String, dynamic>)['revised_count'] ?? 0;
        lastNotice = t('全文润色完成，共优化 $cnt 句译文', 'Refinement complete: updated $cnt translation(s)');
      } else {
        lastNotice = t('润色失败：${res['error']}', 'Refinement failed: ${res['error']}');
      }
    } finally {
      refiningSession = false;
      notifyListeners();
    }
  }

  List<SubtitleSegment> loadSessionSegments(String sessionId) {
    if (_ffi == null) return const [];
    final res = _ffi!.getSegments(sessionId);
    if (res['ok'] == true && res['data'] is List) {
      return (res['data'] as List)
          .map((e) => SubtitleSegment.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    return const [];
  }

  void setCaptureMode(AudioCaptureMode mode) {
    captureMode = mode;
    notifyListeners();
    _saveSettings();
  }

  void setSelectedMic(String? micId) {
    selectedMicId = micId;
    notifyListeners();
    _saveSettings();
  }

  void setRecordAudio(bool enabled) {
    recordAudio = enabled;
    notifyListeners();
    _saveSettings();
  }

  void setEnableAec(bool enabled) {
    enableAec = enabled;
    notifyListeners();
    _saveSettings();
  }

  void setSourceLang(String lang) {
    sourceLang = lang;
    notifyListeners();
    _saveSettings();
  }

  void setTargetLang(String lang) {
    targetLang = lang;
    _ffi?.setTargetLang(lang);
    notifyListeners();
    _saveSettings();
  }

  void toggleHotwordPreset(String presetId) {
    if (enabledHotwordPresets.contains(presetId)) {
      enabledHotwordPresets = {...enabledHotwordPresets}..remove(presetId);
    } else {
      enabledHotwordPresets = {...enabledHotwordPresets, presetId};
    }
    notifyListeners();
    _saveSettings();
  }

  void setCustomHotwords(String text) {
    customHotwords = text;
    notifyListeners();
    _saveSettings();
  }

  // ---- Start / Stop live capture session ----

  Future<void> toggleStartStop() async {
    if (engineRunning) {
      await stopCapture();
    } else {
      await startCapture();
    }
  }

  Future<void> startCapture() async {
    if (_ffi == null) {
      _ffi = BabelFfi.tryLoad();
      if (_ffi != null) {
        _ffi!.init(dataDir);
        logFilePath = _ffi!.getLogPath();
        _loadHotwordPresets();
        refreshMicrophones();
        refreshSessions();
      } else {
        final err = BabelFfi.lastLoadError;
        final base = t('原生引擎尚未加载', 'Native engine not loaded');
        lastNotice = (err != null && err.isNotEmpty) ? '$base [$err]' : base;
        notifyListeners();
        return;
      }
    }

    final active = activeProvider;
    final activeLabel = active.localizedName(isEnglish);
    if (!active.isLocalEngine && !active.isConfigured) {
      lastNotice = t(
        '当前所选模型「$activeLabel」尚未配置完成，请前往「模型与设置」填写 API Key',
        'Active provider "$activeLabel" is not configured yet. Enter API Key in Settings.',
      );
      notifyListeners();
      return;
    }
    if (active.isLocalEngine && !hasAsrModel && !hasMtModel) {
      lastNotice = t(
        '尚未检测到本地模型，请在「模型与设置」一键下载模型，或切换至云端 API',
        'No local models detected. Download models in Settings or switch to a Cloud API.',
      );
      notifyListeners();
      return;
    }

    liveSegments.clear();
    _discardedSegmentIds.clear();
    final cfg = {
      'source_lang': sourceLang,
      'target_lang': targetLang,
      'capture_mode': captureMode.wire,
      'selected_mic_id': selectedMicId,
      'record_audio': recordAudio,
      'enable_aec': enableAec,
      'data_dir': dataDir,
      'asr_engine': _resolveWhisperModelPath() != null ? 'whisper' : 'sensevoice',
      'hotword_presets': enabledHotwordPresets.toList(),
      'custom_hotwords': customHotwords,
      'cloud': active.toRustCloudJson(),
      'models': {
        'vad_model': p.join(modelsDir, 'silero_vad.onnx'),
        'asr_model': p.join(modelsDir, 'sense-voice', 'model.int8.onnx'),
        'asr_tokens': p.join(modelsDir, 'sense-voice', 'tokens.txt'),
        'whisper_model': _resolveWhisperModelPath(),
        'mt_model': _resolveMtModelPath(),
      },
      'endpoint_silence_ms': 420,
      'max_segment_ms': 6000,
      'draft_interval_ms': 240,
    };

    final res = _ffi!.startSession(cfg);
    if (res['ok'] == true) {
      final session = SessionInfo.fromJson(res['data'] as Map<String, dynamic>);
      activeSessionId = session.id;
      engineRunning = true;
      paused = false;
      lastNotice = null;

      // Start platform native audio capture / foreground service where needed
      if (Platform.isAndroid || Platform.isMacOS) {
        try {
          await _platformChannel.invokeMethod('startSystemAudioCapture', {
            'captureMode': captureMode.wire,
            'showOverlay': Platform.isAndroid,
          });
          if (Platform.isAndroid) {
            androidOverlayRunning = true;
          }
        } catch (e) {
          lastNotice = t('系统音频权限提示：$e', 'System audio permission notice: $e');
        }
      }

      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(
        const Duration(milliseconds: 40),
        (_) => _drainEvents(),
      );
      refreshSessions();
    } else {
      lastNotice = t('启动失败：${res['error']}', 'Failed to start: ${res['error']}');
    }
    notifyListeners();
  }

  Future<void> stopCapture() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    try {
      await _platformChannel.invokeMethod('stopSystemAudioCapture');
    } catch (_) {}
    androidOverlayRunning = false;
    _ffi?.stopSession();
    engineRunning = false;
    paused = false;
    systemLevel = 0;
    micLevel = 0;
    refreshSessions();
    notifyListeners();
  }

  void togglePause() {
    if (!engineRunning) return;
    paused = !paused;
    _ffi?.setPaused(paused);
    notifyListeners();
  }

  void _drainEvents() {
    if (_ffi == null) return;
    var dirty = false;
    var captionChanged = false;
    for (var i = 0; i < 32; i++) {
      final ev = _ffi!.pollEvent();
      if (ev == null || ev['ok'] != true) break;
      final body = ev['data'] as Map<String, dynamic>?;
      if (body == null) continue;
      final type = body['type'] as String?;
      final data = body['data'];

      if (type == 'segment_updated' && data is Map<String, dynamic>) {
        final seg = SubtitleSegment.fromJson(data);
        if (seg.status != SubtitleStatus.draft && seg.sourceText.trim().isEmpty) {
          _discardedSegmentIds.add(seg.id);
          if (_discardedSegmentIds.length > 512) {
            _discardedSegmentIds.remove(_discardedSegmentIds.first);
          }
          liveSegments.removeWhere((s) => s.id == seg.id);
          dirty = true;
          captionChanged = true;
          continue;
        }
        if (seg.status == SubtitleStatus.draft && _discardedSegmentIds.contains(seg.id)) {
          continue;
        }
        var nextSeg = seg;
        final idx = liveSegments.indexWhere((s) => s.id == seg.id);
        if (idx >= 0) {
          final existing = liveSegments[idx];
          if (existing.status != SubtitleStatus.draft &&
              seg.status == SubtitleStatus.draft) {
            continue;
          }
          if (existing.status == SubtitleStatus.draft &&
              seg.status == SubtitleStatus.draft &&
              seg.sourceText.length < existing.sourceText.length) {
            nextSeg = SubtitleSegment(
              id: seg.id,
              sessionId: seg.sessionId,
              source: seg.source,
              startMs: seg.startMs,
              endMs: seg.endMs,
              detectedLang: seg.detectedLang,
              targetLang: seg.targetLang,
              sourceText: existing.sourceText,
              translatedText: seg.translatedText,
              status: seg.status,
              prevSourceText: seg.prevSourceText,
              prevTranslatedText: seg.prevTranslatedText,
              revisionCount: seg.revisionCount,
              revisionKind: seg.revisionKind,
            );
          }
          final sameLangClear = nextSeg.detectedLang.isNotEmpty &&
              nextSeg.detectedLang.toLowerCase() == targetLang.toLowerCase();
          if (nextSeg.translatedText.isEmpty &&
              existing.translatedText.isNotEmpty &&
              !sameLangClear) {
            nextSeg = SubtitleSegment(
              id: nextSeg.id,
              sessionId: nextSeg.sessionId,
              source: nextSeg.source,
              startMs: nextSeg.startMs,
              endMs: nextSeg.endMs,
              detectedLang: nextSeg.detectedLang,
              targetLang: nextSeg.targetLang,
              sourceText: nextSeg.sourceText,
              translatedText: existing.translatedText,
              status: nextSeg.status,
              prevSourceText: nextSeg.prevSourceText,
              prevTranslatedText: nextSeg.prevTranslatedText,
              revisionCount: nextSeg.revisionCount,
              revisionKind: nextSeg.revisionKind,
            );
          }
          liveSegments[idx] = nextSeg;
        } else {
          var insertAt = liveSegments.length;
          while (insertAt > 0 && liveSegments[insertAt - 1].id > nextSeg.id) {
            insertAt--;
          }
          liveSegments.insert(insertAt, nextSeg);
        }
        dirty = true;
        captionChanged = true;
      } else if (type == 'audio_level' && data is Map<String, dynamic>) {
        final src = data['source'] as String?;
        final rms = (data['rms'] as num?)?.toDouble() ?? 0.0;
        if (src == 'system') {
          systemLevel = rms;
        } else {
          micLevel = rms;
        }
        dirty = true;
      } else if (type == 'error' && data is String) {
        lastNotice = data;
        dirty = true;
      }
    }
    if (captionChanged && Platform.isAndroid && androidOverlayRunning) {
      _pushCaptionToAndroidOverlay();
    }
    if (dirty) notifyListeners();
  }

  void _pushCaptionToAndroidOverlay() {
    final visible = liveSegments.length <= subtitleContextLines
        ? liveSegments
        : liveSegments.sublist(liveSegments.length - subtitleContextLines);
    final srcLines = <String>[];
    final trLines = <String>[];
    for (final s in visible) {
      if (showOriginal || s.translatedText.isEmpty) {
        srcLines.add('[${s.source.label(isEnglish)}] ${s.sourceText}');
      }
      if (s.translatedText.isNotEmpty) {
        trLines.add(s.translatedText);
      }
    }
    _platformChannel.invokeMethod('updateOverlayCaption', {
      'sourceText': srcLines.join('\n'),
      'translatedText': trLines.join('\n'),
      'fontSize': fontSize,
      'opacity': overlayOpacity,
    }).catchError((_) {});
  }

  // ---- Direct Copy (Translations / Bilingual / SRT / VTT / MD / TXT) ----

  String _formatTs(int ms, String sep) {
    final clamped = ms < 0 ? 0 : ms;
    final h = (clamped ~/ 3600000).toString().padLeft(2, '0');
    final m = ((clamped % 3600000) ~/ 60000).toString().padLeft(2, '0');
    final s = ((clamped % 60000) ~/ 1000).toString().padLeft(2, '0');
    final rem = (clamped % 1000).toString().padLeft(3, '0');
    return '$h:$m:$s$sep$rem';
  }

  String _formatExportBody(
    SubtitleSegment seg,
    ExportSubtitleTrack track,
    bool includeSourceTag,
  ) {
    final prefix = includeSourceTag ? '[${seg.source.label(isEnglish)}] ' : '';
    final src = seg.sourceText.trim();
    final tr = seg.translatedText.trim();
    final same = tr.isEmpty || tr == src;
    switch (track) {
      case ExportSubtitleTrack.bilingualTranslatedFirst:
        return same ? '$prefix$src' : '$prefix$tr\n$src';
      case ExportSubtitleTrack.bilingualSourceFirst:
        return same ? '$prefix$src' : '$prefix$src\n$tr';
      case ExportSubtitleTrack.translatedOnly:
        return same ? '$prefix$src' : '$prefix$tr';
      case ExportSubtitleTrack.sourceOnly:
        return '$prefix$src';
    }
  }

  String formatSubtitlesForCopy(
    List<SubtitleSegment> segs, {
    required String mode, // 'translations' | 'bilingual' | 'originals' | 'formatted'
    ExportSubtitleFormat format = ExportSubtitleFormat.srt,
    ExportSubtitleTrack track = ExportSubtitleTrack.bilingualTranslatedFirst,
    bool includeSourceTag = true,
  }) {
    if (mode == 'translations') {
      return segs
          .map((s) {
            final tr = s.translatedText.trim();
            return tr.isEmpty ? s.sourceText.trim() : tr;
          })
          .where((l) => l.isNotEmpty)
          .join('\n');
    }
    if (mode == 'originals') {
      return segs
          .map((s) => s.sourceText.trim())
          .where((l) => l.isNotEmpty)
          .join('\n');
    }
    if (mode == 'bilingual') {
      return segs.map((s) {
        final hasTr =
            s.translatedText.trim().isNotEmpty && s.translatedText != s.sourceText;
        final badge = s.source.label(isEnglish);
        return hasTr
            ? '[${s.formattedTime}] [$badge] ${s.sourceText}\n${s.translatedText}'
            : '[${s.formattedTime}] [$badge] ${s.sourceText}';
      }).join('\n\n');
    }
    switch (format) {
      case ExportSubtitleFormat.srt:
        return List.generate(segs.length, (i) {
          final seg = segs[i];
          final start = _formatTs(seg.startMs, ',');
          final end = _formatTs(
              seg.endMs > seg.startMs + 100 ? seg.endMs : seg.startMs + 100,
              ',');
          return '${i + 1}\n$start --> $end\n${_formatExportBody(seg, track, includeSourceTag)}';
        }).join('\n\n');
      case ExportSubtitleFormat.vtt:
        final body = segs.map((seg) {
          final start = _formatTs(seg.startMs, '.');
          final end = _formatTs(
              seg.endMs > seg.startMs + 100 ? seg.endMs : seg.startMs + 100,
              '.');
          return '$start --> $end\n${_formatExportBody(seg, track, includeSourceTag)}';
        }).join('\n\n');
        return 'WEBVTT\n\n$body';
      case ExportSubtitleFormat.markdown:
        final header = t('# BabelFloat 字幕导出\n\n', '# BabelFloat Subtitles\n\n');
        final rows = segs.map((seg) {
          final body = _formatExportBody(seg, track, includeSourceTag)
              .replaceAll('\n', '  \n  ');
          return '- **`[${seg.formattedTime}]`** $body';
        }).join('\n');
        return '$header$rows';
      case ExportSubtitleFormat.txt:
        return segs.map((seg) {
          final body = _formatExportBody(seg, track, includeSourceTag)
              .replaceAll('\n', ' | ');
          return '[${seg.formattedTime}] $body';
        }).join('\n');
    }
  }

  Future<void> copyText(String text, {String? notice}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: trimmed));
    lastNotice = notice ?? t('已复制到剪贴板', 'Copied to clipboard');
    notifyListeners();
  }

  Future<void> copySegments(
    List<SubtitleSegment> segs, {
    required String mode,
    ExportSubtitleFormat format = ExportSubtitleFormat.srt,
    ExportSubtitleTrack track = ExportSubtitleTrack.bilingualTranslatedFirst,
    bool includeSourceTag = true,
  }) async {
    if (segs.isEmpty) {
      lastNotice = t('当前没有可复制的字幕内容', 'No subtitles available to copy');
      notifyListeners();
      return;
    }
    final payload = formatSubtitlesForCopy(
      segs,
      mode: mode,
      format: format,
      track: track,
      includeSourceTag: includeSourceTag,
    );
    await Clipboard.setData(ClipboardData(text: payload));
    final n = segs.length;
    if (mode == 'translations') {
      lastNotice = t('已复制全部译文（$n 条）', 'Copied $n translation(s)');
    } else if (mode == 'originals') {
      lastNotice = t('已复制全部原文（$n 条）', 'Copied $n original line(s)');
    } else if (mode == 'bilingual') {
      lastNotice = t('已复制双语字幕（$n 条）', 'Copied $n bilingual subtitle(s)');
    } else {
      final tag = format.ext.toUpperCase();
      lastNotice = t('已复制 $tag 字幕内容（$n 条）', 'Copied $tag subtitle text ($n cue(s))');
    }
    notifyListeners();
  }

  // ---- Export & Diagnostic Logs ----

  Future<String?> exportSubtitles({
    required String sessionId,
    required ExportSubtitleFormat format,
    required ExportSubtitleTrack track,
    bool includeSourceTag = true,
  }) async {
    if (_ffi == null) return null;
    final exportDir = await _exportsDirectory();
    final dst = p.join(exportDir.path, 'BabelFloat_$sessionId.${format.ext}');
    final res = _ffi!.exportSubtitles({
      'session_id': sessionId,
      'format': format.wire,
      'track': track.wire,
      'include_source_tag': includeSourceTag,
      'dst_path': dst,
    });
    if (res['ok'] == true) {
      lastNotice = t('字幕已导出：$dst', 'Subtitles exported: $dst');
      notifyListeners();
      return dst;
    }
    lastNotice = t('导出字幕失败：${res['error']}', 'Subtitle export failed: ${res['error']}');
    notifyListeners();
    return null;
  }

  Future<String?> exportRecording(String sessionId) async {
    if (_ffi == null) return null;
    final exportDir = await _exportsDirectory();
    final dst = p.join(exportDir.path, 'BabelFloat_$sessionId.wav');
    final res = _ffi!.exportRecording(sessionId, dst);
    if (res['ok'] == true) {
      lastNotice = t('录音已导出：$dst', 'Audio exported: $dst');
      notifyListeners();
      return dst;
    }
    lastNotice = t('导出录音失败：${res['error']}', 'Audio export failed: ${res['error']}');
    notifyListeners();
    return null;
  }

  Future<String> readDiagnosticLogTail({int maxLines = 80}) async {
    final path = logFilePath ?? p.join(dataDir, 'logs', 'babelfloat.log');
    final file = File(path);
    if (!file.existsSync()) {
      return t(
        '暂无诊断日志（开始一次识别后会自动记录）',
        'No diagnostic log yet (recorded automatically once capture starts).',
      );
    }
    final lines = await file.readAsLines();
    final start = lines.length > maxLines ? lines.length - maxLines : 0;
    return lines.sublist(start).join('\n');
  }

  Future<Directory> _exportsDirectory() async {
    final base = await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'BabelFloatExports'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  // ---- Native Floating Overlay Controls ----

  Future<void> toggleStandaloneOverlayMode() async {
    if (Platform.isAndroid) {
      await toggleAndroidFloatingOverlay();
      return;
    }
    standaloneOverlayMode = !standaloneOverlayMode;
    try {
      await _platformChannel.invokeMethod('setFloatingOverlayMode', {
        'enabled': standaloneOverlayMode,
        'clickThrough': standaloneOverlayMode && overlayLocked,
      });
    } catch (_) {}
    notifyListeners();
  }

  Future<void> toggleAndroidFloatingOverlay() async {
    if (!Platform.isAndroid) return;
    try {
      if (androidOverlayRunning) {
        await _platformChannel.invokeMethod('hideFloatingOverlay');
        androidOverlayRunning = false;
      } else {
        await _platformChannel.invokeMethod('showFloatingOverlay');
        androidOverlayRunning = true;
        _pushCaptionToAndroidOverlay();
      }
    } catch (e) {
      lastNotice = t('请先授予悬浮窗权限：$e', 'Grant floating overlay permission first: $e');
    }
    notifyListeners();
  }

  Future<void> toggleOverlayLock() async {
    overlayLocked = !overlayLocked;
    try {
      await _platformChannel.invokeMethod('setOverlayClickThrough', {
        'enabled': overlayLocked,
      });
    } catch (_) {}
    notifyListeners();
  }

  void setSubtitleContextLines(int lines) {
    subtitleContextLines = lines.clamp(1, 6);
    notifyListeners();
    _saveSettings();
    if (Platform.isAndroid && androidOverlayRunning) {
      _pushCaptionToAndroidOverlay();
    }
  }

  void toggleExpanded() {
    overlayExpanded = !overlayExpanded;
    notifyListeners();
  }

  void toggleShowOriginal() {
    showOriginal = !showOriginal;
    notifyListeners();
    _saveSettings();
    if (Platform.isAndroid && androidOverlayRunning) {
      _pushCaptionToAndroidOverlay();
    }
  }

  void setFontSize(double v) {
    fontSize = v.clamp(12.0, 24.0);
    notifyListeners();
    _saveSettings();
  }

  void setOverlayOpacity(double v) {
    overlayOpacity = v.clamp(0.35, 0.96);
    notifyListeners();
    _saveSettings();
  }

  // ---- Cross-platform in-app update checking, download & install ----

  Future<void> _loadAndroidVersionInfo() async {
    if (!Platform.isAndroid) return;
    try {
      final raw = await _platformChannel
          .invokeMapMethod<dynamic, dynamic>('getAppVersionInfo');
      if (raw != null) {
        final vn = (raw['versionName'] as String? ?? '').trim();
        if (vn.isNotEmpty) appVersion = vn;
        appBuildNumber = (raw['versionCode'] as num?)?.toInt() ?? appBuildNumber;
        final abi = (raw['abi'] as String? ?? '').trim();
        final info = detectPlatformArch(androidAbiOverride: abi);
        appPlatform = info.platform;
        appArch = info.arch;
      }
    } catch (_) {
      final info = detectPlatformArch();
      appPlatform = info.platform;
      appArch = info.arch;
    }
  }

  void dismissUpdateBanner() {
    updateBannerDismissed = true;
    notifyListeners();
  }

  Future<void> checkForUpdates({bool silent = false}) async {
    if (checkingUpdate) return;
    checkingUpdate = true;
    if (!silent) {
      updateStatus = t('正在检查 GitHub 最新版本...', 'Checking GitHub Releases...');
      notifyListeners();
    }
    try {
      final latest = await fetchLatestRelease(
        platform: appPlatform,
        arch: appArch,
        currentVersion: appVersion,
      );
      if (latest == null) {
        if (!silent) {
          updateStatus = t('暂未找到发布版本', 'No releases found yet');
        }
      } else if (compareSemver(latest.version, appVersion) > 0) {
        availableUpdate = latest;
        updateBannerDismissed = false;
        updateStatus = t(
          '发现新版本 ${latest.tagName}${latest.formattedSize.isNotEmpty ? '（${latest.formattedSize}）' : ''}',
          'Update available: ${latest.tagName}${latest.formattedSize.isNotEmpty ? ' (${latest.formattedSize})' : ''}',
        );
      } else {
        availableUpdate = null;
        if (!silent) {
          updateStatus = t(
            '当前已是最新版本 (v$appVersion · $appArch)',
            'You are up to date (v$appVersion · $appArch)',
          );
        }
      }
    } catch (e) {
      if (!silent) {
        updateStatus = t(
          '检查更新失败：$e',
          'Update check failed: $e',
        );
      }
    } finally {
      checkingUpdate = false;
      notifyListeners();
    }
  }

  void cancelUpdateDownload() {
    _cancelUpdateDownload = true;
    notifyListeners();
  }

  Future<Directory> _resolveUpdatesDir() async {
    if (Platform.isAndroid) {
      try {
        final ext = await getExternalStorageDirectory();
        if (ext != null) {
          final dir = Directory(p.join(ext.path, 'updates'));
          await dir.create(recursive: true);
          return dir;
        }
      } catch (_) {}
      final sup = await getApplicationSupportDirectory();
      final dir = Directory(p.join(sup.path, 'updates'));
      await dir.create(recursive: true);
      return dir;
    }
    try {
      final dl = await getDownloadsDirectory();
      if (dl != null) {
        await dl.create(recursive: true);
        return dl;
      }
    } catch (_) {}
    final sup = await getApplicationSupportDirectory();
    final dir = Directory(p.join(sup.path, 'updates'));
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> downloadAndInstallUpdate() async {
    final upd = availableUpdate;
    if (upd == null || downloadingUpdate) return;
    final url = upd.assetUrl;
    final name = upd.assetName;
    if (url == null || url.isEmpty || name == null || name.isEmpty) {
      await openReleasePage();
      return;
    }

    downloadingUpdate = true;
    _cancelUpdateDownload = false;
    updateDownloadProgress = 0.0;
    updateStatus = t('正在连接下载 $name...', 'Downloading $name...');
    notifyListeners();

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'BabelFloat/$appVersion';
    try {
      final dir = await _resolveUpdatesDir();
      final dest = File(p.join(dir.path, name));
      var lastNotifyMs = 0;
      await downloadFileResumable(
        client: client,
        url: url,
        destFile: dest,
        isCancelled: () => _cancelUpdateDownload,
        onProgress: (received, total) {
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastNotifyMs < 150 && (total <= 0 || received < total)) {
            return;
          }
          lastNotifyMs = now;
          if (total > 0) {
            updateDownloadProgress = (received / total).clamp(0.0, 1.0);
            final rMb = (received / (1024 * 1024)).toStringAsFixed(1);
            final tMb = (total / (1024 * 1024)).toStringAsFixed(1);
            updateStatus = t(
              '下载更新 $name：$rMb / $tMb MB (${(updateDownloadProgress * 100).round()}%)',
              'Downloading $name: $rMb / $tMb MB (${(updateDownloadProgress * 100).round()}%)',
            );
          } else {
            final rMb = (received / (1024 * 1024)).toStringAsFixed(1);
            updateStatus = t('下载更新 $name：$rMb MB...', 'Downloading $name: $rMb MB...');
          }
          notifyListeners();
        },
      );

      downloadedUpdatePath = dest.path;
      updateDownloadProgress = 1.0;
      downloadingUpdate = false;
      notifyListeners();

      await installDownloadedUpdate();
    } catch (e) {
      downloadingUpdate = false;
      if (_cancelUpdateDownload) {
        updateStatus = t('已暂停更新下载（已保留断点缓存）', 'Update download paused (progress saved)');
      } else {
        updateStatus = t('下载更新失败：$e', 'Update download failed: $e');
      }
      notifyListeners();
    } finally {
      client.close(force: true);
    }
  }

  Future<void> installDownloadedUpdate() async {
    final path = downloadedUpdatePath;
    if (path == null || !File(path).existsSync()) {
      updateStatus = t('未找到已下载的安装包，请重新下载', 'Downloaded package not found');
      notifyListeners();
      return;
    }

    if (Platform.isAndroid) {
      try {
        final raw = await _platformChannel.invokeMapMethod<dynamic, dynamic>(
          'installAndroidApk',
          {'apkPath': path},
        );
        final status = raw?['status'] as String? ?? 'error';
        if (status == 'launched') {
          updateStatus = t(
            '已调起系统安装器（若提示签名不一致，请先卸载旧版后再安装）',
            'System installer launched (if signature mismatch occurs, uninstall old version first)',
          );
        } else if (status == 'needs_permission') {
          updateStatus = t(
            '请在系统设置中允许 BabelFloat「安装未知应用」，返回后点击「立即安装」',
            'Allow "Install unknown apps" for BabelFloat, then return and tap Install',
          );
        } else {
          updateStatus = t(
            '调起安装失败：${raw?['message'] ?? 'unknown'}',
            'Installer error: ${raw?['message'] ?? 'unknown'}',
          );
        }
      } catch (e) {
        updateStatus = t('调起安装失败：$e', 'Installer error: $e');
      }
    } else if (Platform.isWindows) {
      try {
        await Process.start('explorer.exe', ['/select,', path], runInShell: false);
        updateStatus = t(
          '安装包已下载并定位：$path（解压覆盖原目录即可更新）',
          'Update saved & revealed: $path (extract over app folder to update)',
        );
      } catch (e) {
        updateStatus = t('已下载到 $path（请手动打开解压）：$e', 'Saved to $path: $e');
      }
    } else if (Platform.isLinux) {
      try {
        await Process.start('xdg-open', [File(path).parent.path], runInShell: false);
        updateStatus = t(
          '安装包已下载到：$path（已打开所在目录）',
          'Update saved to: $path (folder opened)',
        );
      } catch (e) {
        updateStatus = t('已下载到 $path：$e', 'Saved to $path: $e');
      }
    } else if (Platform.isMacOS) {
      try {
        await Process.start('open', [path], runInShell: false);
        updateStatus = t(
          '已下载并打开安装包：$path',
          'Downloaded & opened installer: $path',
        );
      } catch (e) {
        updateStatus = t('已下载到 $path：$e', 'Saved to $path: $e');
      }
    }
    notifyListeners();
  }

  Future<void> openReleasePage() async {
    final url = availableUpdate?.htmlUrl ??
        'https://github.com/$kGithubRepo/releases/latest';
    try {
      if (Platform.isAndroid) {
        await _platformChannel.invokeMethod('openUrl', {'url': url});
      } else if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', url], runInShell: false);
      } else if (Platform.isLinux) {
        await Process.start('xdg-open', [url], runInShell: false);
      } else if (Platform.isMacOS) {
        await Process.start('open', [url], runInShell: false);
      }
    } catch (e) {
      lastNotice = t('请手动访问：$url', 'Open manually: $url');
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _downloadPollTimer?.cancel();
    super.dispose();
  }
}
