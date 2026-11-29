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

/// Direct `dart:ffi` wrapper over `libbabel_bridge` (macOS / Windows / Android).
class BabelFfi {
  BabelFfi._(this._lib) {
    _freeString = _lib.lookupFunction<_FreeStrNative, _FreeStrDart>('babel_free_string');
    _init = _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_init');
    _listMics = _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>('babel_list_mics_json');
    _startSession = _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_start_session_json');
    _stopSession = _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>('babel_stop_session');
    _pollEvent = _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>('babel_poll_event_json');
    _setPaused = _lib.lookupFunction<_SetPausedNative, _SetPausedDart>('babel_set_paused');
    _setTargetLang = _lib.lookupFunction<_SetLangNative, _SetLangDart>('babel_set_target_lang');
    _listSessions = _lib.lookupFunction<_NoArgRetStrNative, _NoArgRetStrDart>('babel_list_sessions_json');
    _getSegments = _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_get_segments_json');
    _exportSubtitles = _lib.lookupFunction<_StrArgRetStrNative, _StrArgRetStrDart>('babel_export_subtitles_json');
    _exportRecording = _lib.lookupFunction<_TwoStrRetStrNative, _TwoStrRetStrDart>('babel_export_recording_json');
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
  late final _StrArgRetStrDart _getSegments;
  late final _StrArgRetStrDart _exportSubtitles;
  late final _TwoStrRetStrDart _exportRecording;

  static BabelFfi? tryLoad() {
    final candidates = <String>[];
    if (Platform.isMacOS) {
      candidates.addAll([
        'libbabel_bridge.dylib',
        '${File(Platform.resolvedExecutable).parent.parent.path}/Frameworks/libbabel_bridge.dylib',
        '../rust/target/release/libbabel_bridge.dylib',
        '../rust/target/debug/libbabel_bridge.dylib',
      ]);
    } else if (Platform.isWindows) {
      candidates.addAll([
        'babel_bridge.dll',
        '../rust/target/release/babel_bridge.dll',
        '../rust/target/debug/babel_bridge.dll',
      ]);
    } else if (Platform.isAndroid) {
      candidates.add('libbabel_bridge.so');
    }

    for (final path in candidates) {
      try {
        return BabelFfi._(DynamicLibrary.open(path));
      } catch (_) {}
    }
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

  Map<String, dynamic> init(String dataDir) {
    final p = dataDir.toNativeUtf8();
    try {
      return _consumeJson(_init(p));
    } finally {
      malloc.free(p);
    }
  }

  Map<String, dynamic> listMicrophones() => _consumeJson(_listMics());

  Map<String, dynamic> startSession(Map<String, dynamic> config) {
    final p = jsonEncode(config).toNativeUtf8();
    try {
      return _consumeJson(_startSession(p));
    } finally {
      malloc.free(p);
    }
  }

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

  Map<String, dynamic> getSegments(String sessionId) {
    final p = sessionId.toNativeUtf8();
    try {
      return _consumeJson(_getSegments(p));
    } finally {
      malloc.free(p);
    }
  }

  Map<String, dynamic> exportSubtitles(Map<String, dynamic> req) {
    final p = jsonEncode(req).toNativeUtf8();
    try {
      return _consumeJson(_exportSubtitles(p));
    } finally {
      malloc.free(p);
    }
  }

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
}
