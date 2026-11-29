import AppKit
import AVFoundation
import Darwin
import Metal
import ScreenCaptureKit
import SwiftUI

// ============================================================================
// Rust C-ABI Bridge (libbabel_bridge.dylib)
// ============================================================================

private typealias BabelFreeStrFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void
private typealias BabelStrRetStrFn = @convention(c) (UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?
private typealias BabelNoArgRetStrFn = @convention(c) () -> UnsafeMutablePointer<CChar>?
private typealias BabelTwoStrRetStrFn = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?
private typealias BabelSetBoolFn = @convention(c) (Bool) -> Void
private typealias BabelSetStrFn = @convention(c) (UnsafePointer<CChar>?) -> Void
private typealias BabelPushAudioFn = @convention(c) (Int32, UnsafePointer<Float>, Int) -> Void

final class RustEngineBridge {
    static let shared = RustEngineBridge()

    private var handle: UnsafeMutableRawPointer?
    private var fnFree: BabelFreeStrFn?
    private var fnInit: BabelStrRetStrFn?
    private var fnListMics: BabelNoArgRetStrFn?
    private var fnStartSession: BabelStrRetStrFn?
    private var fnStopSession: BabelNoArgRetStrFn?
    private var fnPollEvent: BabelNoArgRetStrFn?
    private var fnSetPaused: BabelSetBoolFn?
    private var fnSetTargetLang: BabelSetStrFn?
    private var fnPushAudio: BabelPushAudioFn?
    private var fnListSessions: BabelNoArgRetStrFn?
    private var fnSearchSessions: BabelStrRetStrFn?
    private var fnGetSegments: BabelStrRetStrFn?
    private var fnDeleteSession: BabelStrRetStrFn?
    private var fnReviseSegment: BabelStrRetStrFn?
    private var fnRefineSessionTranslations: BabelStrRetStrFn?
    private var fnTestCloud: BabelStrRetStrFn?
    private var fnExportSubtitles: BabelStrRetStrFn?
    private var fnExportRecording: BabelTwoStrRetStrFn?

    var isLoaded: Bool { handle != nil }

    private init() {
        let candidates: [String] = [
            Bundle.main.privateFrameworksPath.map { "\($0)/libbabel_bridge.dylib" },
            Bundle.main.bundlePath + "/Contents/Frameworks/libbabel_bridge.dylib",
            FileManager.default.currentDirectoryPath + "/rust/target/release/libbabel_bridge.dylib",
        ].compactMap { $0 }

        for path in candidates where FileManager.default.fileExists(atPath: path) {
            if let h = dlopen(path, RTLD_NOW | RTLD_GLOBAL) {
                handle = h
                fnFree = loadSym("babel_free_string")
                fnInit = loadSym("babel_init")
                fnListMics = loadSym("babel_list_mics_json")
                fnStartSession = loadSym("babel_start_session_json")
                fnStopSession = loadSym("babel_stop_session")
                fnPollEvent = loadSym("babel_poll_event_json")
                fnSetPaused = loadSym("babel_set_paused")
                fnSetTargetLang = loadSym("babel_set_target_lang")
                fnPushAudio = loadSym("babel_push_external_audio")
                fnListSessions = loadSym("babel_list_sessions_json")
                fnSearchSessions = loadSym("babel_search_sessions_json")
                fnGetSegments = loadSym("babel_get_segments_json")
                fnDeleteSession = loadSym("babel_delete_session_json")
                fnReviseSegment = loadSym("babel_revise_segment_json")
                fnRefineSessionTranslations = loadSym("babel_refine_session_translations_json")
                fnTestCloud = loadSym("babel_test_cloud_json")
                fnExportSubtitles = loadSym("babel_export_subtitles_json")
                fnExportRecording = loadSym("babel_export_recording_json")
                break
            }
        }
    }

    private func loadSym<T>(_ name: String) -> T? {
        guard let h = handle, let sym = dlsym(h, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    private func consumeJson(_ ptr: UnsafeMutablePointer<CChar>?) -> [String: Any]? {
        guard let ptr else { return nil }
        defer { fnFree?(ptr) }
        let str = String(cString: ptr)
        guard let data = str.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }

    func initEngine(dataDir: String) -> Bool {
        guard let fnInit else { return false }
        let res = dataDir.withCString { consumeJson(fnInit($0)) }
        return (res?["ok"] as? Bool) == true
    }

    func listMics() -> [MicDevice] {
        guard let fnListMics, let res = consumeJson(fnListMics()),
              (res["ok"] as? Bool) == true,
              let arr = res["data"] as? [[String: Any]] else {
            return []
        }
        return arr.map {
            MicDevice(
                id: $0["id"] as? String ?? "",
                name: $0["name"] as? String ?? "Unknown Mic",
                isDefault: $0["is_default"] as? Bool ?? false
            )
        }
    }

    func listSessions() -> [HistorySession] {
        return searchSessions(query: "")
    }

    func searchSessions(query: String) -> [HistorySession] {
        let res: [String: Any]?
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let fnListSessions else { return [] }
            res = consumeJson(fnListSessions())
        } else if let fnSearchSessions {
            res = query.withCString { consumeJson(fnSearchSessions($0)) }
        } else {
            return []
        }
        guard (res?["ok"] as? Bool) == true,
              let arr = res?["data"] as? [[String: Any]] else {
            return []
        }
        return arr.map {
            HistorySession(
                id: $0["id"] as? String ?? "",
                title: $0["title"] as? String ?? "未命名会话",
                createdAt: $0["created_at"] as? String ?? "",
                durationMs: $0["duration_ms"] as? Int ?? 0,
                audioPath: $0["audio_path"] as? String,
                targetLang: $0["target_lang"] as? String ?? "zh",
                captureMode: $0["capture_mode"] as? String ?? "system_and_microphone"
            )
        }
    }

    static func parseSubtitle(_ d: [String: Any]) -> LiveSubtitle {
        let prevSrc = (d["prev_source_text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let prevTr = (d["prev_translated_text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return LiveSubtitle(
            id: d["id"] as? Int ?? 0,
            source: d["source"] as? String ?? "system",
            startMs: d["start_ms"] as? Int ?? 0,
            endMs: d["end_ms"] as? Int ?? 0,
            detectedLang: d["detected_lang"] as? String ?? "auto",
            sourceText: d["source_text"] as? String ?? "",
            translatedText: d["translated_text"] as? String ?? "",
            isDraft: (d["status"] as? String) == "draft",
            prevSourceText: prevSrc,
            prevTranslatedText: prevTr,
            revisionCount: d["revision_count"] as? Int ?? 0,
            revisionKind: d["revision_kind"] as? String ?? "none"
        )
    }

    func getSegments(sessionId: String) -> [LiveSubtitle] {
        guard let fnGetSegments else { return [] }
        let res = sessionId.withCString { consumeJson(fnGetSegments($0)) }
        guard (res?["ok"] as? Bool) == true,
              let arr = res?["data"] as? [[String: Any]] else {
            return []
        }
        return arr.map { Self.parseSubtitle($0) }
    }

    func reviseSegment(
        sessionId: String,
        segmentId: Int,
        sourceText: String?,
        translatedText: String?,
        retranslate: Bool,
        targetLang: String?,
        mtModelPath: String?,
        cloud: [String: Any]? = nil
    ) -> Result<LiveSubtitle, Error> {
        var req: [String: Any] = [
            "session_id": sessionId,
            "segment_id": segmentId,
            "retranslate": retranslate,
        ]
        if let sourceText { req["source_text"] = sourceText }
        if let translatedText { req["translated_text"] = translatedText }
        if let targetLang { req["target_lang"] = targetLang }
        if let mtModelPath { req["mt_model_path"] = mtModelPath }
        if let cloud { req["cloud"] = cloud }

        guard let fnReviseSegment,
              let data = try? JSONSerialization.data(withJSONObject: req),
              let json = String(data: data, encoding: .utf8) else {
            return .failure(NSError(domain: "BabelFloat", code: -1, userInfo: [NSLocalizedDescriptionKey: "修订接口不可用"]))
        }
        let res = json.withCString { consumeJson(fnReviseSegment($0)) }
        if (res?["ok"] as? Bool) == true,
           let segDict = res?["data"] as? [String: Any] {
            return .success(Self.parseSubtitle(segDict))
        }
        return .failure(NSError(domain: "BabelFloat", code: -2, userInfo: [NSLocalizedDescriptionKey: res?["error"] as? String ?? "修订保存失败"]))
    }

    func refineSessionTranslations(
        sessionId: String,
        targetLang: String?,
        mtModelPath: String,
        cloud: [String: Any]? = nil
    ) -> Result<(segments: [LiveSubtitle], revisedCount: Int), Error> {
        var req: [String: Any] = [
            "session_id": sessionId,
            "mt_model_path": mtModelPath,
        ]
        if let targetLang { req["target_lang"] = targetLang }
        if let cloud { req["cloud"] = cloud }

        guard let fnRefineSessionTranslations,
              let data = try? JSONSerialization.data(withJSONObject: req),
              let json = String(data: data, encoding: .utf8) else {
            return .failure(NSError(domain: "BabelFloat", code: -1, userInfo: [NSLocalizedDescriptionKey: "上下文精修接口不可用"]))
        }
        let res = json.withCString { consumeJson(fnRefineSessionTranslations($0)) }
        if (res?["ok"] as? Bool) == true,
           let payload = res?["data"] as? [String: Any],
           let arr = payload["segments"] as? [[String: Any]] {
            let segs = arr.map { Self.parseSubtitle($0) }
            let count = payload["revised_count"] as? Int ?? 0
            return .success((segs, count))
        }
        return .failure(NSError(domain: "BabelFloat", code: -2, userInfo: [NSLocalizedDescriptionKey: res?["error"] as? String ?? "上下文语义精修失败"]))
    }

    func testCloudConnection(cloud: [String: Any]) -> Result<(latencyMs: Int, sampleOutput: String, model: String), Error> {
        guard let fnTestCloud,
              let data = try? JSONSerialization.data(withJSONObject: cloud),
              let json = String(data: data, encoding: .utf8) else {
            return .failure(NSError(domain: "BabelFloat", code: -1, userInfo: [NSLocalizedDescriptionKey: "云端测试接口不可用"]))
        }
        let res = json.withCString { consumeJson(fnTestCloud($0)) }
        if (res?["ok"] as? Bool) == true,
           let payload = res?["data"] as? [String: Any] {
            return .success((
                latencyMs: payload["latency_ms"] as? Int ?? 0,
                sampleOutput: payload["sample_output"] as? String ?? "",
                model: payload["model"] as? String ?? ""
            ))
        }
        return .failure(NSError(domain: "BabelFloat", code: -2, userInfo: [NSLocalizedDescriptionKey: res?["error"] as? String ?? "连接测试失败"]))
    }

    func deleteSession(sessionId: String) -> Bool {
        guard let fnDeleteSession else { return false }
        let res = sessionId.withCString { consumeJson(fnDeleteSession($0)) }
        return (res?["ok"] as? Bool) == true
    }

    func startSession(config: [String: Any]) -> (ok: Bool, sessionId: String?, error: String?) {
        guard let fnStartSession,
              let data = try? JSONSerialization.data(withJSONObject: config),
              let jsonStr = String(data: data, encoding: .utf8) else {
            return (false, nil, "engine not loaded")
        }
        let res = jsonStr.withCString { consumeJson(fnStartSession($0)) }
        if (res?["ok"] as? Bool) == true,
           let s = res?["data"] as? [String: Any] {
            return (true, s["id"] as? String, nil)
        }
        return (false, nil, res?["error"] as? String ?? "unknown error")
    }

    func stopSession() {
        _ = consumeJson(fnStopSession?())
    }

    func pollEvent() -> [String: Any]? {
        guard let fnPollEvent else { return nil }
        return consumeJson(fnPollEvent())
    }

    func setPaused(_ paused: Bool) {
        fnSetPaused?(paused)
    }

    func setTargetLang(_ lang: String) {
        lang.withCString { fnSetTargetLang?($0) }
    }

    func pushSystemAudio(ptr: UnsafePointer<Float>, count: Int) {
        fnPushAudio?(0, ptr, count)
    }

    func exportSubtitles(sessionId: String, format: String, track: String, includeSourceTag: Bool, dstPath: String) -> Result<String, Error> {
        let req: [String: Any] = [
            "session_id": sessionId,
            "format": format,
            "track": track,
            "include_source_tag": includeSourceTag,
            "dst_path": dstPath,
        ]
        guard let fnExportSubtitles,
              let data = try? JSONSerialization.data(withJSONObject: req),
              let json = String(data: data, encoding: .utf8) else {
            return .failure(NSError(domain: "BabelFloat", code: -1, userInfo: [NSLocalizedDescriptionKey: "Engine unavailable"]))
        }
        let res = json.withCString { consumeJson(fnExportSubtitles($0)) }
        if (res?["ok"] as? Bool) == true {
            return .success(dstPath)
        }
        return .failure(NSError(domain: "BabelFloat", code: -2, userInfo: [NSLocalizedDescriptionKey: res?["error"] as? String ?? "Export failed"]))
    }

    func exportRecording(sessionId: String, dstPath: String) -> Result<String, Error> {
        guard let fnExportRecording else {
            return .failure(NSError(domain: "BabelFloat", code: -1, userInfo: [NSLocalizedDescriptionKey: "Engine unavailable"]))
        }
        let res = sessionId.withCString { sid in
            dstPath.withCString { dst in
                consumeJson(fnExportRecording(sid, dst))
            }
        }
        if (res?["ok"] as? Bool) == true {
            return .success(dstPath)
        }
        return .failure(NSError(domain: "BabelFloat", code: -2, userInfo: [NSLocalizedDescriptionKey: res?["error"] as? String ?? "Export failed"]))
    }
}

// ============================================================================
// macOS 13+ ScreenCaptureKit System Audio Capturer (No Virtual Driver Needed)
// ============================================================================

@available(macOS 13.0, *)
final class SystemAudioCapturer: NSObject, SCStreamOutput {
    private var stream: SCStream?
    private var resamplePos: Double = 0.0
    private var lastMonoSample: Float = 0.0
    private var loggedFormat = false

    func start() async throws {
        await stop()
        resamplePos = 0.0
        lastMonoSample = 0.0
        loggedFormat = false
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else {
            throw NSError(domain: "BabelFloat", code: -1, userInfo: [NSLocalizedDescriptionKey: "未找到可用显示器以采集系统音频"])
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let cfg = SCStreamConfiguration()
        cfg.capturesAudio = true
        cfg.excludesCurrentProcessAudio = true
        // Use macOS native 48 kHz stereo to avoid ScreenCaptureKit's 16kHz ASBD/sample-rate mismatch bug,
        // and perform stateful fractional downmix + resampling to 16 kHz mono below.
        cfg.sampleRate = 48000
        cfg.channelCount = 2
        cfg.width = 2
        cfg.height = 2
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let sc = SCStream(filter: filter, configuration: cfg, delegate: nil)
        try sc.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "com.babelfloat.sckit.audio"))
        try await sc.startCapture()
        self.stream = sc
    }

    func stop() async {
        if let sc = stream {
            try? await sc.stopCapture()
            stream = nil
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }

        var asbdRate: Double = 48000
        var isInterleaved = false
        var channels = 1
        if let fmtDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
           let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmtDesc)?.pointee {
            asbdRate = asbd.mSampleRate > 0 ? asbd.mSampleRate : 48000
            channels = max(1, Int(asbd.mChannelsPerFrame))
            isInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
        }

        // Cross-check true sample rate using CMSampleBuffer duration so we NEVER
        // accidentally 3x-downsample if macOS reports a stale ASBD sample rate!
        let numFramesHint = CMSampleBufferGetNumSamples(sampleBuffer)
        let durSec = CMTimeGetSeconds(CMSampleBufferGetDuration(sampleBuffer))
        let srcRate: Double
        if numFramesHint > 0 && durSec.isFinite && durSec > 0.001 {
            let inferred = Double(numFramesHint) / durSec
            // Snap to standard audio rates if close
            if abs(inferred - 16000) < 500 {
                srcRate = 16000
            } else if abs(inferred - 44100) < 800 {
                srcRate = 44100
            } else if abs(inferred - 48000) < 800 {
                srcRate = 48000
            } else {
                srcRate = asbdRate
            }
        } else {
            srcRate = asbdRate
        }

        var neededSize: Int = 0
        CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &neededSize,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard neededSize > 0 else { return }

        let rawBuf = UnsafeMutableRawPointer.allocate(byteCount: neededSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawBuf.deallocate() }
        let ablPtr = rawBuf.assumingMemoryBound(to: AudioBufferList.self)

        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: neededSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(ablPtr)
        guard let first = buffers.first, let mData = first.mData, first.mDataByteSize > 0 else { return }

        // Downmix to mono f32
        var mono: [Float] = []
        if isInterleaved {
            let totalSamples = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            let frames = totalSamples / channels
            let ptr = mData.assumingMemoryBound(to: Float.self)
            mono.reserveCapacity(frames)
            if channels == 1 {
                mono.append(contentsOf: UnsafeBufferPointer(start: ptr, count: frames))
            } else {
                let inv = 1.0 / Float(channels)
                for f in 0..<frames {
                    var sum: Float = 0
                    for ch in 0..<channels { sum += ptr[f * channels + ch] }
                    mono.append(sum * inv)
                }
            }
        } else {
            let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            mono = [Float](repeating: 0, count: frames)
            let bufCount = buffers.count
            let inv = 1.0 / Float(max(1, bufCount))
            for b in buffers {
                guard let bd = b.mData else { continue }
                let ptr = bd.assumingMemoryBound(to: Float.self)
                let n = min(frames, Int(b.mDataByteSize) / MemoryLayout<Float>.size)
                for i in 0..<n { mono[i] += ptr[i] * inv }
            }
        }
        guard !mono.isEmpty else { return }

        // Stateful phase-continuous resampling to 16 kHz mono f32
        let pcm16k: [Float]
        if abs(srcRate - 16000.0) < 100.0 {
            pcm16k = mono
            lastMonoSample = mono.last ?? 0
        } else {
            let step = srcRate / 16000.0
            let estOut = Int(ceil(Double(mono.count) / step)) + 2
            var out = [Float]()
            out.reserveCapacity(estOut)
            var pos = resamplePos
            let count = mono.count
            while pos < Double(count) {
                let idx = Int(floor(pos))
                let frac = Float(pos - Double(idx))
                let s0 = idx < 0 ? lastMonoSample : mono[idx]
                let s1 = (idx + 1 < count) ? mono[idx + 1] : mono[count - 1]
                out.append(s0 + (s1 - s0) * frac)
                pos += step
            }
            resamplePos = pos - Double(count)
            lastMonoSample = mono[count - 1]
            pcm16k = out
        }

        if !loggedFormat {
            loggedFormat = true
            NSLog("BabelFloat SCKit audio: numFrames=%d dur=%.4fs asbdRate=%.0f inferredRate=%.0f ch=%d interleaved=%d -> out16k=%d",
                  numFramesHint, durSec, asbdRate, srcRate, channels, isInterleaved ? 1 : 0, pcm16k.count)
        }

        if !pcm16k.isEmpty {
            pcm16k.withUnsafeBufferPointer { bp in
                if let base = bp.baseAddress {
                    RustEngineBridge.shared.pushSystemAudio(ptr: base, count: bp.count)
                }
            }
        }
    }
}

// ============================================================================
// Domain Models
// ============================================================================

struct MicDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let isDefault: Bool
}

struct LiveSubtitle: Identifiable, Equatable {
    let id: Int
    let source: String // "system" | "microphone"
    let startMs: Int
    let endMs: Int
    let detectedLang: String
    var sourceText: String
    var translatedText: String
    var isDraft: Bool
    var prevSourceText: String? = nil
    var prevTranslatedText: String? = nil
    var revisionCount: Int = 0
    var revisionKind: String = "none" // "none" | "auto_lookback" | "manual"

    var sourceBadge: String { source == "microphone" ? "我" : "系统" }
    var formattedTime: String {
        let secs = startMs / 1000
        return String(format: "%02d:%02d", secs / 60, secs % 60)
    }

    var hasSourceRevision: Bool {
        guard let prev = prevSourceText, !prev.isEmpty else { return false }
        return prev != sourceText
    }

    var hasTranslationRevision: Bool {
        guard let prev = prevTranslatedText, !prev.isEmpty else { return false }
        return prev != translatedText
    }

    var hasRevision: Bool {
        revisionCount > 0 || hasSourceRevision || hasTranslationRevision
    }

    var isManualRevised: Bool { revisionKind == "manual" }
    var isAutoRevised: Bool { revisionKind == "auto_lookback" }

    var revisionShortBadge: String {
        if isManualRevised {
            return revisionCount > 1 ? "已修改 ×\(revisionCount)" : "已修改"
        }
        return revisionCount > 1 ? "回溯修正 ×\(revisionCount)" : "回溯修正"
    }

    var revisionBadgeText: String {
        let scope: String
        if hasSourceRevision && hasTranslationRevision {
            scope = "原文+译文"
        } else if hasSourceRevision {
            scope = "原文"
        } else if hasTranslationRevision {
            scope = "译文"
        } else {
            scope = ""
        }
        let suffix = scope.isEmpty ? "" : "·\(scope)"
        let times = revisionCount > 1 ? " ×\(revisionCount)" : ""
        return isManualRevised ? "已手动修订\(suffix)\(times)" : "已回溯修正\(suffix)\(times)"
    }
}

struct HistorySession: Identifiable, Hashable {
    let id: String
    let title: String
    let createdAt: String
    let durationMs: Int
    let audioPath: String?
    let targetLang: String
    let captureMode: String

    var formattedDuration: String {
        let secs = durationMs / 1000
        return String(format: "%02d:%02d", secs / 60, secs % 60)
    }

    var captureModeLabel: String {
        switch captureMode {
        case "system_only": return "仅系统声音"
        case "microphone_only": return "仅麦克风"
        default: return "系统 + 麦克风"
        }
    }
}

enum CaptureModeOption: String, CaseIterable, Identifiable {
    case systemAndMic = "system_and_microphone"
    case systemOnly = "system_only"
    case micOnly = "microphone_only"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .systemAndMic: return "系统 + 麦"
        case .systemOnly: return "仅系统"
        case .micOnly: return "仅麦克风"
        }
    }
    var fullLabel: String {
        switch self {
        case .systemAndMic: return "系统声音 + 麦克风同时采集"
        case .systemOnly: return "仅采集系统声音"
        case .micOnly: return "仅采集麦克风"
        }
    }
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case live = "实时字幕"
    case history = "历史记录"
    case settings = "模型与配置"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .live: return "captions.bubble.fill"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "slider.horizontal.3"
        }
    }
}

enum ExportFormatOption: String, CaseIterable, Identifiable {
    case srt = "srt"
    case vtt = "vtt"
    case markdown = "markdown"
    case txt = "txt"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .srt: return "SRT (.srt)"
        case .vtt: return "WebVTT (.vtt)"
        case .markdown: return "Markdown (.md)"
        case .txt: return "纯文本 (.txt)"
        }
    }
    var fileExt: String {
        self == .markdown ? "md" : rawValue
    }
}

enum ExportTrackOption: String, CaseIterable, Identifiable {
    case bilingualTranslatedFirst = "bilingual_translated_first"
    case bilingualSourceFirst = "bilingual_source_first"
    case translatedOnly = "translated_only"
    case sourceOnly = "source_only"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .bilingualTranslatedFirst: return "双语（译文在上）"
        case .bilingualSourceFirst: return "双语（原文在上）"
        case .translatedOnly: return "仅译文"
        case .sourceOnly: return "仅原文"
        }
    }
}

struct HardwareProfile {
    let chipName: String
    let gpuName: String
    let ramGB: Int
    let cpuCores: Int
    let tierTitle: String
    let recommendedAsr: String // "whisper" | "sensevoice"
    let recommendedMtFile: String
    let recommendationReason: String

    static func detect() -> HardwareProfile {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var brand = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &brand, &size, nil, 0)
        let chip = String(cString: brand).trimmingCharacters(in: .whitespacesAndNewlines)
        let chipLabel = chip.isEmpty ? "Apple Silicon" : chip

        let gpu = MTLCreateSystemDefaultDevice()?.name ?? "CPU 模式"
        let ramGB = max(1, Int(round(Double(ProcessInfo.processInfo.physicalMemory) / (1024 * 1024 * 1024))))
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let hasMetal = MTLCreateSystemDefaultDevice() != nil

        if ramGB >= 24 && hasMetal {
            return HardwareProfile(
                chipName: chipLabel,
                gpuName: gpu,
                ramGB: ramGB,
                cpuCores: cores,
                tierTitle: "旗舰高配档（24GB+ Metal）",
                recommendedAsr: "whisper_turbo",
                recommendedMtFile: "HY-MT1.5-1.8B-Q4_K_M.gguf",
                recommendationReason: "内存与 Metal 算力充裕，推荐 Whisper Large-v3-Turbo（中文自动融合 SenseVoice ITN 数字增强）+ 腾讯 HY-MT1.5"
            )
        } else if ramGB >= 12 && hasMetal {
            return HardwareProfile(
                chipName: chipLabel,
                gpuName: gpu,
                ramGB: ramGB,
                cpuCores: cores,
                tierTitle: "均衡实时档（16GB Metal）",
                recommendedAsr: "whisper_small",
                recommendedMtFile: "HY-MT1.5-1.8B-Q4_K_M.gguf",
                recommendationReason: "最适合 M1/16GB 实时追剧与直播：英文 Whisper Small Metal + 中文 SenseVoice ITN 数字增强，兼顾极速实时与精准数字识别"
            )
        } else {
            return HardwareProfile(
                chipName: chipLabel,
                gpuName: gpu,
                ramGB: ramGB,
                cpuCores: cores,
                tierTitle: "极速轻量档（8GB / 低功耗）",
                recommendedAsr: "sensevoice",
                recommendedMtFile: "HY-MT1.5-1.8B-Q4_K_M.gguf",
                recommendationReason: "内存偏紧，推荐 SenseVoice-Small (228 MB) 极速识别 + 腾讯 HY-MT1.5-1.8B，兼顾低占用与流畅度"
            )
        }
    }
}

struct MtModelOption: Identifiable {
    let id: String // filename in models/translator/
    let title: String
    let desc: String
    let sizeHint: String
    let downloadUrl: String

    static let catalog: [MtModelOption] = [
        .init(
            id: "HY-MT1.5-1.8B-Q4_K_M.gguf",
            title: "腾讯 HY-MT1.5-1.8B (Q4_K_M)",
            desc: "均衡首选 · 专为翻译微调，中英日韩流畅且极快",
            sizeHint: "1.1 GB",
            downloadUrl: "https://hf-mirror.com/tencent/HY-MT1.5-1.8B-GGUF/resolve/main/HY-MT1.5-1.8B-Q4_K_M.gguf"
        ),
        .init(
            id: "HY-MT1.5-1.8B-Q8_0.gguf",
            title: "腾讯 HY-MT1.5-1.8B (Q8_0 无损量化)",
            desc: "更高精度量化版本，适合 16GB+ 追求细节还原",
            sizeHint: "1.9 GB",
            downloadUrl: "https://hf-mirror.com/tencent/HY-MT1.5-1.8B-GGUF/resolve/main/HY-MT1.5-1.8B-Q8_0.gguf"
        ),
        .init(
            id: "HY-MT1.5-7B-Q4_K_M.gguf",
            title: "腾讯 HY-MT1.5-7B (Q4_K_M 旗舰版)",
            desc: "旗舰级译文文采，推荐 24GB+ 内存 Apple Silicon",
            sizeHint: "4.5 GB",
            downloadUrl: "https://hf-mirror.com/tencent/HY-MT1.5-7B-GGUF/resolve/main/HY-MT1.5-7B-Q4_K_M.gguf"
        ),
    ]
}

struct CustomProviderConfig: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var baseUrl: String
    var apiKey: String
    var useAsr: Bool
    var asrModel: String
    var useMt: Bool
    var mtModel: String
    var fallbackToLocal: Bool

    var isLocalHostEndpoint: Bool {
        let lower = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.contains("://localhost")
            || lower.contains("://127.0.0.1")
            || lower.contains("://0.0.0.0")
            || lower.contains("://[::1]")
            || lower.contains(".local:")
            || lower.contains(".local/")
    }

    var hasValidBaseUrl: Bool {
        let trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty else {
            return false
        }
        return true
    }

    var isReady: Bool {
        let authOk = !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLocalHostEndpoint
        let asrOk = !useAsr || !asrModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let mtOk = !useMt || !mtModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasValidBaseUrl && authOk && (useAsr || useMt) && asrOk && mtOk
    }

    var canTestConnection: Bool {
        let authOk = !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLocalHostEndpoint
        let mtOk = !mtModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasValidBaseUrl && authOk && mtOk
    }

    var missingReason: String? {
        if !hasValidBaseUrl {
            return "请填写完整的 Base URL（如 https://api.xxx.com/v1）"
        }
        if apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocalHostEndpoint {
            return "请先填写 API Key（本地 localhost 可留空）"
        }
        if !useAsr && !useMt {
            return "请至少开启识别(ASR)或翻译(MT)其中一项"
        }
        if useMt && mtModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "请填写翻译模型 ID"
        }
        if useAsr && asrModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "请填写语音识别模型 ID"
        }
        return nil
    }
}

struct CustomProviderTemplate: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let name: String
    let baseUrl: String
    let useAsr: Bool
    let asrModel: String
    let useMt: Bool
    let mtModel: String

    static let all: [CustomProviderTemplate] = [
        .init(
            id: "deepseek",
            title: "DeepSeek",
            subtitle: "deepseek-chat 翻译 + 本地识别",
            name: "DeepSeek 官方",
            baseUrl: "https://api.deepseek.com/v1",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: "deepseek-chat"
        ),
        .init(
            id: "openai",
            title: "OpenAI / 中转",
            subtitle: "whisper-1 + gpt-4o-mini",
            name: "OpenAI 兼容接口",
            baseUrl: "https://api.openai.com/v1",
            useAsr: true,
            asrModel: "whisper-1",
            useMt: true,
            mtModel: "gpt-4o-mini"
        ),
        .init(
            id: "ollama",
            title: "本地 Ollama",
            subtitle: "无需 Key · 本机大模型翻译",
            name: "本地 Ollama",
            baseUrl: "http://localhost:11434/v1",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: "qwen2.5:7b"
        ),
        .init(
            id: "dashscope",
            title: "阿里云百炼",
            subtitle: "qwen-turbo 极速翻译",
            name: "阿里云百炼",
            baseUrl: "https://dashscope.aliyuncs.com/compatible-mode/v1",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: "qwen-turbo"
        ),
        .init(
            id: "openrouter",
            title: "OpenRouter",
            subtitle: "聚合多模型统一接入",
            name: "OpenRouter",
            baseUrl: "https://openrouter.ai/api/v1",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: "google/gemini-2.0-flash-001"
        ),
        .init(
            id: "blank",
            title: "空白自定义",
            subtitle: "自由填写任意兼容接口",
            name: "我的自定义模型",
            baseUrl: "https://",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: ""
        ),
    ]
}

struct ProviderListItem: Identifiable {
    let id: String         // "local" | "siliconflow" | "groq" | "custom-..."
    let name: String
    let shortPill: String
    let subtitle: String
    let icon: String
    let tint: Color
    let isOnline: Bool
    let isReady: Bool
    let isCustom: Bool
}

enum InferenceMode: String, CaseIterable, Identifiable {
    case local = "local"
    case siliconflow = "siliconflow"
    case groq = "groq"

    var id: String { rawValue }
    var shortLabel: String {
        switch self {
        case .local: return "纯本地"
        case .siliconflow: return "硅基流动"
        case .groq: return "Groq"
        }
    }
    var fullLabel: String {
        switch self {
        case .local: return "线下本地模型"
        case .siliconflow: return "线上 API · 硅基流动"
        case .groq: return "线上 API · Groq"
        }
    }
    var subtitle: String {
        switch self {
        case .local: return "完全离线 · Apple Metal"
        case .siliconflow: return "国内直连 · 免费极速"
        case .groq: return "LPU 极速 · Whisper v3"
        }
    }
    var icon: String {
        switch self {
        case .local: return "desktopcomputer"
        case .siliconflow: return "cloud.bolt.fill"
        case .groq: return "bolt.fill"
        }
    }
}

struct SiliconFlowModelPreset: Identifiable {
    let id: String
    let title: String
    let badge: String
    let desc: String

    static let asrPresets: [SiliconFlowModelPreset] = [
        .init(
            id: "FunAudioLLM/SenseVoiceSmall",
            title: "SenseVoice-Small (云端)",
            badge: "免费推荐",
            desc: "极速多语种（中英日韩粤），低延迟高准确度"
        ),
        .init(
            id: "TeleAI/TeleSpeechASR",
            title: "TeleSpeechASR (星辰语音)",
            badge: "中文增强",
            desc: "中文普通话与方言/混说表现优秀"
        ),
    ]

    static let mtPresets: [SiliconFlowModelPreset] = [
        .init(
            id: "Qwen/Qwen2.5-7B-Instruct",
            title: "通义千问 Qwen2.5-7B",
            badge: "极速首选 ~0.4s",
            desc: "实测首字 ~350ms、零提示词泄漏 · 强上下文消歧与双向语义回溯"
        ),
        .init(
            id: "THUDM/GLM-4-9B-0414",
            title: "智谱 GLM-4-9B",
            badge: "极速备选 ~0.7s",
            desc: "9B 参数，响应稳定、中英文语感自然流畅"
        ),
        .init(
            id: "tencent/Hunyuan-MT-7B",
            title: "腾讯混元 Hunyuan-MT-7B",
            badge: "单句直译 ~0.9s",
            desc: "33 语种专用翻译模型（已优化为单句模式，避免串句）"
        ),
        .init(
            id: "Qwen/Qwen3-8B",
            title: "通义千问 Qwen3-8B",
            badge: "免费",
            desc: "新一代 8B 指令模型，口语与科技翻译细腻（响应略慢于 Qwen2.5）"
        ),
    ]

    static let groqAsrPresets: [SiliconFlowModelPreset] = [
        .init(
            id: "whisper-large-v3-turbo",
            title: "Whisper Large-v3-Turbo",
            badge: "极速推荐",
            desc: "216x 实时 LPU 加速 · 原生支持热词与跨句上下文"
        ),
        .init(
            id: "whisper-large-v3",
            title: "Whisper Large-v3 (满血)",
            badge: "最高精度",
            desc: "99 语种最高识别精度，适合专业演讲与复杂口音"
        ),
    ]

    static let groqMtPresets: [SiliconFlowModelPreset] = [
        .init(
            id: "qwen/qwen3-32b",
            title: "Qwen3-32B (LPU 极速)",
            badge: "中英首选",
            desc: "32B 强中英理解与语义消歧 · 已自动关闭思考标签"
        ),
        .init(
            id: "llama-3.3-70b-versatile",
            title: "Llama 3.3 70B Versatile",
            badge: "70B 旗舰",
            desc: "70B 参数旗舰级上下文语义回溯纠错与地道表达"
        ),
        .init(
            id: "llama-3.1-8b-instant",
            title: "Llama 3.1 8B Instant",
            badge: "超高额度",
            desc: "千字/秒超低延迟，免费额度极其充裕"
        ),
    ]
}

struct HotwordPresetItem: Identifiable {
    let id: String
    let title: String
    let badge: String?
    let sample: String

    static let all: [HotwordPresetItem] = [
        .init(
            id: "livestream_memes",
            title: "直播热梗与弹幕黑话",
            badge: "识别+梗翻",
            sample: "Chat(水友), Cooked(寄了), Skill issue(纯属菜), Clutch, Copium, Cheese(逃课), 破防, 红温, 下饭, 切片"
        ),
        .init(
            id: "gaming",
            title: "游戏与电竞",
            badge: "识别+术语",
            sample: "Boss, DPS, Nerf, Buff, Parry(弹反), Iframe(无敌帧), Underleveled, Aggro, GG, AFK, Gank, Valorant, LOL"
        ),
        .init(
            id: "vtuber_acg",
            title: "二次元与 VTuber 直播",
            badge: "识别+梗翻",
            sample: "VTuber, Hololive, SuperChat, SC, Oshi(主推), Gacha(抽卡), 上舰, 单推, 歌回, 熟肉, 烤肉, 欧皇, 非酋"
        ),
        .init(
            id: "geo_resources",
            title: "地理与自然资源",
            badge: "识别+术语",
            sample: "GIS, LiDAR, DEM, NDVI, GNSS, RTK, 遥感, 坐标参考系, 土地利用, 生态红线, 喀斯特, 含水层, 稀土, 碳汇"
        ),
        .init(
            id: "world_places",
            title: "世界各国与知名地名",
            badge: "识别+地名",
            sample: "Aomori(青森), Hokkaido(北海道), Edinburgh(爱丁堡), Reykjavik(雷克雅未克), Zurich, Patagonia, 苏伊士运河, 马六甲海峡"
        ),
        .init(
            id: "internet",
            title: "互联网与直播平台",
            badge: nil,
            sample: "Twitch, Discord, TeamSpeak, YouTube, Bilibili, OBS, 推流, 弹幕, 直播间, UP主"
        ),
        .init(
            id: "it",
            title: "IT 与软件开发",
            badge: nil,
            sample: "GitHub, Docker, Kubernetes, Rust, Python, Flutter, API, SDK, SQLite, Debug"
        ),
        .init(
            id: "ai",
            title: "AI 与大模型",
            badge: nil,
            sample: "LLM, ASR, VAD, AEC, ONNX, GGUF, Whisper, Qwen, Hunyuan, Gemini, Claude"
        ),
        .init(
            id: "finance",
            title: "金融与投资",
            badge: nil,
            sample: "IPO, ETF, PE, ROE, CPI, Fed, Nasdaq, 美联储, 量化, 期权"
        ),
        .init(
            id: "pro",
            title: "商业与专业术语",
            badge: nil,
            sample: "KPI, OKR, ROI, SaaS, NDA, GDPR, Benchmark, SOTA, 临床, 病理"
        ),
    ]
}

// ============================================================================
// Audio Playback Helper for History Sessions
// ============================================================================

@MainActor
final class SessionAudioPlayer: ObservableObject {
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var loadedPath: String?

    func load(path: String?) {
        stop()
        loadedPath = path
        player = nil
        duration = 0
        guard let path else { return }
        let targetPath = path
        // Load AVAudioPlayer off @MainActor so switching History tab or sessions is <2ms instant!
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard FileManager.default.fileExists(atPath: targetPath),
                  let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: targetPath)) else {
                return
            }
            let dur = p.duration
            DispatchQueue.main.async {
                guard let self, self.loadedPath == targetPath else { return }
                self.player = p
                self.duration = dur
                self.currentTime = 0
            }
        }
    }

    func togglePlay() {
        if player == nil, let path = loadedPath,
           let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) {
            player = p
            duration = p.duration
        }
        guard let p = player else { return }
        if p.isPlaying {
            p.pause()
            isPlaying = false
            timer?.invalidate()
        } else {
            p.play()
            isPlaying = true
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let pl = self.player else { return }
                    self.currentTime = pl.currentTime
                    if !pl.isPlaying {
                        self.isPlaying = false
                        self.timer?.invalidate()
                    }
                }
            }
        }
    }

    func seek(toSeconds sec: Double) {
        if player == nil, let path = loadedPath,
           let p = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path)) {
            player = p
            duration = p.duration
        }
        guard let p = player else { return }
        p.currentTime = max(0, min(sec, p.duration))
        currentTime = p.currentTime
        if !p.isPlaying {
            togglePlay()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        isPlaying = false
        currentTime = 0
    }
}

// ============================================================================
// Isolated High-Frequency Observable Stores (Zero Cross-Tab Re-render Storm!)
// ============================================================================

@MainActor
final class AudioLevelStore: ObservableObject {
    @Published var systemLevel: Double = 0
    @Published var micLevel: Double = 0
}

@MainActor
final class OverlayHoverStore: ObservableObject {
    @Published var isOverlayHovered: Bool = true
    @Published var isTempUnlockedByOption: Bool = false
}

@MainActor
final class LiveTranscriptStore: ObservableObject {
    @Published var segments: [LiveSubtitle] = []

    var liveScrollToken: String {
        guard let last = segments.last else { return "empty" }
        return "\(segments.count)|\(last.id)|\(last.sourceText.count)|\(last.translatedText.count)|\(last.revisionCount)"
    }
}

enum SettingsSubTab: String, CaseIterable, Identifiable {
    case engine = "引擎与模型"
    case hotwords = "专业热词"
    case overlay = "悬浮窗与断句"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .engine: return "cpu.fill"
        case .hotwords: return "text.book.closed.fill"
        case .overlay: return "macwindow"
        }
    }
}

// ============================================================================
// Shared ViewModel powering BOTH Main Dashboard Window & Floating Overlay
// ============================================================================

@MainActor
final class BabelViewModel: ObservableObject {
    @Published var selectedTab: SidebarTab = .live
    @Published var selectedSettingsSubTab: SettingsSubTab = .engine
    @Published var isRunning = false
    @Published var isPaused = false
    @Published var isOverlayVisible = true
    @Published var isImmersiveMode: Bool = UserDefaults.standard.bool(forKey: "babelfloat.immersiveMode") {
        didSet {
            UserDefaults.standard.set(isImmersiveMode, forKey: "babelfloat.immersiveMode")
            syncPanelShadow()
        }
    }
    /// Number of recent context sentences ALWAYS displayed in the floating subtitle window (default 2, adjustable 1...6).
    @Published var subtitleContextLines: Int = {
        let saved = UserDefaults.standard.integer(forKey: "babelfloat.subtitleContextLines")
        return saved >= 1 && saved <= 6 ? saved : 2
    }() {
        didSet {
            let clamped = max(1, min(6, subtitleContextLines))
            if clamped != subtitleContextLines {
                subtitleContextLines = clamped
                return
            }
            UserDefaults.standard.set(subtitleContextLines, forKey: "babelfloat.subtitleContextLines")
            adjustPanelHeightForContextLines()
        }
    }
    @Published var isExpanded = false
    @Published var isMinimizedPill = false
    @Published var isClickThrough = false
    @Published var hasPendingModelChanges = false
    @Published var showOriginal = true
    @Published var autoFollowLive = true
    @Published var showRevisionDiff = false
    @Published var recordAudio = true
    @Published var enableAec = true
    @Published var revisingSegmentId: Int? = nil
    @Published var isRefiningSession: Bool = false
    @Published var requestedEditSegmentId: Int? = nil
    @Published var captureMode: CaptureModeOption = .systemAndMic
    @Published var selectedAsrEngine: String = UserDefaults.standard.string(forKey: "babelfloat.local.asrEngine") ?? "whisper_small" {
        didSet {
            UserDefaults.standard.set(selectedAsrEngine, forKey: "babelfloat.local.asrEngine")
            if isRunning && (!isAsrOnline) { hasPendingModelChanges = true }
        }
    }
    @Published var selectedMtModelFile: String = UserDefaults.standard.string(forKey: "babelfloat.local.mtModel") ?? "HY-MT1.5-1.8B-Q4_K_M.gguf" {
        didSet {
            UserDefaults.standard.set(selectedMtModelFile, forKey: "babelfloat.local.mtModel")
            if isRunning && (!isMtOnline) { hasPendingModelChanges = true }
        }
    }
    @Published var isDownloadingModel: String? = nil

    // User-added Custom OpenAI-compatible Providers (DeepSeek, OpenAI, Ollama, DashScope, OneAPI, etc.)
    @Published var customProviders: [CustomProviderConfig] = {
        guard let data = UserDefaults.standard.data(forKey: "babelfloat.customProviders"),
              let list = try? JSONDecoder().decode([CustomProviderConfig].self, from: data) else {
            return []
        }
        return list
    }() {
        didSet {
            if let data = try? JSONEncoder().encode(customProviders) {
                UserDefaults.standard.set(data, forKey: "babelfloat.customProviders")
            }
            if isRunning && activeProviderId.hasPrefix("custom-") {
                hasPendingModelChanges = true
            }
        }
    }

    // SEPARATION OF CONCERNS:
    // - `activeProviderId`: the provider ACTUALLY SELECTED & APPLIED for live translation ("local" | "siliconflow" | "groq" | "custom-...").
    // - `editingProviderId`: which provider's settings form is currently being viewed/edited in Settings (NEVER mutates activeProviderId!).
    @Published var activeProviderId: String = {
        let sfKey = (UserDefaults.standard.string(forKey: "babelfloat.sf.apiKey") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let groqKey = (UserDefaults.standard.string(forKey: "babelfloat.groq.apiKey") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let saved = UserDefaults.standard.string(forKey: "babelfloat.activeProviderId"), !saved.isEmpty {
            return saved
        }
        if let legacy = UserDefaults.standard.string(forKey: "babelfloat.inferenceMode") {
            if legacy == "siliconflow" && !sfKey.isEmpty { return "siliconflow" }
            if legacy == "groq" && !groqKey.isEmpty { return "groq" }
            if legacy == "local" { return "local" }
        }
        return !sfKey.isEmpty ? "siliconflow" : "local"
    }() {
        didSet {
            UserDefaults.standard.set(activeProviderId, forKey: "babelfloat.activeProviderId")
            UserDefaults.standard.set(activeProviderId, forKey: "babelfloat.inferenceMode")
            UserDefaults.standard.set(activeProviderId == "siliconflow", forKey: "babelfloat.sf.enabled")
            if isRunning { hasPendingModelChanges = true }
        }
    }

    @Published var editingProviderId: String = "local"

    // Legacy computed bridge kept for clean helper readability
    var inferenceMode: InferenceMode {
        if activeProviderId == "siliconflow" { return .siliconflow }
        if activeProviderId == "groq" { return .groq }
        return .local
    }

    // SiliconFlow (硅基流动) settings — independent per-provider ASR/MT toggles!
    @Published var siliconFlowApiKey: String = UserDefaults.standard.string(forKey: "babelfloat.sf.apiKey") ?? "" {
        didSet { UserDefaults.standard.set(siliconFlowApiKey, forKey: "babelfloat.sf.apiKey") }
    }
    @Published var siliconFlowBaseUrl: String = UserDefaults.standard.string(forKey: "babelfloat.sf.baseUrl") ?? "https://api.siliconflow.cn/v1" {
        didSet { UserDefaults.standard.set(siliconFlowBaseUrl, forKey: "babelfloat.sf.baseUrl") }
    }
    @Published var siliconFlowAsrModel: String = UserDefaults.standard.string(forKey: "babelfloat.sf.asrModel") ?? "FunAudioLLM/SenseVoiceSmall" {
        didSet {
            UserDefaults.standard.set(siliconFlowAsrModel, forKey: "babelfloat.sf.asrModel")
            if isRunning && activeProviderId == "siliconflow" { hasPendingModelChanges = true }
        }
    }
    @Published var siliconFlowMtModel: String = UserDefaults.standard.string(forKey: "babelfloat.sf.mtModel") ?? "Qwen/Qwen2.5-7B-Instruct" {
        didSet {
            UserDefaults.standard.set(siliconFlowMtModel, forKey: "babelfloat.sf.mtModel")
            if isRunning && activeProviderId == "siliconflow" { hasPendingModelChanges = true }
        }
    }
    @Published var siliconFlowUseAsr: Bool = UserDefaults.standard.object(forKey: "babelfloat.sf.useAsr") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(siliconFlowUseAsr, forKey: "babelfloat.sf.useAsr")
            if isRunning && activeProviderId == "siliconflow" { hasPendingModelChanges = true }
        }
    }
    @Published var siliconFlowUseMt: Bool = UserDefaults.standard.object(forKey: "babelfloat.sf.useMt") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(siliconFlowUseMt, forKey: "babelfloat.sf.useMt")
            if isRunning && activeProviderId == "siliconflow" { hasPendingModelChanges = true }
        }
    }

    // Groq LPU settings (persisted independently!)
    @Published var groqApiKey: String = UserDefaults.standard.string(forKey: "babelfloat.groq.apiKey") ?? "" {
        didSet { UserDefaults.standard.set(groqApiKey, forKey: "babelfloat.groq.apiKey") }
    }
    @Published var groqBaseUrl: String = UserDefaults.standard.string(forKey: "babelfloat.groq.baseUrl") ?? "https://api.groq.com/openai/v1" {
        didSet { UserDefaults.standard.set(groqBaseUrl, forKey: "babelfloat.groq.baseUrl") }
    }
    @Published var groqAsrModel: String = UserDefaults.standard.string(forKey: "babelfloat.groq.asrModel") ?? "whisper-large-v3-turbo" {
        didSet {
            UserDefaults.standard.set(groqAsrModel, forKey: "babelfloat.groq.asrModel")
            if isRunning && activeProviderId == "groq" { hasPendingModelChanges = true }
        }
    }
    @Published var groqMtModel: String = UserDefaults.standard.string(forKey: "babelfloat.groq.mtModel") ?? "qwen/qwen3-32b" {
        didSet {
            UserDefaults.standard.set(groqMtModel, forKey: "babelfloat.groq.mtModel")
            if isRunning && activeProviderId == "groq" { hasPendingModelChanges = true }
        }
    }
    @Published var groqUseAsr: Bool = UserDefaults.standard.object(forKey: "babelfloat.groq.useAsr") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(groqUseAsr, forKey: "babelfloat.groq.useAsr")
            if isRunning && activeProviderId == "groq" { hasPendingModelChanges = true }
        }
    }
    @Published var groqUseMt: Bool = UserDefaults.standard.object(forKey: "babelfloat.groq.useMt") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(groqUseMt, forKey: "babelfloat.groq.useMt")
            if isRunning && activeProviderId == "groq" { hasPendingModelChanges = true }
        }
    }

    @Published var cloudFallbackToLocal: Bool = UserDefaults.standard.object(forKey: "babelfloat.sf.fallbackLocal") as? Bool ?? true {
        didSet { UserDefaults.standard.set(cloudFallbackToLocal, forKey: "babelfloat.sf.fallbackLocal") }
    }
    @Published var isTestingCloud: Bool = false
    @Published var testingProviderId: String? = nil
    @Published var cloudTestMessageByProvider: [String: String] = [:]
    @Published var cloudTestSuccessByProvider: [String: Bool] = [:]

    // Unified provider catalog (Local + SiliconFlow + Groq + all user Custom providers)
    var allProviders: [ProviderListItem] {
        var list: [ProviderListItem] = [
            ProviderListItem(
                id: "local",
                name: "线下本地模型",
                shortPill: "线下·本地",
                subtitle: "离线零出网 · Apple Metal",
                icon: "desktopcomputer",
                tint: .cyan,
                isOnline: false,
                isReady: true,
                isCustom: false
            ),
            ProviderListItem(
                id: "siliconflow",
                name: "硅基流动",
                shortPill: "线上·硅基",
                subtitle: "国内直连 · 免费极速",
                icon: "cloud.bolt.fill",
                tint: .mint,
                isOnline: true,
                isReady: isProviderReady("siliconflow"),
                isCustom: false
            ),
            ProviderListItem(
                id: "groq",
                name: "Groq",
                shortPill: "线上·Groq",
                subtitle: "LPU 极速 · Whisper v3",
                icon: "bolt.fill",
                tint: .orange,
                isOnline: true,
                isReady: isProviderReady("groq"),
                isCustom: false
            ),
        ]
        for cp in customProviders {
            let trimmedName = cp.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = trimmedName.isEmpty ? "自定义接入" : trimmedName
            let short = displayName.count > 6 ? String(displayName.prefix(6)) : displayName
            list.append(
                ProviderListItem(
                    id: cp.id,
                    name: displayName,
                    shortPill: cp.isLocalHostEndpoint ? "自建·\(short)" : "线上·\(short)",
                    subtitle: cp.mtModel.isEmpty ? cp.baseUrl : cp.mtModel,
                    icon: cp.isLocalHostEndpoint ? "server.rack" : "puzzlepiece.extension.fill",
                    tint: .purple,
                    isOnline: !cp.isLocalHostEndpoint,
                    isReady: cp.isReady,
                    isCustom: true
                )
            )
        }
        return list
    }

    func customProvider(id: String) -> CustomProviderConfig? {
        customProviders.first(where: { $0.id == id })
    }

    func isProviderReady(_ id: String) -> Bool {
        switch id {
        case "local":
            return true
        case "siliconflow":
            return !siliconFlowApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && (siliconFlowUseAsr || siliconFlowUseMt)
        case "groq":
            return !groqApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && (groqUseAsr || groqUseMt)
        default:
            return customProvider(id: id)?.isReady ?? false
        }
    }

    func providerNotReadyReason(_ id: String) -> String? {
        switch id {
        case "local":
            return nil
        case "siliconflow":
            if siliconFlowApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "请先填写硅基流动 API Key"
            }
            if !siliconFlowUseAsr && !siliconFlowUseMt {
                return "请至少开启识别(ASR)或翻译(MT)其中一项"
            }
            return nil
        case "groq":
            if groqApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "请先填写 Groq API Key"
            }
            if !groqUseAsr && !groqUseMt {
                return "请至少开启识别(ASR)或翻译(MT)其中一项"
            }
            return nil
        default:
            return customProvider(id: id)?.missingReason ?? "未找到该自定义配置"
        }
    }

    func providerDisplayName(_ id: String) -> String {
        allProviders.first(where: { $0.id == id })?.name ?? "线下本地模型"
    }

    func cloudConfigDict(for providerId: String) -> [String: Any] {
        switch providerId {
        case "groq":
            let base = groqBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            let asr = groqAsrModel.trimmingCharacters(in: .whitespacesAndNewlines)
            let mt = groqMtModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return [
                "enabled": true,
                "provider": "groq",
                "base_url": base.isEmpty ? "https://api.groq.com/openai/v1" : base,
                "api_key": groqApiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                "use_cloud_asr": groqUseAsr,
                "asr_model": asr.isEmpty ? "whisper-large-v3-turbo" : asr,
                "use_cloud_mt": groqUseMt,
                "mt_model": mt.isEmpty ? "qwen/qwen3-32b" : mt,
                "fallback_to_local": cloudFallbackToLocal,
            ]
        case "siliconflow":
            let base = siliconFlowBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            let asr = siliconFlowAsrModel.trimmingCharacters(in: .whitespacesAndNewlines)
            let mt = siliconFlowMtModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return [
                "enabled": true,
                "provider": "siliconflow",
                "base_url": base.isEmpty ? "https://api.siliconflow.cn/v1" : base,
                "api_key": siliconFlowApiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                "use_cloud_asr": siliconFlowUseAsr,
                "asr_model": asr.isEmpty ? "FunAudioLLM/SenseVoiceSmall" : asr,
                "use_cloud_mt": siliconFlowUseMt,
                "mt_model": mt.isEmpty ? "Qwen/Qwen2.5-7B-Instruct" : mt,
                "fallback_to_local": cloudFallbackToLocal,
            ]
        case "local":
            return [
                "enabled": false,
                "provider": "local",
                "base_url": "",
                "api_key": "",
                "use_cloud_asr": false,
                "asr_model": "",
                "use_cloud_mt": false,
                "mt_model": "",
                "fallback_to_local": true,
            ]
        default:
            if let cp = customProvider(id: providerId) {
                return [
                    "enabled": true,
                    "provider": cp.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Custom" : cp.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    "base_url": cp.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines),
                    "api_key": cp.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                    "use_cloud_asr": cp.useAsr,
                    "asr_model": cp.asrModel.trimmingCharacters(in: .whitespacesAndNewlines),
                    "use_cloud_mt": cp.useMt,
                    "mt_model": cp.mtModel.trimmingCharacters(in: .whitespacesAndNewlines),
                    "fallback_to_local": cp.fallbackToLocal,
                ]
            }
            return [
                "enabled": false,
                "provider": "local",
                "base_url": "",
                "api_key": "",
                "use_cloud_asr": false,
                "asr_model": "",
                "use_cloud_mt": false,
                "mt_model": "",
                "fallback_to_local": true,
            ]
        }
    }

    var cloudConfigDict: [String: Any] {
        cloudConfigDict(for: activeProviderId)
    }

    var isCloudActive: Bool {
        activeProviderId != "local" && isProviderReady(activeProviderId)
    }

    func addCustomProvider(from template: CustomProviderTemplate) {
        let newCfg = CustomProviderConfig(
            id: "custom-\(UUID().uuidString.prefix(8).lowercased())",
            name: template.name,
            baseUrl: template.baseUrl,
            apiKey: "",
            useAsr: template.useAsr,
            asrModel: template.asrModel,
            useMt: template.useMt,
            mtModel: template.mtModel,
            fallbackToLocal: true
        )
        customProviders.append(newCfg)
        editingProviderId = newCfg.id
        statusMessage = "已新建自定义接入「\(newCfg.name)」，填写完配置后点「启用此方案」即可使用（不影响当前运行方案）"
    }

    func deleteCustomProvider(id: String) {
        customProviders.removeAll(where: { $0.id == id })
        if activeProviderId == id {
            activeProviderId = isProviderReady("siliconflow") ? "siliconflow" : "local"
        }
        if editingProviderId == id {
            editingProviderId = activeProviderId
        }
        statusMessage = "已删除该自定义模型接入"
    }

    func updateCustomProvider(id: String, mutate: (inout CustomProviderConfig) -> Void) {
        guard let idx = customProviders.firstIndex(where: { $0.id == id }) else { return }
        var copy = customProviders[idx]
        mutate(&copy)
        if copy != customProviders[idx] {
            customProviders[idx] = copy
        }
    }

    var isActiveCustomLocalhost: Bool {
        customProvider(id: activeProviderId)?.isLocalHostEndpoint == true
    }

    var localAsrShortName: String {
        switch selectedAsrEngine {
        case "sensevoice": return "SenseVoice-Small"
        case "whisper_turbo": return "Whisper Large-v3-Turbo"
        default: return "Whisper Small 混合"
        }
    }

    /// Explicitly activates a ready provider; if not configured yet, opens its settings editor
    /// WITHOUT disturbing the currently active engine!
    func activateProvider(_ id: String, applyImmediatelyIfRunning: Bool = true) {
        if !isProviderReady(id) {
            editingProviderId = id
            selectedSettingsSubTab = .engine
            showMainWindow(tab: .settings)
            let reason = providerNotReadyReason(id) ?? "尚未完成配置"
            statusMessage = "「\(providerDisplayName(id))」\(reason) — 已为你打开配置面板，当前运行方案不受影响"
            return
        }
        let changed = activeProviderId != id
        activeProviderId = id
        if isRunning && (changed || hasPendingModelChanges) && applyImmediatelyIfRunning {
            applyModelChangesNow()
        } else {
            hasPendingModelChanges = false
            statusMessage = "已启用「\(providerDisplayName(id))」：\(activeAsrShortName) + \(activeMtShortName)"
        }
    }

    func openProviderConfig(_ id: String) {
        editingProviderId = id
        selectedSettingsSubTab = .engine
        showMainWindow(tab: .settings)
    }
    let hardware: HardwareProfile = HardwareProfile.detect()
    @Published var sourceLang = "auto"
    @Published var targetLang = "zh"
    @Published var selectedHotwordPresets: Set<String> = {
        if let arr = UserDefaults.standard.stringArray(forKey: "babelfloat.hotwordPresets") {
            return Set(arr)
        }
        return ["livestream_memes", "gaming", "geo_resources", "world_places", "internet", "it", "ai"]
    }() {
        didSet {
            UserDefaults.standard.set(Array(selectedHotwordPresets), forKey: "babelfloat.hotwordPresets")
        }
    }
    @Published var customHotwords: String = UserDefaults.standard.string(forKey: "babelfloat.customHotwords") ?? "Twitch, BabelFloat, TeamSpeak" {
        didSet {
            UserDefaults.standard.set(customHotwords, forKey: "babelfloat.customHotwords")
        }
    }
    @Published var fontSize: CGFloat = 15
    @Published var overlayOpacity: Double = 0.78
    @Published var endpointSilenceMs: Double = 420
    @Published var maxSegmentMs: Double = 4500

    @Published var microphones: [MicDevice] = []
    @Published var selectedMicId: String? = nil
    @Published var statusMessage: String? = nil

    // High-frequency isolated stores so SettingsTab / HistoryTab NEVER re-render at 50Hz!
    let transcriptStore = LiveTranscriptStore()
    let audioLevels = AudioLevelStore()
    let hoverStore = OverlayHoverStore()
    private var modelFileCache: [String: (exists: Bool, sizeText: String)] = [:]
    private let historyQueue = DispatchQueue(label: "com.babelfloat.history.io", qos: .userInitiated)
    private var historyRequestSeq: Int = 0

    // History tab state
    @Published var historySessions: [HistorySession] = []
    @Published var selectedHistoryId: String? = nil
    @Published var selectedHistorySegments: [LiveSubtitle] = []
    @Published var historySearch: String = ""

    // Export preferences
    @Published var exportFormat: ExportFormatOption = .srt
    @Published var exportTrack: ExportTrackOption = .bilingualTranslatedFirst
    @Published var includeSourceTag: Bool = true

    var activeSessionId: String?
    weak var panel: NSPanel?
    weak var mainWindow: NSWindow?
    let audioPlayer = SessionAudioPlayer()

    private var pollTimer: Timer?
    private var panelInteractionTimer: Timer?
    private var lastOverlayHoverDate: Date = .distantPast
    private let engineQueue = DispatchQueue(label: "com.babelfloat.engine.lifecycle", qos: .userInitiated)
    private let scCapturer = SystemAudioCapturer()
    let dataDir: String
    let modelsDir: String

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("BabelFloat", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.dataDir = dir.path

        if let resPath = Bundle.main.resourcePath {
            let bundled = (resPath as NSString).appendingPathComponent("models")
            if FileManager.default.fileExists(atPath: bundled) {
                self.modelsDir = bundled
            } else {
                self.modelsDir = FileManager.default.currentDirectoryPath + "/models"
            }
        } else {
            self.modelsDir = FileManager.default.currentDirectoryPath + "/models"
        }

        if UserDefaults.standard.string(forKey: "babelfloat.local.asrEngine") == nil {
            self.selectedAsrEngine = hardware.recommendedAsr
        }
        // Keep editingProviderId initialized to activeProviderId (and ensure activeProviderId exists)
        if activeProviderId != "local" && activeProviderId != "siliconflow" && activeProviderId != "groq"
            && customProvider(id: activeProviderId) == nil {
            self.activeProviderId = "local"
        }
        self.editingProviderId = self.activeProviderId
        rebuildModelFileCache()
        if RustEngineBridge.shared.initEngine(dataDir: dataDir) {
            refreshMics()
            refreshHistory()
        } else {
            statusMessage = "未找到 libbabel_bridge.dylib"
        }
    }

    func rebuildModelFileCache() {
        var relPaths = [
            "whisper/ggml-small-q5_1.bin",
            "whisper/ggml-large-v3-turbo-q5_0.bin",
            "sense-voice/model.int8.onnx",
        ]
        for opt in MtModelOption.catalog {
            relPaths.append("translator/\(opt.id)")
        }
        var cache: [String: (exists: Bool, sizeText: String)] = [:]
        for rel in relPaths {
            let full = (modelsDir as NSString).appendingPathComponent(rel)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: full),
               let bytes = attrs[.size] as? Int64 {
                let mb = Double(bytes) / (1024 * 1024)
                let label = mb >= 1024 ? String(format: "%.2f GB", mb / 1024) : String(format: "%.1f MB", mb)
                cache[rel] = (true, label)
            } else {
                cache[rel] = (false, "未下载")
            }
        }
        self.modelFileCache = cache
    }

    func refreshMics() {
        historyQueue.async { [weak self] in
            let mics = RustEngineBridge.shared.listMics()
            DispatchQueue.main.async {
                self?.microphones = mics
            }
        }
    }

    func refreshHistory() {
        let query = historySearch
        historyRequestSeq += 1
        let seq = historyRequestSeq
        historyQueue.async { [weak self] in
            let list = RustEngineBridge.shared.searchSessions(query: query)
            DispatchQueue.main.async {
                guard let self, self.historyRequestSeq == seq else { return }
                self.historySessions = list
                if let sid = self.selectedHistoryId, list.contains(where: { $0.id == sid }) {
                    self.selectHistorySession(sid)
                } else if let first = list.first?.id {
                    self.selectHistorySession(first)
                } else {
                    self.selectedHistoryId = nil
                    self.selectedHistorySegments = []
                    self.audioPlayer.load(path: nil)
                }
            }
        }
    }

    func copyToClipboard(_ text: String, notice: String = "已复制到剪贴板") {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        statusMessage = notice
    }

    func selectHistorySession(_ id: String) {
        selectedHistoryId = id
        let audio = historySessions.first(where: { $0.id == id })?.audioPath
        audioPlayer.load(path: audio)
        historyQueue.async { [weak self] in
            let segs = RustEngineBridge.shared.getSegments(sessionId: id)
            DispatchQueue.main.async {
                guard let self, self.selectedHistoryId == id else { return }
                self.selectedHistorySegments = segs
            }
        }
    }

    func deleteHistorySession(_ id: String) {
        if selectedHistoryId == id {
            audioPlayer.stop()
        }
        historyQueue.async { [weak self] in
            _ = RustEngineBridge.shared.deleteSession(sessionId: id)
            DispatchQueue.main.async {
                self?.refreshHistory()
            }
        }
    }

    func modelFileSizeLabel(_ relPath: String) -> (exists: Bool, sizeText: String) {
        if let cached = modelFileCache[relPath] {
            return cached
        }
        let full = (modelsDir as NSString).appendingPathComponent(relPath)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: full),
              let bytes = attrs[.size] as? Int64 else {
            return (false, "未下载")
        }
        let mb = Double(bytes) / (1024 * 1024)
        let res = (true, mb >= 1024 ? String(format: "%.2f GB", mb / 1024) : String(format: "%.1f MB", mb))
        modelFileCache[relPath] = res
        return res
    }

    func toggleStartStop() {
        if isRunning { stop() } else { start() }
    }

    var activeMtModelFilename: String {
        if modelFileSizeLabel("translator/\(selectedMtModelFile)").exists {
            return selectedMtModelFile
        }
        if modelFileSizeLabel("translator/HY-MT1.5-1.8B-Q4_K_M.gguf").exists {
            return "HY-MT1.5-1.8B-Q4_K_M.gguf"
        }
        return "qwen2.5-1.5b-instruct-q4_k_m.gguf"
    }

    var activeProviderItem: ProviderListItem {
        allProviders.first(where: { $0.id == activeProviderId }) ?? allProviders[0]
    }

    var isAsrOnline: Bool {
        switch activeProviderId {
        case "siliconflow":
            return isProviderReady("siliconflow") && siliconFlowUseAsr
        case "groq":
            return isProviderReady("groq") && groqUseAsr
        case "local":
            return false
        default:
            if let cp = customProvider(id: activeProviderId), cp.isReady {
                return cp.useAsr
            }
            return false
        }
    }

    var isMtOnline: Bool {
        switch activeProviderId {
        case "siliconflow":
            return isProviderReady("siliconflow") && siliconFlowUseMt
        case "groq":
            return isProviderReady("groq") && groqUseMt
        case "local":
            return false
        default:
            if let cp = customProvider(id: activeProviderId), cp.isReady {
                return cp.useMt
            }
            return false
        }
    }

    var isEffectivelyOnline: Bool {
        isAsrOnline || isMtOnline
    }

    var isCloudMissingKey: Bool {
        activeProviderId != "local" && !isProviderReady(activeProviderId)
    }

    var engineModeBadgeTitle: String {
        let item = activeProviderItem
        if activeProviderId == "local" {
            return "线下本地模型"
        }
        if !item.isReady {
            return "\(item.name) 未配置 · 暂走本地"
        }
        if let cp = customProvider(id: activeProviderId), cp.isLocalHostEndpoint {
            return "自定义本地 · \(item.name)"
        }
        return "线上 API · \(item.name)"
    }

    var engineShortPillTitle: String {
        let item = activeProviderItem
        if !item.isReady { return "线下·本地" }
        return item.shortPill
    }

    var engineAccentColor: Color {
        let item = activeProviderItem
        if !item.isReady { return .orange }
        return item.tint
    }

    var activeProviderTagLabel: String {
        let item = activeProviderItem
        if activeProviderId == "local" || !item.isReady { return "线下本地" }
        if let cp = customProvider(id: activeProviderId), cp.isLocalHostEndpoint {
            return "自建 · \(item.name)"
        }
        return "线上 API · \(item.name)"
    }

    var activeAsrShortName: String {
        if isAsrOnline {
            let modelId: String = {
                switch activeProviderId {
                case "siliconflow": return siliconFlowAsrModel
                case "groq": return groqAsrModel
                default: return customProvider(id: activeProviderId)?.asrModel ?? ""
                }
            }()
            let allPresets = SiliconFlowModelPreset.asrPresets + SiliconFlowModelPreset.groqAsrPresets
            if let p = allPresets.first(where: { $0.id == modelId }) {
                return p.title
            }
            return modelId.split(separator: "/").last.map(String.init) ?? modelId
        }
        switch selectedAsrEngine {
        case "sensevoice": return "SenseVoice-Small"
        case "whisper_turbo": return "Whisper Large-v3-Turbo"
        default: return "Whisper Small 混合"
        }
    }

    var activeMtShortName: String {
        if isMtOnline {
            let modelId: String = {
                switch activeProviderId {
                case "siliconflow": return siliconFlowMtModel
                case "groq": return groqMtModel
                default: return customProvider(id: activeProviderId)?.mtModel ?? ""
                }
            }()
            let allPresets = SiliconFlowModelPreset.mtPresets + SiliconFlowModelPreset.groqMtPresets
            if let p = allPresets.first(where: { $0.id == modelId }) {
                return p.title
            }
            return modelId.split(separator: "/").last.map(String.init) ?? modelId
        }
        if let item = MtModelOption.catalog.first(where: { $0.id == activeMtModelFilename }) {
            return item.title
        }
        return activeMtModelFilename
    }

    /// Concise model name for the 220pt sidebar card so it never ellipses.
    var sidebarMtShortName: String {
        let full = activeMtShortName
        if let range = full.range(of: " (") {
            return String(full[..<range.lowerBound])
        }
        return full
    }

    var activeMtDisplayName: String {
        if let item = MtModelOption.catalog.first(where: { $0.id == activeMtModelFilename }) {
            return "\(item.title) (Apple Metal)"
        }
        return activeMtModelFilename
    }

    var activeAsrDisplaySummary: String {
        isAsrOnline ? "\(activeAsrShortName) · \(activeProviderItem.name)" : "\(activeAsrShortName) (本地)"
    }

    var activeMtDisplaySummary: String {
        isMtOnline ? "\(activeMtShortName) · \(activeProviderItem.name)" : "\(activeMtShortName) (本地)"
    }

    func applyModelChangesNow() {
        hasPendingModelChanges = false
        guard isRunning else {
            statusMessage = "已保存最新模型配置：\(activeAsrDisplaySummary) + \(activeMtDisplaySummary)"
            return
        }
        statusMessage = "正在应用新模型配置（\(activeAsrDisplaySummary) + \(activeMtDisplaySummary)）..."
        stop { [weak self] in
            self?.start()
        }
    }

    func applyRecommendedPreset() {
        selectedAsrEngine = hardware.recommendedAsr
        if modelFileSizeLabel("translator/\(hardware.recommendedMtFile)").exists {
            selectedMtModelFile = hardware.recommendedMtFile
        }
        let asrTitle = selectedAsrEngine == "whisper_turbo"
            ? "Whisper Large-v3-Turbo"
            : (selectedAsrEngine == "sensevoice" ? "SenseVoice-Small" : "Whisper Small (中英混合)")
        statusMessage = "已应用本机推荐方案（\(hardware.tierTitle)）：\(asrTitle) + \(activeMtModelFilename)"
    }

    func downloadMtModel(_ option: MtModelOption) {
        guard isDownloadingModel == nil else { return }
        isDownloadingModel = option.id
        statusMessage = "正在后台下载 \(option.title)（\(option.sizeHint)）..."
        let dst = "\(modelsDir)/translator/\(option.id)"
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
            proc.arguments = ["-fL", "--retry", "3", "-C", "-", "-o", dst, option.downloadUrl]
            do {
                try proc.run()
                proc.waitUntilExit()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isDownloadingModel = nil
                    if proc.terminationStatus == 0 {
                        self.rebuildModelFileCache()
                        self.selectedMtModelFile = option.id
                        self.statusMessage = "\(option.title) 下载完成并已切换！"
                    } else {
                        self.statusMessage = "下载失败（退出码 \(proc.terminationStatus)），请检查网络后重试"
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isDownloadingModel = nil
                    self?.statusMessage = "下载启动失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func start() {
        hasPendingModelChanges = false
        transcriptStore.segments.removeAll()
        let isSenseVoice = selectedAsrEngine == "sensevoice"
        let whisperFile = selectedAsrEngine == "whisper_turbo"
            ? "ggml-large-v3-turbo-q5_0.bin"
            : "ggml-small-q5_1.bin"
        let asrLabel: String = activeAsrDisplaySummary
        let mtLabel: String = activeMtDisplaySummary
        if isCloudMissingKey {
            statusMessage = "当前方案未填 API Key，本次先使用本地模型（请在「模型与配置」填写 Key）"
        } else {
            statusMessage = "正在启动引擎（\(asrLabel) + \(mtLabel)）..."
        }
        let cfg: [String: Any] = [
            "asr_engine": isSenseVoice ? "sensevoice" : "whisper",
            "source_lang": sourceLang,
            "target_lang": targetLang,
            "capture_mode": captureMode.rawValue,
            "selected_mic_id": selectedMicId as Any,
            "record_audio": recordAudio,
            "enable_aec": enableAec,
            "hotword_presets": Array(selectedHotwordPresets),
            "custom_hotwords": customHotwords,
            "cloud": cloudConfigDict,
            "data_dir": dataDir,
            "models": [
                "vad_model": "\(modelsDir)/silero_vad.onnx",
                "asr_model": "\(modelsDir)/sense-voice/model.int8.onnx",
                "asr_tokens": "\(modelsDir)/sense-voice/tokens.txt",
                "whisper_model": "\(modelsDir)/whisper/\(whisperFile)",
                "mt_model": "\(modelsDir)/translator/\(activeMtModelFilename)",
            ],
            "endpoint_silence_ms": Int(endpointSilenceMs),
            "max_segment_ms": Int(maxSegmentMs),
            // Pass-1 SenseVoice CPU drafts run every 300ms for instant live captions & simultaneous MT,
            // then Pass-2 Whisper/Cloud refines & corrects each finished clause in-place!
            "draft_interval_ms": 300,
        ]

        let captureModeNow = captureMode
        let cfgJson = (try? JSONSerialization.data(withJSONObject: cfg))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        engineQueue.async { [weak self] in
            let parsed = (try? JSONSerialization.jsonObject(with: Data(cfgJson.utf8)) as? [String: Any]) ?? [:]
            let res = RustEngineBridge.shared.startSession(config: parsed)
            DispatchQueue.main.async {
                guard let self else { return }
                if res.ok {
                    self.activeSessionId = res.sessionId
                    self.isRunning = true
                    self.isPaused = false
                    self.statusMessage = nil
                    self.setOverlayVisible(true)
                    self.startPolling()
                    self.refreshHistory()
                    if captureModeNow != .micOnly {
                        Task {
                            do {
                                try await self.scCapturer.start()
                            } catch {
                                self.statusMessage = "系统音频权限未开启：请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中勾选 BabelFloat 后重启"
                            }
                        }
                    }
                } else {
                    self.statusMessage = "启动失败：\(res.error ?? "未知错误")"
                }
            }
        }
    }

    func stop(completion: (() -> Void)? = nil) {
        // Immediately update UI & stop capture on MainActor (0ms latency, zero UI freeze!).
        pollTimer?.invalidate()
        pollTimer = nil
        isRunning = false
        isPaused = false
        audioLevels.systemLevel = 0
        audioLevels.micLevel = 0
        Task { await scCapturer.stop() }

        // Run Rust pipeline teardown & WAV/SQLite finalization off the main thread on the
        // serial lifecycle queue so rapid Stop -> Start never races and UI stays 100% smooth!
        engineQueue.async { [weak self] in
            RustEngineBridge.shared.stopSession()
            DispatchQueue.main.async {
                self?.refreshHistory()
                completion?()
            }
        }
    }

    func togglePause() {
        guard isRunning else { return }
        isPaused.toggle()
        RustEngineBridge.shared.setPaused(isPaused)
    }

    func setTargetLang(_ lang: String) {
        targetLang = lang
        RustEngineBridge.shared.setTargetLang(lang)
    }

    func setOverlayVisible(_ visible: Bool) {
        isOverlayVisible = visible
        if visible {
            panel?.orderFrontRegardless()
        } else {
            panel?.orderOut(nil)
        }
    }

    func showMainWindow(tab: SidebarTab? = nil) {
        if let tab { selectedTab = tab }
        if selectedTab == .history { refreshHistory() }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    func setClickThrough(_ locked: Bool) {
        isClickThrough = locked
        hoverStore.isTempUnlockedByOption = false
        if locked {
            hoverStore.isOverlayHovered = false
            panel?.ignoresMouseEvents = true
            startPanelInteractionMonitor()
            statusMessage = "悬浮窗已开启穿透锁定：字幕区可穿透点击；移至右上角可点「🔒 解锁 / ⚙️ 配置」，或按住 Option(⌥) 临时操作"
        } else {
            panel?.ignoresMouseEvents = false
            if statusMessage?.contains("穿透锁定") == true {
                statusMessage = nil
            }
        }
    }

    func toggleClickThrough() {
        setClickThrough(!isClickThrough)
    }

    func startPanelInteractionMonitor() {
        guard panelInteractionTimer == nil else { return }
        panelInteractionTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updatePanelMouseInteraction()
            }
        }
    }

    private func updatePanelMouseInteraction() {
        guard let panel, isOverlayVisible else {
            if hoverStore.isOverlayHovered { hoverStore.isOverlayHovered = false }
            return
        }
        let loc = NSEvent.mouseLocation
        let frame = panel.frame
        let insidePanel = frame.contains(loc)
        let insideGraceBand = frame.insetBy(dx: -8, dy: -8).contains(loc)
        let optionHeld = NSEvent.modifierFlags.contains(.option)

        if isClickThrough {
            let unlockZone = NSRect(
                x: frame.maxX - 136,
                y: frame.maxY - 36,
                width: 136,
                height: 36
            )
            let inUnlockZone = isMinimizedPill ? insidePanel : unlockZone.contains(loc)
            let allowMouse = isMinimizedPill || (optionHeld && insidePanel) || inUnlockZone
            if panel.ignoresMouseEvents == allowMouse {
                panel.ignoresMouseEvents = !allowMouse
            }
            let tempUnlock = optionHeld && insidePanel
            if hoverStore.isTempUnlockedByOption != tempUnlock {
                hoverStore.isTempUnlockedByOption = tempUnlock
            }
            if hoverStore.isOverlayHovered != tempUnlock {
                hoverStore.isOverlayHovered = tempUnlock
            }
        } else {
            if panel.ignoresMouseEvents {
                panel.ignoresMouseEvents = false
            }
            if hoverStore.isTempUnlockedByOption {
                hoverStore.isTempUnlockedByOption = false
            }
            if insideGraceBand {
                lastOverlayHoverDate = Date()
                if !hoverStore.isOverlayHovered {
                    hoverStore.isOverlayHovered = true
                }
            } else if hoverStore.isOverlayHovered {
                let hasOpenPopupMenu = NSApp.windows.contains {
                    $0.isVisible && $0.level.rawValue >= NSWindow.Level.popUpMenu.rawValue
                }
                if hasOpenPopupMenu {
                    lastOverlayHoverDate = Date()
                } else if Date().timeIntervalSince(lastOverlayHoverDate) > 0.45 {
                    hoverStore.isOverlayHovered = false
                }
            }
        }
    }

    func syncPanelShadow() {
        guard let panel else { return }
        let wantShadow = !isImmersiveMode || isMinimizedPill
        if panel.hasShadow != wantShadow {
            panel.hasShadow = wantShadow
            panel.invalidateShadow()
        }
    }

    func toggleMinimizedPill() {
        isMinimizedPill.toggle()
        syncPanelShadow()
        resizePanelForCurrentState()
    }

    func toggleExpanded() {
        isExpanded.toggle()
        resizePanelForCurrentState()
    }

    func suggestedPanelHeight(forLines lines: Int? = nil) -> CGFloat {
        let n = max(1, min(6, lines ?? subtitleContextLines))
        let perSentence: CGFloat = showOriginal
            ? (fontSize * 3.2 + 18)
            : (fontSize * 1.8 + 14)
        let toolbarAndPadding: CGFloat = 58
        return min(560, max(124, toolbarAndPadding + CGFloat(n) * perSentence))
    }

    func adjustPanelHeightForContextLines() {
        guard let panel, !isMinimizedPill else { return }
        var frame = panel.frame
        let targetH = suggestedPanelHeight()
        let screenMaxY = (panel.screen ?? NSScreen.main)?.visibleFrame.maxY ?? 900
        let finalH = isExpanded ? max(targetH + 44, 340) : targetH
        // Grow/shrink smoothly from the bottom edge (keep subtitle bottom anchor steady!).
        frame.size.height = finalH
        if frame.maxY > screenMaxY {
            frame.origin.y = max(20, screenMaxY - finalH)
        }
        panel.setFrame(frame, display: true, animate: true)
    }

    func resizePanelForCurrentState() {
        guard let panel else { return }
        panel.minSize = isMinimizedPill ? NSSize(width: 132, height: 40) : NSSize(width: 620, height: 96)
        var frame = panel.frame
        let newWidth: CGFloat = isMinimizedPill ? 136 : max(frame.width, 640)
        let suggested = suggestedPanelHeight()
        let newHeight: CGFloat = isMinimizedPill ? 40 : (isExpanded ? max(frame.height, suggested + 44, 340) : max(frame.height, suggested))
        let midX = frame.midX
        frame.size = NSSize(width: newWidth, height: newHeight)
        frame.origin.x = midX - newWidth / 2
        panel.setFrame(frame, display: true, animate: true)
    }

    func restartApp() {
        let bundlePath = Bundle.main.bundlePath
        let launchAndExit: () -> Void = {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/sh")
            task.arguments = ["-c", "sleep 0.35 && open -n \"\(bundlePath)\""]
            try? task.run()
            NSApp.terminate(nil)
        }
        var fired = false
        stop {
            guard !fired else { return }
            fired = true
            launchAndExit()
        }
        // Never hang restart longer than 400ms even if a cloud socket is mid-flight.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard !fired else { return }
            fired = true
            launchAndExit()
        }
    }

    func quitApp() {
        var fired = false
        stop {
            guard !fired else { return }
            fired = true
            NSApp.terminate(nil)
        }
        // Gracefully flush WAV/SQLite up to 350ms, then terminate immediately with zero beachball!
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard !fired else { return }
            fired = true
            NSApp.terminate(nil)
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.drainEvents()
            }
        }
    }

    private func drainEvents() {
        for _ in 0..<48 {
            guard let ev = RustEngineBridge.shared.pollEvent(),
                  (ev["ok"] as? Bool) == true,
                  let body = ev["data"] as? [String: Any],
                  let type = body["type"] as? String else {
                break
            }
            if type == "segment_updated", let d = body["data"] as? [String: Any] {
                var seg = RustEngineBridge.parseSubtitle(d)
                if let idx = transcriptStore.segments.firstIndex(where: { $0.id == seg.id }) {
                    let existing = transcriptStore.segments[idx]
                    // Never let a stale background auto-event overwrite a user's manual edit,
                    // and never let a late Draft regress an already-Final segment.
                    if existing.isManualRevised && !seg.isManualRevised {
                        continue
                    }
                    if !existing.isDraft && seg.isDraft {
                        continue
                    }
                    // Never let a slightly older Draft MT callback shrink fresher live Draft ASR text!
                    if existing.isDraft && seg.isDraft && seg.sourceText.count < existing.sourceText.count {
                        seg.sourceText = existing.sourceText
                    }
                    // Preserve live draft translation across intermediate ASR refreshes so the
                    // translated line never flickers blank while new words are being translated.
                    let sameLangClear = !seg.isDraft
                        && !seg.detectedLang.isEmpty
                        && seg.detectedLang.lowercased() == targetLang.lowercased()
                    if seg.translatedText.isEmpty && !existing.translatedText.isEmpty && !sameLangClear {
                        seg.translatedText = existing.translatedText
                    }
                    transcriptStore.segments[idx] = seg
                } else {
                    transcriptStore.segments.append(seg)
                }
            } else if type == "audio_level", let d = body["data"] as? [String: Any] {
                let rms = d["rms"] as? Double ?? 0
                if (d["source"] as? String) == "system" {
                    audioLevels.systemLevel = rms
                } else {
                    audioLevels.micLevel = rms
                }
            } else if type == "error", let msg = body["data"] as? String {
                statusMessage = msg
            }
        }
    }

    func openEditorForLiveSegment(_ segmentId: Int) {
        requestedEditSegmentId = segmentId
        showMainWindow(tab: .live)
    }

    func reviseSegment(
        sessionId: String,
        segmentId: Int,
        sourceText: String?,
        translatedText: String?,
        retranslate: Bool
    ) {
        guard revisingSegmentId == nil else { return }
        revisingSegmentId = segmentId
        if retranslate {
            statusMessage = "正在结合上下文重新翻译第 #\(segmentId) 条字幕..."
        }
        let mtPath = "\(modelsDir)/translator/\(activeMtModelFilename)"
        let tgtLang = targetLang
        let cloudJson = (try? JSONSerialization.data(withJSONObject: cloudConfigDict))
            .flatMap { String(data: $0, encoding: .utf8) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let cloudDict = cloudJson.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            let res = RustEngineBridge.shared.reviseSegment(
                sessionId: sessionId,
                segmentId: segmentId,
                sourceText: sourceText,
                translatedText: translatedText,
                retranslate: retranslate,
                targetLang: tgtLang,
                mtModelPath: retranslate ? mtPath : nil,
                cloud: cloudDict
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.revisingSegmentId = nil
                switch res {
                case .success(let updated):
                    if self.activeSessionId == sessionId,
                       let idx = self.transcriptStore.segments.firstIndex(where: { $0.id == updated.id }) {
                        self.transcriptStore.segments[idx] = updated
                    }
                    if self.selectedHistoryId == sessionId,
                       let idx = self.selectedHistorySegments.firstIndex(where: { $0.id == updated.id }) {
                        self.selectedHistorySegments[idx] = updated
                    }
                    self.statusMessage = retranslate
                        ? "已回溯修改原文并结合上下文完成重翻（#\(updated.id)）"
                        : "已保存回溯修改（#\(updated.id)）"
                case .failure(let e):
                    self.statusMessage = "回溯修改失败：\(e.localizedDescription)"
                }
            }
        }
    }

    func refineSessionTranslations(sessionId: String) {
        guard !isRefiningSession, revisingSegmentId == nil else { return }
        isRefiningSession = true
        statusMessage = "正在基于前后句双向语境回溯精修本会话全部译文..."
        let mtPath = "\(modelsDir)/translator/\(activeMtModelFilename)"
        let tgtLang = targetLang
        let cloudJson = (try? JSONSerialization.data(withJSONObject: cloudConfigDict))
            .flatMap { String(data: $0, encoding: .utf8) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let cloudDict = cloudJson.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            let res = RustEngineBridge.shared.refineSessionTranslations(
                sessionId: sessionId,
                targetLang: tgtLang,
                mtModelPath: mtPath,
                cloud: cloudDict
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRefiningSession = false
                switch res {
                case .success(let (updatedSegs, revisedCount)):
                    if self.activeSessionId == sessionId {
                        self.transcriptStore.segments = updatedSegs
                    }
                    if self.selectedHistoryId == sessionId {
                        self.selectedHistorySegments = updatedSegs
                    }
                    self.statusMessage = revisedCount > 0
                        ? "✨ 上下文语义回溯精修完成：共修正 \(revisedCount) 条译文语义"
                        : "✨ 上下文语义检查完成：当前译文与前后语境一致"
                case .failure(let e):
                    self.statusMessage = "上下文语义精修失败：\(e.localizedDescription)"
                }
            }
        }
    }

    func switchInferenceMode(_ mode: InferenceMode) {
        activateProvider(mode.rawValue, applyImmediatelyIfRunning: true)
    }

    func testCloudProviderConnection(for providerId: String? = nil) {
        let targetId = providerId ?? editingProviderId
        guard !isTestingCloud, targetId != "local" else { return }
        let providerLabel = providerDisplayName(targetId)
        isTestingCloud = true
        testingProviderId = targetId
        cloudTestSuccessByProvider[targetId] = nil
        cloudTestMessageByProvider[targetId] = "正在测试「\(providerLabel)」接口与所选翻译模型..."
        let dict = cloudConfigDict(for: targetId)
        let cloudJson = (try? JSONSerialization.data(withJSONObject: dict))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let parsed = (try? JSONSerialization.jsonObject(with: Data(cloudJson.utf8)) as? [String: Any]) ?? [:]
            let res = RustEngineBridge.shared.testCloudConnection(cloud: parsed)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isTestingCloud = false
                self.testingProviderId = nil
                switch res {
                case .success(let info):
                    self.cloudTestSuccessByProvider[targetId] = true
                    self.cloudTestMessageByProvider[targetId] = "\(providerLabel) 连接成功（\(info.latencyMs)ms · \(info.model)）：\(info.sampleOutput)"
                case .failure(let e):
                    self.cloudTestSuccessByProvider[targetId] = false
                    self.cloudTestMessageByProvider[targetId] = "\(providerLabel) 连接失败：\(e.localizedDescription)"
                }
            }
        }
    }

    func exportSubtitlesWithPanel(sessionId: String? = nil, format: ExportFormatOption? = nil) {
        guard let sid = sessionId ?? activeSessionId else {
            statusMessage = "请先选择或开始一个会话再导出字幕"
            return
        }
        let fmt = format ?? exportFormat
        let save = NSSavePanel()
        save.nameFieldStringValue = "BabelFloat_字幕.\(fmt.fileExt)"
        if save.runModal() == .OK, let url = save.url {
            let res = RustEngineBridge.shared.exportSubtitles(
                sessionId: sid,
                format: fmt.rawValue,
                track: exportTrack.rawValue,
                includeSourceTag: includeSourceTag,
                dstPath: url.path
            )
            switch res {
            case .success(let p): statusMessage = "字幕已导出：\(p)"
            case .failure(let e): statusMessage = "导出失败：\(e.localizedDescription)"
            }
        }
    }

    func exportRecordingWithPanel(sessionId: String? = nil) {
        guard let sid = sessionId ?? activeSessionId else {
            statusMessage = "请先选择或开始一个会话再导出录音"
            return
        }
        let save = NSSavePanel()
        save.nameFieldStringValue = "BabelFloat_录音.wav"
        if save.runModal() == .OK, let url = save.url {
            let res = RustEngineBridge.shared.exportRecording(sessionId: sid, dstPath: url.path)
            switch res {
            case .success(let p): statusMessage = "录音已导出：\(p)"
            case .failure(let e): statusMessage = "导出录音失败：\(e.localizedDescription)"
            }
        }
    }

    var diagnosticLogPath: String {
        "\(dataDir)/logs/babelfloat.log"
    }

    func openDiagnosticLog() {
        let url = URL(fileURLWithPath: diagnosticLogPath)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            revealDiagnosticLogFolder()
        }
    }

    func revealDiagnosticLogFolder() {
        let logUrl = URL(fileURLWithPath: diagnosticLogPath)
        let dirUrl = logUrl.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dirUrl, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: logUrl.path) {
            NSWorkspace.shared.activateFileViewerSelecting([logUrl])
        } else {
            NSWorkspace.shared.open(dirUrl)
        }
    }

    func clearDiagnosticLog() {
        let url = URL(fileURLWithPath: diagnosticLogPath)
        if let fh = try? FileHandle(forWritingTo: url) {
            try? fh.truncate(atOffset: 0)
            try? fh.close()
        }
        statusMessage = "已清空诊断日志"
    }
}

// ============================================================================
// Main Dashboard Window (MacWhisper / 讯飞听见-inspired HCI)
// ============================================================================

struct SidebarEngineStatusCard: View {
    @ObservedObject var vm: BabelViewModel

    var body: some View {
        let onlineSlotLabel = vm.isActiveCustomLocalhost ? "自建" : "线上"
        Button(action: {
            vm.editingProviderId = vm.activeProviderId
            vm.selectedSettingsSubTab = .engine
            vm.selectedTab = .settings
        }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(vm.engineAccentColor)
                        .frame(width: 7, height: 7)
                    Text(vm.engineModeBadgeTitle)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(vm.engineAccentColor)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.white.opacity(0.4))
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(vm.isAsrOnline ? onlineSlotLabel : "本地")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(vm.isAsrOnline ? vm.engineAccentColor : .cyan)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background((vm.isAsrOnline ? vm.engineAccentColor : Color.cyan).opacity(0.18))
                            .cornerRadius(4)
                        Text(vm.activeAsrShortName)
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                    HStack(spacing: 4) {
                        Text(vm.isMtOnline ? onlineSlotLabel : "本地")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(vm.isMtOnline ? vm.engineAccentColor : .cyan)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background((vm.isMtOnline ? vm.engineAccentColor : Color.cyan).opacity(0.18))
                            .cornerRadius(4)
                        Text(vm.sidebarMtShortName)
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(vm.engineAccentColor.opacity(0.1))
            .cornerRadius(9)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(vm.engineAccentColor.opacity(0.35), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
        .help("当前生效引擎（线上 API / 线下本地），单击前往修改模型配置")
    }
}

struct MainDashboardView: View {
    @ObservedObject var vm: BabelViewModel

    var body: some View {
        HStack(spacing: 0) {
            // Left Sidebar
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "captions.bubble.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.cyan)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("BabelFloat")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                        Text("实时双语字幕助手")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.5))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 8)

                // Permanent always-visible Online API vs. Offline Local Engine Card
                SidebarEngineStatusCard(vm: vm)

                ForEach(SidebarTab.allCases) { tab in
                    Button(action: {
                        vm.selectedTab = tab
                        if tab == .history { vm.refreshHistory() }
                    }) {
                        HStack(spacing: 10) {
                            Image(systemName: tab.icon)
                                .frame(width: 18)
                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: vm.selectedTab == tab ? .semibold : .regular))
                            Spacer()
                            if tab == .history && !vm.historySessions.isEmpty {
                                Text("\(vm.historySessions.count)")
                                    .font(.system(size: 10, weight: .medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.white.opacity(0.12))
                                    .cornerRadius(8)
                            }
                        }
                        .foregroundColor(vm.selectedTab == tab ? .white : .white.opacity(0.68))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(vm.selectedTab == tab ? Color.cyan.opacity(0.22) : Color.clear)
                        .cornerRadius(8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)
                }

                Spacer()

                // Quick overlay visibility toggle & primary CTA
                VStack(spacing: 8) {
                    if vm.isClickThrough {
                        Button(action: { vm.setClickThrough(false) }) {
                            HStack(spacing: 5) {
                                Image(systemName: "lock.open.fill")
                                    .font(.system(size: 11))
                                Text("解锁悬浮窗穿透")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color.cyan.opacity(0.22))
                            .foregroundColor(.cyan)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.cyan.opacity(0.45), lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("解除悬浮窗鼠标穿透锁定，恢复悬浮窗工具栏与拖拽缩放")
                    }

                    Toggle("显示悬浮字幕窗", isOn: Binding(
                        get: { vm.isOverlayVisible },
                        set: { vm.setOverlayVisible($0) }
                    ))
                    .toggleStyle(.switch)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.85))

                    Button(action: { vm.toggleStartStop() }) {
                        HStack {
                            Image(systemName: vm.isRunning ? "stop.fill" : "play.fill")
                            Text(vm.isRunning ? "停止识别" : "开始实时字幕")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(vm.isRunning ? Color.red.opacity(0.85) : Color.green.opacity(0.85))
                        .foregroundColor(.white)
                        .cornerRadius(10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)
                .background(Color.white.opacity(0.04))
            }
            .frame(width: 220)
            .background(Color(red: 0.08, green: 0.09, blue: 0.12))

            Divider().background(Color.white.opacity(0.08))

            // Right Detail Area
            VStack(spacing: 0) {
                if let msg = vm.statusMessage {
                    HStack {
                        Image(systemName: "info.circle.fill").foregroundColor(.cyan)
                        Text(msg).font(.system(size: 12)).foregroundColor(.white.opacity(0.9))
                        Spacer()
                        Button(action: { vm.statusMessage = nil }) {
                            Image(systemName: "xmark").font(.system(size: 10)).foregroundColor(.white.opacity(0.6))
                        }.buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.cyan.opacity(0.14))
                }

                switch vm.selectedTab {
                case .live:
                    LiveConsoleTab(vm: vm, transcript: vm.transcriptStore)
                case .history:
                    HistoryTab(vm: vm)
                case .settings:
                    SettingsTab(vm: vm)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.06, green: 0.07, blue: 0.09))
        }
        .frame(minWidth: 960, minHeight: 620)
        .preferredColorScheme(.dark)
    }
}

struct AudioMetersBar: View {
    @ObservedObject var levels: AudioLevelStore

    var body: some View {
        HStack(spacing: 18) {
            AudioMeterRow(label: "系统声音", level: levels.systemLevel, color: .cyan)
            AudioMeterRow(label: "麦克风", level: levels.micLevel, color: .mint)
        }
    }
}

struct LiveConsoleTab: View {
    @ObservedObject var vm: BabelViewModel
    @ObservedObject var transcript: LiveTranscriptStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Audio & language control bar (clean ergonomic 2-row header with zero text clipping)
            VStack(alignment: .leading, spacing: 11) {
                // Row 1: Title + Source & Target Language Pickers
                HStack(spacing: 12) {
                    Text("采集与翻译控制")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Picker("源语种", selection: $vm.sourceLang) {
                        Text("自动检测").tag("auto")
                        Text("中文（中英混说）").tag("zh")
                        Text("English").tag("en")
                        Text("日本語").tag("ja")
                        Text("한국어").tag("ko")
                    }
                    .frame(width: 210)

                    Picker("目标语种", selection: Binding(
                        get: { vm.targetLang },
                        set: { vm.setTargetLang($0) }
                    )) {
                        Text("简体中文").tag("zh")
                        Text("English").tag("en")
                        Text("日本語").tag("ja")
                        Text("한국어").tag("ko")
                    }
                    .frame(width: 175)
                }

                // Row 2: Unmistakable Active Engine Switcher (separated from Config: clicking unconfigured jumps to config without breaking active engine!)
                HStack(spacing: 10) {
                    Text("启用方案：")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.65))
                        .fixedSize()
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3) {
                            ForEach(vm.allProviders) { item in
                                let selected = vm.activeProviderId == item.id
                                Button(action: { vm.activateProvider(item.id) }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: item.icon).font(.system(size: 10))
                                        Text(item.shortPill)
                                            .font(.system(size: 11, weight: .semibold))
                                            .lineLimit(1)
                                            .fixedSize()
                                        if !item.isReady {
                                            Text("未配")
                                                .font(.system(size: 9, weight: .medium))
                                                .foregroundColor(.orange.opacity(0.9))
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Color.orange.opacity(0.18))
                                                .cornerRadius(3)
                                                .fixedSize()
                                        }
                                    }
                                    .foregroundColor(selected ? .white : (item.isReady ? .white.opacity(0.7) : .white.opacity(0.45)))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(selected ? item.tint.opacity(0.32) : Color.clear)
                                    .cornerRadius(6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(item.isReady ? "单击立即启用「\(item.name)」" : "「\(item.name)」尚未配置，单击前往填写（不影响当前运行方案）")
                            }
                        }
                        .padding(3)
                        .background(Color.white.opacity(0.07))
                        .cornerRadius(8)
                    }
                    .frame(height: 30)

                    Button(action: {
                        vm.selectedSettingsSubTab = .engine
                        vm.selectedTab = .settings
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 10.5))
                                .foregroundColor(vm.engineAccentColor)
                            Text("配置 / 接入模型")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.88))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(vm.engineAccentColor.opacity(0.14))
                        .cornerRadius(7)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(vm.engineAccentColor.opacity(0.35), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Picker("采集模式", selection: $vm.captureMode) {
                    ForEach(CaptureModeOption.allCases) { opt in
                        Text(opt.fullLabel).tag(opt)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 12) {
                    Text("麦克风：").font(.system(size: 12)).foregroundColor(.white.opacity(0.75))
                    Picker("", selection: $vm.selectedMicId) {
                        Text("跟随系统默认麦克风（推荐）").tag(String?.none)
                        ForEach(vm.microphones) { mic in
                            Text(mic.isDefault ? "\(mic.name) [系统默认]" : mic.name).tag(Optional(mic.id))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 320)

                    Button(action: { vm.refreshMics() }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("刷新麦克风列表")

                    Spacer()

                    Toggle("同步录制 WAV", isOn: $vm.recordAudio)
                        .font(.system(size: 12))

                    Toggle("外放回声消除 (AEC)", isOn: $vm.enableAec)
                        .font(.system(size: 12))
                        .help("参考 TeamSpeak / WebRTC AEC：系统+麦同时采集时自动抑制外放回声，防止重复识别和重复录制")
                }

                // Dual live meters (isolated observer — 50Hz updates never re-render pickers/settings!)
                AudioMetersBar(levels: vm.audioLevels)
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            // Live bilingual transcript stream
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text("本次实时字幕流（\(transcript.segments.count) 条）")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white.opacity(0.88))
                    Button(action: { vm.autoFollowLive.toggle() }) {
                        HStack(spacing: 4) {
                            Image(systemName: vm.autoFollowLive ? "arrow.down.to.line.circle.fill" : "arrow.down.to.line")
                                .font(.system(size: 11))
                            Text(vm.autoFollowLive ? "实时跟随中" : "已暂停跟随")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(vm.autoFollowLive ? .cyan : .white.opacity(0.65))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((vm.autoFollowLive ? Color.cyan : Color.white).opacity(0.15))
                        .cornerRadius(6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(vm.autoFollowLive ? "当前默认实时跟随正在说的内容（点击可暂停滚动以回看历史）" : "点击恢复实时跟随最新字幕")
                    Spacer()
                    Toggle("显示修改对比", isOn: $vm.showRevisionDiff)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.75))
                    Button(action: {
                        if let sid = vm.activeSessionId {
                            vm.refineSessionTranslations(sessionId: sid)
                        }
                    }) {
                        Label(vm.isRefiningSession ? "精修中..." : "上下文精修译文", systemImage: "sparkles")
                    }
                    .disabled(vm.activeSessionId == nil || transcript.segments.isEmpty || vm.isRefiningSession)
                    .help("结合前后句（±2句）上下文重新审校本会话全部译文，自动修正多义词、代词与断句语义偏差")
                    Button("导出 SRT") { vm.exportSubtitlesWithPanel(format: .srt) }
                        .disabled(vm.activeSessionId == nil)
                    Button("导出录音 WAV") { vm.exportRecordingWithPanel() }
                        .disabled(vm.activeSessionId == nil)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if transcript.segments.isEmpty {
                                Text("点击左侧「开始实时字幕」或悬浮窗上的 ▶ 开始监听，所有识别与翻译结果会同步保存在「历史记录」中。")
                                    .font(.system(size: 13))
                                    .foregroundColor(.white.opacity(0.45))
                                    .padding(.vertical, 32)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            } else {
                                ForEach(transcript.segments) { seg in
                                    SubtitleRowCard(
                                        seg: seg,
                                        fontSize: 14,
                                        showOriginal: true,
                                        showRevisionDiff: vm.showRevisionDiff,
                                        isRevising: vm.revisingSegmentId == seg.id,
                                        autoOpenEdit: vm.requestedEditSegmentId == seg.id,
                                        onCopy: { text in
                                            vm.copyToClipboard(text, notice: "已复制该条字幕")
                                        },
                                        onRevise: (!seg.isDraft && vm.activeSessionId != nil) ? { newSrc, newTr, retranslate in
                                            if let sid = vm.activeSessionId {
                                                vm.requestedEditSegmentId = nil
                                                vm.reviseSegment(
                                                    sessionId: sid,
                                                    segmentId: seg.id,
                                                    sourceText: newSrc,
                                                    translatedText: newTr,
                                                    retranslate: retranslate
                                                )
                                            }
                                        } : nil,
                                        onContextRefine: (!seg.isDraft && vm.activeSessionId != nil && !seg.translatedText.isEmpty) ? {
                                            if let sid = vm.activeSessionId {
                                                vm.reviseSegment(
                                                    sessionId: sid,
                                                    segmentId: seg.id,
                                                    sourceText: nil,
                                                    translatedText: nil,
                                                    retranslate: true
                                                )
                                            }
                                        } : nil
                                    )
                                    .id(seg.id)
                                }
                                Color.clear
                                    .frame(height: 1)
                                    .id("LIVE_BOTTOM_ANCHOR")
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: transcript.liveScrollToken) { _ in
                        if vm.autoFollowLive {
                            withAnimation(.easeOut(duration: 0.12)) {
                                proxy.scrollTo("LIVE_BOTTOM_ANCHOR", anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: vm.autoFollowLive) { follow in
                        if follow {
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo("LIVE_BOTTOM_ANCHOR", anchor: .bottom)
                            }
                        }
                    }
                    .onChange(of: vm.requestedEditSegmentId) { targetId in
                        if let targetId {
                            vm.autoFollowLive = false
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(targetId, anchor: .center)
                            }
                        }
                    }
                }
                .background(Color.black.opacity(0.25))
                .cornerRadius(10)
            }
        }
        .padding(20)
    }
}

struct HistoryTab: View {
    @ObservedObject var vm: BabelViewModel

    var selectedSession: HistorySession? {
        vm.historySessions.first(where: { $0.id == vm.selectedHistoryId })
    }

    var displayedSegments: [LiveSubtitle] {
        let q = vm.historySearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return vm.selectedHistorySegments }
        let matched = vm.selectedHistorySegments.filter {
            $0.sourceText.lowercased().contains(q) || $0.translatedText.lowercased().contains(q)
        }
        return matched.isEmpty ? vm.selectedHistorySegments : matched
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Session List
            VStack(spacing: 8) {
                HStack {
                    TextField("搜索标题或字幕内容...", text: $vm.historySearch)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: vm.historySearch) { _ in
                            vm.refreshHistory()
                        }
                    Button(action: { vm.refreshHistory() }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("刷新历史记录")
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)

                if vm.historySessions.isEmpty {
                    Spacer()
                    Text(vm.historySearch.isEmpty ? "暂无历史记录" : "未找到包含「\(vm.historySearch)」的会话")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                } else {
                    List(vm.historySessions, selection: Binding(
                        get: { vm.selectedHistoryId },
                        set: { if let id = $0 { vm.selectHistorySession(id) } }
                    )) { session in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Text(session.captureModeLabel)
                                Text("·")
                                Text(session.formattedDuration)
                                if session.audioPath != nil {
                                    Image(systemName: "waveform")
                                        .foregroundColor(.mint)
                                }
                            }
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.55))
                        }
                        .padding(.vertical, 4)
                        .tag(session.id)
                        .contextMenu {
                            Button("导出 SRT 字幕...") { vm.exportSubtitlesWithPanel(sessionId: session.id, format: .srt) }
                            if session.audioPath != nil {
                                Button("导出 WAV 录音...") { vm.exportRecordingWithPanel(sessionId: session.id) }
                            }
                            Divider()
                            Button("删除此会话", role: .destructive) { vm.deleteHistorySession(session.id) }
                        }
                    }
                    .listStyle(.inset)
                }
            }
            .frame(width: 230)

            Divider().background(Color.white.opacity(0.08))

            // Right Session Detail + Audio Player + Export Controls
            VStack(alignment: .leading, spacing: 11) {
                if let session = selectedSession {
                    let histRevisedCount = vm.selectedHistorySegments.filter(\.hasRevision).count
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(session.title)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            if histRevisedCount > 0 {
                                Text("✨ \(histRevisedCount) 条回溯修订")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(.orange)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.16))
                                    .cornerRadius(6)
                                    .fixedSize()
                            }
                            Spacer()
                            Button(role: .destructive, action: { vm.deleteHistorySession(session.id) }) {
                                Image(systemName: "trash")
                            }
                            .help("删除会话")
                        }

                        HStack(spacing: 10) {
                            Text("\(session.captureModeLabel) · 时长 \(session.formattedDuration) · 共 \(vm.selectedHistorySegments.count) 条字幕")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.58))
                                .lineLimit(1)
                            Spacer()
                            Toggle("显示回溯对比", isOn: $vm.showRevisionDiff)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.82))
                                .fixedSize()
                            Button(action: {
                                vm.refineSessionTranslations(sessionId: session.id)
                            }) {
                                Label(vm.isRefiningSession ? "语义精修中..." : "全篇上下文精修", systemImage: "sparkles")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .fixedSize()
                            }
                            .buttonStyle(.bordered)
                            .disabled(vm.selectedHistorySegments.isEmpty || vm.isRefiningSession)
                            .help("结合每条字幕前后 ±2 句的完整上下文重新审校译文")
                        }
                    }

                    // Built-in WAV audio playback bar
                    if session.audioPath != nil {
                        AudioPlayerBar(player: vm.audioPlayer)
                    }

                    // Clean 2-row Export options card (zero wrapped text or button truncation!)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Picker("格式", selection: $vm.exportFormat) {
                                ForEach(ExportFormatOption.allCases) { f in Text(f.label).tag(f) }
                            }
                            .frame(width: 170)

                            Picker("轨道", selection: $vm.exportTrack) {
                                ForEach(ExportTrackOption.allCases) { t in Text(t.label).tag(t) }
                            }
                            .frame(width: 195)

                            Toggle("包含音源标记", isOn: $vm.includeSourceTag)
                                .font(.system(size: 12))
                                .fixedSize()

                            Spacer()
                        }

                        HStack(spacing: 8) {
                            Button("复制全文") {
                                let allText = displayedSegments.map { seg in
                                    let hasTr = !seg.translatedText.isEmpty && seg.translatedText != seg.sourceText
                                    return hasTr
                                        ? "[\(seg.formattedTime)] [\(seg.sourceBadge)] \(seg.sourceText)\n\(seg.translatedText)"
                                        : "[\(seg.formattedTime)] [\(seg.sourceBadge)] \(seg.sourceText)"
                                }.joined(separator: "\n\n")
                                vm.copyToClipboard(allText, notice: "已复制全部字幕（\(displayedSegments.count) 条）")
                            }
                            .buttonStyle(.bordered)
                            .fixedSize()
                            .disabled(displayedSegments.isEmpty)

                            Button("导出字幕") {
                                vm.exportSubtitlesWithPanel(sessionId: session.id)
                            }
                            .buttonStyle(.borderedProminent)
                            .fixedSize()

                            if session.audioPath != nil {
                                Button("导出录音 WAV") {
                                    vm.exportRecordingWithPanel(sessionId: session.id)
                                }
                                .buttonStyle(.bordered)
                                .fixedSize()
                            }

                            Spacer()
                            Text("点击铅笔图标可回溯修改单条原文与译文")
                                .font(.system(size: 10.5))
                                .foregroundColor(.white.opacity(0.45))
                                .lineLimit(1)
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(10)

                    // Transcript list (text is freely selectable & copyable; click timestamp to seek audio!)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            if displayedSegments.isEmpty {
                                Text("此会话未记录到有效语音字幕")
                                    .font(.system(size: 13))
                                    .foregroundColor(.white.opacity(0.45))
                                    .padding(.vertical, 30)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            } else {
                                ForEach(displayedSegments) { seg in
                                    SubtitleRowCard(
                                        seg: seg,
                                        fontSize: 14,
                                        showOriginal: true,
                                        showRevisionDiff: vm.showRevisionDiff,
                                        isRevising: vm.revisingSegmentId == seg.id,
                                        onSeek: session.audioPath != nil ? {
                                            vm.audioPlayer.seek(toSeconds: Double(seg.startMs) / 1000.0)
                                        } : nil,
                                        onCopy: { text in
                                            vm.copyToClipboard(text, notice: "已复制该条字幕")
                                        },
                                        onRevise: { newSrc, newTr, retranslate in
                                            vm.reviseSegment(
                                                sessionId: session.id,
                                                segmentId: seg.id,
                                                sourceText: newSrc,
                                                translatedText: newTr,
                                                retranslate: retranslate
                                            )
                                        },
                                        onContextRefine: !seg.translatedText.isEmpty ? {
                                            vm.reviseSegment(
                                                sessionId: session.id,
                                                segmentId: seg.id,
                                                sourceText: nil,
                                                translatedText: nil,
                                                retranslate: true
                                            )
                                        } : nil
                                    )
                                }
                            }
                        }
                        .padding(10)
                    }
                    .background(Color.black.opacity(0.25))
                    .cornerRadius(10)
                } else {
                    Spacer()
                    Text("在左侧选择一个历史会话，即可回放录音、查看双语字幕并一键导出")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .center)
                    Spacer()
                }
            }
            .padding(18)
        }
    }
}

struct ActiveEngineSummaryBanner: View {
    @ObservedObject var vm: BabelViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(vm.isRunning ? Color.green : vm.engineAccentColor)
                        .frame(width: 8, height: 8)
                    Text(vm.isRunning ? "运行中" : "当前启用方案")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .fixedSize()
                }

                HStack(spacing: 5) {
                    Image(systemName: vm.activeProviderItem.icon)
                        .font(.system(size: 11))
                    Text(vm.engineModeBadgeTitle)
                        .font(.system(size: 11.5, weight: .bold))
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundColor(vm.engineAccentColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(vm.engineAccentColor.opacity(0.18))
                .cornerRadius(6)

                Spacer()

                if vm.isRunning && vm.hasPendingModelChanges {
                    Button(action: { vm.applyModelChangesNow() }) {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11, weight: .bold))
                            Text("立即应用新配置")
                                .font(.system(size: 11.5, weight: .bold))
                                .fixedSize()
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.cyan)
                        .cornerRadius(8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    let readyItems = vm.allProviders.filter { $0.isReady }
                    let unreadyItems = vm.allProviders.filter { !$0.isReady }
                    Section("已就绪 · 点击立即切换启用") {
                        ForEach(readyItems) { item in
                            Button(item.id == vm.activeProviderId ? "✓ \(item.name)" : item.name) {
                                vm.activateProvider(item.id)
                            }
                        }
                    }
                    if !unreadyItems.isEmpty {
                        Section("尚未配置 · 点击先去填写") {
                            ForEach(unreadyItems) { item in
                                Button("\(item.name)（未配置 · 去填写）") {
                                    vm.editingProviderId = item.id
                                    vm.selectedSettingsSubTab = .engine
                                }
                            }
                        }
                    }
                    Divider()
                    Button("＋ 新增自定义模型接入...") {
                        vm.editingProviderId = "__add_custom__"
                        vm.selectedSettingsSubTab = .engine
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("切换启用方案")
                            .font(.system(size: 11.5, weight: .semibold))
                            .fixedSize()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .opacity(0.75)
                    }
                    .foregroundColor(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.11))
                    .cornerRadius(7)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    )
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("快速切换当前生效的推理引擎（仅切换已就绪的方案）")
            }

            HStack(spacing: 10) {
                engineSlotCard(
                    role: "语音识别 (ASR)",
                    modelName: vm.activeAsrShortName,
                    isOnline: vm.isAsrOnline,
                    providerTag: vm.activeProviderTagLabel
                )
                engineSlotCard(
                    role: "实时翻译与回溯 (MT)",
                    modelName: vm.activeMtShortName,
                    isOnline: vm.isMtOnline,
                    providerTag: vm.activeProviderTagLabel
                )
            }
        }
        .padding(14)
        .background(vm.engineAccentColor.opacity(0.08))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(vm.hasPendingModelChanges ? Color.cyan.opacity(0.75) : vm.engineAccentColor.opacity(0.32), lineWidth: 1)
        )
    }

    private func engineSlotCard(role: String, modelName: String, isOnline: Bool, providerTag: String) -> some View {
        let tagTint: Color = isOnline ? vm.engineAccentColor : .cyan
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(role)
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.55))
                Spacer()
                Text(isOnline ? providerTag : "线下本地")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(tagTint)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(tagTint.opacity(0.18))
                    .cornerRadius(4)
                    .fixedSize()
            }
            Text(modelName)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06))
        .cornerRadius(8)
    }
}

struct LocalModelsSettingsSection: View {
    @ObservedObject var vm: BabelViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("本地语音识别 (ASR) 模型")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text("单击卡片即选")
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.45))
                }

                let whisperSmall = vm.modelFileSizeLabel("whisper/ggml-small-q5_1.bin")
                let whisperTurbo = vm.modelFileSizeLabel("whisper/ggml-large-v3-turbo-q5_0.bin")
                let sv = vm.modelFileSizeLabel("sense-voice/model.int8.onnx")

                HStack(spacing: 10) {
                    AsrChoiceCard(
                        title: "Whisper Small",
                        subtitle: "英文 Metal + 中文 ITN 数字增强 · 极速实时",
                        size: whisperSmall.sizeText,
                        ready: whisperSmall.exists,
                        selected: vm.selectedAsrEngine == "whisper_small",
                        recommended: vm.hardware.recommendedAsr == "whisper_small",
                        onSelect: { vm.selectedAsrEngine = "whisper_small" }
                    )
                    AsrChoiceCard(
                        title: "Whisper Turbo",
                        subtitle: "99 语种高精度 · 英文复杂口音首选",
                        size: whisperTurbo.sizeText,
                        ready: whisperTurbo.exists,
                        selected: vm.selectedAsrEngine == "whisper_turbo",
                        recommended: vm.hardware.recommendedAsr == "whisper_turbo",
                        onSelect: { vm.selectedAsrEngine = "whisper_turbo" }
                    )
                    AsrChoiceCard(
                        title: "SenseVoice-Small",
                        subtitle: "全语种 CPU 极速 ~50ms · 超低功耗",
                        size: sv.sizeText,
                        ready: sv.exists,
                        selected: vm.selectedAsrEngine == "sensevoice",
                        recommended: vm.hardware.recommendedAsr == "sensevoice",
                        onSelect: { vm.selectedAsrEngine = "sensevoice" }
                    )
                }

                Divider().background(Color.white.opacity(0.08))

                HStack {
                    Text("本地翻译 (MT) 模型")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text("单击整行即选")
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.45))
                }

                ForEach(MtModelOption.catalog) { opt in
                    let status = vm.modelFileSizeLabel("translator/\(opt.id)")
                    let isSelected = vm.activeMtModelFilename == opt.id
                    Button(action: {
                        if status.exists {
                            vm.selectedMtModelFile = opt.id
                            vm.statusMessage = vm.isRunning
                                ? "已切换本地翻译模型为 \(opt.title)（点击顶部「立即应用新配置」生效）"
                                : "已切换本地翻译模型为 \(opt.title)"
                        } else if vm.isDownloadingModel == nil {
                            vm.downloadMtModel(opt)
                        }
                    }) {
                        HStack(spacing: 10) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : (status.exists ? "circle" : "icloud.and.arrow.down"))
                                .foregroundColor(isSelected ? .cyan : (status.exists ? .white.opacity(0.5) : .amberFallback))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(opt.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    if vm.hardware.recommendedMtFile == opt.id {
                                        Text("推荐")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(.mint)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.mint.opacity(0.18))
                                            .cornerRadius(4)
                                            .fixedSize()
                                    }
                                }
                                Text(opt.desc)
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.55))
                                    .lineLimit(1)
                            }
                            Spacer()
                            if status.exists {
                                Text(status.sizeText)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.green)
                                    .fixedSize()
                                Text(isSelected ? (vm.isMtOnline ? "已选定" : "使用中") : "选用")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(isSelected ? .cyan : .white.opacity(0.75))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(isSelected ? Color.cyan.opacity(0.2) : Color.white.opacity(0.08))
                                    .cornerRadius(6)
                                    .fixedSize()
                            } else {
                                Text(opt.sizeHint)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.45))
                                    .fixedSize()
                                Text(vm.isDownloadingModel == opt.id ? "下载中..." : "下载")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.amberFallback)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Color.amberFallback.opacity(0.15))
                                    .cornerRadius(6)
                                    .fixedSize()
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSelected ? Color.cyan.opacity(0.15) : Color.white.opacity(0.03))
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? Color.cyan.opacity(0.55) : Color.white.opacity(0.06), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            HStack(spacing: 10) {
                Image(systemName: "cpu.fill").foregroundColor(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text("本机硬件：\(vm.hardware.chipName) · \(vm.hardware.ramGB) GB · \(vm.hardware.gpuName)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                    Text(vm.hardware.recommendationReason)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(2)
                }
                Spacer()
                Button(action: { vm.applyRecommendedPreset() }) {
                    Label("应用推荐", systemImage: "wand.and.stars")
                        .font(.system(size: 11.5, weight: .semibold))
                        .fixedSize()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(12)
            .background(Color.cyan.opacity(0.07))
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cyan.opacity(0.24), lineWidth: 1))
        }
    }
}

struct SettingsTab: View {
    @ObservedObject var vm: BabelViewModel
    @State private var showLocalFallbackInCloud = false

    var body: some View {
        VStack(spacing: 0) {
            // Pinned top area (NEVER scrolls away): Active Online/Offline Status + 3 Ergonomic Sub-Tabs
            VStack(alignment: .leading, spacing: 12) {
                ActiveEngineSummaryBanner(vm: vm)

                HStack(spacing: 6) {
                    ForEach(SettingsSubTab.allCases) { sub in
                        let active = vm.selectedSettingsSubTab == sub
                        Button(action: { vm.selectedSettingsSubTab = sub }) {
                            HStack(spacing: 6) {
                                Image(systemName: sub.icon)
                                    .font(.system(size: 11.5))
                                Text(sub.rawValue)
                                    .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .foregroundColor(active ? .white : .white.opacity(0.62))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(active ? Color.cyan.opacity(0.24) : Color.white.opacity(0.05))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(active ? Color.cyan.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .background(Color(red: 0.06, green: 0.07, blue: 0.09))

            Divider().background(Color.white.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch vm.selectedSettingsSubTab {
                    case .engine:
                        ProviderConfigManagerCard(vm: vm)
                        if vm.editingProviderId != "local" && vm.editingProviderId != "__add_custom__" {
                            DisclosureGroup(isExpanded: $showLocalFallbackInCloud) {
                                LocalModelsSettingsSection(vm: vm)
                                    .padding(.top, 10)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "desktopcomputer")
                                        .foregroundColor(.white.opacity(0.6))
                                    Text("本机离线 / 兜底模型配置（关闭云端 ASR 或断网回退时使用）")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundColor(.white.opacity(0.78))
                                }
                                .contentShape(Rectangle())
                            }
                            .padding(14)
                            .background(Color.white.opacity(0.04))
                            .cornerRadius(12)
                        }
                    case .hotwords:
                        hotwordsCard
                    case .overlay:
                        overlayAppearanceCard
                        vadTuningCard
                        diagnosticLogCard
                    }
                }
                .padding(20)
            }
        }
    }

    private var hotwordsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("预置专业热词与直播梗词库")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                Text("标有「识别+梗翻 / 术语 / 地名」的词库除提升语音识别外，还会在句中命中时自动注入地道译法（如 Chat→水友们、LiDAR→激光雷达、Aomori→青森），普通句子零额外耗时。")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.6))
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(HotwordPresetItem.all) { item in
                    let selected = vm.selectedHotwordPresets.contains(item.id)
                    Button(action: {
                        if selected {
                            vm.selectedHotwordPresets.remove(item.id)
                        } else {
                            vm.selectedHotwordPresets.insert(item.id)
                        }
                    }) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(selected ? .cyan : .white.opacity(0.4))
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(item.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    if let badge = item.badge {
                                        Text(badge)
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundColor(.mint)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(Color.mint.opacity(0.18))
                                            .cornerRadius(4)
                                            .fixedSize()
                                    }
                                }
                                Text(item.sample)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.white.opacity(0.58))
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(11)
                        .background(selected ? Color.cyan.opacity(0.15) : Color.white.opacity(0.04))
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(selected ? Color.cyan.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("自定义热词（用逗号分隔，自动保存，下次开始识别生效）：")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                TextField("例如：Twitch, BabelFloat, 主播昵称, 专属梗...", text: $vm.customHotwords)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var overlayAppearanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("悬浮窗外观与交互")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)

            HStack {
                Text("字幕字号：\(Int(vm.fontSize)) pt").frame(width: 155, alignment: .leading)
                Slider(value: $vm.fontSize, in: 12...24, step: 1)
            }
            HStack {
                Text("始终显示上下文：\(vm.subtitleContextLines) 句").frame(width: 155, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { Double(vm.subtitleContextLines) },
                        set: { vm.subtitleContextLines = Int($0.rounded()) }
                    ),
                    in: 1...6,
                    step: 1
                )
                Text(vm.subtitleContextLines == 2 ? "推荐" : "\(vm.subtitleContextLines) 句")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.cyan)
                    .frame(width: 34, alignment: .trailing)
            }
            Text("悬浮窗沉浸字幕将始终保留最近 \(vm.subtitleContextLines) 句对照，方便随时看上下文，不会因句子较长而被缩成 1 句；也可直接在悬浮窗顶栏「\(vm.subtitleContextLines)句 ⌄」随时调节。")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.55))
            HStack {
                Text("卡片不透明度：\(Int(vm.overlayOpacity * 100))%").frame(width: 155, alignment: .leading)
                Slider(value: $vm.overlayOpacity, in: 0.35...0.95)
            }
            Toggle("沉浸式双语字幕模式（无框透明 · 仅保留文字阴影，鼠标移入自动浮现顶栏）", isOn: $vm.isImmersiveMode)
            Toggle("显示双语原文（关闭则仅显示译文）", isOn: $vm.showOriginal)
            Toggle("在主界面展示回溯修改前后对比", isOn: $vm.showRevisionDiff)
            Toggle("鼠标穿透锁定（字幕区穿透防误触 · 右上角可随时解锁或按住 Option ⌥ 临时操作）", isOn: Binding(
                get: { vm.isClickThrough },
                set: { vm.setClickThrough($0) }
            ))
        }
        .font(.system(size: 13))
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var vadTuningCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("断句与实时性调节")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)

            Toggle("外放回声消除（AEC，防止系统外放被麦克风重复录入）", isOn: $vm.enableAec)
            HStack {
                Text("停顿断句阈值：\(Int(vm.endpointSilenceMs)) ms").frame(width: 175, alignment: .leading)
                Slider(value: $vm.endpointSilenceMs, in: 250...1200, step: 50)
            }
            HStack {
                Text("单句最长切分：\(String(format: "%.1f", vm.maxSegmentMs / 1000)) 秒").frame(width: 175, alignment: .leading)
                Slider(value: $vm.maxSegmentMs, in: 3000...10000, step: 500)
            }
        }
        .font(.system(size: 13))
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var diagnosticLogCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .foregroundColor(.cyan)
                Text("性能与诊断日志（自动记录 VAD / ASR / 翻译耗时与错误）")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Button("打开日志") { vm.openDiagnosticLog() }
                    .buttonStyle(.borderedProminent)
                    .font(.system(size: 11.5, weight: .semibold))
                Button("定位目录") { vm.revealDiagnosticLogFolder() }
                    .buttonStyle(.bordered)
                    .font(.system(size: 11.5))
                Button("清空") { vm.clearDiagnosticLog() }
                    .buttonStyle(.bordered)
                    .font(.system(size: 11.5))
            }
            Text(vm.diagnosticLogPath)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(.white.opacity(0.5))
                .lineLimit(1)
                .textSelection(.enabled)
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }
}

struct SiliconFlowPresetButton: View {
    let preset: SiliconFlowModelPreset
    let selected: Bool
    var accent: Color = .mint
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(selected ? accent : .white.opacity(0.4))
                    Text(preset.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(preset.badge)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.18))
                        .cornerRadius(4)
                        .fixedSize()
                }
                Text(preset.desc)
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? accent.opacity(0.14) : Color.white.opacity(0.04))
            .cornerRadius(9)
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(selected ? accent.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ProviderConfigManagerCard: View {
    @ObservedObject var vm: BabelViewModel

    private var editedItem: ProviderListItem? {
        vm.allProviders.first(where: { $0.id == vm.editingProviderId })
    }

    private var panelAccent: Color {
        if vm.editingProviderId == "__add_custom__" { return .purple }
        return editedItem?.tint ?? .cyan
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            selectorHeaderRow
            providerSelectorGrid

            Divider().background(Color.white.opacity(0.1))

            if vm.editingProviderId == "__add_custom__" {
                AddCustomProviderPickerView(vm: vm)
            } else if let item = editedItem {
                editedProviderActionBar(item: item)
                if item.id == "local" {
                    LocalModelsSettingsSection(vm: vm)
                } else if item.id == "siliconflow" || item.id == "groq" {
                    BuiltInCloudProviderEditor(vm: vm, providerId: item.id)
                } else {
                    CustomProviderEditorView(vm: vm, providerId: item.id)
                }
            }
        }
        .padding(16)
        .background(panelAccent.opacity(0.06))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(panelAccent.opacity(0.32), lineWidth: 1)
        )
    }

    private var selectorHeaderRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill")
                .foregroundColor(panelAccent)
            Text("模型与 API 服务商配置")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .fixedSize()
            Text("单击仅切换下方配置面板，不影响上方运行方案")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.55))
                .lineLimit(1)
            Spacer(minLength: 6)

            let adding = vm.editingProviderId == "__add_custom__"
            Button(action: {
                vm.editingProviderId = adding ? vm.activeProviderId : "__add_custom__"
            }) {
                HStack(spacing: 4) {
                    Image(systemName: adding ? "xmark" : "plus")
                        .font(.system(size: 10.5, weight: .bold))
                    Text(adding ? "取消新增" : "自定义接入")
                        .font(.system(size: 11.5, weight: .semibold))
                        .fixedSize()
                }
                .foregroundColor(adding ? .white : .purple)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(adding ? Color.purple.opacity(0.35) : Color.purple.opacity(0.16))
                .cornerRadius(7)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Color.purple.opacity(0.55), lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("接入 DeepSeek、OpenAI / 中转站、阿里云百炼、OpenRouter、本地 Ollama 等兼容接口")
        }
    }

    private var providerSelectorGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
            ],
            spacing: 8
        ) {
            ForEach(vm.allProviders) { item in
                let isEditing = vm.editingProviderId == item.id
                let isActive = vm.activeProviderId == item.id
                Button(action: { vm.editingProviderId = item.id }) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: item.icon)
                                .font(.system(size: 11))
                                .foregroundColor(isEditing ? item.tint : (isActive ? item.tint : .white.opacity(0.6)))
                            Text(item.name)
                                .font(.system(size: 12, weight: isEditing ? .bold : .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if isActive {
                                Text("使用中")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(.green)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.green.opacity(0.2))
                                    .cornerRadius(4)
                                    .fixedSize()
                            } else if !item.isReady {
                                Text("未配置")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(.orange)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.orange.opacity(0.18))
                                    .cornerRadius(4)
                                    .fixedSize()
                            } else {
                                Text("已就绪")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundColor(.white.opacity(0.6))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.white.opacity(0.08))
                                    .cornerRadius(4)
                                    .fixedSize()
                            }
                        }
                        Text(item.subtitle)
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(isEditing ? item.tint.opacity(0.2) : Color.white.opacity(0.04))
                    .cornerRadius(9)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(
                                isEditing ? item.tint.opacity(0.85) : (isActive ? Color.green.opacity(0.35) : Color.white.opacity(0.08)),
                                lineWidth: isEditing ? 1.5 : 1
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func editedProviderActionBar(item: ProviderListItem) -> some View {
        let isActive = vm.activeProviderId == item.id
        let roleTag: String = {
            if item.id == "local" { return "纯离线本地" }
            if item.isCustom { return item.isOnline ? "自定义 OpenAI 兼容" : "自定义本地服务" }
            return "内置云端 API"
        }()

        return HStack(spacing: 10) {
            Image(systemName: item.icon)
                .font(.system(size: 13))
                .foregroundColor(item.tint)
            Text("正在配置：\(item.name)")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
            Text(roleTag)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(item.tint)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(item.tint.opacity(0.16))
                .cornerRadius(4)
                .fixedSize()

            Spacer(minLength: 8)

            if isActive {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11.5))
                    Text("当前使用中")
                        .font(.system(size: 11.5, weight: .bold))
                        .fixedSize()
                }
                .foregroundColor(.green)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.green.opacity(0.16))
                .cornerRadius(7)
            } else if item.isReady {
                Button(action: { vm.activateProvider(item.id) }) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11.5))
                        Text("启用此方案")
                            .font(.system(size: 12, weight: .bold))
                            .fixedSize()
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5.5)
                    .background(item.tint)
                    .cornerRadius(7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11))
                    Text(vm.providerNotReadyReason(item.id) ?? "完善下方配置后即可启用")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundColor(.orange)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(Color.orange.opacity(0.14))
                .cornerRadius(7)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.05))
        .cornerRadius(9)
    }
}

struct BuiltInCloudProviderEditor: View {
    @ObservedObject var vm: BabelViewModel
    let providerId: String
    @State private var revealApiKey = false
    @State private var showCredentialsEditor = false

    private var isGroq: Bool { providerId == "groq" }
    private var providerLabel: String { isGroq ? "Groq" : "硅基流动" }
    private var accent: Color { isGroq ? .orange : .mint }
    private var currentKey: String {
        (isGroq ? vm.groqApiKey : vm.siliconFlowApiKey).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var hasSavedKey: Bool { !currentKey.isEmpty }
    private var isTestingThis: Bool { vm.isTestingCloud && vm.testingProviderId == providerId }
    private var testMsg: String? { vm.cloudTestMessageByProvider[providerId] }
    private var testSucceeded: Bool? { vm.cloudTestSuccessByProvider[providerId] }

    private var statusColor: Color {
        if testSucceeded == true { return .green }
        if testSucceeded == false { return .orange }
        return .cyan
    }

    private var statusIcon: String {
        if testSucceeded == true { return "checkmark.circle.fill" }
        if testSucceeded == false { return "exclamationmark.triangle.fill" }
        return "hourglass"
    }

    private var apiKeyBinding: Binding<String> { isGroq ? $vm.groqApiKey : $vm.siliconFlowApiKey }
    private var baseUrlBinding: Binding<String> { isGroq ? $vm.groqBaseUrl : $vm.siliconFlowBaseUrl }
    private var asrModelBinding: Binding<String> { isGroq ? $vm.groqAsrModel : $vm.siliconFlowAsrModel }
    private var mtModelBinding: Binding<String> { isGroq ? $vm.groqMtModel : $vm.siliconFlowMtModel }
    private var useAsrBinding: Binding<Bool> { isGroq ? $vm.groqUseAsr : $vm.siliconFlowUseAsr }
    private var useMtBinding: Binding<Bool> { isGroq ? $vm.groqUseMt : $vm.siliconFlowUseMt }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !hasSavedKey || showCredentialsEditor {
                credentialsSection
            } else {
                compactCredentialsBar
            }
            Divider().background(Color.white.opacity(0.08))
            asrSection
            Divider().background(Color.white.opacity(0.08))
            mtSection
            Divider().background(Color.white.opacity(0.08))
            footerSection
        }
    }

    private var compactCredentialsBar: some View {
        let masked = currentKey.count > 8 ? "\(currentKey.prefix(4))••••\(currentKey.suffix(4))" : "已保存"
        return HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .font(.system(size: 11))
                .foregroundColor(.green)
            Text("\(providerLabel) API Key 已配置（\(masked)）")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.white.opacity(0.85))
                .lineLimit(1)
            Spacer()
            Button(action: { vm.testCloudProviderConnection(for: providerId) }) {
                HStack(spacing: 4) {
                    if isTestingThis {
                        ProgressView().scaleEffect(0.5).frame(width: 11, height: 11)
                    } else {
                        Image(systemName: "bolt.horizontal.circle.fill")
                            .font(.system(size: 11))
                    }
                    Text(isTestingThis ? "测通中..." : "测试连接")
                        .font(.system(size: 11, weight: .semibold))
                        .fixedSize()
                }
                .foregroundColor(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(accent)
                .cornerRadius(6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(vm.isTestingCloud)

            Button(action: { showCredentialsEditor = true }) {
                Text("修改 Key / 地址")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.82))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.1))
                    .cornerRadius(6)
                    .fixedSize()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.green.opacity(0.09))
        .cornerRadius(8)
    }

    private var credentialsSection: some View {
        let placeholder = isGroq ? "粘贴你的 Groq API Key（gsk_...）" : "粘贴你的硅基流动 API Key（sk-...）"
        let keyUrl = isGroq ? "https://console.groq.com/keys" : "https://cloud.siliconflow.cn/account/ak"
        let defaultUrl = isGroq ? "https://api.groq.com/openai/v1" : "https://api.siliconflow.cn/v1"
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("API Key：")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 72, alignment: .leading)
                if revealApiKey {
                    TextField(placeholder, text: apiKeyBinding)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                } else {
                    SecureField(placeholder, text: apiKeyBinding)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }
                Button(action: { revealApiKey.toggle() }) {
                    Image(systemName: revealApiKey ? "eye.slash" : "eye")
                        .font(.system(size: 12))
                }
                .help(revealApiKey ? "隐藏 API Key" : "显示 API Key")

                Button("获取免费 Key ↗") {
                    if let url = URL(string: keyUrl) {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .font(.system(size: 11))
            }

            HStack(spacing: 8) {
                Text("Base URL：")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 72, alignment: .leading)
                TextField(defaultUrl, text: baseUrlBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                Button("重置默认") {
                    baseUrlBinding.wrappedValue = defaultUrl
                }
                .font(.system(size: 11))
                if hasSavedKey {
                    Button("收起") {
                        showCredentialsEditor = false
                    }
                    .font(.system(size: 11))
                }
            }
        }
    }

    private var asrSection: some View {
        let presets = isGroq ? SiliconFlowModelPreset.groqAsrPresets : SiliconFlowModelPreset.asrPresets
        let placeholder = isGroq ? "whisper-large-v3-turbo" : "FunAudioLLM/SenseVoiceSmall"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("使用 \(providerLabel) 语音识别（ASR）", isOn: useAsrBinding)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Text(isGroq ? "支持热词 + 跨句上下文 + 语种检测" : "POST /audio/transcriptions")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.45))
            }
            if useAsrBinding.wrappedValue {
                HStack(spacing: 10) {
                    ForEach(presets) { preset in
                        SiliconFlowPresetButton(
                            preset: preset,
                            selected: asrModelBinding.wrappedValue == preset.id,
                            accent: accent,
                            onSelect: { asrModelBinding.wrappedValue = preset.id }
                        )
                    }
                }
                HStack(spacing: 8) {
                    Text("ASR 模型 ID：")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.65))
                    TextField(placeholder, text: asrModelBinding)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }
            } else {
                Text("已关闭云端识别：启用此方案时将自动搭配本机「\(vm.localAsrShortName)」进行离线语音识别。")
                    .font(.system(size: 11))
                    .foregroundColor(.cyan.opacity(0.85))
            }
        }
    }

    private var mtSection: some View {
        let presets = isGroq ? SiliconFlowModelPreset.groqMtPresets : SiliconFlowModelPreset.mtPresets
        let placeholder = isGroq ? "qwen/qwen3-32b 或 llama-3.3-70b-versatile" : "tencent/Hunyuan-MT-7B 或其他硅基流动模型 ID"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("使用 \(providerLabel) 翻译与上下文语义回溯（MT）", isOn: useMtBinding)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Text("POST /chat/completions (SSE流式)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.45))
            }
            if useMtBinding.wrappedValue {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(presets) { preset in
                        SiliconFlowPresetButton(
                            preset: preset,
                            selected: mtModelBinding.wrappedValue == preset.id,
                            accent: accent,
                            onSelect: { mtModelBinding.wrappedValue = preset.id }
                        )
                    }
                }
                HStack(spacing: 8) {
                    Text("翻译模型 ID（支持自定义）：")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.65))
                    TextField(placeholder, text: mtModelBinding)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }
            }
        }
    }

    private var footerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle("云端限流或断网时自动无缝回退本地模型", isOn: $vm.cloudFallbackToLocal)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.85))
                Spacer()
                Button(action: { vm.testCloudProviderConnection(for: providerId) }) {
                    HStack(spacing: 5) {
                        if isTestingThis {
                            ProgressView().scaleEffect(0.55).frame(width: 12, height: 12)
                        } else {
                            Image(systemName: "bolt.horizontal.circle.fill")
                        }
                        Text(isTestingThis ? "测通中..." : "测试 \(providerLabel) 连接")
                            .font(.system(size: 12, weight: .semibold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.isTestingCloud || !hasSavedKey)
            }
            if let msg = testMsg {
                HStack(spacing: 6) {
                    Image(systemName: statusIcon)
                        .foregroundColor(statusColor)
                    Text(msg)
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.9))
                        .textSelection(.enabled)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(statusColor.opacity(0.14))
                .cornerRadius(8)
            }
        }
    }
}

struct AddCustomProviderPickerView: View {
    @ObservedObject var vm: BabelViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("新增自定义 OpenAI 兼容模型接入")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Text("支持 DeepSeek、OpenAI / 各类中转站、阿里云百炼、OpenRouter 及本地 Ollama / LM Studio / vLLM 等标准 OpenAI 协议接口。添加与编辑期间不会影响当前运行方案。")
                    .font(.system(size: 11.5))
                    .foregroundColor(.white.opacity(0.65))
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(CustomProviderTemplate.all) { tpl in
                    Button(action: { vm.addCustomProvider(from: tpl) }) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: tpl.id == "ollama" ? "server.rack" : "puzzlepiece.extension.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(.purple)
                                Text(tpl.title)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(tpl.useAsr ? "ASR + 翻译" : "翻译 + 本地识别")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(tpl.useAsr ? .mint : .cyan)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((tpl.useAsr ? Color.mint : Color.cyan).opacity(0.16))
                                    .cornerRadius(4)
                                    .fixedSize()
                            }
                            Text(tpl.subtitle)
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.65))
                                .lineLimit(1)
                            Text(tpl.baseUrl == "https://" ? "自定义 Base URL · 模型 ID" : tpl.baseUrl)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.white.opacity(0.42))
                                .lineLimit(1)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.05))
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.purple.opacity(0.32), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct CustomProviderEditorView: View {
    @ObservedObject var vm: BabelViewModel
    let providerId: String
    @State private var revealApiKey = false

    private var config: CustomProviderConfig? {
        vm.customProvider(id: providerId)
    }

    private func fieldBinding<T>(_ keyPath: WritableKeyPath<CustomProviderConfig, T>, default defaultVal: T) -> Binding<T> {
        Binding(
            get: { vm.customProvider(id: providerId)?[keyPath: keyPath] ?? defaultVal },
            set: { newVal in
                vm.updateCustomProvider(id: providerId) { $0[keyPath: keyPath] = newVal }
            }
        )
    }

    var body: some View {
        if let cfg = config {
            let isTestingThis = vm.isTestingCloud && vm.testingProviderId == providerId
            let testMsg = vm.cloudTestMessageByProvider[providerId]
            let testSucceeded = vm.cloudTestSuccessByProvider[providerId]
            let statusColor: Color = testSucceeded == true ? .green : (testSucceeded == false ? .orange : .cyan)
            let statusIcon: String = testSucceeded == true ? "checkmark.circle.fill" : (testSucceeded == false ? "exclamationmark.triangle.fill" : "hourglass")

            VStack(alignment: .leading, spacing: 12) {
                // Basic endpoint info
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("接入名称：")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 76, alignment: .leading)
                        TextField("如 DeepSeek 官方 / 公司内网网关 / 本地 Ollama", text: fieldBinding(\.name, default: ""))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    }

                    HStack(spacing: 8) {
                        Text("Base URL：")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 76, alignment: .leading)
                        TextField("https://api.deepseek.com/v1 或 http://localhost:11434/v1", text: fieldBinding(\.baseUrl, default: ""))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                        if cfg.isLocalHostEndpoint {
                            Text("本机地址 · 免 Key")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.cyan)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.cyan.opacity(0.16))
                                .cornerRadius(5)
                                .fixedSize()
                        }
                    }

                    HStack(spacing: 8) {
                        Text("API Key：")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 76, alignment: .leading)
                        let keyPlaceholder = cfg.isLocalHostEndpoint
                            ? "本机服务可留空（如 Ollama / LM Studio）"
                            : "粘贴该服务商的 API Key（sk-...）"
                        if revealApiKey {
                            TextField(keyPlaceholder, text: fieldBinding(\.apiKey, default: ""))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        } else {
                            SecureField(keyPlaceholder, text: fieldBinding(\.apiKey, default: ""))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                        Button(action: { revealApiKey.toggle() }) {
                            Image(systemName: revealApiKey ? "eye.slash" : "eye")
                                .font(.system(size: 12))
                        }
                        .help(revealApiKey ? "隐藏 API Key" : "显示 API Key")
                    }
                }

                Divider().background(Color.white.opacity(0.08))

                // Translation (MT) slot
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle("使用此接口进行翻译与上下文语义回溯（MT）", isOn: fieldBinding(\.useMt, default: true))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("POST /chat/completions")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    if cfg.useMt {
                        HStack(spacing: 8) {
                            Text("翻译模型 ID：")
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.75))
                                .frame(width: 82, alignment: .leading)
                            TextField("如 deepseek-chat、gpt-4o-mini、qwen-turbo、qwen2.5:7b", text: fieldBinding(\.mtModel, default: ""))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                    }
                }

                Divider().background(Color.white.opacity(0.08))

                // Speech Recognition (ASR) slot
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle("使用此接口进行语音识别（ASR，可选）", isOn: fieldBinding(\.useAsr, default: false))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("POST /audio/transcriptions")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    if cfg.useAsr {
                        HStack(spacing: 8) {
                            Text("ASR 模型 ID：")
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.75))
                                .frame(width: 82, alignment: .leading)
                            TextField("如 whisper-1、whisper-large-v3-turbo", text: fieldBinding(\.asrModel, default: ""))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "desktopcomputer")
                                .font(.system(size: 11))
                                .foregroundColor(.cyan)
                            Text("关闭云端识别时，将自动用本机「\(vm.localAsrShortName)」离线识别 + 此接口翻译（推荐 DeepSeek / Ollama / 百炼用户保持关闭）")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.7))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.cyan.opacity(0.08))
                        .cornerRadius(7)
                    }
                }

                Divider().background(Color.white.opacity(0.08))

                // Footer actions
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Toggle("接口异常或断网时自动无缝回退本地模型", isOn: fieldBinding(\.fallbackToLocal, default: true))
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.85))
                        Spacer()

                        Button(action: { vm.deleteCustomProvider(id: providerId) }) {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                Text("删除接入")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .fixedSize()
                            }
                            .foregroundColor(.red.opacity(0.9))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.red.opacity(0.12))
                            .cornerRadius(7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button(action: { vm.testCloudProviderConnection(for: providerId) }) {
                            HStack(spacing: 5) {
                                if isTestingThis {
                                    ProgressView().scaleEffect(0.55).frame(width: 12, height: 12)
                                } else {
                                    Image(systemName: "bolt.horizontal.circle.fill")
                                }
                                Text(isTestingThis ? "测通中..." : "测试连接")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(vm.isTestingCloud || !cfg.canTestConnection)
                    }

                    if let msg = testMsg {
                        HStack(spacing: 6) {
                            Image(systemName: statusIcon)
                                .foregroundColor(statusColor)
                            Text(msg)
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.9))
                                .textSelection(.enabled)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(statusColor.opacity(0.14))
                        .cornerRadius(8)
                    }
                }
            }
        }
    }
}

struct AudioMeterRow: View {
    let label: String
    let level: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11)).foregroundColor(.white.opacity(0.65))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.1))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(color)
                        .frame(width: geo.size.width * min(1.0, max(0.0, level * 4.5)))
                }
            }
            .frame(height: 6)
        }
    }
}

struct AudioPlayerBar: View {
    @ObservedObject var player: SessionAudioPlayer

    var body: some View {
        HStack(spacing: 12) {
            Button(action: { player.togglePlay() }) {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 24))
                    .foregroundColor(.cyan)
            }
            .buttonStyle(.plain)

            Text(formatSec(player.currentTime))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.white.opacity(0.7))

            Slider(
                value: Binding(
                    get: { player.currentTime },
                    set: { player.seek(toSeconds: $0) }
                ),
                in: 0...max(0.1, player.duration)
            )

            Text(formatSec(player.duration))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.06))
        .cornerRadius(10)
    }

    private func formatSec(_ s: Double) -> String {
        let total = Int(s)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

struct SubtitleRowCard: View {
    let seg: LiveSubtitle
    let fontSize: CGFloat
    let showOriginal: Bool
    var showRevisionDiff: Bool = true
    var isRevising: Bool = false
    var autoOpenEdit: Bool = false
    var onSeek: (() -> Void)? = nil
    var onCopy: ((String) -> Void)? = nil
    var onRevise: ((String, String, Bool) -> Void)? = nil
    var onContextRefine: (() -> Void)? = nil

    @State private var isEditing = false
    @State private var draftSource = ""
    @State private var draftTranslated = ""
    @State private var localDiffOverride: Bool? = nil

    private var effectiveShowDiff: Bool {
        localDiffOverride ?? showRevisionDiff
    }

    private var accentColor: Color {
        seg.isManualRevised ? .purple : .orange
    }

    private func beginEditing() {
        draftSource = seg.sourceText
        draftTranslated = seg.translatedText
        isEditing = true
    }

    var body: some View {
        let hasDistinctTranslation = !seg.translatedText.isEmpty && seg.translatedText != seg.sourceText
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    // Header & Original Source Row
                    if showOriginal || !hasDistinctTranslation {
                        HStack(alignment: .top, spacing: 6) {
                            if let onSeek {
                                Button(action: onSeek) {
                                    Text(seg.formattedTime)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(.cyan.opacity(0.85))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.cyan.opacity(0.12))
                                        .cornerRadius(4)
                                }
                                .buttonStyle(.plain)
                                .help("跳转到该时间点回听录音")
                            } else {
                                Text(seg.formattedTime)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.4))
                                    .padding(.top, 2)
                            }
                            Text(seg.sourceBadge)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(seg.source == "system" ? .cyan : .mint)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background((seg.source == "system" ? Color.cyan : Color.mint).opacity(0.2))
                                .cornerRadius(4)

                            if effectiveShowDiff && seg.hasRevision {
                                Button(action: {
                                    localDiffOverride = !effectiveShowDiff
                                }) {
                                    HStack(spacing: 3) {
                                        Image(systemName: seg.isManualRevised ? "pencil.line" : "sparkles")
                                            .font(.system(size: 9))
                                        Text(seg.revisionBadgeText)
                                            .font(.system(size: 9, weight: .semibold))
                                    }
                                    .foregroundColor(accentColor)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(accentColor.opacity(0.18))
                                    .cornerRadius(4)
                                }
                                .buttonStyle(.plain)
                                .help("点击收起修改前后对比")
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                if effectiveShowDiff, seg.hasSourceRevision, let prevSrc = seg.prevSourceText {
                                    HStack(alignment: .top, spacing: 4) {
                                        Text("原文前:")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundColor(accentColor.opacity(0.85))
                                        Text(prevSrc)
                                            .font(.system(size: max(10, fontSize - 3)))
                                            .strikethrough(true, color: accentColor.opacity(0.75))
                                            .foregroundColor(.white.opacity(0.48))
                                            .textSelection(.enabled)
                                    }
                                }
                                Text(seg.sourceText)
                                    .font(.system(size: hasDistinctTranslation ? fontSize - 2 : fontSize, weight: hasDistinctTranslation ? .regular : .medium))
                                    .italic(seg.isDraft)
                                    .foregroundColor(hasDistinctTranslation ? .white.opacity(0.78) : .white)
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    // Translated Text + Translation Lookback Diff
                    if hasDistinctTranslation || (effectiveShowDiff && seg.hasTranslationRevision) {
                        VStack(alignment: .leading, spacing: 2) {
                            if effectiveShowDiff, seg.hasTranslationRevision, let prevTr = seg.prevTranslatedText {
                                HStack(alignment: .top, spacing: 4) {
                                    Text("译文前:")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(accentColor.opacity(0.85))
                                    Text(prevTr)
                                        .font(.system(size: max(10, fontSize - 3)))
                                        .strikethrough(true, color: accentColor.opacity(0.75))
                                        .foregroundColor(.white.opacity(0.48))
                                        .textSelection(.enabled)
                                }
                            }
                            if hasDistinctTranslation {
                                Text(seg.translatedText)
                                    .font(.system(size: fontSize, weight: .medium))
                                    .foregroundColor(.white)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(.leading, 46)
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    if isRevising {
                        ProgressView()
                            .scaleEffect(0.55)
                            .frame(width: 14, height: 14)
                    }
                    if let onContextRefine {
                        Button(action: onContextRefine) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11))
                                .foregroundColor(.orange.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                        .disabled(isRevising)
                        .help("结合前后句（±2句）上下文重新语义精修此条译文")
                    }
                    if onRevise != nil {
                        Button(action: {
                            if isEditing { isEditing = false } else { beginEditing() }
                        }) {
                            Image(systemName: isEditing ? "xmark.circle.fill" : "pencil")
                                .font(.system(size: 11))
                                .foregroundColor(isEditing ? .orange : .white.opacity(0.55))
                        }
                        .buttonStyle(.plain)
                        .help("回溯修改原文或译文（支持改原文后自动重翻）")
                    }
                    if let onCopy {
                        Button(action: {
                            let payload = hasDistinctTranslation
                                ? "\(seg.sourceText)\n\(seg.translatedText)"
                                : seg.sourceText
                            onCopy(payload)
                        }) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                        .help("复制本条字幕")
                    }
                }
                .padding(.top, 2)
            }

            // Inline Retroactive Revision Editor for BOTH Original & Translation
            if isEditing, let onRevise {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("修改原文（识别内容）")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.cyan.opacity(0.9))
                        TextField("输入修正后的原文...", text: $draftSource)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("修改译文（翻译结果，留空则仅保留原文）")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.mint.opacity(0.9))
                        TextField("输入修正后的译文...", text: $draftTranslated)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    }
                    HStack(spacing: 8) {
                        Button("保存修改") {
                            onRevise(draftSource, draftTranslated, false)
                            isEditing = false
                        }
                        .buttonStyle(.bordered)
                        .disabled(isRevising || draftSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button(action: {
                            onRevise(draftSource, draftTranslated, true)
                            isEditing = false
                        }) {
                            Label("保存并结合上下文重翻", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isRevising || draftSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Spacer()

                        Button("取消") {
                            isEditing = false
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.white.opacity(0.6))
                    }
                    .font(.system(size: 11))
                }
                .padding(10)
                .background(Color.white.opacity(0.06))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.cyan.opacity(0.35), lineWidth: 1)
                )
                .padding(.leading, 46)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            (effectiveShowDiff && seg.hasRevision)
                ? accentColor.opacity(0.06)
                : Color.clear
        )
        .cornerRadius(8)
        .overlay(
            HStack {
                if effectiveShowDiff && seg.hasRevision {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accentColor.opacity(0.75))
                        .frame(width: 2.5)
                        .padding(.vertical, 4)
                }
                Spacer()
            }
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            if autoOpenEdit && !isEditing {
                beginEditing()
            }
        }
        .onChange(of: autoOpenEdit) { shouldOpen in
            if shouldOpen && !isEditing {
                beginEditing()
            }
        }
    }
}

struct AsrChoiceCard: View {
    let title: String
    let subtitle: String
    let size: String
    let ready: Bool
    let selected: Bool
    let recommended: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(selected ? .cyan : .white.opacity(0.45))
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text(ready ? "已内置 · \(size)" : "未找到")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(ready ? .green : .yellow)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if recommended {
                        Text("推荐")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.mint)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.mint.opacity(0.18))
                            .cornerRadius(4)
                            .fixedSize()
                    }
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.cyan.opacity(0.16) : Color.white.opacity(0.04))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(selected ? Color.cyan.opacity(0.65) : Color.white.opacity(0.08), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension Color {
    static let amberFallback = Color.orange
}

struct ModelRow: View {
    let title: String
    let model: String
    let ready: Bool
    let size: String

    var body: some View {
        HStack {
            Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundColor(ready ? .green : .yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundColor(.white)
                Text(model).font(.system(size: 11)).foregroundColor(.white.opacity(0.55))
            }
            Spacer()
            Text(size)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(ready ? .green : .yellow)
        }
        .padding(.vertical, 4)
    }
}

// ============================================================================
// OPPO ColorOS-Style Floating Subtitle SwiftUI View
// ============================================================================

struct OppoFloatingSubtitleView: View {
    @ObservedObject var vm: BabelViewModel
    @ObservedObject var transcript: LiveTranscriptStore
    @ObservedObject var hover: OverlayHoverStore

    var body: some View {
        if vm.isMinimizedPill {
            HStack(spacing: 6) {
                Circle()
                    .fill(vm.isRunning ? (vm.isPaused ? Color.yellow : Color.green) : Color.gray.opacity(0.6))
                    .frame(width: 8, height: 8)
                Text("BabelFloat")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                Spacer(minLength: 2)
                Button(action: { vm.toggleMinimizedPill() }) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.8))
                }
                .buttonStyle(.plain)
                .help("展开实时字幕悬浮窗")
            }
            .padding(.horizontal, 12)
            .frame(width: 132, height: 40)
            .background(.ultraThinMaterial)
            .background(Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.86))
            .cornerRadius(20)
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.18), lineWidth: 1))
            .contentShape(Rectangle())
            .preferredColorScheme(.dark)
            .onTapGesture { vm.toggleMinimizedPill() }
        } else {
            fullCardBody
        }
    }

    private var isTransparentCinema: Bool {
        vm.isImmersiveMode
            && !hover.isOverlayHovered
            && !vm.isExpanded
            && !hover.isTempUnlockedByOption
            && (vm.isRunning || !transcript.segments.isEmpty)
    }

    @ViewBuilder
    private var floatingToolbar: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(vm.isRunning ? (vm.isPaused ? Color.yellow : Color.green) : Color.gray.opacity(0.6))
                .frame(width: 8, height: 8)
            if vm.isClickThrough && hover.isTempUnlockedByOption {
                Text("⌥ 临时解锁")
                    .font(.system(size: 9.5, weight: .bold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundColor(.cyan)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.cyan.opacity(0.2))
                    .cornerRadius(5)
            }

            engineModeMenu
            captureModeMenu
            targetLangMenu
            contextLinesMenu

            Spacer(minLength: 4)

            Button(action: { vm.isImmersiveMode.toggle() }) {
                HStack(spacing: 3) {
                    Image(systemName: vm.isImmersiveMode ? "film.fill" : "film")
                        .font(.system(size: 10.5))
                    Text("字幕")
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundColor(vm.isImmersiveMode ? .cyan : .white.opacity(0.8))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background((vm.isImmersiveMode ? Color.cyan : Color.white).opacity(vm.isImmersiveMode ? 0.2 : 0.1))
                .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(vm.isImmersiveMode ? "切换回卡片模式（当前：沉浸式无框阴影字幕）" : "切换为沉浸式字幕模式（无框透明 + 柔和文字阴影）")

            Button(action: { vm.autoFollowLive.toggle() }) {
                HStack(spacing: 3) {
                    Image(systemName: vm.autoFollowLive ? "arrow.down.to.line.circle.fill" : "arrow.down.to.line")
                        .font(.system(size: 10.5))
                    Text("实时")
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundColor(vm.autoFollowLive ? .cyan : .white.opacity(0.65))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background((vm.autoFollowLive ? Color.cyan : Color.white).opacity(0.14))
                .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(vm.autoFollowLive ? "默认实时跟随正在说的内容（点击暂停滚动回看）" : "点击恢复自动跟随最新字幕")

            Button(action: { vm.toggleClickThrough() }) {
                Image(systemName: vm.isClickThrough ? "lock.fill" : "lock.open")
                    .font(.system(size: 12))
                    .foregroundColor(vm.isClickThrough ? .cyan : .white.opacity(0.78))
            }
            .buttonStyle(.plain)
            .help("鼠标穿透锁定")

            moreActionsMenu

            Button(action: { vm.toggleStartStop() }) {
                Image(systemName: vm.isRunning ? "stop.circle.fill" : "play.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(vm.isRunning ? .red : .green)
            }
            .buttonStyle(.plain)
            .help(vm.isRunning ? "停止" : "开始实时字幕")

            Button(action: { vm.setOverlayVisible(false) }) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.72))
            }
            .buttonStyle(.plain)
            .help("隐藏悬浮窗（主界面或菜单栏可重新打开）")
        }
        .foregroundColor(.white.opacity(0.88))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            vm.isImmersiveMode
                ? Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.84)
                : Color.white.opacity(0.08)
        )
    }

    private func providerMenuLabel(_ item: ProviderListItem) -> String {
        let prefix = vm.activeProviderId == item.id ? "✓ " : ""
        let emoji: String = {
            if item.id == "local" { return "💻 " }
            if item.id == "siliconflow" { return "☁️ " }
            if item.id == "groq" { return "⚡ " }
            return item.isOnline ? "🔌 " : "🖥️ "
        }()
        let suffix = item.isReady ? "" : "（未配置 · 去填写）"
        return "\(prefix)\(emoji)\(item.name)\(suffix)"
    }

    private var engineModeMenu: some View {
        Menu {
            ForEach(vm.allProviders) { item in
                Button(providerMenuLabel(item)) {
                    vm.activateProvider(item.id)
                }
            }
            Divider()
            Button("➕ 新增自定义模型接入...") {
                vm.editingProviderId = "__add_custom__"
                vm.selectedSettingsSubTab = .engine
                vm.showMainWindow(tab: .settings)
            }
            Button("⚙️ 打开模型与 API 配置...") {
                vm.selectedSettingsSubTab = .engine
                vm.showMainWindow(tab: .settings)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: vm.activeProviderItem.icon)
                    .font(.system(size: 9.5))
                Text(vm.engineShortPillTitle)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .semibold))
                    .opacity(0.65)
            }
            .foregroundColor(vm.engineAccentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(vm.engineAccentColor.opacity(0.18))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(vm.engineAccentColor.opacity(0.38), lineWidth: 0.8)
            )
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("当前推理引擎（点击一键切换已配置的方案，未配置项点击跳转填写且不影响当前方案）")
    }

    private var captureModeMenu: some View {
        Menu {
            ForEach(CaptureModeOption.allCases) { opt in
                Button(opt.label) { vm.captureMode = opt }
            }
            Divider()
            Menu("切换启用方案（本地 / 云端 / 自定义）") {
                ForEach(vm.allProviders) { item in
                    Button(providerMenuLabel(item)) {
                        vm.activateProvider(item.id)
                    }
                }
                Divider()
                Button("➕ 新增自定义模型接入...") {
                    vm.editingProviderId = "__add_custom__"
                    vm.selectedSettingsSubTab = .engine
                    vm.showMainWindow(tab: .settings)
                }
                Button("⚙️ 配置云端 API Key 与模型...") {
                    vm.selectedSettingsSubTab = .engine
                    vm.showMainWindow(tab: .settings)
                }
            }
            Divider()
            Menu("选择麦克风") {
                Button(vm.selectedMicId == nil ? "✓ 系统默认麦克风" : "系统默认麦克风") {
                    vm.selectedMicId = nil
                }
                ForEach(vm.microphones) { mic in
                    Button(vm.selectedMicId == mic.id ? "✓ \(mic.name)" : mic.name) {
                        vm.selectedMicId = mic.id
                    }
                }
                Divider()
                Button("刷新麦克风列表") { vm.refreshMics() }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "waveform").font(.system(size: 10))
                Text(vm.captureMode.label)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .opacity(0.65)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.14))
            .cornerRadius(8)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var targetLangMenu: some View {
        let shortTarget: String = {
            switch vm.targetLang {
            case "zh": return "中文"
            case "en": return "EN"
            case "ja": return "日文"
            case "ko": return "韩文"
            default: return vm.targetLang.uppercased()
            }
        }()
        return Menu {
            Button("简体中文") { vm.setTargetLang("zh") }
            Button("English") { vm.setTargetLang("en") }
            Button("日本語") { vm.setTargetLang("ja") }
            Button("한국어") { vm.setTargetLang("ko") }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe").font(.system(size: 10))
                Text("译→\(shortTarget)")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .opacity(0.65)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.14))
            .cornerRadius(8)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var contextLinesMenu: some View {
        Menu {
            ForEach(1...6, id: \.self) { count in
                let label: String = {
                    switch count {
                    case 1: return "1 句（极简单句）"
                    case 2: return "2 句（推荐 · 上文 + 当前）"
                    case 3: return "3 句（三句上下文）"
                    case 4: return "4 句（四句上下文）"
                    case 5: return "5 句（五句完整语境）"
                    default: return "6 句（六句长上下文）"
                    }
                }()
                Button(vm.subtitleContextLines == count ? "✓ \(label)" : label) {
                    vm.subtitleContextLines = count
                    if !vm.autoFollowLive {
                        vm.autoFollowLive = true
                    }
                }
            }
            Divider()
            Button(vm.autoFollowLive ? "📜 展开滚动历史（查看全部 60 句）" : "✓ 滚动历史模式（点击恢复实时跟随）") {
                vm.autoFollowLive.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "text.justify.left").font(.system(size: 9.5))
                Text("\(vm.subtitleContextLines)句")
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .opacity(0.65)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.14))
            .cornerRadius(8)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("调节悬浮窗始终显示的上下文句数（默认 2 句，可调 1~6 句）")
    }

    private var moreActionsMenu: some View {
        Menu {
            Button("增大字幕字号 (A+)  当前 \(Int(vm.fontSize))pt") {
                vm.fontSize = min(30, vm.fontSize + 1)
            }
            Button("减小字幕字号 (A-)") {
                vm.fontSize = max(11, vm.fontSize - 1)
            }
            Divider()
            Button("增加上下文句数 (+1)  当前 \(vm.subtitleContextLines) 句") {
                vm.subtitleContextLines = min(6, vm.subtitleContextLines + 1)
            }
            Button("减少上下文句数 (-1)") {
                vm.subtitleContextLines = max(1, vm.subtitleContextLines - 1)
            }
            Divider()
            Button(vm.showOriginal ? "✓ 双语显示（原文 + 译文）" : "双语显示（原文 + 译文）") {
                vm.showOriginal = true
            }
            Button(!vm.showOriginal ? "✓ 仅显示译文" : "仅显示译文") {
                vm.showOriginal = false
            }
            Divider()
            Button(vm.isExpanded ? "收起导出栏" : "展开导出栏（SRT / MD / WAV）") {
                vm.toggleExpanded()
            }
            Button("收起为迷你悬浮胶囊") {
                vm.toggleMinimizedPill()
            }
            Divider()
            Button("打开主界面与模型配置...") {
                vm.showMainWindow(tab: .settings)
            }
            Button("查看历史记录...") {
                vm.showMainWindow(tab: .history)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.82))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("更多设置：字号 A+/A-、双语/仅译文、导出、主界面")
    }

    private var fullCardBody: some View {
        let showFullToolbar = (!vm.isClickThrough && (hover.isOverlayHovered || (!vm.isRunning && !isTransparentCinema) || vm.isExpanded))
            || (vm.isClickThrough && hover.isTempUnlockedByOption)
        return ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                if showFullToolbar {
                    floatingToolbar
                }

            if vm.isImmersiveMode && vm.autoFollowLive && !vm.isExpanded {
                // Immersive Translate-style cinema bilingual subtitle layout:
                // Borderless, centered, bottom-anchored, crisp multi-layer text shadow over video.
                // ALWAYS shows `vm.subtitleContextLines` recent sentences (default 2: previous context
                // + current live sentence, adjustable 1...6), never dropping to 1 on long sentences!
                GeometryReader { geo in
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .center, spacing: 6) {
                                Spacer(minLength: 0)
                                if transcript.segments.isEmpty {
                                    Text(vm.isRunning ? "正在监听，说话后自动显示无框双语字幕..." : "点击 ▶ 开始实时双语字幕")
                                        .font(.system(size: vm.fontSize, weight: .medium))
                                        .foregroundColor(.white.opacity(0.85))
                                        .multilineTextAlignment(.center)
                                        .shadow(color: .black.opacity(0.95), radius: 2, x: 0, y: 1)
                                        .shadow(color: .black.opacity(0.85), radius: 6, x: 0, y: 2)
                                } else {
                                    let cinemaLines = Array(transcript.segments.suffix(vm.subtitleContextLines))
                                    ForEach(cinemaLines) { seg in
                                        let hasDistinctTranslation = !seg.translatedText.isEmpty && seg.translatedText != seg.sourceText
                                        let isLatest = seg.id == cinemaLines.last?.id
                                        VStack(alignment: .center, spacing: 2) {
                                            if vm.showOriginal || !hasDistinctTranslation {
                                                Text(seg.sourceText)
                                                    .font(.system(
                                                        size: hasDistinctTranslation ? max(12, vm.fontSize - 1) : (vm.fontSize + 1),
                                                        weight: hasDistinctTranslation ? .medium : .semibold
                                                    ))
                                                    .italic(seg.isDraft && !hasDistinctTranslation)
                                                    .foregroundColor(.white.opacity(isLatest ? (hasDistinctTranslation ? 0.90 : 0.98) : 0.72))
                                                    .multilineTextAlignment(.center)
                                                    .fixedSize(horizontal: false, vertical: true)
                                                    .shadow(color: .black.opacity(0.98), radius: 1.5, x: 0, y: 1)
                                                    .shadow(color: .black.opacity(0.90), radius: 5, x: 0, y: 2)
                                                    .shadow(color: .black.opacity(0.65), radius: 12, x: 0, y: 3)
                                            }
                                            if hasDistinctTranslation {
                                                Text(seg.translatedText)
                                                    .font(.system(size: vm.fontSize + 2, weight: isLatest ? .bold : .semibold))
                                                    .foregroundColor(.white.opacity(isLatest ? (seg.isDraft ? 0.96 : 1.0) : 0.82))
                                                    .multilineTextAlignment(.center)
                                                    .fixedSize(horizontal: false, vertical: true)
                                                    .shadow(color: .black.opacity(0.98), radius: 1.5, x: 0, y: 1)
                                                    .shadow(color: .black.opacity(0.92), radius: 6, x: 0, y: 2)
                                                    .shadow(color: .black.opacity(0.70), radius: 14, x: 0, y: 3)
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 3.5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(Color.black.opacity(isLatest ? 0.28 : 0.16))
                                                .blur(radius: 3.5)
                                        )
                                        .frame(maxWidth: .infinity, alignment: .center)
                                        .id(seg.id)
                                    }
                                    Color.clear
                                        .frame(height: 1)
                                        .id("CINEMA_BOTTOM_ANCHOR")
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .frame(minWidth: geo.size.width, minHeight: geo.size.height, alignment: .bottom)
                        }
                        .onChange(of: transcript.liveScrollToken) { _ in
                            DispatchQueue.main.async {
                                proxy.scrollTo("CINEMA_BOTTOM_ANCHOR", anchor: .bottom)
                            }
                        }
                        .onChange(of: vm.subtitleContextLines) { _ in
                            DispatchQueue.main.async {
                                proxy.scrollTo("CINEMA_BOTTOM_ANCHOR", anchor: .bottom)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if transcript.segments.isEmpty {
                            Text(vm.isRunning ? "正在监听（\(vm.captureMode.label)），说话或播放声音后实时出字幕..." : "点击右上角 ▶ 开始实时字幕（拖拽四角可自由缩放）")
                                .font(.system(size: vm.fontSize - 1))
                                .foregroundColor(.white.opacity(0.6))
                                .padding(.vertical, 8)
                        } else {
                            // Keep latest 60 lines in an eagerly-measured VStack so auto-follow
                            // scrollTo("LIVE_BOTTOM_ANCHOR") ALWAYS pins the active spoken line cleanly.
                            // Pure bilingual display (original + translation); retroactive refinements
                            // update in-place silently without visual badges or strikethrough clutter.
                            let visible = Array(transcript.segments.suffix(60))
                            ForEach(visible) { seg in
                                let hasDistinctTranslation = !seg.translatedText.isEmpty && seg.translatedText != seg.sourceText
                                VStack(alignment: .leading, spacing: 2.5) {
                                    if vm.showOriginal || !hasDistinctTranslation {
                                        Text(seg.sourceText)
                                            .font(.system(
                                                size: hasDistinctTranslation ? (vm.fontSize - 2) : vm.fontSize,
                                                weight: hasDistinctTranslation ? .regular : .medium
                                            ))
                                            .italic(seg.isDraft)
                                            .foregroundColor(
                                                hasDistinctTranslation
                                                    ? .white.opacity(seg.isDraft ? 0.5 : 0.76)
                                                    : .white.opacity(seg.isDraft ? 0.65 : 1.0)
                                            )
                                            .fixedSize(horizontal: false, vertical: true)
                                            .textSelection(.enabled)
                                    }
                                    if hasDistinctTranslation {
                                        Text(seg.translatedText)
                                            .font(.system(size: vm.fontSize, weight: .medium))
                                            .foregroundColor(.white)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .textSelection(.enabled)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contextMenu {
                                    if !seg.isDraft {
                                        Button("修改此条原文 / 译文...") {
                                            vm.openEditorForLiveSegment(seg.id)
                                        }
                                        if let sid = vm.activeSessionId, !seg.translatedText.isEmpty {
                                            Button("结合上下文重翻此句") {
                                                vm.reviseSegment(
                                                    sessionId: sid,
                                                    segmentId: seg.id,
                                                    sourceText: nil,
                                                    translatedText: nil,
                                                    retranslate: true
                                                )
                                            }
                                        }
                                    }
                                    Button("复制此条字幕") {
                                        let txt = hasDistinctTranslation ? "\(seg.sourceText)\n\(seg.translatedText)" : seg.sourceText
                                        vm.copyToClipboard(txt, notice: "已复制该条字幕")
                                    }
                                }
                                .id(seg.id)
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("LIVE_BOTTOM_ANCHOR")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                .overlay(alignment: .bottom) {
                    if !vm.autoFollowLive && !transcript.segments.isEmpty && !vm.isClickThrough {
                        Button(action: {
                            vm.autoFollowLive = true
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo("LIVE_BOTTOM_ANCHOR", anchor: .bottom)
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.down.to.line")
                                    .font(.system(size: 10, weight: .bold))
                                Text("回到当前正在说的内容")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.cyan.opacity(0.85))
                            .cornerRadius(12)
                            .shadow(radius: 4)
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 6)
                    }
                }
                .onChange(of: transcript.liveScrollToken) { _ in
                    if vm.autoFollowLive {
                        DispatchQueue.main.async {
                            withAnimation(.easeOut(duration: 0.10)) {
                                proxy.scrollTo("LIVE_BOTTOM_ANCHOR", anchor: .bottom)
                            }
                        }
                    }
                }
                .onChange(of: vm.autoFollowLive) { follow in
                    if follow {
                        withAnimation(.easeOut(duration: 0.14)) {
                            proxy.scrollTo("LIVE_BOTTOM_ANCHOR", anchor: .bottom)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            } // end else (card scroll mode)

            if vm.isExpanded && (!vm.isClickThrough || hover.isTempUnlockedByOption) {
                HStack(spacing: 12) {
                    Button("导出 SRT") { vm.exportSubtitlesWithPanel(format: .srt) }
                        .buttonStyle(.bordered)
                    Button("导出 MD") { vm.exportSubtitlesWithPanel(format: .markdown) }
                        .buttonStyle(.bordered)
                    Button("导出录音 WAV") { vm.exportRecordingWithPanel() }
                        .buttonStyle(.bordered)
                    Spacer()
                    Text("拖拽边角可调宽高")
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.45))
                }
                .font(.system(size: 11))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.05))
            }
            } // end VStack

            // Interactive top-right mini pill while locked: remains clickable even when the
            // subtitle body underneath is 100% mouse click-through!
            if vm.isClickThrough && !hover.isTempUnlockedByOption {
                HStack(spacing: 6) {
                    Button(action: { vm.setClickThrough(false) }) {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9.5))
                            Text("解锁")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundColor(.cyan)
                    }
                    .buttonStyle(.plain)
                    .help("点击解除穿透锁定（或按住 Option ⌥ 临时操作整个悬浮窗）")

                    Divider()
                        .frame(height: 10)
                        .background(Color.white.opacity(0.25))

                    Button(action: { vm.showMainWindow(tab: .settings) }) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help("打开主界面与模型配置")
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color(red: 0.08, green: 0.10, blue: 0.14).opacity(0.88))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.cyan.opacity(0.5), lineWidth: 0.9)
                )
                .padding(.top, 6)
                .padding(.trailing, 10)
                .opacity(isTransparentCinema ? 0.42 : 0.95)
            }
        }
        .frame(minWidth: 620, maxWidth: .infinity, minHeight: 96, maxHeight: .infinity)
        .background(
            Group {
                if isTransparentCinema {
                    // Use 0.2% alpha when unlocked so macOS WindowServer still delivers mouse
                    // move/drag events across the whole overlay while staying visually 100% clear!
                    Color.black.opacity(vm.isClickThrough ? 0.0 : 0.002)
                } else if vm.isImmersiveMode {
                    Color.black.opacity(0.46)
                } else {
                    ZStack {
                        Color.clear.background(.ultraThinMaterial)
                        Color(red: 0.07, green: 0.08, blue: 0.11).opacity(vm.overlayOpacity)
                    }
                }
            }
        )
        .cornerRadius(18)
        .overlay(
            ZStack(alignment: .bottomTrailing) {
                if !isTransparentCinema {
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(vm.isClickThrough ? Color.cyan.opacity(0.55) : Color.white.opacity(0.16), lineWidth: 1)
                }
                if hover.isOverlayHovered {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.35))
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
        )
        .preferredColorScheme(.dark)
    }
}

/// Custom NSHostingView that accepts first mouse clicks even when the window is inactive,
/// eliminating macOS's "click once to focus, click again to toggle" double-click friction!
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// ============================================================================
// AppDelegate: Main Dashboard NSWindow + Floating NSPanel + Menu Bar
// ============================================================================

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var mainWindow: NSWindow!
    private var panel: NSPanel!
    private var statusItem: NSStatusItem!
    private let vm = BabelViewModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        // 1) Main Dashboard Window (History, Audio Playback, Settings)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1060, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.minSize = NSSize(width: 960, height: 620)
        win.title = "BabelFloat — 实时双语字幕"
        win.appearance = NSAppearance(named: .darkAqua)
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = FirstMouseHostingView(rootView: MainDashboardView(vm: vm))
        win.makeKeyAndOrderFront(nil)
        self.mainWindow = win
        self.vm.mainWindow = win

        // 2) OPPO-style Floating Subtitle Overlay NSPanel
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 720
        let height: CGFloat = vm.suggestedPanelHeight()
        let rect = NSRect(
            x: screen.midX - width / 2,
            y: screen.minY + 60,
            width: width,
            height: height
        )

        let p = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        p.minSize = NSSize(width: 620, height: 96)
        p.maxSize = NSSize(width: 1400, height: 800)
        p.appearance = NSAppearance(named: .darkAqua)
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = !vm.isImmersiveMode
        p.isMovableByWindowBackground = true
        p.contentView = FirstMouseHostingView(
            rootView: OppoFloatingSubtitleView(
                vm: vm,
                transcript: vm.transcriptStore,
                hover: vm.hoverStore
            )
        )
        p.orderFrontRegardless()
        self.panel = p
        self.vm.panel = p
        self.vm.startPanelInteractionMonitor()

        setupMenuBar()
        NSApp.activate(ignoringOtherApps: true)

        if let dumpDir = ProcessInfo.processInfo.environment["BABELFLOAT_DUMP_SCREENSHOTS_DIR"], !dumpDir.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.runVisualAuditDump(to: dumpDir)
            }
        }
    }

    private func saveWindowSnapshot(_ window: NSWindow, to path: String) {
        guard let view = window.contentView else { return }
        window.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard bounds.width > 10, bounds.height > 10,
              let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }

    private func runVisualAuditDump(to dir: String) {
        let origActive = vm.activeProviderId
        let origEditing = vm.editingProviderId
        let origLines = vm.subtitleContextLines
        let origImmersive = vm.isImmersiveMode
        let origSegments = vm.transcriptStore.segments

        let sampleSegs: [LiveSubtitle] = [
            LiveSubtitle(
                id: 1,
                source: "system",
                startMs: 1200,
                endMs: 4100,
                detectedLang: "en",
                sourceText: "Before 2070 BC, the Yellow River flooded every summer and reshaped the plains.",
                translatedText: "公元前 2070 年之前，黄河每年夏天都会泛滥并重塑平原地貌。",
                isDraft: false,
                prevSourceText: nil,
                prevTranslatedText: nil,
                revisionCount: 0,
                revisionKind: "none"
            ),
            LiveSubtitle(
                id: 2,
                source: "system",
                startMs: 4300,
                endMs: 7600,
                detectedLang: "en",
                sourceText: "So when engineers designed the irrigation channels, they built layered levees along both banks.",
                translatedText: "因此当工程师设计灌溉渠道时，他们在两岸修建了多层堤防。",
                isDraft: false,
                prevSourceText: nil,
                prevTranslatedText: nil,
                revisionCount: 0,
                revisionKind: "none"
            ),
            LiveSubtitle(
                id: 3,
                source: "system",
                startMs: 7800,
                endMs: 10200,
                detectedLang: "en",
                sourceText: "And if you look at today's benchmark, latency dropped by more than half.",
                translatedText: "如果你看今天的实测数据，延迟已经降低了一半以上。",
                isDraft: true,
                prevSourceText: nil,
                prevTranslatedText: nil,
                revisionCount: 0,
                revisionKind: "none"
            ),
        ]

        let steps: [(String, () -> Void, Bool)] = [
            ("01_float_2lines_context.png", {
                self.vm.isImmersiveMode = true
                self.vm.autoFollowLive = true
                self.vm.transcriptStore.segments = sampleSegs
                self.vm.subtitleContextLines = 2
                self.vm.hoverStore.isOverlayHovered = true
            }, true),
            ("02_float_3lines_context.png", {
                self.vm.isImmersiveMode = true
                self.vm.autoFollowLive = true
                self.vm.transcriptStore.segments = sampleSegs
                self.vm.subtitleContextLines = 3
                self.vm.hoverStore.isOverlayHovered = true
            }, true),
            ("02b_float_toolbar_2lines.png", {
                self.vm.isImmersiveMode = false
                self.vm.autoFollowLive = true
                self.vm.transcriptStore.segments = sampleSegs
                self.vm.subtitleContextLines = 2
                self.vm.hoverStore.isOverlayHovered = true
            }, true),
            ("03_settings_overlay_lines.png", {
                self.vm.subtitleContextLines = 2
                self.vm.selectedTab = .settings
                self.vm.selectedSettingsSubTab = .overlay
            }, false),
            ("04_settings_hotwords.png", {
                self.vm.selectedTab = .settings
                self.vm.selectedSettingsSubTab = .hotwords
            }, false),
            ("05_live_main.png", {
                self.vm.transcriptStore.segments = origSegments
                self.vm.selectedTab = .live
            }, false),
        ]

        func runStep(_ idx: Int) {
            guard idx < steps.count else {
                self.vm.transcriptStore.segments = origSegments
                self.vm.isImmersiveMode = origImmersive
                self.vm.subtitleContextLines = origLines
                self.vm.activeProviderId = origActive
                self.vm.editingProviderId = origEditing
                NSApp.terminate(nil)
                return
            }
            let (filename, action, isFloat) = steps[idx]
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                let targetWin: NSWindow = isFloat ? self.panel : self.mainWindow
                self.saveWindowSnapshot(targetWin, to: "\(dir)/\(filename)")
                runStep(idx + 1)
            }
        }
        runStep(0)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        vm.showMainWindow()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard vm.isRunning else { return .terminateNow }
        var replied = false
        vm.stop {
            guard !replied else { return }
            replied = true
            sender.reply(toApplicationShouldTerminate: true)
        }
        // Bound Cmd+Q / Dock quit to <= 350ms so an in-flight network request never hangs exit!
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard !replied else { return }
            replied = true
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            let img = NSImage(systemSymbolName: "captions.bubble.fill", accessibilityDescription: "BabelFloat")
            img?.isTemplate = true
            btn.image = img
        }
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "打开主界面（历史与配置）", action: #selector(openDashboard), keyEquivalent: "1"))
        menu.addItem(NSMenuItem(title: "显示 / 置顶悬浮字幕窗", action: #selector(showPanel), keyEquivalent: "2"))
        menu.addItem(NSMenuItem(title: "解锁鼠标穿透", action: #selector(unlockClickThrough), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "导出 SRT 字幕...", action: #selector(menuExportSrt), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "导出 WAV 录音...", action: #selector(menuExportWav), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "打开性能与诊断日志...", action: #selector(menuOpenLog), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "重启 BabelFloat", action: #selector(restartApp), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: "退出 BabelFloat", action: #selector(quitApp), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    @objc private func openDashboard() { vm.showMainWindow() }
    @objc private func showPanel() {
        if vm.isMinimizedPill { vm.toggleMinimizedPill() }
        vm.setOverlayVisible(true)
    }
    @objc private func unlockClickThrough() {
        vm.setClickThrough(false)
    }
    @objc private func menuExportSrt() { vm.exportSubtitlesWithPanel(format: .srt) }
    @objc private func menuExportWav() { vm.exportRecordingWithPanel() }
    @objc private func menuOpenLog() { vm.openDiagnosticLog() }
    @objc private func restartApp() { vm.restartApp() }
    @objc private func quitApp() { vm.quitApp() }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
