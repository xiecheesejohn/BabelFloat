import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../ffi/babel_ffi.dart';
import '../models/babel_models.dart';

/// Central reactive controller bridging Rust (`BabelFfi`) and native platform
/// channels (macOS NSPanel + ScreenCaptureKit, Windows Win32 overlay, Android ForegroundService).
class BabelAppController extends ChangeNotifier {
  static const MethodChannel _platformChannel =
      MethodChannel('com.babelfloat/native');

  BabelFfi? _ffi;
  Timer? _pollTimer;

  bool initialized = false;
  bool engineRunning = false;
  bool paused = false;
  bool recordAudio = true;

  AudioCaptureMode captureMode = AudioCaptureMode.systemAndMicrophone;
  String targetLang = 'zh';
  /// `null` means follow the OS default microphone.
  String? selectedMicId;
  List<AudioDeviceInfo> microphones = const [];

  double systemLevel = 0.0;
  double micLevel = 0.0;

  // OPPO-style floating subtitle UI state
  bool showOriginal = true;
  bool overlayExpanded = false;
  bool overlayLocked = false;
  bool overlayCollapsedPill = false;
  double fontSize = 15.0;
  double overlayOpacity = 0.84;

  String? activeSessionId;
  final List<SubtitleSegment> liveSegments = [];
  List<SessionInfo> sessions = const [];

  String dataDir = '';
  String modelsDir = '';
  String? lastNotice;

  Future<void> init() async {
    final docs = await getApplicationSupportDirectory();
    dataDir = p.join(docs.path, 'babel_data');
    await Directory(dataDir).create(recursive: true);

    modelsDir = _resolveBundledModelsDir();
    _ffi = BabelFfi.tryLoad();

    if (_ffi != null) {
      _ffi!.init(dataDir);
      refreshMicrophones();
      refreshSessions();
    } else {
      lastNotice = '未加载到 libbabel_bridge 动态库（请先编译 rust/crates/babel-bridge）';
    }

    initialized = true;
    notifyListeners();
  }

  /// Resolves the bundled local models directory packaged inside the app binary.
  String _resolveBundledModelsDir() {
    if (Platform.isMacOS) {
      final res = p.join(
        File(Platform.resolvedExecutable).parent.parent.path,
        'Resources',
        'models',
      );
      if (Directory(res).existsSync()) return res;
    } else if (Platform.isWindows) {
      final res = p.join(
        File(Platform.resolvedExecutable).parent.path,
        'data',
        'models',
      );
      if (Directory(res).existsSync()) return res;
    }
    // Dev fallback to monorepo `models/` folder
    return p.normalize(p.join(Directory.current.path, '..', 'models'));
  }

  bool get hasVadModel =>
      File(p.join(modelsDir, 'silero_vad.onnx')).existsSync();
  bool get hasAsrModel =>
      File(p.join(modelsDir, 'sense-voice', 'model.int8.onnx')).existsSync();
  bool get hasMtModel =>
      File(p.join(modelsDir, 'translator', 'qwen2.5-1.5b-instruct-q4_k_m.gguf'))
          .existsSync() ||
      File(p.join(modelsDir, 'translator', 'qwen2.5-0.5b-instruct-q4_k_m.gguf'))
          .existsSync();

  String _resolveMtModelPath() {
    final full =
        p.join(modelsDir, 'translator', 'qwen2.5-1.5b-instruct-q4_k_m.gguf');
    if (File(full).existsSync()) return full;
    return p.join(modelsDir, 'translator', 'qwen2.5-0.5b-instruct-q4_k_m.gguf');
  }

  void refreshMicrophones() {
    if (_ffi == null) return;
    final res = _ffi!.listMicrophones();
    if (res['ok'] == true && res['data'] is List) {
      microphones = (res['data'] as List)
          .map((e) => AudioDeviceInfo.fromJson(e as Map<String, dynamic>))
          .toList();
      // Keep selectedMicId == null (System Default) unless user explicitly picked one.
      notifyListeners();
    }
  }

  void refreshSessions() {
    if (_ffi == null) return;
    final res = _ffi!.listSessions();
    if (res['ok'] == true && res['data'] is List) {
      sessions = (res['data'] as List)
          .map((e) => SessionInfo.fromJson(e as Map<String, dynamic>))
          .toList();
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
  }

  void setSelectedMic(String? micId) {
    selectedMicId = micId;
    notifyListeners();
  }

  void setRecordAudio(bool enabled) {
    recordAudio = enabled;
    notifyListeners();
  }

  void setTargetLang(String lang) {
    targetLang = lang;
    _ffi?.setTargetLang(lang);
    notifyListeners();
  }

  Future<void> toggleStartStop() async {
    if (engineRunning) {
      await stopCapture();
    } else {
      await startCapture();
    }
  }

  Future<void> startCapture() async {
    if (_ffi == null) {
      lastNotice = '原生引擎尚未加载';
      notifyListeners();
      return;
    }

    liveSegments.clear();
    final cfg = {
      'target_lang': targetLang,
      'capture_mode': captureMode.wire,
      'selected_mic_id': selectedMicId,
      'record_audio': recordAudio,
      'data_dir': dataDir,
      'models': {
        'vad_model': p.join(modelsDir, 'silero_vad.onnx'),
        'asr_model': p.join(modelsDir, 'sense-voice', 'model.int8.onnx'),
        'asr_tokens': p.join(modelsDir, 'sense-voice', 'tokens.txt'),
        'mt_model': _resolveMtModelPath(),
      },
      'endpoint_silence_ms': 450,
      'max_segment_ms': 8000,
      'draft_interval_ms': 450,
    };

    final res = _ffi!.startSession(cfg);
    if (res['ok'] == true) {
      final session = SessionInfo.fromJson(res['data'] as Map<String, dynamic>);
      activeSessionId = session.id;
      engineRunning = true;
      paused = false;
      lastNotice = null;

      // Notify native side (e.g. macOS ScreenCaptureKit or Android ForegroundService)
      if (captureMode != AudioCaptureMode.microphoneOnly) {
        try {
          await _platformChannel.invokeMethod('startSystemAudioCapture');
        } catch (_) {}
      }

      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(
        const Duration(milliseconds: 40),
        (_) => _drainEvents(),
      );
      refreshSessions();
    } else {
      lastNotice = '启动失败：${res['error']}';
    }
    notifyListeners();
  }

  Future<void> stopCapture() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    try {
      await _platformChannel.invokeMethod('stopSystemAudioCapture');
    } catch (_) {}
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
    for (var i = 0; i < 32; i++) {
      final ev = _ffi!.pollEvent();
      if (ev == null || ev['ok'] != true) break;
      final body = ev['data'] as Map<String, dynamic>?;
      if (body == null) continue;
      final type = body['type'] as String?;
      final data = body['data'];

      if (type == 'segment_updated' && data is Map<String, dynamic>) {
        final seg = SubtitleSegment.fromJson(data);
        final idx = liveSegments.indexWhere((s) => s.id == seg.id);
        if (idx >= 0) {
          liveSegments[idx] = seg;
        } else {
          liveSegments.add(seg);
        }
        dirty = true;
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
    if (dirty) notifyListeners();
  }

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
      lastNotice = '字幕已导出：$dst';
      notifyListeners();
      return dst;
    }
    lastNotice = '导出字幕失败：${res['error']}';
    notifyListeners();
    return null;
  }

  Future<String?> exportRecording(String sessionId) async {
    if (_ffi == null) return null;
    final exportDir = await _exportsDirectory();
    final dst = p.join(exportDir.path, 'BabelFloat_$sessionId.wav');
    final res = _ffi!.exportRecording(sessionId, dst);
    if (res['ok'] == true) {
      lastNotice = '录音已导出：$dst';
      notifyListeners();
      return dst;
    }
    lastNotice = '导出录音失败：${res['error']}';
    notifyListeners();
    return null;
  }

  Future<Directory> _exportsDirectory() async {
    final base = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'BabelFloatExports'));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return dir;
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

  Future<void> openNativeOverlayWindow() async {
    try {
      await _platformChannel.invokeMethod('showFloatingOverlay');
    } catch (_) {}
  }

  void toggleExpanded() {
    overlayExpanded = !overlayExpanded;
    notifyListeners();
  }

  void toggleShowOriginal() {
    showOriginal = !showOriginal;
    notifyListeners();
  }

  void setFontSize(double v) {
    fontSize = v.clamp(12.0, 24.0);
    notifyListeners();
  }

  void setOverlayOpacity(double v) {
    overlayOpacity = v.clamp(0.35, 0.96);
    notifyListeners();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }
}
