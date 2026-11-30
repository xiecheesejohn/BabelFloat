import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _FreeStrNative = Void Function(Pointer<Utf8>);
typedef _FreeStrDart = void Function(Pointer<Utf8>);

typedef _StrArgRetStrNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _StrArgRetStrDart = Pointer<Utf8> Function(Pointer<Utf8>);

typedef _NoArgRetStrNative = Pointer<Utf8> Function();
typedef _NoArgRetStrDart = Pointer<Utf8> Function();

typedef _TwoStrRetStrNative = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _TwoStrRetStrDart = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);

typedef _SetPausedNative = Void Function(Bool);
typedef _SetPausedDart = void Function(bool);

typedef _SetLangNative = Void Function(Pointer<Utf8>);
typedef _SetLangDart = void Function(Pointer<Utf8>);

/// Direct `dart:ffi` wrapper over `libbabel_bridge` (macOS / Windows / Linux / Android).
class BabelFfi {
  BabelFfi._(this._lib) {
    _freeString = _lib.lookupFunction<_FreeStrNative, _FreeStrDart>('babel_free_string');
    _init = _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_init');
    _listMics = _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>('babel_list_mics_json');
    _startSession =
        _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_start_session_json');
    _stopSession = _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>('babel_stop_session');
    _pollEvent =
        _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>('babel_poll_event_json');
    _setPaused = _lib.lookupFunction<_SetPausedNative, _SetPausedDart>('babel_set_paused');
    _setTargetLang =
        _lib.lookupFunction<_SetLangNative, _SetLangDart>('babel_set_target_lang');
    _listSessions =
        _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>('babel_list_sessions_json');
    _searchSessions =
        _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_search_sessions_json');
    _getSegments =
        _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_get_segments_json');
    _deleteSession =
        _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_delete_session_json');
    _reviseSegment =
        _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_revise_segment_json');
    _refineSession = _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>(
      'babel_refine_session_translations_json',
    );
    _testCloud =
        _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_test_cloud_json');
    _exportSubtitles =
        _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_export_subtitles_json');
    _exportRecording =
        _lib.lookupFunction<_TwoStrRetStrNative, _TwoStrRetStrDart>('babel_export_recording_json');
    _listHotwordPresets = _tryLookupNoArg('babel_list_hotword_presets_json');
    _getLogPath = _tryLookupNoArg('babel_get_log_path_json');
  }

  final DynamicLibrary _lib;
  late final _FreeStrDart _freeString;
  late final _StrArgRetStrDart _init;
  late final _NoArgRetStrDart _listMics;
  late final _StrArgRetStrDart _startSession;
  late final _NoArgRetStrDart _stopSession;
  late final _NoArgRetStrDart _pollEvent;
  late final _SetPausedDart _setPaused;
  late final _SetLangDart _setTargetLang;
  late final _NoArgRetStrDart _listSessions;
  late final _StrArgRetStrDart _searchSessions;
  late final _StrArgRetStrDart _getSegments;
  late final _StrArgRetStrDart _deleteSession;
  late final _StrArgRetStrDart _reviseSegment;
  late final _StrArgRetStrDart _refineSession;
  late final _StrArgRetStrDart _testCloud;
  late final _StrArgRetStrDart _exportSubtitles;
  late final _TwoStrRetStrDart _exportRecording;
  late final _NoArgRetStrDart? _listHotwordPresets;
  late final _NoArgRetStrDart? _getLogPath;

  _NoArgRetStrDart? _tryLookupNoArg(String symbol) {
    try {
      return _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>(symbol);
    } catch (_) {
      return null;
    }
  }

  static String? lastLoadError;

  static BabelFfi? tryLoad() {
    lastLoadError = null;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[];
    final preloadErrors = <String>[];
    if (Platform.isMacOS) {
      candidates.addAll([
        'libbabel_bridge.dylib',
        '${File(Platform.resolvedExecutable).parent.parent.path}/Frameworks/libbabel_bridge.dylib',
        '../rust/target/release/libbabel_bridge.dylib',
        '../rust/target/debug/libbabel_bridge.dylib',
      ]);
    } else if (Platform.isWindows) {
      candidates.addAll([
        '$exeDir\\babel_bridge.dll',
        'babel_bridge.dll',
        '../rust/target/release/babel_bridge.dll',
        '../rust/target/debug/babel_bridge.dll',
      ]);
    } else if (Platform.isLinux) {
      candidates.addAll([
        '$exeDir/lib/libbabel_bridge.so',
        '$exeDir/libbabel_bridge.so',
        'libbabel_bridge.so',
        '../rust/target/release/libbabel_bridge.so',
        '../rust/target/debug/libbabel_bridge.so',
      ]);
    } else if (Platform.isAndroid) {
      // Preload transitive native libraries so linker namespace lookups resolve reliably.
      for (final dep in const ['libc++_shared.so', 'libonnxruntime.so', 'libsherpa-onnx-c-api.so']) {
        try {
          DynamicLibrary.open(dep);
        } catch (e) {
          preloadErrors.add('$dep: $e');
        }
      }
      candidates.add('libbabel_bridge.so');
    }

    final errors = <String>[];
    for (final path in candidates) {
      try {
        final ffi = BabelFfi._(DynamicLibrary.open(path));
        lastLoadError = null;
        return ffi;
      } catch (e) {
        errors.add('$path: $e');
      }
    }
    lastLoadError = [
      ...errors,
      if (preloadErrors.isNotEmpty) 'preload: ${preloadErrors.join("; ")}',
    ].join(' | ');
    return null;
  }

  Map<String, dynamic> _consumeJson(Pointer<Utf8> ptr) {
    if (ptr == nullptr) return const {'ok': false, 'error': 'null'};
    try {
      final raw = ptr.toDartString();
      return jsonDecode(raw) as Map<String, dynamic>;
    } finally {
      _freeString(ptr);
    }
  }

  Map<String, dynamic> _callStr(
    _StrArgRetStrDart fn,
    String arg,
  ) {
    final p = arg.toNativeUtf8();
    try {
      return _consumeJson(fn(p));
    } finally {
      malloc.free(p);
    }
  }

  Map<String, dynamic> init(String dataDir) => _callStr(_init, dataDir);

  Map<String, dynamic> listMicrophones() => _consumeJson(_listMics());

  Map<String, dynamic> startSession(Map<String, dynamic> config) =>
      _callStr(_startSession, jsonEncode(config));

  Map<String, dynamic> stopSession() => _consumeJson(_stopSession());

  Map<String, dynamic>? pollEvent() {
    final ptr = _pollEvent();
    if (ptr == nullptr) return null;
    return _consumeJson(ptr);
  }

  void setPaused(bool paused) => _setPaused(paused);

  void setTargetLang(String lang) {
    final p = lang.toNativeUtf8();
    try {
      _setTargetLang(p);
    } finally {
      malloc.free(p);
    }
  }

  Map<String, dynamic> listSessions() => _consumeJson(_listSessions());

  Map<String, dynamic> searchSessions(String query) =>
      _callStr(_searchSessions, query);

  Map<String, dynamic> getSegments(String sessionId) =>
      _callStr(_getSegments, sessionId);

  Map<String, dynamic> deleteSession(String sessionId) =>
      _callStr(_deleteSession, sessionId);

  Map<String, dynamic> reviseSegment(Map<String, dynamic> req) =>
      _callStr(_reviseSegment, jsonEncode(req));

  Map<String, dynamic> refineSessionTranslations(Map<String, dynamic> req) =>
      _callStr(_refineSession, jsonEncode(req));

  Map<String, dynamic> testCloud(Map<String, dynamic> cloudConfig) =>
      _callStr(_testCloud, jsonEncode(cloudConfig));

  Map<String, dynamic> exportSubtitles(Map<String, dynamic> req) =>
      _callStr(_exportSubtitles, jsonEncode(req));

  Map<String, dynamic> exportRecording(String sessionId, String dstPath) {
    final s = sessionId.toNativeUtf8();
    final d = dstPath.toNativeUtf8();
    try {
      return _consumeJson(_exportRecording(s, d));
    } finally {
      malloc.free(s);
      malloc.free(d);
    }
  }

  Map<String, dynamic> listHotwordPresets() {
    if (_listHotwordPresets == null) {
      return const {'ok': false, 'error': 'unsupported'};
    }
    return _consumeJson(_listHotwordPresets());
  }

  String? getLogPath() {
    if (_getLogPath == null) return null;
    final res = _consumeJson(_getLogPath());
    if (res['ok'] == true && res['data'] is String) {
      return res['data'] as String;
    }
    return null;
  }
}
