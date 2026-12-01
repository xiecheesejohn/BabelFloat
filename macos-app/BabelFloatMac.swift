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
final class SystemAudioCapturer: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var resamplePos: Double = 0.0
    private var lastMonoSample: Float = 0.0
    private var loggedFormat = false
    private let stateLock = NSLock()
    private var isStopping = false
    var onStreamStopped: ((Error) -> Void)?

    private func setStopping(_ value: Bool) {
        stateLock.withLock { isStopping = value }
    }

    private func setActiveStream(_ sc: SCStream?) {
        stateLock.withLock { stream = sc }
    }

    private func detachStreamForStop() -> SCStream? {
        stateLock.withLock {
            isStopping = true
            let sc = stream
            stream = nil
            return sc
        }
    }

    func start() async throws {
        await stop()
        setStopping(false)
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

        let sc = SCStream(filter: filter, configuration: cfg, delegate: self)
        try sc.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "com.babelfloat.sckit.audio"))
        try await sc.startCapture()
        setActiveStream(sc)
    }

    func stop() async {
        if let sc = detachStreamForStop() {
            try? await sc.stopCapture()
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let shouldNotify = stateLock.withLock {
            let notify = !isStopping && (self.stream === stream)
            if self.stream === stream {
                self.stream = nil
            }
            return notify
        }
        guard shouldNotify else { return }
        NSLog("BabelFloat SCKit stream stopped unexpectedly: %@", error.localizedDescription)
        onStreamStopped?(error)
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

enum AppUILanguage: String, CaseIterable, Identifiable {
    case zh = "zh"
    case en = "en"

    var id: String { rawValue }
    var shortLabel: String { self == .zh ? "中文" : "EN" }
    var displayName: String { self == .zh ? "简体中文" : "English" }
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

    var sourceBadge: String { sourceBadge(isEn: false) }
    func sourceBadge(isEn: Bool) -> String {
        if isEn {
            return source == "microphone" ? "Me" : "Sys"
        }
        return source == "microphone" ? "我" : "系统"
    }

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

    func revisionShortBadge(isEn: Bool) -> String {
        if isEn {
            if isManualRevised {
                return revisionCount > 1 ? "Edited ×\(revisionCount)" : "Edited"
            }
            return revisionCount > 1 ? "Refined ×\(revisionCount)" : "Refined"
        }
        if isManualRevised {
            return revisionCount > 1 ? "已修改 ×\(revisionCount)" : "已修改"
        }
        return revisionCount > 1 ? "回溯修正 ×\(revisionCount)" : "回溯修正"
    }

    func revisionBadgeText(isEn: Bool) -> String {
        let scope: String
        if isEn {
            if hasSourceRevision && hasTranslationRevision {
                scope = "Src+Trans"
            } else if hasSourceRevision {
                scope = "Source"
            } else if hasTranslationRevision {
                scope = "Trans"
            } else {
                scope = ""
            }
            let suffix = scope.isEmpty ? "" : " · \(scope)"
            let times = revisionCount > 1 ? " ×\(revisionCount)" : ""
            return isManualRevised ? "Edited\(suffix)\(times)" : "Refined\(suffix)\(times)"
        }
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

    func captureModeLabel(isEn: Bool) -> String {
        if isEn {
            switch captureMode {
            case "system_only": return "System Only"
            case "microphone_only": return "Mic Only"
            default: return "System + Mic"
            }
        }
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
    func label(isEn: Bool) -> String {
        if isEn {
            switch self {
            case .systemAndMic: return "Sys+Mic"
            case .systemOnly: return "System"
            case .micOnly: return "Mic"
            }
        }
        switch self {
        case .systemAndMic: return "系统 + 麦"
        case .systemOnly: return "仅系统"
        case .micOnly: return "仅麦克风"
        }
    }
    func fullLabel(isEn: Bool) -> String {
        if isEn {
            switch self {
            case .systemAndMic: return "System + Microphone"
            case .systemOnly: return "System Audio Only"
            case .micOnly: return "Microphone Only"
            }
        }
        switch self {
        case .systemAndMic: return "系统声音 + 麦克风同时采集"
        case .systemOnly: return "仅采集系统声音"
        case .micOnly: return "仅采集麦克风"
        }
    }
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case live = "live"
    case history = "history"
    case settings = "settings"

    var id: String { rawValue }
    func title(isEn: Bool) -> String {
        switch self {
        case .live: return isEn ? "Live Subtitles" : "实时字幕"
        case .history: return isEn ? "History" : "历史记录"
        case .settings: return isEn ? "Models & Settings" : "模型与配置"
        }
    }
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
    func label(isEn: Bool) -> String {
        switch self {
        case .srt: return "SRT (.srt)"
        case .vtt: return "WebVTT (.vtt)"
        case .markdown: return "Markdown (.md)"
        case .txt: return isEn ? "Plain Text (.txt)" : "纯文本 (.txt)"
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
    func label(isEn: Bool) -> String {
        if isEn {
            switch self {
            case .bilingualTranslatedFirst: return "Bilingual (Trans. top)"
            case .bilingualSourceFirst: return "Bilingual (Orig. top)"
            case .translatedOnly: return "Translation Only"
            case .sourceOnly: return "Original Only"
            }
        }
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
    let hasMetal: Bool
    let ramGB: Int
    let cpuCores: Int
    let tierTitleZh: String
    let tierTitleEn: String
    let recommendedAsr: String // "whisper_turbo" | "whisper_small" | "sensevoice"
    let recommendedMtFile: String
    let recommendationReasonZh: String
    let recommendationReasonEn: String

    func gpuLabel(isEn: Bool) -> String {
        if hasMetal { return gpuName }
        return isEn ? "CPU Mode" : "CPU 模式"
    }

    func tierTitle(isEn: Bool) -> String { isEn ? tierTitleEn : tierTitleZh }
    func recommendationReason(isEn: Bool) -> String { isEn ? recommendationReasonEn : recommendationReasonZh }

    static func detect() -> HardwareProfile {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var brand = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &brand, &size, nil, 0)
        let chip = String(cString: brand).trimmingCharacters(in: .whitespacesAndNewlines)
        let chipLabel = chip.isEmpty ? "Apple Silicon" : chip

        let metalDev = MTLCreateSystemDefaultDevice()
        let gpu = metalDev?.name ?? "CPU"
        let ramGB = max(1, Int(round(Double(ProcessInfo.processInfo.physicalMemory) / (1024 * 1024 * 1024))))
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let hasMetal = metalDev != nil

        if ramGB >= 24 && hasMetal {
            return HardwareProfile(
                chipName: chipLabel,
                gpuName: gpu,
                hasMetal: hasMetal,
                ramGB: ramGB,
                cpuCores: cores,
                tierTitleZh: "旗舰高配档（24GB+ Metal）",
                tierTitleEn: "Flagship Tier (24GB+ Metal)",
                recommendedAsr: "whisper_turbo",
                recommendedMtFile: "HY-MT1.5-1.8B-Q4_K_M.gguf",
                recommendationReasonZh: "内存与 Metal 算力充裕，推荐 Whisper Large-v3-Turbo（中文自动融合 SenseVoice ITN 数字增强）+ 腾讯 HY-MT1.5",
                recommendationReasonEn: "Ample memory & Metal GPU: Whisper Large-v3-Turbo (with SenseVoice ITN) + Tencent HY-MT1.5 recommended."
            )
        } else if ramGB >= 12 && hasMetal {
            return HardwareProfile(
                chipName: chipLabel,
                gpuName: gpu,
                hasMetal: hasMetal,
                ramGB: ramGB,
                cpuCores: cores,
                tierTitleZh: "均衡实时档（16GB Metal）",
                tierTitleEn: "Balanced Realtime Tier (16GB Metal)",
                recommendedAsr: "whisper_small",
                recommendedMtFile: "HY-MT1.5-1.8B-Q4_K_M.gguf",
                recommendationReasonZh: "最适合 M1/16GB 实时追剧与直播：英文 Whisper Small Metal + 中文 SenseVoice ITN 数字增强，兼顾极速实时与精准数字识别",
                recommendationReasonEn: "Best for 16GB real-time streams & videos: Whisper Small Metal + SenseVoice ITN balances speed and accuracy."
            )
        } else {
            return HardwareProfile(
                chipName: chipLabel,
                gpuName: gpu,
                hasMetal: hasMetal,
                ramGB: ramGB,
                cpuCores: cores,
                tierTitleZh: "极速轻量档（8GB / 低功耗）",
                tierTitleEn: "Lightweight Tier (8GB / Low Power)",
                recommendedAsr: "sensevoice",
                recommendedMtFile: "HY-MT1.5-1.8B-Q4_K_M.gguf",
                recommendationReasonZh: "内存偏紧，推荐 SenseVoice-Small (228 MB) 极速识别 + 腾讯 HY-MT1.5-1.8B，兼顾低占用与流畅度",
                recommendationReasonEn: "Compact memory footprint: SenseVoice-Small (228 MB) + Tencent HY-MT1.5-1.8B recommended."
            )
        }
    }
}

struct MtModelOption: Identifiable {
    let id: String // filename in models/translator/
    let titleZh: String
    let titleEn: String
    let descZh: String
    let descEn: String
    let sizeHint: String
    let downloadUrl: String

    func title(isEn: Bool) -> String { isEn ? titleEn : titleZh }
    func desc(isEn: Bool) -> String { isEn ? descEn : descZh }

    static let catalog: [MtModelOption] = [
        .init(
            id: "HY-MT1.5-1.8B-Q4_K_M.gguf",
            titleZh: "腾讯 HY-MT1.5-1.8B (Q4_K_M)",
            titleEn: "Tencent HY-MT1.5-1.8B (Q4_K_M)",
            descZh: "均衡首选 · 专为翻译微调，中英日韩流畅且极快",
            descEn: "Balanced pick · Translation-tuned, fast & natural across ZH/EN/JA/KO",
            sizeHint: "1.1 GB",
            downloadUrl: "https://hf-mirror.com/tencent/HY-MT1.5-1.8B-GGUF/resolve/main/HY-MT1.5-1.8B-Q4_K_M.gguf"
        ),
        .init(
            id: "HY-MT1.5-1.8B-Q8_0.gguf",
            titleZh: "腾讯 HY-MT1.5-1.8B (Q8_0 无损量化)",
            titleEn: "Tencent HY-MT1.5-1.8B (Q8_0)",
            descZh: "更高精度量化版本，适合 16GB+ 追求细节还原",
            descEn: "Higher-precision quantization for 16GB+ devices seeking finer nuance",
            sizeHint: "1.9 GB",
            downloadUrl: "https://hf-mirror.com/tencent/HY-MT1.5-1.8B-GGUF/resolve/main/HY-MT1.5-1.8B-Q8_0.gguf"
        ),
        .init(
            id: "HY-MT1.5-7B-Q4_K_M.gguf",
            titleZh: "腾讯 HY-MT1.5-7B (Q4_K_M 旗舰版)",
            titleEn: "Tencent HY-MT1.5-7B (Q4_K_M Flagship)",
            descZh: "旗舰级译文文采，推荐 24GB+ 内存 Apple Silicon",
            descEn: "Flagship translation fluency · Recommended for 24GB+ Apple Silicon",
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

    func missingReason(isEn: Bool) -> String? {
        if !hasValidBaseUrl {
            return isEn ? "Enter a valid Base URL (e.g. https://api.xxx.com/v1)" : "请填写完整的 Base URL（如 https://api.xxx.com/v1）"
        }
        if apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocalHostEndpoint {
            return isEn ? "Enter API Key (optional for localhost)" : "请先填写 API Key（本地 localhost 可留空）"
        }
        if !useAsr && !useMt {
            return isEn ? "Enable at least ASR or MT" : "请至少开启识别(ASR)或翻译(MT)其中一项"
        }
        if useMt && mtModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return isEn ? "Enter Translation (MT) Model ID" : "请填写翻译模型 ID"
        }
        if useAsr && asrModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return isEn ? "Enter Speech Recognition (ASR) Model ID" : "请填写语音识别模型 ID"
        }
        return nil
    }
}

struct CustomProviderTemplate: Identifiable {
    let id: String
    let titleZh: String
    let titleEn: String
    let subtitleZh: String
    let subtitleEn: String
    let nameZh: String
    let nameEn: String
    let baseUrl: String
    let useAsr: Bool
    let asrModel: String
    let useMt: Bool
    let mtModel: String

    func title(isEn: Bool) -> String { isEn ? titleEn : titleZh }
    func subtitle(isEn: Bool) -> String { isEn ? subtitleEn : subtitleZh }
    func defaultName(isEn: Bool) -> String { isEn ? nameEn : nameZh }

    static let all: [CustomProviderTemplate] = [
        .init(
            id: "deepseek",
            titleZh: "DeepSeek",
            titleEn: "DeepSeek",
            subtitleZh: "deepseek-chat 翻译 + 本地识别",
            subtitleEn: "deepseek-chat MT + Local ASR",
            nameZh: "DeepSeek 官方",
            nameEn: "DeepSeek API",
            baseUrl: "https://api.deepseek.com/v1",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: "deepseek-chat"
        ),
        .init(
            id: "openai",
            titleZh: "OpenAI / 中转",
            titleEn: "OpenAI / Proxy",
            subtitleZh: "whisper-1 + gpt-4o-mini",
            subtitleEn: "whisper-1 + gpt-4o-mini",
            nameZh: "OpenAI 兼容接口",
            nameEn: "OpenAI Compatible",
            baseUrl: "https://api.openai.com/v1",
            useAsr: true,
            asrModel: "whisper-1",
            useMt: true,
            mtModel: "gpt-4o-mini"
        ),
        .init(
            id: "ollama",
            titleZh: "本地 Ollama",
            titleEn: "Local Ollama",
            subtitleZh: "无需 Key · 本机大模型翻译",
            subtitleEn: "No API Key · Local LLM translation",
            nameZh: "本地 Ollama",
            nameEn: "Local Ollama",
            baseUrl: "http://localhost:11434/v1",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: "qwen2.5:7b"
        ),
        .init(
            id: "dashscope",
            titleZh: "阿里云百炼",
            titleEn: "Alibaba DashScope",
            subtitleZh: "qwen-turbo 极速翻译",
            subtitleEn: "qwen-turbo fast translation",
            nameZh: "阿里云百炼",
            nameEn: "Alibaba DashScope",
            baseUrl: "https://dashscope.aliyuncs.com/compatible-mode/v1",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: "qwen-turbo"
        ),
        .init(
            id: "openrouter",
            titleZh: "OpenRouter",
            titleEn: "OpenRouter",
            subtitleZh: "聚合多模型统一接入",
            subtitleEn: "Unified gateway for 100+ LLMs",
            nameZh: "OpenRouter",
            nameEn: "OpenRouter",
            baseUrl: "https://openrouter.ai/api/v1",
            useAsr: false,
            asrModel: "",
            useMt: true,
            mtModel: "google/gemini-2.0-flash-001"
        ),
        .init(
            id: "blank",
            titleZh: "空白自定义",
            titleEn: "Custom Blank",
            subtitleZh: "自由填写任意兼容接口",
            subtitleEn: "Any OpenAI-compatible endpoint",
            nameZh: "我的自定义模型",
            nameEn: "My Custom Provider",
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
    func shortLabel(isEn: Bool) -> String {
        switch self {
        case .local: return isEn ? "Local" : "纯本地"
        case .siliconflow: return isEn ? "SiliconFlow" : "硅基流动"
        case .groq: return "Groq"
        }
    }
    func fullLabel(isEn: Bool) -> String {
        switch self {
        case .local: return isEn ? "Offline Local Models" : "线下本地模型"
        case .siliconflow: return isEn ? "Cloud API · SiliconFlow" : "线上 API · 硅基流动"
        case .groq: return isEn ? "Cloud API · Groq" : "线上 API · Groq"
        }
    }
    func subtitle(isEn: Bool) -> String {
        switch self {
        case .local: return isEn ? "100% Offline · Apple Metal" : "完全离线 · Apple Metal"
        case .siliconflow: return isEn ? "Fast CN Direct · Free Tier" : "国内直连 · 免费极速"
        case .groq: return isEn ? "LPU Speed · Whisper v3" : "LPU 极速 · Whisper v3"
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
    let titleZh: String
    let titleEn: String
    let badgeZh: String
    let badgeEn: String
    let descZh: String
    let descEn: String

    func title(isEn: Bool) -> String { isEn ? titleEn : titleZh }
    func badge(isEn: Bool) -> String { isEn ? badgeEn : badgeZh }
    func desc(isEn: Bool) -> String { isEn ? descEn : descZh }

    static let asrPresets: [SiliconFlowModelPreset] = [
        .init(
            id: "FunAudioLLM/SenseVoiceSmall",
            titleZh: "SenseVoice-Small (云端)",
            titleEn: "SenseVoice-Small (Cloud)",
            badgeZh: "免费推荐",
            badgeEn: "Free Pick",
            descZh: "极速多语种（中英日韩粤），低延迟高准确度",
            descEn: "Ultra-fast multilingual (ZH/EN/JA/KO/YUE), low latency"
        ),
        .init(
            id: "TeleAI/TeleSpeechASR",
            titleZh: "TeleSpeechASR (星辰语音)",
            titleEn: "TeleSpeechASR",
            badgeZh: "中文增强",
            badgeEn: "ZH Boost",
            descZh: "中文普通话与方言/混说表现优秀",
            descEn: "Strong on Mandarin, dialects, and code-switching"
        ),
    ]

    static let mtPresets: [SiliconFlowModelPreset] = [
        .init(
            id: "Qwen/Qwen2.5-7B-Instruct",
            titleZh: "通义千问 Qwen2.5-7B",
            titleEn: "Qwen2.5-7B Instruct",
            badgeZh: "极速首选 ~0.4s",
            badgeEn: "Fastest ~0.4s",
            descZh: "实测首字 ~350ms、零提示词泄漏 · 强上下文消歧与双向语义回溯",
            descEn: "~350ms TTFT, zero prompt leak · Strong context & lookback"
        ),
        .init(
            id: "THUDM/GLM-4-9B-0414",
            titleZh: "智谱 GLM-4-9B",
            titleEn: "GLM-4-9B",
            badgeZh: "极速备选 ~0.7s",
            badgeEn: "Fast Alt ~0.7s",
            descZh: "9B 参数，响应稳定、中英文语感自然流畅",
            descEn: "9B model with stable latency and natural bilingual phrasing"
        ),
        .init(
            id: "tencent/Hunyuan-MT-7B",
            titleZh: "腾讯混元 Hunyuan-MT-7B",
            titleEn: "Tencent Hunyuan-MT-7B",
            badgeZh: "单句直译 ~0.9s",
            badgeEn: "Direct MT ~0.9s",
            descZh: "33 语种专用翻译模型（已优化为单句模式，避免串句）",
            descEn: "33-language dedicated translation model (single-clause tuned)"
        ),
        .init(
            id: "Qwen/Qwen3-8B",
            titleZh: "通义千问 Qwen3-8B",
            titleEn: "Qwen3-8B",
            badgeZh: "免费",
            badgeEn: "Free",
            descZh: "新一代 8B 指令模型，口语与科技翻译细腻（响应略慢于 Qwen2.5）",
            descEn: "Next-gen 8B instruct model with nuanced colloquial & tech MT"
        ),
    ]

    static let groqAsrPresets: [SiliconFlowModelPreset] = [
        .init(
            id: "whisper-large-v3-turbo",
            titleZh: "Whisper Large-v3-Turbo",
            titleEn: "Whisper Large-v3-Turbo",
            badgeZh: "极速推荐",
            badgeEn: "Fast Pick",
            descZh: "216x 实时 LPU 加速 · 原生支持热词与跨句上下文",
            descEn: "216x realtime LPU · Native hotwords & cross-sentence prompt"
        ),
        .init(
            id: "whisper-large-v3",
            titleZh: "Whisper Large-v3 (满血)",
            titleEn: "Whisper Large-v3 (Full)",
            badgeZh: "最高精度",
            badgeEn: "Max Accuracy",
            descZh: "99 语种最高识别精度，适合专业演讲与复杂口音",
            descEn: "Top accuracy across 99 languages for talks & tough accents"
        ),
    ]

    static let groqMtPresets: [SiliconFlowModelPreset] = [
        .init(
            id: "qwen/qwen3-32b",
            titleZh: "Qwen3-32B (LPU 极速)",
            titleEn: "Qwen3-32B (LPU Fast)",
            badgeZh: "中英首选",
            badgeEn: "ZH/EN Pick",
            descZh: "32B 强中英理解与语义消歧 · 已自动关闭思考标签",
            descEn: "32B strong disambiguation · Thinking tags auto-disabled"
        ),
        .init(
            id: "llama-3.3-70b-versatile",
            titleZh: "Llama 3.3 70B Versatile",
            titleEn: "Llama 3.3 70B Versatile",
            badgeZh: "70B 旗舰",
            badgeEn: "70B Flagship",
            descZh: "70B 参数旗舰级上下文语义回溯纠错与地道表达",
            descEn: "70B flagship context lookback refinement & idiomatic output"
        ),
        .init(
            id: "llama-3.1-8b-instant",
            titleZh: "Llama 3.1 8B Instant",
            titleEn: "Llama 3.1 8B Instant",
            badgeZh: "超高额度",
            badgeEn: "High Quota",
            descZh: "千字/秒超低延迟，免费额度极其充裕",
            descEn: "1000+ tok/s ultra-low latency with generous free quota"
        ),
    ]
}

struct HotwordPresetItem: Identifiable {
    let id: String
    let titleZh: String
    let titleEn: String
    let badgeZh: String?
    let badgeEn: String?
    let sampleZh: String
    let sampleEn: String

    func title(isEn: Bool) -> String { isEn ? titleEn : titleZh }
    func badge(isEn: Bool) -> String? { isEn ? badgeEn : badgeZh }
    func sample(isEn: Bool) -> String { isEn ? sampleEn : sampleZh }

    static let all: [HotwordPresetItem] = [
        .init(
            id: "livestream_memes",
            titleZh: "直播热梗与弹幕黑话",
            titleEn: "Livestream Memes & Chat Slang",
            badgeZh: "识别+梗翻",
            badgeEn: "ASR + Slang",
            sampleZh: "Chat(水友), Cooked(寄了), Skill issue(纯属菜), Clutch, Copium, Cheese(逃课), 破防, 红温, 下饭, 切片",
            sampleEn: "Chat, Cooked, Skill issue, Clutch, Copium, Cheese, Pog, KEKW, 破防, 红温, 下饭, 切片"
        ),
        .init(
            id: "cs2",
            titleZh: "CS2 电竞·选手与点位",
            titleEn: "CS2 Esports, Pros & Callouts",
            badgeZh: "识别+选手/点位",
            badgeEn: "ASR + CS2",
            sampleZh: "s1mple(森破), ZywOo(载物), donk, m0NESY(小孩), JamYoung(小鞠), z4kr(三叶), Mirage/Inferno, 香蕉道, 连接, VIP, 跳台, 甜甜圈, K1, 大狙",
            sampleEn: "s1mple, ZywOo, donk, m0NESY, JamYoung, z4kr, TYLOO, Mirage, Inferno, Banana, Connector, Jungle, Pit, Coffins, Donut, Secret, AWP"
        ),
        .init(
            id: "gaming",
            titleZh: "游戏与电竞",
            titleEn: "Gaming & Esports",
            badgeZh: "识别+术语",
            badgeEn: "ASR + Terms",
            sampleZh: "Boss, DPS, Nerf, Buff, Parry(弹反), Iframe(无敌帧), Underleveled, Aggro, GG, AFK, Gank, Valorant, LOL",
            sampleEn: "Boss, DPS, Nerf, Buff, Parry, Iframe, Underleveled, Aggro, GG, AFK, Gank, Valorant, LOL"
        ),
        .init(
            id: "vtuber_acg",
            titleZh: "二次元与 VTuber 直播",
            titleEn: "ACG & VTuber Streams",
            badgeZh: "识别+梗翻",
            badgeEn: "ASR + Slang",
            sampleZh: "VTuber, Hololive, SuperChat, SC, Oshi(主推), Gacha(抽卡), 上舰, 单推, 歌回, 熟肉, 烤肉, 欧皇, 非酋",
            sampleEn: "VTuber, Hololive, SuperChat, SC, Oshi, Gacha, 歌回, 熟肉, 烤肉, 单推, 上舰"
        ),
        .init(
            id: "geo_resources",
            titleZh: "地理与自然资源",
            titleEn: "Geography & Natural Resources",
            badgeZh: "识别+术语",
            badgeEn: "ASR + Terms",
            sampleZh: "GIS, LiDAR, DEM, NDVI, GNSS, RTK, 遥感, 坐标参考系, 土地利用, 生态红线, 喀斯特, 含水层, 稀土, 碳汇",
            sampleEn: "GIS, LiDAR, DEM, NDVI, GNSS, RTK, Remote Sensing, CRS, Karst, Aquifer, Rare Earth, Carbon Sink"
        ),
        .init(
            id: "world_places",
            titleZh: "世界各国与知名地名",
            titleEn: "World Countries & Places",
            badgeZh: "识别+地名",
            badgeEn: "ASR + Places",
            sampleZh: "Aomori(青森), Hokkaido(北海道), Edinburgh(爱丁堡), Reykjavik(雷克雅未克), Zurich, Patagonia, 苏伊士运河, 马六甲海峡",
            sampleEn: "Aomori, Hokkaido, Edinburgh, Reykjavik, Zurich, Patagonia, Suez Canal, Strait of Malacca"
        ),
        .init(
            id: "internet",
            titleZh: "互联网与直播平台",
            titleEn: "Streaming & Web Platforms",
            badgeZh: nil,
            badgeEn: nil,
            sampleZh: "Twitch, Discord, TeamSpeak, YouTube, Bilibili, OBS, 推流, 弹幕, 直播间, UP主",
            sampleEn: "Twitch, Discord, TeamSpeak, YouTube, Bilibili, OBS, Livestream, Danmaku"
        ),
        .init(
            id: "it",
            titleZh: "IT 与软件开发",
            titleEn: "IT & Software Engineering",
            badgeZh: nil,
            badgeEn: nil,
            sampleZh: "GitHub, Docker, Kubernetes, Rust, Python, Flutter, API, SDK, SQLite, Debug",
            sampleEn: "GitHub, Docker, Kubernetes, Rust, Python, Flutter, API, SDK, SQLite, Debug"
        ),
        .init(
            id: "ai",
            titleZh: "AI 与大模型",
            titleEn: "AI & Large Language Models",
            badgeZh: "识别+纠错/术语",
            badgeEn: "ASR + AI",
            sampleZh: "Gemini, DeepSeek, Claude, OpenAI, Anthropic, ChatGPT, 幻方量化, Antigravity, MoE, TPU, RAG, 算力",
            sampleEn: "Gemini, DeepSeek, Claude, OpenAI, Anthropic, ChatGPT, High-Flyer Quant, Antigravity, MoE, TPU, RAG"
        ),
        .init(
            id: "finance",
            titleZh: "金融与投资",
            titleEn: "Finance & Investing",
            badgeZh: "识别+纠错",
            badgeEn: "ASR + Fix",
            sampleZh: "IPO, ETF, 幻方量化, 量化, 对冲, 私募, PE, ROE, CPI, Fed, Nasdaq, 美联储, 期权",
            sampleEn: "IPO, ETF, High-Flyer Quant, Quantitative, Hedge Fund, PE, ROE, CPI, Fed, Nasdaq, Options"
        ),
        .init(
            id: "pro",
            titleZh: "商业与专业术语",
            titleEn: "Business & Professional Terms",
            badgeZh: nil,
            badgeEn: nil,
            sampleZh: "KPI, OKR, ROI, SaaS, NDA, GDPR, Benchmark, SOTA, 临床, 病理",
            sampleEn: "KPI, OKR, ROI, SaaS, NDA, GDPR, Benchmark, SOTA, Clinical, Pathology"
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
    @Published var copyToast: String? = nil
    private var toastSeq: Int = 0

    func showCopyToast(_ text: String) {
        toastSeq &+= 1
        let seq = toastSeq
        copyToast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self, self.toastSeq == seq else { return }
            self.copyToast = nil
        }
    }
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
    case engine = "engine"
    case hotwords = "hotwords"
    case overlay = "overlay"

    var id: String { rawValue }
    func title(isEn: Bool) -> String {
        switch self {
        case .engine: return isEn ? "Engines & Models" : "引擎与模型"
        case .hotwords: return isEn ? "Hotwords & Glossaries" : "专业热词"
        case .overlay: return isEn ? "Overlay & General" : "悬浮窗与通用"
        }
    }
    var icon: String {
        switch self {
        case .engine: return "cpu.fill"
        case .hotwords: return "text.book.closed.fill"
        case .overlay: return "macwindow"
        }
    }
}

struct AppUpdateInfo: Equatable {
    let tagName: String
    let version: String
    let releaseNotes: String
    let htmlUrl: String
    let assetName: String?
    let assetUrl: String?
    let assetSize: Int64

    var formattedSize: String {
        guard assetSize > 0 else { return "" }
        return String(format: "%.1f MB", Double(assetSize) / (1024.0 * 1024.0))
    }
}

private func compareSemver(_ a: String, _ b: String) -> Int {
    func parseCore(_ raw: String) -> [Int] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
        let parts = s.split(separator: ".")
        return (0..<3).map { idx in
            guard idx < parts.count else { return 0 }
            let digits = parts[idx].filter { $0.isNumber }
            return Int(digits) ?? 0
        }
    }
    func isPrerelease(_ raw: String) -> Bool {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        return s.contains("-")
    }
    let pa = parseCore(a)
    let pb = parseCore(b)
    for i in 0..<3 {
        if pa[i] != pb[i] { return pa[i] < pb[i] ? -1 : 1 }
    }
    let preA = isPrerelease(a)
    let preB = isPrerelease(b)
    if preA == preB { return 0 }
    return preA ? -1 : 1
}

// ============================================================================
// Shared ViewModel powering BOTH Main Dashboard Window & Floating Overlay
// ============================================================================

@MainActor
final class BabelViewModel: ObservableObject {
    @Published var appLanguage: AppUILanguage = {
        if let saved = UserDefaults.standard.string(forKey: "babelfloat.appLanguage"),
           let lang = AppUILanguage(rawValue: saved) {
            return lang
        }
        return .zh
    }() {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: "babelfloat.appLanguage")
            onUILanguageChanged?()
        }
    }
    var isEnglish: Bool { appLanguage == .en }
    func L(_ zh: String, _ en: String) -> String { isEnglish ? en : zh }
    var onUILanguageChanged: (() -> Void)?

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
    @Published var siliconFlowUseAsr: Bool = UserDefaults.standard.object(forKey: "babelfloat.sf.useAsr") as? Bool ?? false {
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
                name: L("线下本地模型", "Local Models"),
                shortPill: L("线下·本地", "Local"),
                subtitle: L("离线零出网 · Apple Metal", "100% Offline · Apple Metal"),
                icon: "desktopcomputer",
                tint: .cyan,
                isOnline: false,
                isReady: true,
                isCustom: false
            ),
            ProviderListItem(
                id: "siliconflow",
                name: L("硅基流动", "SiliconFlow"),
                shortPill: L("线上·硅基", "Cloud·SF"),
                subtitle: L("国内直连 · 免费极速", "Fast CN Direct · Free Tier"),
                icon: "cloud.bolt.fill",
                tint: .mint,
                isOnline: true,
                isReady: isProviderReady("siliconflow"),
                isCustom: false
            ),
            ProviderListItem(
                id: "groq",
                name: "Groq",
                shortPill: L("线上·Groq", "Cloud·Groq"),
                subtitle: L("LPU 极速 · Whisper v3", "LPU Speed · Whisper v3"),
                icon: "bolt.fill",
                tint: .orange,
                isOnline: true,
                isReady: isProviderReady("groq"),
                isCustom: false
            ),
        ]
        for cp in customProviders {
            let trimmedName = cp.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = trimmedName.isEmpty ? L("自定义接入", "Custom") : trimmedName
            let short = displayName.count > 6 ? String(displayName.prefix(6)) : displayName
            list.append(
                ProviderListItem(
                    id: cp.id,
                    name: displayName,
                    shortPill: cp.isLocalHostEndpoint
                        ? L("自建·\(short)", "Self·\(short)")
                        : L("线上·\(short)", "API·\(short)"),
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
                return L("请先填写硅基流动 API Key", "Enter SiliconFlow API Key first")
            }
            if !siliconFlowUseAsr && !siliconFlowUseMt {
                return L("请至少开启识别(ASR)或翻译(MT)其中一项", "Enable at least ASR or MT")
            }
            return nil
        case "groq":
            if groqApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L("请先填写 Groq API Key", "Enter Groq API Key first")
            }
            if !groqUseAsr && !groqUseMt {
                return L("请至少开启识别(ASR)或翻译(MT)其中一项", "Enable at least ASR or MT")
            }
            return nil
        default:
            return customProvider(id: id)?.missingReason(isEn: isEnglish) ?? L("未找到该自定义配置", "Custom provider not found")
        }
    }

    func providerDisplayName(_ id: String) -> String {
        allProviders.first(where: { $0.id == id })?.name ?? L("线下本地模型", "Local Models")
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
            name: template.defaultName(isEn: isEnglish),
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
        statusMessage = L(
            "已新建自定义接入「\(newCfg.name)」，填写完配置后点「启用此方案」即可使用（不影响当前运行方案）",
            "Created custom provider \"\(newCfg.name)\". Configure it below and click \"Activate\" when ready."
        )
    }

    func deleteCustomProvider(id: String) {
        customProviders.removeAll(where: { $0.id == id })
        if activeProviderId == id {
            activeProviderId = isProviderReady("siliconflow") ? "siliconflow" : "local"
        }
        if editingProviderId == id {
            editingProviderId = activeProviderId
        }
        statusMessage = L("已删除该自定义模型接入", "Deleted custom provider")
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
        default: return L("Whisper Small 混合", "Whisper Small Hybrid")
        }
    }

    /// Explicitly activates a ready provider; if not configured yet, opens its settings editor
    /// WITHOUT disturbing the currently active engine!
    func activateProvider(_ id: String, applyImmediatelyIfRunning: Bool = true) {
        if !isProviderReady(id) {
            editingProviderId = id
            selectedSettingsSubTab = .engine
            showMainWindow(tab: .settings)
            let reason = providerNotReadyReason(id) ?? L("尚未完成配置", "Not configured yet")
            statusMessage = L(
                "「\(providerDisplayName(id))」\(reason) — 已为你打开配置面板，当前运行方案不受影响",
                "\"\(providerDisplayName(id))\": \(reason) — opened settings without interrupting the active engine."
            )
            return
        }
        let changed = activeProviderId != id
        activeProviderId = id
        if isRunning && (changed || hasPendingModelChanges) && applyImmediatelyIfRunning {
            applyModelChangesNow()
        } else {
            hasPendingModelChanges = false
            statusMessage = L(
                "已启用「\(providerDisplayName(id))」：\(activeAsrShortName) + \(activeMtShortName)",
                "Activated \"\(providerDisplayName(id))\": \(activeAsrShortName) + \(activeMtShortName)"
            )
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
        let defaults = UserDefaults.standard
        if let arr = defaults.stringArray(forKey: "babelfloat.hotwordPresets") {
            var set = Set(arr)
            if !defaults.bool(forKey: "babelfloat.migrated.cs2Preset") {
                set.insert("cs2")
                defaults.set(Array(set), forKey: "babelfloat.hotwordPresets")
                defaults.set(true, forKey: "babelfloat.migrated.cs2Preset")
            }
            return set
        }
        defaults.set(true, forKey: "babelfloat.migrated.cs2Preset")
        return ["livestream_memes", "cs2", "gaming", "geo_resources", "world_places", "internet", "it", "ai"]
    }() {
        didSet {
            UserDefaults.standard.set(Array(selectedHotwordPresets), forKey: "babelfloat.hotwordPresets")
        }
    }
    @Published var customHotwords: String = {
        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: "babelfloat.customHotwords")
        if let saved, saved == "Twitch, BabelFloat, TeamSpeak" && !defaults.bool(forKey: "babelfloat.migrated.emptyCustomHotwords") {
            defaults.set("", forKey: "babelfloat.customHotwords")
            defaults.set(true, forKey: "babelfloat.migrated.emptyCustomHotwords")
            return ""
        }
        defaults.set(true, forKey: "babelfloat.migrated.emptyCustomHotwords")
        return saved ?? ""
    }() {
        didSet {
            UserDefaults.standard.set(customHotwords, forKey: "babelfloat.customHotwords")
        }
    }
    @Published var fontSize: CGFloat = 15
    @Published var overlayOpacity: Double = 0.78
    @Published var endpointSilenceMs: Double = 420
    @Published var maxSegmentMs: Double = 6000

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
    private var scRecoveryTask: Task<Void, Never>?
    private var wakeObservers: [NSObjectProtocol] = []
    private var discardedSegmentIds: Set<Int> = []
    // In-app update state (GitHub Releases)
    let appVersion: String = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.2.1"
    let appBuild: String = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "3"
    #if arch(arm64)
    let appArch: String = "arm64"
    #else
    let appArch: String = "x86_64"
    #endif
    @Published var checkingUpdate = false
    @Published var availableUpdate: AppUpdateInfo? = nil
    @Published var updateStatusMessage: String = ""
    @Published var downloadingUpdate = false
    @Published var updateDownloadProgress: Double = 0.0
    @Published var downloadedUpdatePath: String? = nil
    private var updateDownloadTask: Task<Void, Never>?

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
            statusMessage = L("未找到 libbabel_bridge.dylib", "libbabel_bridge.dylib not found")
        }

        scCapturer.onStreamStopped = { [weak self] error in
            Task { @MainActor in
                self?.scheduleSystemAudioRecovery(reason: "SCStream stopped: \(error.localizedDescription)")
            }
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for name: NSNotification.Name in [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            let obs = wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleSystemAudioRecovery(reason: "system wake (\(name.rawValue))")
                }
            }
            wakeObservers.append(obs)
        }

        // Silent non-blocking update check 3 seconds after launch
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await self?.checkForUpdates(silent: true)
        }
    }

    private func scheduleSystemAudioRecovery(reason: String) {
        guard isRunning, captureMode != .micOnly else { return }
        scRecoveryTask?.cancel()
        scRecoveryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            NSLog("BabelFloat recovering system audio capture (%@)...", reason)
            let delays: [UInt64] = [1_000_000_000, 2_000_000_000, 4_000_000_000]
            for (idx, delayNs) in delays.enumerated() {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, self.isRunning, self.captureMode != .micOnly else { return }
                do {
                    try await self.scCapturer.start()
                    NSLog("BabelFloat system audio capture recovered on attempt #%d", idx + 1)
                    if let msg = self.statusMessage,
                       msg.contains("系统音频") || msg.contains("System audio") {
                        self.statusMessage = nil
                    }
                    return
                } catch {
                    NSLog("BabelFloat system audio recovery attempt #%d failed: %@", idx + 1, error.localizedDescription)
                }
            }
            if self.isRunning && self.captureMode != .micOnly {
                self.statusMessage = self.L(
                    "系统休眠唤醒后系统音频采集未能自动恢复，请点击停止后重新开始",
                    "System audio capture could not recover after wake; please Stop and Start again."
                )
            }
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
                cache[rel] = (false, "")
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

    func copyToClipboard(_ text: String, notice: String? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        let msg = notice ?? L("已复制到剪贴板", "Copied to clipboard")
        statusMessage = msg
        hoverStore.showCopyToast(msg)
    }

    enum CopySubtitleKind {
        case translationsOnly
        case bilingual
        case originalsOnly
        case srt
        case formatted(ExportFormatOption)
    }

    private func formatTimestampMs(_ ms: Int, sep: String) -> String {
        let clamped = max(0, ms)
        let h = clamped / 3_600_000
        let m = (clamped % 3_600_000) / 60_000
        let s = (clamped % 60_000) / 1_000
        let rem = clamped % 1_000
        return String(format: "%02d:%02d:%02d%@%03d", h, m, s, sep, rem)
    }

    private func formatExportBody(_ seg: LiveSubtitle) -> String {
        let prefix = includeSourceTag ? "[\(seg.sourceBadge(isEn: isEnglish))] " : ""
        let src = seg.sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let tr = seg.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let same = tr.isEmpty || tr == src
        switch exportTrack {
        case .bilingualTranslatedFirst:
            return same ? "\(prefix)\(src)" : "\(prefix)\(tr)\n\(src)"
        case .bilingualSourceFirst:
            return same ? "\(prefix)\(src)" : "\(prefix)\(src)\n\(tr)"
        case .translatedOnly:
            return same ? "\(prefix)\(src)" : "\(prefix)\(tr)"
        case .sourceOnly:
            return "\(prefix)\(src)"
        }
    }

    func formatSubtitlesForCopy(_ segments: [LiveSubtitle], kind: CopySubtitleKind) -> String {
        switch kind {
        case .translationsOnly:
            return segments.compactMap { seg -> String? in
                let tr = seg.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
                let src = seg.sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
                let chosen = tr.isEmpty ? src : tr
                return chosen.isEmpty ? nil : chosen
            }.joined(separator: "\n")

        case .originalsOnly:
            return segments.compactMap { seg -> String? in
                let src = seg.sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
                return src.isEmpty ? nil : src
            }.joined(separator: "\n")

        case .bilingual:
            return segments.map { seg in
                let hasTr = !seg.translatedText.isEmpty && seg.translatedText != seg.sourceText
                let badge = seg.sourceBadge(isEn: isEnglish)
                return hasTr
                    ? "[\(seg.formattedTime)] [\(badge)] \(seg.sourceText)\n\(seg.translatedText)"
                    : "[\(seg.formattedTime)] [\(badge)] \(seg.sourceText)"
            }.joined(separator: "\n\n")

        case .srt:
            return formatSubtitlesForCopy(segments, kind: .formatted(.srt))

        case .formatted(let fmt):
            switch fmt {
            case .srt:
                return segments.enumerated().map { idx, seg in
                    let start = formatTimestampMs(seg.startMs, sep: ",")
                    let end = formatTimestampMs(max(seg.endMs, seg.startMs + 100), sep: ",")
                    return "\(idx + 1)\n\(start) --> \(end)\n\(formatExportBody(seg))"
                }.joined(separator: "\n\n")
            case .vtt:
                let body = segments.map { seg in
                    let start = formatTimestampMs(seg.startMs, sep: ".")
                    let end = formatTimestampMs(max(seg.endMs, seg.startMs + 100), sep: ".")
                    return "\(start) --> \(end)\n\(formatExportBody(seg))"
                }.joined(separator: "\n\n")
                return "WEBVTT\n\n\(body)"
            case .markdown:
                let header = L("# BabelFloat 字幕导出\n\n", "# BabelFloat Subtitles\n\n")
                let rows = segments.map { seg in
                    let body = formatExportBody(seg).replacingOccurrences(of: "\n", with: "  \n  ")
                    return "- **`[\(seg.formattedTime)]`** \(body)"
                }.joined(separator: "\n")
                return header + rows
            case .txt:
                return segments.map { seg in
                    let body = formatExportBody(seg).replacingOccurrences(of: "\n", with: " | ")
                    return "[\(seg.formattedTime)] \(body)"
                }.joined(separator: "\n")
            }
        }
    }

    func copySubtitles(_ segments: [LiveSubtitle], kind: CopySubtitleKind) {
        guard !segments.isEmpty else {
            statusMessage = L("当前没有可复制的字幕内容", "No subtitles available to copy")
            return
        }
        let text = formatSubtitlesForCopy(segments, kind: kind)
        let n = segments.count
        let notice: String = {
            switch kind {
            case .translationsOnly:
                return L("已复制全部译文（\(n) 条）", "Copied \(n) translation(s) to clipboard")
            case .originalsOnly:
                return L("已复制全部原文（\(n) 条）", "Copied \(n) original line(s) to clipboard")
            case .bilingual:
                return L("已复制双语字幕（\(n) 条）", "Copied \(n) bilingual subtitle(s) to clipboard")
            case .srt:
                return L("已复制 SRT 字幕内容（\(n) 条）", "Copied SRT subtitle text (\(n) cue(s))")
            case .formatted(let fmt):
                let tag = fmt.fileExt.uppercased()
                return L("已复制 \(tag) 字幕内容（\(n) 条）", "Copied \(tag) subtitle text (\(n) cue(s))")
            }
        }()
        copyToClipboard(text, notice: notice)
    }

    func copySessionSubtitles(sessionId: String, kind: CopySubtitleKind) {
        historyQueue.async { [weak self] in
            let segs = RustEngineBridge.shared.getSegments(sessionId: sessionId)
            DispatchQueue.main.async {
                self?.copySubtitles(segs, kind: kind)
            }
        }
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
            return cached.exists ? cached : (false, L("未下载", "Not downloaded"))
        }
        let full = (modelsDir as NSString).appendingPathComponent(relPath)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: full),
              let bytes = attrs[.size] as? Int64 else {
            return (false, L("未下载", "Not downloaded"))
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
            return L("线下本地模型", "Offline Local Models")
        }
        if !item.isReady {
            return L("\(item.name) 未配置 · 暂走本地", "\(item.name) unconfigured · Local")
        }
        if let cp = customProvider(id: activeProviderId), cp.isLocalHostEndpoint {
            return L("自定义本地 · \(item.name)", "Self-Hosted · \(item.name)")
        }
        return L("线上 API · \(item.name)", "Cloud API · \(item.name)")
    }

    var engineShortPillTitle: String {
        let item = activeProviderItem
        if !item.isReady { return L("线下·本地", "Local") }
        return item.shortPill
    }

    var engineAccentColor: Color {
        let item = activeProviderItem
        if !item.isReady { return .orange }
        return item.tint
    }

    var activeProviderTagLabel: String {
        let item = activeProviderItem
        if activeProviderId == "local" || !item.isReady { return L("线下本地", "Local") }
        if let cp = customProvider(id: activeProviderId), cp.isLocalHostEndpoint {
            return L("自建 · \(item.name)", "Self · \(item.name)")
        }
        return L("线上 API · \(item.name)", "Cloud · \(item.name)")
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
                return p.title(isEn: isEnglish)
            }
            return modelId.split(separator: "/").last.map(String.init) ?? modelId
        }
        switch selectedAsrEngine {
        case "sensevoice": return "SenseVoice-Small"
        case "whisper_turbo": return "Whisper Large-v3-Turbo"
        default: return L("Whisper Small 混合", "Whisper Small Hybrid")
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
                return p.title(isEn: isEnglish)
            }
            return modelId.split(separator: "/").last.map(String.init) ?? modelId
        }
        if let item = MtModelOption.catalog.first(where: { $0.id == activeMtModelFilename }) {
            return item.title(isEn: isEnglish)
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
            return "\(item.title(isEn: isEnglish)) (Apple Metal)"
        }
        return activeMtModelFilename
    }

    var activeAsrDisplaySummary: String {
        isAsrOnline
            ? "\(activeAsrShortName) · \(activeProviderItem.name)"
            : "\(activeAsrShortName) (\(L("本地", "Local")))"
    }

    var activeMtDisplaySummary: String {
        isMtOnline
            ? "\(activeMtShortName) · \(activeProviderItem.name)"
            : "\(activeMtShortName) (\(L("本地", "Local")))"
    }

    func applyModelChangesNow() {
        hasPendingModelChanges = false
        guard isRunning else {
            statusMessage = L(
                "已保存最新模型配置：\(activeAsrDisplaySummary) + \(activeMtDisplaySummary)",
                "Saved model config: \(activeAsrDisplaySummary) + \(activeMtDisplaySummary)"
            )
            return
        }
        statusMessage = L(
            "正在应用新模型配置（\(activeAsrDisplaySummary) + \(activeMtDisplaySummary)）...",
            "Applying new model config (\(activeAsrDisplaySummary) + \(activeMtDisplaySummary))..."
        )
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
            : (selectedAsrEngine == "sensevoice" ? "SenseVoice-Small" : L("Whisper Small (中英混合)", "Whisper Small (Hybrid)"))
        statusMessage = L(
            "已应用本机推荐方案（\(hardware.tierTitle(isEn: false))）：\(asrTitle) + \(activeMtModelFilename)",
            "Applied recommended preset (\(hardware.tierTitle(isEn: true))): \(asrTitle) + \(activeMtModelFilename)"
        )
    }

    func downloadMtModel(_ option: MtModelOption) {
        guard isDownloadingModel == nil else { return }
        isDownloadingModel = option.id
        let optTitle = option.title(isEn: isEnglish)
        statusMessage = L(
            "正在后台下载 \(optTitle)（\(option.sizeHint)）...",
            "Downloading \(optTitle) (\(option.sizeHint)) in background..."
        )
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
                    let titleNow = option.title(isEn: self.isEnglish)
                    if proc.terminationStatus == 0 {
                        self.rebuildModelFileCache()
                        self.selectedMtModelFile = option.id
                        self.statusMessage = self.L(
                            "\(titleNow) 下载完成并已切换！",
                            "\(titleNow) downloaded and selected!"
                        )
                    } else {
                        self.statusMessage = self.L(
                            "下载失败（退出码 \(proc.terminationStatus)），请检查网络后重试",
                            "Download failed (exit code \(proc.terminationStatus)). Check network and retry."
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isDownloadingModel = nil
                    self?.statusMessage = self?.L(
                        "下载启动失败：\(error.localizedDescription)",
                        "Failed to start download: \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    func start() {
        hasPendingModelChanges = false
        scRecoveryTask?.cancel()
        scRecoveryTask = nil
        discardedSegmentIds.removeAll()
        transcriptStore.segments.removeAll()
        let isSenseVoice = selectedAsrEngine == "sensevoice"
        let whisperFile = selectedAsrEngine == "whisper_turbo"
            ? "ggml-large-v3-turbo-q5_0.bin"
            : "ggml-small-q5_1.bin"
        let asrLabel: String = activeAsrDisplaySummary
        let mtLabel: String = activeMtDisplaySummary
        if isCloudMissingKey {
            statusMessage = L(
                "当前方案未填 API Key，本次先使用本地模型（请在「模型与配置」填写 Key）",
                "API key missing for active provider — using local models instead (configure in Models & Settings)."
            )
        } else {
            statusMessage = L(
                "正在启动引擎（\(asrLabel) + \(mtLabel)）...",
                "Starting engine (\(asrLabel) + \(mtLabel))..."
            )
        }
        // Pass enabled hotword presets in canonical priority order (AI & CS2 first) instead of
        // Swift Set's randomized iteration order so Whisper's initial_prompt is 100% deterministic!
        let orderedPresets: [String] = {
            let priority = ["ai", "cs2", "livestream_memes", "gaming", "geo_resources", "world_places", "vtuber_acg", "internet", "it", "finance", "pro"]
            return priority.filter { selectedHotwordPresets.contains($0) }
                + selectedHotwordPresets.filter { !priority.contains($0) }.sorted()
        }()
        let cfg: [String: Any] = [
            "asr_engine": isSenseVoice ? "sensevoice" : "whisper",
            "source_lang": sourceLang,
            "target_lang": targetLang,
            "capture_mode": captureMode.rawValue,
            "selected_mic_id": selectedMicId as Any,
            "record_audio": recordAudio,
            "enable_aec": enableAec,
            "hotword_presets": orderedPresets,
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
                                self.statusMessage = self.L(
                                    "系统音频权限未开启：请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中勾选 BabelFloat 后重启",
                                    "System audio permission required: enable BabelFloat in System Settings → Privacy & Security → Screen & System Audio Recording, then restart."
                                )
                            }
                        }
                    }
                } else {
                    self.statusMessage = self.L(
                        "启动失败：\(res.error ?? "未知错误")",
                        "Failed to start: \(res.error ?? "Unknown error")"
                    )
                }
            }
        }
    }

    func stop(completion: (() -> Void)? = nil) {
        // Immediately update UI & stop capture on MainActor (0ms latency, zero UI freeze!).
        scRecoveryTask?.cancel()
        scRecoveryTask = nil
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
            statusMessage = L(
                "悬浮窗已开启穿透锁定：字幕区可穿透点击；移至右上角可点「🔒 解锁 / ⚙️ 配置」，或按住 Option(⌥) 临时操作",
                "Click-through locked: click passes through subtitles. Hover top-right to Unlock/Settings, or hold Option (⌥) temporarily."
            )
        } else {
            panel?.ignoresMouseEvents = false
            if statusMessage?.contains("穿透锁定") == true || statusMessage?.contains("Click-through locked") == true {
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
                // If Pass-2 or VAD finalized a previously flashed Pass-1 draft as empty (dropped noise/hallucination),
                // remove that ghost draft row cleanly and prevent late out-of-order Draft events from resurrecting it.
                if !seg.isDraft && seg.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    discardedSegmentIds.insert(seg.id)
                    if discardedSegmentIds.count > 512, let minId = discardedSegmentIds.min() {
                        discardedSegmentIds.remove(minId)
                    }
                    transcriptStore.segments.removeAll { $0.id == seg.id }
                    continue
                }
                if seg.isDraft && discardedSegmentIds.contains(seg.id) {
                    continue
                }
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
                    // translated line never flickers blank while new words are being translated,
                    // EXCEPT when the detected language matches targetLang (e.g. a Chinese sentence
                    // opened with an English word that triggered false Draft MT, then corrected back to zh).
                    let sameLangClear = !seg.detectedLang.isEmpty
                        && seg.detectedLang.lowercased() == targetLang.lowercased()
                    if seg.translatedText.isEmpty && !existing.translatedText.isEmpty && !sameLangClear {
                        seg.translatedText = existing.translatedText
                    }
                    transcriptStore.segments[idx] = seg
                } else {
                    // Insert sorted by monotonic segment ID so an out-of-order Pass-1/Pass-2 event
                    // never appends an older sentence after a newer one.
                    if let insertIdx = transcriptStore.segments.lastIndex(where: { $0.id < seg.id }) {
                        transcriptStore.segments.insert(seg, at: insertIdx + 1)
                    } else if transcriptStore.segments.isEmpty {
                        transcriptStore.segments.append(seg)
                    } else {
                        transcriptStore.segments.insert(seg, at: 0)
                    }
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
            statusMessage = L(
                "正在结合上下文重新翻译第 #\(segmentId) 条字幕...",
                "Re-translating segment #\(segmentId) with surrounding context..."
            )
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
                        ? self.L("已回溯修改原文并结合上下文完成重翻（#\(updated.id)）", "Updated and context-retranslated segment #\(updated.id)")
                        : self.L("已保存回溯修改（#\(updated.id)）", "Saved revision for segment #\(updated.id)")
                case .failure(let e):
                    self.statusMessage = self.L("回溯修改失败：\(e.localizedDescription)", "Revision failed: \(e.localizedDescription)")
                }
            }
        }
    }

    func refineSessionTranslations(sessionId: String) {
        guard !isRefiningSession, revisingSegmentId == nil else { return }
        isRefiningSession = true
        statusMessage = L(
            "正在基于前后句双向语境回溯精修本会话全部译文...",
            "Refining all session translations with bidirectional context..."
        )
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
                        ? self.L("✨ 上下文语义回溯精修完成：共修正 \(revisedCount) 条译文语义", "✨ Context refinement complete: updated \(revisedCount) translation(s)")
                        : self.L("✨ 上下文语义检查完成：当前译文与前后语境一致", "✨ Context check complete: translations already align with context")
                case .failure(let e):
                    self.statusMessage = self.L("上下文语义精修失败：\(e.localizedDescription)", "Context refinement failed: \(e.localizedDescription)")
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
        cloudTestMessageByProvider[targetId] = L(
            "正在测试「\(providerLabel)」接口与所选翻译模型...",
            "Testing \"\(providerLabel)\" API and selected MT model..."
        )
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
                    self.cloudTestMessageByProvider[targetId] = self.L(
                        "\(providerLabel) 连接成功（\(info.latencyMs)ms · \(info.model)）：\(info.sampleOutput)",
                        "\(providerLabel) connected (\(info.latencyMs)ms · \(info.model)): \(info.sampleOutput)"
                    )
                case .failure(let e):
                    self.cloudTestSuccessByProvider[targetId] = false
                    self.cloudTestMessageByProvider[targetId] = self.L(
                        "\(providerLabel) 连接失败：\(e.localizedDescription)",
                        "\(providerLabel) connection failed: \(e.localizedDescription)"
                    )
                }
            }
        }
    }

    func exportSubtitlesWithPanel(sessionId: String? = nil, format: ExportFormatOption? = nil) {
        guard let sid = sessionId ?? activeSessionId else {
            statusMessage = L("请先选择或开始一个会话再导出字幕", "Select or start a session before exporting subtitles")
            return
        }
        let fmt = format ?? exportFormat
        let save = NSSavePanel()
        save.nameFieldStringValue = L("BabelFloat_字幕.\(fmt.fileExt)", "BabelFloat_Subtitles.\(fmt.fileExt)")
        if save.runModal() == .OK, let url = save.url {
            let res = RustEngineBridge.shared.exportSubtitles(
                sessionId: sid,
                format: fmt.rawValue,
                track: exportTrack.rawValue,
                includeSourceTag: includeSourceTag,
                dstPath: url.path
            )
            switch res {
            case .success(let p): statusMessage = L("字幕已导出：\(p)", "Subtitles exported: \(p)")
            case .failure(let e): statusMessage = L("导出失败：\(e.localizedDescription)", "Export failed: \(e.localizedDescription)")
            }
        }
    }

    func exportRecordingWithPanel(sessionId: String? = nil) {
        guard let sid = sessionId ?? activeSessionId else {
            statusMessage = L("请先选择或开始一个会话再导出录音", "Select or start a session before exporting audio")
            return
        }
        let save = NSSavePanel()
        save.nameFieldStringValue = L("BabelFloat_录音.wav", "BabelFloat_Recording.wav")
        if save.runModal() == .OK, let url = save.url {
            let res = RustEngineBridge.shared.exportRecording(sessionId: sid, dstPath: url.path)
            switch res {
            case .success(let p): statusMessage = L("录音已导出：\(p)", "Recording exported: \(p)")
            case .failure(let e): statusMessage = L("导出录音失败：\(e.localizedDescription)", "Audio export failed: \(e.localizedDescription)")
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
        statusMessage = L("已清空诊断日志", "Diagnostic log cleared")
    }

    // MARK: - In-App Software Update (GitHub Releases)

    func checkForUpdates(silent: Bool = false) async {
        guard !checkingUpdate else { return }
        checkingUpdate = true
        if !silent {
            updateStatusMessage = L("正在检查 GitHub 最新版本...", "Checking GitHub Releases...")
        }
        defer { checkingUpdate = false }

        guard let url = URL(string: "https://api.github.com/repos/xiecheesejohn/BabelFloat/releases/latest") else { return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("BabelFloat/\(appVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                if !silent {
                    updateStatusMessage = L("检查更新失败：HTTP \(code)", "Update check failed: HTTP \(code)")
                }
                return
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = (json["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !tagName.isEmpty else {
                if !silent {
                    updateStatusMessage = L("未找到有效发布版本", "No valid release found")
                }
                return
            }
            let cleanVer = (tagName.hasPrefix("v") || tagName.hasPrefix("V")) ? String(tagName.dropFirst()) : tagName
            let htmlUrl = (json["html_url"] as? String) ?? "https://github.com/xiecheesejohn/BabelFloat/releases/latest"
            let notes = ((json["body"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let assets = (json["assets"] as? [[String: Any]]) ?? []

            let archTokens: [String] = appArch == "arm64" ? ["arm64", "aarch64"] : ["x64", "x86_64", "intel"]
            var bestAsset: [String: Any]? = nil
            var bestScore = -1
            for asset in assets {
                let name = ((asset["name"] as? String) ?? "").lowercased()
                let dl = ((asset["browser_download_url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard name.hasSuffix(".dmg"), !dl.isEmpty else { continue }
                var score = 0
                if name.contains("macos") || name.contains("darwin") { score += 10 }
                for tok in archTokens {
                    if name.contains(tok) {
                        score += (tok == appArch) ? 10 : 6
                        break
                    }
                }
                if score > bestScore {
                    bestScore = score
                    bestAsset = asset
                }
            }

            if compareSemver(cleanVer, appVersion) > 0 {
                let info = AppUpdateInfo(
                    tagName: tagName,
                    version: cleanVer,
                    releaseNotes: notes,
                    htmlUrl: htmlUrl,
                    assetName: bestAsset?["name"] as? String,
                    assetUrl: bestAsset?["browser_download_url"] as? String,
                    assetSize: (bestAsset?["size"] as? NSNumber)?.int64Value ?? 0
                )
                availableUpdate = info
                let sizeTag = info.formattedSize.isEmpty ? "" : "（\(info.formattedSize)）"
                updateStatusMessage = L("发现新版本 \(tagName)\(sizeTag)", "Update available: \(tagName)\(sizeTag)")
            } else {
                availableUpdate = nil
                if !silent {
                    updateStatusMessage = L(
                        "当前已是最新版本（v\(appVersion) · \(appArch)）",
                        "You are up to date (v\(appVersion) · \(appArch))"
                    )
                }
            }
        } catch {
            if !silent {
                updateStatusMessage = L("检查更新失败：\(error.localizedDescription)", "Update check failed: \(error.localizedDescription)")
            }
        }
    }

    func downloadAndOpenUpdate() {
        guard let upd = availableUpdate, !downloadingUpdate else { return }
        guard let assetUrlStr = upd.assetUrl, let assetName = upd.assetName,
              let url = URL(string: assetUrlStr) else {
            openUpdateReleasePage()
            return
        }

        downloadingUpdate = true
        updateDownloadProgress = 0.0
        updateStatusMessage = L("正在下载 \(assetName)...", "Downloading \(assetName)...")

        updateDownloadTask?.cancel()
        updateDownloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.downloadingUpdate = false }
            do {
                let dlDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? URL(fileURLWithPath: NSTemporaryDirectory())
                try FileManager.default.createDirectory(at: dlDir, withIntermediateDirectories: true)
                let destUrl = dlDir.appendingPathComponent(assetName)
                let partUrl = dlDir.appendingPathComponent("\(assetName).part")

                if !FileManager.default.fileExists(atPath: destUrl.path) {
                    var req = URLRequest(url: url, timeoutInterval: 60)
                    req.setValue("BabelFloat/\(self.appVersion)", forHTTPHeaderField: "User-Agent")
                    let existingSize = (try? FileManager.default.attributesOfItem(atPath: partUrl.path)[.size] as? NSNumber)?.int64Value ?? 0
                    if existingSize > 0 {
                        req.setValue("bytes=\(existingSize)-", forHTTPHeaderField: "Range")
                    }

                    let (bytes, response) = try await URLSession.shared.bytes(for: req)
                    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                        throw NSError(domain: "BabelUpdate", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
                    }
                    let resumed = (http.statusCode == 206 && existingSize > 0)
                    let startOffset: Int64 = resumed ? existingSize : 0
                    let expectedLen = response.expectedContentLength
                    let totalBytes: Int64 = expectedLen > 0 ? (startOffset + expectedLen) : upd.assetSize

                    if !resumed || !FileManager.default.fileExists(atPath: partUrl.path) {
                        FileManager.default.createFile(atPath: partUrl.path, contents: nil)
                    }
                    let fh = try FileHandle(forWritingTo: partUrl)
                    defer { try? fh.close() }
                    if resumed {
                        try fh.seekToEnd()
                    } else {
                        try fh.truncate(atOffset: 0)
                    }

                    var received: Int64 = startOffset
                    var buffer = Data()
                    buffer.reserveCapacity(128 * 1024)
                    var lastUiUpdate = Date.distantPast

                    for try await byte in bytes {
                        if Task.isCancelled { throw CancellationError() }
                        buffer.append(byte)
                        if buffer.count >= 64 * 1024 {
                            try fh.write(contentsOf: buffer)
                            received += Int64(buffer.count)
                            buffer.removeAll(keepingCapacity: true)
                            let now = Date()
                            if now.timeIntervalSince(lastUiUpdate) >= 0.15 {
                                lastUiUpdate = now
                                if totalBytes > 0 {
                                    let p = min(1.0, max(0.0, Double(received) / Double(totalBytes)))
                                    self.updateDownloadProgress = p
                                    let rMb = String(format: "%.1f", Double(received) / 1048576.0)
                                    let tMb = String(format: "%.1f", Double(totalBytes) / 1048576.0)
                                    self.updateStatusMessage = self.L(
                                        "下载更新 \(assetName)：\(rMb) / \(tMb) MB (\(Int((p * 100).rounded()))%)",
                                        "Downloading \(assetName): \(rMb) / \(tMb) MB (\(Int((p * 100).rounded()))%)"
                                    )
                                }
                            }
                        }
                    }
                    if !buffer.isEmpty {
                        try fh.write(contentsOf: buffer)
                        received += Int64(buffer.count)
                    }
                    try fh.synchronize()
                    if FileManager.default.fileExists(atPath: destUrl.path) {
                        try FileManager.default.removeItem(at: destUrl)
                    }
                    try FileManager.default.moveItem(at: partUrl, to: destUrl)
                }

                self.downloadedUpdatePath = destUrl.path
                self.updateDownloadProgress = 1.0
                NSWorkspace.shared.open(destUrl)
                self.updateStatusMessage = self.L(
                    "安装包已下载并打开：\(destUrl.lastPathComponent)（拖入 Applications 覆盖更新即可）",
                    "Downloaded & opened \(destUrl.lastPathComponent) — drag into Applications to update."
                )
            } catch is CancellationError {
                self.updateStatusMessage = self.L("已暂停更新下载（保留断点缓存）", "Update download paused (progress saved)")
            } catch {
                self.updateStatusMessage = self.L("下载更新失败：\(error.localizedDescription)", "Update download failed: \(error.localizedDescription)")
            }
        }
    }

    func cancelUpdateDownload() {
        updateDownloadTask?.cancel()
        updateDownloadTask = nil
    }

    func openDownloadedUpdate() {
        guard let p = downloadedUpdatePath, FileManager.default.fileExists(atPath: p) else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: p))
    }

    func revealDownloadedUpdate() {
        guard let p = downloadedUpdatePath, FileManager.default.fileExists(atPath: p) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)])
    }

    func openUpdateReleasePage() {
        let urlStr = availableUpdate?.htmlUrl ?? "https://github.com/xiecheesejohn/BabelFloat/releases/latest"
        if let u = URL(string: urlStr) {
            NSWorkspace.shared.open(u)
        }
    }
}

// ============================================================================
// Main Dashboard Window (MacWhisper / 讯飞听见-inspired HCI)
// ============================================================================

struct SidebarEngineStatusCard: View {
    @ObservedObject var vm: BabelViewModel

    var body: some View {
        let onlineSlotLabel = vm.isActiveCustomLocalhost ? vm.L("自建", "Self") : vm.L("线上", "API")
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
                        Text(vm.isAsrOnline ? onlineSlotLabel : vm.L("本地", "Local"))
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
                        Text(vm.isMtOnline ? onlineSlotLabel : vm.L("本地", "Local"))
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
        .help(vm.L("当前生效引擎（线上 API / 线下本地），单击前往修改模型配置", "Active engine (Cloud API / Local). Click to configure models."))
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
                        HStack(spacing: 5) {
                            Text("BabelFloat")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                            Text("v\(vm.appVersion)")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.cyan.opacity(0.9))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.cyan.opacity(0.14))
                                .cornerRadius(4)
                        }
                        Text(vm.L("实时双语字幕助手 · \(vm.appArch)", "Live Bilingual Subtitles · \(vm.appArch)"))
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.5))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 8)

                if let upd = vm.availableUpdate {
                    Button(action: {
                        vm.selectedTab = .settings
                        vm.selectedSettingsSubTab = .overlay
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 11.5))
                            Text(vm.L("发现新版本 \(upd.tagName)", "Update \(upd.tagName)"))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5))
                        }
                        .foregroundColor(.cyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.cyan.opacity(0.14))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.cyan.opacity(0.42), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
                }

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
                            Text(tab.title(isEn: vm.isEnglish))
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

                // Quick UI language switcher, overlay visibility toggle & primary CTA
                VStack(spacing: 9) {
                    // Instant 1-click ZH / EN interface language switcher
                    HStack(spacing: 6) {
                        Image(systemName: "globe")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.65))
                        Text(vm.L("界面语言", "Language"))
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.75))
                        Spacer(minLength: 2)
                        HStack(spacing: 2) {
                            ForEach(AppUILanguage.allCases) { lang in
                                let active = vm.appLanguage == lang
                                Button(action: { vm.appLanguage = lang }) {
                                    Text(lang.shortLabel)
                                        .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                        .foregroundColor(active ? .black : .white.opacity(0.72))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(active ? Color.cyan : Color.clear)
                                        .cornerRadius(5)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2)
                        .background(Color.white.opacity(0.09))
                        .cornerRadius(7)
                    }
                    .help(vm.L("切换软件界面语言（中文 / English）", "Switch app display language (中文 / English)"))

                    if vm.isClickThrough {
                        Button(action: { vm.setClickThrough(false) }) {
                            HStack(spacing: 5) {
                                Image(systemName: "lock.open.fill")
                                    .font(.system(size: 11))
                                Text(vm.L("解锁悬浮窗穿透", "Unlock Click-Through"))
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
                        .help(vm.L("解除悬浮窗鼠标穿透锁定，恢复悬浮窗工具栏与拖拽缩放", "Unlock overlay click-through to restore toolbar and resizing"))
                    }

                    Toggle(vm.L("显示悬浮字幕窗", "Floating Overlay"), isOn: Binding(
                        get: { vm.isOverlayVisible },
                        set: { vm.setOverlayVisible($0) }
                    ))
                    .toggleStyle(.switch)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.85))

                    Button(action: { vm.toggleStartStop() }) {
                        HStack {
                            Image(systemName: vm.isRunning ? "stop.fill" : "play.fill")
                            Text(vm.isRunning ? vm.L("停止识别", "Stop Capture") : vm.L("开始实时字幕", "Start Subtitles"))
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
    let isEn: Bool

    var body: some View {
        HStack(spacing: 18) {
            AudioMeterRow(label: isEn ? "System Audio" : "系统声音", level: levels.systemLevel, color: .cyan)
            AudioMeterRow(label: isEn ? "Microphone" : "麦克风", level: levels.micLevel, color: .mint)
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
                    Text(vm.L("采集与翻译控制", "Capture & Translation"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Picker(vm.L("源语种", "Source"), selection: $vm.sourceLang) {
                        Text(vm.L("自动检测", "Auto Detect")).tag("auto")
                        Text(vm.L("中文（中英混说）", "Chinese (ZH/EN Mix)")).tag("zh")
                        Text("English").tag("en")
                        Text("日本語").tag("ja")
                        Text("한국어").tag("ko")
                        Text(vm.L("Русский（俄语）", "Русский (Russian)")).tag("ru")
                    }
                    .frame(width: 215)

                    Picker(vm.L("目标语种", "Target"), selection: Binding(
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
                    Text(vm.L("启用方案：", "Engine:"))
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
                                            Text(vm.L("未配", "Setup"))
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
                                .help(item.isReady
                                      ? vm.L("单击立即启用「\(item.name)」", "Click to activate \"\(item.name)\"")
                                      : vm.L("「\(item.name)」尚未配置，单击前往填写（不影响当前运行方案）", "\"\(item.name)\" is not configured yet. Click to open settings."))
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
                            Text(vm.L("配置 / 接入模型", "Models / APIs"))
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

                Picker(vm.L("采集模式", "Capture"), selection: $vm.captureMode) {
                    ForEach(CaptureModeOption.allCases) { opt in
                        Text(opt.fullLabel(isEn: vm.isEnglish)).tag(opt)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 12) {
                    Text(vm.L("麦克风：", "Mic:")).font(.system(size: 12)).foregroundColor(.white.opacity(0.75))
                    Picker("", selection: $vm.selectedMicId) {
                        Text(vm.L("跟随系统默认麦克风（推荐）", "System Default Microphone (Recommended)")).tag(String?.none)
                        ForEach(vm.microphones) { mic in
                            Text(mic.isDefault ? "\(mic.name) [\(vm.L("系统默认", "Default"))]" : mic.name).tag(Optional(mic.id))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 320)

                    Button(action: { vm.refreshMics() }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help(vm.L("刷新麦克风列表", "Refresh microphone list"))

                    Spacer()

                    Toggle(vm.L("同步录制 WAV", "Record WAV"), isOn: $vm.recordAudio)
                        .font(.system(size: 12))

                    Toggle(vm.L("外放回声消除 (AEC)", "Echo Cancel (AEC)"), isOn: $vm.enableAec)
                        .font(.system(size: 12))
                        .help(vm.L("参考 TeamSpeak / WebRTC AEC：系统+麦同时采集时自动抑制外放回声，防止重复识别和重复录制", "Suppresses speaker echo in System+Mic mode to prevent duplicate captions."))
                }

                // Dual live meters (isolated observer — 50Hz updates never re-render pickers/settings!)
                AudioMetersBar(levels: vm.audioLevels, isEn: vm.isEnglish)
            }
            .padding(16)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)

            // Live bilingual transcript stream
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(vm.L("实时字幕（\(transcript.segments.count) 条）", "Live (\(transcript.segments.count))"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white.opacity(0.88))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Button(action: { vm.autoFollowLive.toggle() }) {
                        HStack(spacing: 4) {
                            Image(systemName: vm.autoFollowLive ? "arrow.down.to.line.circle.fill" : "arrow.down.to.line")
                                .font(.system(size: 11))
                            Text(vm.autoFollowLive ? vm.L("实时跟随", "Follow") : vm.L("已暂停", "Paused"))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundColor(vm.autoFollowLive ? .cyan : .white.opacity(0.65))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((vm.autoFollowLive ? Color.cyan : Color.white).opacity(0.15))
                        .cornerRadius(6)
                        .contentShape(Rectangle())
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .help(vm.autoFollowLive
                          ? vm.L("当前默认实时跟随正在说的内容（点击可暂停滚动以回看历史）", "Auto-scrolling to latest captions (click to pause)")
                          : vm.L("点击恢复实时跟随最新字幕", "Click to resume auto-follow"))
                    Spacer(minLength: 4)
                    Toggle(vm.L("修改对比", "Diff"), isOn: $vm.showRevisionDiff)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.75))
                        .fixedSize()
                    Button(action: {
                        if let sid = vm.activeSessionId {
                            vm.refineSessionTranslations(sessionId: sid)
                        }
                    }) {
                        Label(vm.isRefiningSession ? vm.L("精修中...", "Refining...") : vm.L("上下文精修", "Refine"), systemImage: "sparkles")
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .disabled(vm.activeSessionId == nil || transcript.segments.isEmpty || vm.isRefiningSession)
                    .help(vm.L("结合前后句（±2句）上下文重新审校本会话全部译文，自动修正多义词、代词与断句语义偏差", "Refine all translations using ±2 surrounding sentences"))

                    Button(action: {
                        vm.copySubtitles(transcript.segments, kind: .translationsOnly)
                    }) {
                        Label(vm.L("复制译文", "Copy Trans"), systemImage: "doc.on.doc")
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .disabled(transcript.segments.isEmpty)
                    .help(vm.L("一键直接复制本次全部翻译内容", "Copy all live translations directly"))

                    Menu {
                        Button(vm.L("复制全部译文", "Copy All Translations")) {
                            vm.copySubtitles(transcript.segments, kind: .translationsOnly)
                        }
                        Button(vm.L("复制双语字幕", "Copy Bilingual")) {
                            vm.copySubtitles(transcript.segments, kind: .bilingual)
                        }
                        Button(vm.L("复制全部原文", "Copy All Originals")) {
                            vm.copySubtitles(transcript.segments, kind: .originalsOnly)
                        }
                        Divider()
                        Button(vm.L("复制 SRT 字幕内容", "Copy SRT Subtitle Text")) {
                            vm.copySubtitles(transcript.segments, kind: .srt)
                        }
                        Button(vm.L("复制 Markdown 纪要", "Copy Markdown Notes")) {
                            vm.copySubtitles(transcript.segments, kind: .formatted(.markdown))
                        }
                    } label: {
                        Text(vm.L("复制字幕", "Copy Sub"))
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .disabled(transcript.segments.isEmpty)
                    .help(vm.L("直接复制译文、双语全文、原文或 SRT/MD 字幕文件内容", "Directly copy translations, bilingual text, or SRT/MD subtitle content"))

                    Menu {
                        Button(vm.L("导出 SRT 字幕文件", "Export SRT File")) { vm.exportSubtitlesWithPanel(format: .srt) }
                        Button(vm.L("导出录音 WAV 文件", "Export WAV Audio")) { vm.exportRecordingWithPanel() }
                    } label: {
                        Text(vm.L("导出", "Export"))
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .disabled(vm.activeSessionId == nil)
                    .help(vm.L("导出 SRT 字幕文件或原始录音 WAV", "Export SRT subtitle file or raw WAV recording"))
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            if transcript.segments.isEmpty {
                                Text(vm.L("点击左侧「开始实时字幕」或悬浮窗上的 ▶ 开始监听，所有识别与翻译结果会同步保存在「历史记录」中。", "Click \"Start Subtitles\" on the left or ▶ on the floating bar to begin. All captions are saved to History."))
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
                                        isEn: vm.isEnglish,
                                        showRevisionDiff: vm.showRevisionDiff,
                                        isRevising: vm.revisingSegmentId == seg.id,
                                        autoOpenEdit: vm.requestedEditSegmentId == seg.id,
                                        onCopy: { text in
                                            vm.copyToClipboard(text, notice: vm.L("已复制该条字幕", "Copied subtitle"))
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
                    TextField(vm.L("搜索会话或字幕...", "Search sessions..."), text: $vm.historySearch)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: vm.historySearch) { _ in
                            vm.refreshHistory()
                        }
                    Button(action: { vm.refreshHistory() }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help(vm.L("刷新历史记录", "Refresh history"))
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)

                if vm.historySessions.isEmpty {
                    Spacer()
                    Text(vm.historySearch.isEmpty
                         ? vm.L("暂无历史记录", "No sessions yet")
                         : vm.L("未找到包含「\(vm.historySearch)」的会话", "No sessions matching \"\(vm.historySearch)\""))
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
                                Text(session.captureModeLabel(isEn: vm.isEnglish))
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
                            Button(vm.L("复制全部译文", "Copy All Translations")) {
                                vm.copySessionSubtitles(sessionId: session.id, kind: .translationsOnly)
                            }
                            Button(vm.L("复制 SRT 字幕内容", "Copy SRT Subtitle Text")) {
                                vm.copySessionSubtitles(sessionId: session.id, kind: .srt)
                            }
                            Button(vm.L("复制双语全文", "Copy Bilingual Text")) {
                                vm.copySessionSubtitles(sessionId: session.id, kind: .bilingual)
                            }
                            Divider()
                            Button(vm.L("导出 SRT 字幕...", "Export SRT Subtitles...")) { vm.exportSubtitlesWithPanel(sessionId: session.id, format: .srt) }
                            if session.audioPath != nil {
                                Button(vm.L("导出 WAV 录音...", "Export WAV Audio...")) { vm.exportRecordingWithPanel(sessionId: session.id) }
                            }
                            Divider()
                            Button(vm.L("删除此会话", "Delete Session"), role: .destructive) { vm.deleteHistorySession(session.id) }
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
                                Text(vm.L("✨ \(histRevisedCount) 条回溯修订", "✨ \(histRevisedCount) refined"))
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
                            .help(vm.L("删除会话", "Delete session"))
                        }

                        HStack(spacing: 10) {
                            Text(vm.L(
                                "\(session.captureModeLabel(isEn: false)) · 时长 \(session.formattedDuration) · 共 \(vm.selectedHistorySegments.count) 条字幕",
                                "\(session.captureModeLabel(isEn: true)) · \(session.formattedDuration) · \(vm.selectedHistorySegments.count) captions"
                            ))
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.58))
                                .lineLimit(1)
                            Spacer()
                            Toggle(vm.L("显示回溯对比", "Show Diff"), isOn: $vm.showRevisionDiff)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.82))
                                .fixedSize()
                            Button(action: {
                                vm.refineSessionTranslations(sessionId: session.id)
                            }) {
                                Label(vm.isRefiningSession ? vm.L("语义精修中...", "Refining...") : vm.L("全篇上下文精修", "Refine All"), systemImage: "sparkles")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .fixedSize()
                            }
                            .buttonStyle(.bordered)
                            .disabled(vm.selectedHistorySegments.isEmpty || vm.isRefiningSession)
                            .help(vm.L("结合每条字幕前后 ±2 句的完整上下文重新审校译文", "Refine all translations using ±2 surrounding sentences"))
                        }
                    }

                    // Built-in WAV audio playback bar
                    if session.audioPath != nil {
                        AudioPlayerBar(player: vm.audioPlayer)
                    }

                    // Clean 2-row Export options card (zero wrapped text or button truncation!)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Picker(vm.L("格式", "Format"), selection: $vm.exportFormat) {
                                ForEach(ExportFormatOption.allCases) { f in Text(f.label(isEn: vm.isEnglish)).tag(f) }
                            }
                            .frame(width: 185)

                            Picker(vm.L("轨道", "Track"), selection: $vm.exportTrack) {
                                ForEach(ExportTrackOption.allCases) { t in Text(t.label(isEn: vm.isEnglish)).tag(t) }
                            }
                            .frame(width: 225)

                            Toggle(vm.L("包含音源标记", "Source Tag"), isOn: $vm.includeSourceTag)
                                .font(.system(size: 12))
                                .fixedSize()

                            Spacer()
                        }

                        HStack(spacing: 8) {
                            Button(action: {
                                vm.copySubtitles(displayedSegments, kind: .translationsOnly)
                            }) {
                                Label(vm.L("复制译文", "Copy Trans"), systemImage: "doc.on.doc")
                            }
                            .buttonStyle(.bordered)
                            .fixedSize()
                            .disabled(displayedSegments.isEmpty)
                            .help(vm.L("一键复制本会话全部翻译内容", "Copy all translations directly"))

                            Button(action: {
                                vm.copySubtitles(displayedSegments, kind: .formatted(vm.exportFormat))
                            }) {
                                let tag = vm.exportFormat.fileExt.uppercased()
                                Label(vm.L("复制 \(tag)", "Copy \(tag)"), systemImage: "captions.bubble")
                            }
                            .buttonStyle(.bordered)
                            .fixedSize()
                            .disabled(displayedSegments.isEmpty)
                            .help(vm.L("按上方所选格式与轨道直接复制字幕文件内容（SRT / VTT / MD / TXT）", "Copy full formatted subtitle file content directly"))

                            Button(vm.L("复制双语", "Copy Bilingual")) {
                                vm.copySubtitles(displayedSegments, kind: .bilingual)
                            }
                            .buttonStyle(.bordered)
                            .fixedSize()
                            .disabled(displayedSegments.isEmpty)

                            Button(vm.L("导出字幕", "Export File")) {
                                vm.exportSubtitlesWithPanel(sessionId: session.id)
                            }
                            .buttonStyle(.borderedProminent)
                            .fixedSize()

                            if session.audioPath != nil {
                                Button(vm.L("导出 WAV", "Export WAV")) {
                                    vm.exportRecordingWithPanel(sessionId: session.id)
                                }
                                .buttonStyle(.bordered)
                                .fixedSize()
                            }

                            Spacer()
                        }
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(10)

                    // Transcript list (text is freely selectable & copyable; click timestamp to seek audio!)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            if displayedSegments.isEmpty {
                                Text(vm.L("此会话未记录到有效语音字幕", "No speech captions recorded in this session"))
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
                                        isEn: vm.isEnglish,
                                        showRevisionDiff: vm.showRevisionDiff,
                                        isRevising: vm.revisingSegmentId == seg.id,
                                        onSeek: session.audioPath != nil ? {
                                            vm.audioPlayer.seek(toSeconds: Double(seg.startMs) / 1000.0)
                                        } : nil,
                                        onCopy: { text in
                                            vm.copyToClipboard(text, notice: vm.L("已复制该条字幕", "Copied subtitle"))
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
                    Text(vm.L("在左侧选择一个历史会话，即可回放录音、查看双语字幕并一键导出", "Select a session on the left to play back audio, view bilingual captions, and export"))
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
                    Text(vm.isRunning ? vm.L("运行中", "Running") : vm.L("当前启用方案", "Active Engine"))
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
                            Text(vm.L("立即应用新配置", "Apply Changes"))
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
                    Section(vm.L("已就绪 · 点击立即切换启用", "Ready · Click to activate")) {
                        ForEach(readyItems) { item in
                            Button(item.id == vm.activeProviderId ? "✓ \(item.name)" : item.name) {
                                vm.activateProvider(item.id)
                            }
                        }
                    }
                    if !unreadyItems.isEmpty {
                        Section(vm.L("尚未配置 · 点击先去填写", "Unconfigured · Click to set up")) {
                            ForEach(unreadyItems) { item in
                                Button(vm.L("\(item.name)（未配置 · 去填写）", "\(item.name) (Setup required)")) {
                                    vm.editingProviderId = item.id
                                    vm.selectedSettingsSubTab = .engine
                                }
                            }
                        }
                    }
                    Divider()
                    Button(vm.L("＋ 新增自定义模型接入...", "+ Add Custom Provider...")) {
                        vm.editingProviderId = "__add_custom__"
                        vm.selectedSettingsSubTab = .engine
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(vm.L("切换启用方案", "Switch Engine"))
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
                .help(vm.L("快速切换当前生效的推理引擎（仅切换已就绪的方案）", "Quickly switch active inference engine"))
            }

            HStack(spacing: 10) {
                engineSlotCard(
                    role: vm.L("语音识别 (ASR)", "Speech Recognition (ASR)"),
                    modelName: vm.activeAsrShortName,
                    isOnline: vm.isAsrOnline,
                    providerTag: vm.activeProviderTagLabel
                )
                engineSlotCard(
                    role: vm.L("实时翻译与回溯 (MT)", "Translation & Lookback (MT)"),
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
                Text(isOnline ? providerTag : vm.L("线下本地", "Local"))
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
                    Text(vm.L("本地语音识别 (ASR) 模型", "Local Speech Recognition (ASR) Models"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text(vm.L("单击卡片即选", "Click card to select"))
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.45))
                }

                let whisperSmall = vm.modelFileSizeLabel("whisper/ggml-small-q5_1.bin")
                let whisperTurbo = vm.modelFileSizeLabel("whisper/ggml-large-v3-turbo-q5_0.bin")
                let sv = vm.modelFileSizeLabel("sense-voice/model.int8.onnx")

                HStack(spacing: 10) {
                    AsrChoiceCard(
                        title: "Whisper Small",
                        subtitle: vm.L("英文 Metal + 中文 ITN 数字增强 · 极速实时", "English Metal + Chinese ITN · Fast realtime"),
                        size: whisperSmall.sizeText,
                        ready: whisperSmall.exists,
                        selected: vm.selectedAsrEngine == "whisper_small",
                        recommended: vm.hardware.recommendedAsr == "whisper_small",
                        isEn: vm.isEnglish,
                        onSelect: { vm.selectedAsrEngine = "whisper_small" }
                    )
                    AsrChoiceCard(
                        title: "Whisper Turbo",
                        subtitle: vm.L("99 语种高精度 · 英文复杂口音首选", "99-language high accuracy · Tough accents"),
                        size: whisperTurbo.sizeText,
                        ready: whisperTurbo.exists,
                        selected: vm.selectedAsrEngine == "whisper_turbo",
                        recommended: vm.hardware.recommendedAsr == "whisper_turbo",
                        isEn: vm.isEnglish,
                        onSelect: { vm.selectedAsrEngine = "whisper_turbo" }
                    )
                    AsrChoiceCard(
                        title: "SenseVoice-Small",
                        subtitle: vm.L("全语种 CPU 极速 ~50ms · 超低功耗", "Ultra-fast ~50ms CPU · Low power"),
                        size: sv.sizeText,
                        ready: sv.exists,
                        selected: vm.selectedAsrEngine == "sensevoice",
                        recommended: vm.hardware.recommendedAsr == "sensevoice",
                        isEn: vm.isEnglish,
                        onSelect: { vm.selectedAsrEngine = "sensevoice" }
                    )
                }

                Divider().background(Color.white.opacity(0.08))

                HStack {
                    Text(vm.L("本地翻译 (MT) 模型", "Local Translation (MT) Models"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text(vm.L("单击整行即选", "Click row to select"))
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.45))
                }

                ForEach(MtModelOption.catalog) { opt in
                    let status = vm.modelFileSizeLabel("translator/\(opt.id)")
                    let isSelected = vm.activeMtModelFilename == opt.id
                    let optTitle = opt.title(isEn: vm.isEnglish)
                    Button(action: {
                        if status.exists {
                            vm.selectedMtModelFile = opt.id
                            vm.statusMessage = vm.isRunning
                                ? vm.L("已切换本地翻译模型为 \(optTitle)（点击顶部「立即应用新配置」生效）", "Selected local MT model \(optTitle) (click \"Apply Changes\" above)")
                                : vm.L("已切换本地翻译模型为 \(optTitle)", "Selected local MT model \(optTitle)")
                        } else if vm.isDownloadingModel == nil {
                            vm.downloadMtModel(opt)
                        }
                    }) {
                        HStack(spacing: 10) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : (status.exists ? "circle" : "icloud.and.arrow.down"))
                                .foregroundColor(isSelected ? .cyan : (status.exists ? .white.opacity(0.5) : .amberFallback))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(optTitle)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    if vm.hardware.recommendedMtFile == opt.id {
                                        Text(vm.L("推荐", "Pick"))
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(.mint)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.mint.opacity(0.18))
                                            .cornerRadius(4)
                                            .fixedSize()
                                    }
                                }
                                Text(opt.desc(isEn: vm.isEnglish))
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
                                Text(isSelected
                                     ? (vm.isMtOnline ? vm.L("已选定", "Selected") : vm.L("使用中", "Active"))
                                     : vm.L("选用", "Use"))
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
                                Text(vm.isDownloadingModel == opt.id ? vm.L("下载中...", "Downloading...") : vm.L("下载", "Download"))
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
                    Text(vm.L(
                        "本机硬件：\(vm.hardware.chipName) · \(vm.hardware.ramGB) GB · \(vm.hardware.gpuLabel(isEn: false))",
                        "Hardware: \(vm.hardware.chipName) · \(vm.hardware.ramGB) GB · \(vm.hardware.gpuLabel(isEn: true))"
                    ))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                    Text(vm.hardware.recommendationReason(isEn: vm.isEnglish))
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(2)
                }
                Spacer()
                Button(action: { vm.applyRecommendedPreset() }) {
                    Label(vm.L("应用推荐", "Auto Pick"), systemImage: "wand.and.stars")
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
                                Text(sub.title(isEn: vm.isEnglish))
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
                                    Text(vm.L("本机离线 / 兜底模型配置（关闭云端 ASR 或断网回退时使用）", "Local / Fallback Models (used when cloud ASR is off or offline)"))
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
                        interfaceLanguageCard
                        overlayAppearanceCard
                        vadTuningCard
                        diagnosticLogCard
                        softwareUpdateCard
                    }
                }
                .padding(20)
            }
        }
    }

    private var interfaceLanguageCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "globe")
                .font(.system(size: 16))
                .foregroundColor(.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.L("界面语言 / Interface Language", "Interface Language / 界面语言"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(.white)
                Text(vm.L("切换应用界面、悬浮窗工具栏与菜单栏语言（实时生效，无需重启）", "Switch app UI, floating overlay, and menu bar language immediately without restarting."))
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.58))
            }
            Spacer()
            Picker("", selection: $vm.appLanguage) {
                ForEach(AppUILanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 185)
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var hotwordsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(vm.L("预置专业热词与直播梗词库", "Built-in Hotwords & Glossaries"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                Text(vm.L(
                    "标有「识别+梗翻 / 术语 / 地名」的词库除提升语音识别外，还会在句中命中时自动注入地道译法（如 Chat→水友们、LiDAR→激光雷达、Aomori→青森），普通句子零额外耗时。",
                    "Packs tagged ASR + Slang / Terms / Places boost speech recognition and auto-inject idiomatic glossary mappings only when matched, with zero overhead on normal sentences."
                ))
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
                                    Text(item.title(isEn: vm.isEnglish))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    if let badge = item.badge(isEn: vm.isEnglish) {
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
                                Text(item.sample(isEn: vm.isEnglish))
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
                Text(vm.L("自定义热词（用逗号分隔，自动保存，下次开始识别生效）：", "Custom Hotwords (comma-separated, auto-saved, applied on next capture):"))
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                TextField(vm.L("例如：Twitch, BabelFloat, 主播昵称, 专属梗...", "e.g. Twitch, BabelFloat, StreamerName, CustomTerm..."), text: $vm.customHotwords)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(12)
    }

    private var overlayAppearanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(vm.L("悬浮窗外观与交互", "Floating Overlay Appearance & Behavior"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)

            HStack {
                Text(vm.L("字幕字号：\(Int(vm.fontSize)) pt", "Font size: \(Int(vm.fontSize)) pt"))
                    .frame(width: 180, alignment: .leading)
                Slider(value: $vm.fontSize, in: 12...24, step: 1)
            }
            HStack {
                Text(vm.L("始终显示上下文：\(vm.subtitleContextLines) 句", "Context lines: \(vm.subtitleContextLines)"))
                    .frame(width: 180, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { Double(vm.subtitleContextLines) },
                        set: { vm.subtitleContextLines = Int($0.rounded()) }
                    ),
                    in: 1...6,
                    step: 1
                )
                Text(vm.subtitleContextLines == 2 ? vm.L("推荐", "Pick") : vm.L("\(vm.subtitleContextLines) 句", "\(vm.subtitleContextLines)L"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.cyan)
                    .frame(width: 38, alignment: .trailing)
            }
            Text(vm.L(
                "悬浮窗沉浸字幕将始终保留最近 \(vm.subtitleContextLines) 句对照，方便随时看上下文，不会因句子较长而被缩成 1 句；也可直接在悬浮窗顶栏「\(vm.subtitleContextLines)句 ⌄」随时调节。",
                "Cinema overlay always keeps the latest \(vm.subtitleContextLines) bilingual sentence(s) visible for context. You can also adjust it from the floating bar."
            ))
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.55))
            HStack {
                Text(vm.L("卡片不透明度：\(Int(vm.overlayOpacity * 100))%", "Card opacity: \(Int(vm.overlayOpacity * 100))%"))
                    .frame(width: 180, alignment: .leading)
                Slider(value: $vm.overlayOpacity, in: 0.35...0.95)
            }
            Toggle(vm.L("沉浸式双语字幕模式（无框透明 · 仅保留文字阴影，鼠标移入自动浮现顶栏）", "Immersive cinema mode (borderless transparent text with soft shadows; toolbar appears on hover)"), isOn: $vm.isImmersiveMode)
            Toggle(vm.L("显示双语原文（关闭则仅显示译文）", "Show original text (turn off for translation only)"), isOn: $vm.showOriginal)
            Toggle(vm.L("在主界面展示回溯修改前后对比", "Show revision before/after diff in main window"), isOn: $vm.showRevisionDiff)
            Toggle(vm.L("鼠标穿透锁定（字幕区穿透防误触 · 右上角可随时解锁或按住 Option ⌥ 临时操作）", "Click-through lock (clicks pass through captions; unlock at top-right or hold Option ⌥)"), isOn: Binding(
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
            Text(vm.L("断句与实时性调节", "Segmentation & Latency Tuning"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)

            Toggle(vm.L("外放回声消除（AEC，防止系统外放被麦克风重复录入）", "Acoustic Echo Cancellation (AEC — prevents speaker bleed into mic)"), isOn: $vm.enableAec)
            HStack {
                Text(vm.L("停顿断句阈值：\(Int(vm.endpointSilenceMs)) ms", "Pause split: \(Int(vm.endpointSilenceMs)) ms"))
                    .frame(width: 180, alignment: .leading)
                Slider(value: $vm.endpointSilenceMs, in: 250...1200, step: 50)
            }
            HStack {
                Text(vm.L("单句最长切分：\(String(format: "%.1f", vm.maxSegmentMs / 1000)) 秒", "Max segment: \(String(format: "%.1f", vm.maxSegmentMs / 1000)) s"))
                    .frame(width: 180, alignment: .leading)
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
                Text(vm.L("性能与诊断日志（自动记录 VAD / ASR / 翻译耗时与错误）", "Performance & Diagnostic Log (VAD / ASR / MT timing & errors)"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Button(vm.L("打开日志", "Open Log")) { vm.openDiagnosticLog() }
                    .buttonStyle(.borderedProminent)
                    .font(.system(size: 11.5, weight: .semibold))
                Button(vm.L("定位目录", "Reveal")) { vm.revealDiagnosticLogFolder() }
                    .buttonStyle(.bordered)
                    .font(.system(size: 11.5))
                Button(vm.L("清空", "Clear")) { vm.clearDiagnosticLog() }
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

    private var softwareUpdateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .foregroundColor(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.L("应用版本与在线更新", "App Version & Software Updates"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white)
                    Text(vm.L(
                        "当前版本：v\(vm.appVersion) (build \(vm.appBuild)) · macos-\(vm.appArch)",
                        "Current: v\(vm.appVersion) (build \(vm.appBuild)) · macos-\(vm.appArch)"
                    ))
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.58))
                }
                Spacer()
                Button(action: {
                    Task { await vm.checkForUpdates(silent: false) }
                }) {
                    Text(vm.checkingUpdate ? vm.L("检查中...", "Checking...") : vm.L("检查更新", "Check Updates"))
                }
                .buttonStyle(.bordered)
                .font(.system(size: 11.5))
                .disabled(vm.checkingUpdate || vm.downloadingUpdate)
            }

            if !vm.updateStatusMessage.isEmpty {
                Text(vm.updateStatusMessage)
                    .font(.system(size: 11.5))
                    .foregroundColor(.cyan)
            }

            if let upd = vm.availableUpdate {
                VStack(alignment: .leading, spacing: 8) {
                    let assetLine = [upd.assetName, upd.formattedSize.isEmpty ? nil : "(\(upd.formattedSize))"]
                        .compactMap { $0 }
                        .joined(separator: " ")
                    Text(vm.L("最新版本：\(upd.tagName) \(assetLine)", "Latest: \(upd.tagName) \(assetLine)"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.cyan)

                    if !upd.releaseNotes.isEmpty {
                        ScrollView {
                            Text(upd.releaseNotes)
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.76))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 110)
                    }

                    if vm.downloadingUpdate {
                        ProgressView(value: vm.updateDownloadProgress)
                            .progressViewStyle(.linear)
                        HStack {
                            Spacer()
                            Button(vm.L("暂停下载", "Pause")) { vm.cancelUpdateDownload() }
                                .buttonStyle(.bordered)
                                .font(.system(size: 11.5))
                        }
                    } else {
                        HStack(spacing: 8) {
                            if let p = vm.downloadedUpdatePath, FileManager.default.fileExists(atPath: p) {
                                Button(vm.L("打开已下载安装包 (.dmg)", "Open Downloaded .dmg")) {
                                    vm.openDownloadedUpdate()
                                }
                                .buttonStyle(.borderedProminent)
                                .font(.system(size: 11.5, weight: .semibold))

                                Button(vm.L("在 Finder 中显示", "Reveal in Finder")) {
                                    vm.revealDownloadedUpdate()
                                }
                                .buttonStyle(.bordered)
                                .font(.system(size: 11.5))
                            } else {
                                Button(vm.L("下载并打开安装包 (.dmg)", "Download & Open .dmg")) {
                                    vm.downloadAndOpenUpdate()
                                }
                                .buttonStyle(.borderedProminent)
                                .font(.system(size: 11.5, weight: .semibold))
                            }
                            Button(vm.L("打开 GitHub 发布页", "Open Release Page")) {
                                vm.openUpdateReleasePage()
                            }
                            .buttonStyle(.bordered)
                            .font(.system(size: 11.5))
                        }
                    }
                }
                .padding(12)
                .background(Color.cyan.opacity(0.08))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.cyan.opacity(0.32), lineWidth: 1)
                )
            } else {
                Button(vm.L("前往 GitHub Releases 查看全部版本", "View all releases on GitHub")) {
                    vm.openUpdateReleasePage()
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }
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
    var isEn: Bool = false
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(selected ? accent : .white.opacity(0.4))
                    Text(preset.title(isEn: isEn))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(preset.badge(isEn: isEn))
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.18))
                        .cornerRadius(4)
                        .fixedSize()
                }
                Text(preset.desc(isEn: isEn))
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
            Text(vm.L("模型与 API 服务商配置", "Model & API Provider Config"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .fixedSize()
            Text(vm.L("单击仅切换下方配置面板，不影响上方运行方案", "Click to edit below without changing active engine"))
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
                    Text(adding ? vm.L("取消新增", "Cancel") : vm.L("自定义接入", "Add Custom"))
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
            .help(vm.L("接入 DeepSeek、OpenAI / 中转站、阿里云百炼、OpenRouter、本地 Ollama 等兼容接口", "Connect DeepSeek, OpenAI, DashScope, OpenRouter, local Ollama, etc."))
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
                                Text(vm.L("使用中", "Active"))
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundColor(.green)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.green.opacity(0.2))
                                    .cornerRadius(4)
                                    .fixedSize()
                            } else if !item.isReady {
                                Text(vm.L("未配置", "Setup"))
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(.orange)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.orange.opacity(0.18))
                                    .cornerRadius(4)
                                    .fixedSize()
                            } else {
                                Text(vm.L("已就绪", "Ready"))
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
            if item.id == "local" { return vm.L("纯离线本地", "Offline Local") }
            if item.isCustom { return item.isOnline ? vm.L("自定义 OpenAI 兼容", "Custom OpenAI API") : vm.L("自定义本地服务", "Self-Hosted Local") }
            return vm.L("内置云端 API", "Built-in Cloud API")
        }()

        return HStack(spacing: 10) {
            Image(systemName: item.icon)
                .font(.system(size: 13))
                .foregroundColor(item.tint)
            Text(vm.L("正在配置：\(item.name)", "Configuring: \(item.name)"))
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
                    Text(vm.L("当前使用中", "Active Now"))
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
                        Text(vm.L("启用此方案", "Activate"))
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
                    Text(vm.providerNotReadyReason(item.id) ?? vm.L("完善下方配置后即可启用", "Complete setup below to activate"))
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
    private var providerLabel: String { isGroq ? "Groq" : vm.L("硅基流动", "SiliconFlow") }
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
        let masked = currentKey.count > 8 ? "\(currentKey.prefix(4))••••\(currentKey.suffix(4))" : vm.L("已保存", "Saved")
        return HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .font(.system(size: 11))
                .foregroundColor(.green)
            Text(vm.L("\(providerLabel) API Key 已配置（\(masked)）", "\(providerLabel) API Key saved (\(masked))"))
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
                    Text(isTestingThis ? vm.L("测通中...", "Testing...") : vm.L("测试连接", "Test"))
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
                Text(vm.L("修改 Key / 地址", "Edit Key / URL"))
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
        let placeholder = isGroq
            ? vm.L("粘贴你的 Groq API Key（gsk_...）", "Paste your Groq API Key (gsk_...)")
            : vm.L("粘贴你的硅基流动 API Key（sk-...）", "Paste your SiliconFlow API Key (sk-...)")
        let keyUrl = isGroq ? "https://console.groq.com/keys" : "https://cloud.siliconflow.cn/account/ak"
        let defaultUrl = isGroq ? "https://api.groq.com/openai/v1" : "https://api.siliconflow.cn/v1"
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(vm.L("API Key：", "API Key:"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 78, alignment: .leading)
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
                .help(revealApiKey ? vm.L("隐藏 API Key", "Hide API Key") : vm.L("显示 API Key", "Show API Key"))

                Button(vm.L("获取免费 Key ↗", "Get Free Key ↗")) {
                    if let url = URL(string: keyUrl) {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .font(.system(size: 11))
            }

            HStack(spacing: 8) {
                Text(vm.L("Base URL：", "Base URL:"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 78, alignment: .leading)
                TextField(defaultUrl, text: baseUrlBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                Button(vm.L("重置默认", "Reset")) {
                    baseUrlBinding.wrappedValue = defaultUrl
                }
                .font(.system(size: 11))
                if hasSavedKey {
                    Button(vm.L("收起", "Collapse")) {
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
                Toggle(vm.L("使用 \(providerLabel) 语音识别（ASR）", "Use \(providerLabel) Speech Recognition (ASR)"), isOn: useAsrBinding)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Text(isGroq ? vm.L("支持热词 + 跨句上下文 + 语种检测", "Hotwords + cross-sentence prompt + lang ID") : "POST /audio/transcriptions")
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
                            isEn: vm.isEnglish,
                            onSelect: { asrModelBinding.wrappedValue = preset.id }
                        )
                    }
                }
                HStack(spacing: 8) {
                    Text(vm.L("ASR 模型 ID：", "ASR Model ID:"))
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.65))
                    TextField(placeholder, text: asrModelBinding)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }
            } else {
                Text(vm.L(
                    "推荐保持关闭：自动搭配本机「\(vm.localAsrShortName)」Metal 离线识别 + \(providerLabel) 云端翻译（英/日文准确度远高于云端 SenseVoiceSmall，且零超时）。",
                    "Recommended off on Mac: pairs local \"\(vm.localAsrShortName)\" Metal ASR with \(providerLabel) cloud MT (far higher EN/JA accuracy and zero timeouts)."
                ))
                    .font(.system(size: 11))
                    .foregroundColor(.cyan.opacity(0.85))
            }
        }
    }

    private var mtSection: some View {
        let presets = isGroq ? SiliconFlowModelPreset.groqMtPresets : SiliconFlowModelPreset.mtPresets
        let placeholder = isGroq
            ? vm.L("qwen/qwen3-32b 或 llama-3.3-70b-versatile", "qwen/qwen3-32b or llama-3.3-70b-versatile")
            : vm.L("Qwen/Qwen2.5-7B-Instruct 或其他硅基流动模型 ID", "Qwen/Qwen2.5-7B-Instruct or other SiliconFlow model ID")
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle(vm.L("使用 \(providerLabel) 翻译与上下文语义回溯（MT）", "Use \(providerLabel) Translation & Lookback (MT)"), isOn: useMtBinding)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Text(vm.L("POST /chat/completions (SSE流式)", "POST /chat/completions (SSE Stream)"))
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
                            isEn: vm.isEnglish,
                            onSelect: { mtModelBinding.wrappedValue = preset.id }
                        )
                    }
                }
                HStack(spacing: 8) {
                    Text(vm.L("翻译模型 ID（支持自定义）：", "MT Model ID (customizable):"))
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
                Toggle(vm.L("云端限流或断网时自动无缝回退本地模型", "Auto-fallback to local models on rate limit or disconnect"), isOn: $vm.cloudFallbackToLocal)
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
                        Text(isTestingThis ? vm.L("测通中...", "Testing...") : vm.L("测试 \(providerLabel) 连接", "Test \(providerLabel)"))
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
                Text(vm.L("新增自定义 OpenAI 兼容模型接入", "Add Custom OpenAI-Compatible Provider"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Text(vm.L(
                    "支持 DeepSeek、OpenAI / 各类中转站、阿里云百炼、OpenRouter 及本地 Ollama / LM Studio / vLLM 等标准 OpenAI 协议接口。添加与编辑期间不会影响当前运行方案。",
                    "Supports DeepSeek, OpenAI / proxies, DashScope, OpenRouter, and local Ollama / LM Studio / vLLM endpoints. Adding or editing does not interrupt your active engine."
                ))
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
                                Text(tpl.title(isEn: vm.isEnglish))
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(tpl.useAsr ? vm.L("ASR + 翻译", "ASR + MT") : vm.L("翻译 + 本地识别", "MT + Local ASR"))
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(tpl.useAsr ? .mint : .cyan)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((tpl.useAsr ? Color.mint : Color.cyan).opacity(0.16))
                                    .cornerRadius(4)
                                    .fixedSize()
                            }
                            Text(tpl.subtitle(isEn: vm.isEnglish))
                                .font(.system(size: 11))
                                .foregroundColor(.white.opacity(0.65))
                                .lineLimit(1)
                            Text(tpl.baseUrl == "https://" ? vm.L("自定义 Base URL · 模型 ID", "Custom Base URL · Model ID") : tpl.baseUrl)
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
                        Text(vm.L("接入名称：", "Name:"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 82, alignment: .leading)
                        TextField(vm.L("如 DeepSeek 官方 / 公司内网网关 / 本地 Ollama", "e.g. DeepSeek API / Self-Hosted Gateway / Local Ollama"), text: fieldBinding(\.name, default: ""))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    }

                    HStack(spacing: 8) {
                        Text(vm.L("Base URL：", "Base URL:"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 82, alignment: .leading)
                        TextField(vm.L("https://api.deepseek.com/v1 或 http://localhost:11434/v1", "https://api.deepseek.com/v1 or http://localhost:11434/v1"), text: fieldBinding(\.baseUrl, default: ""))
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                        if cfg.isLocalHostEndpoint {
                            Text(vm.L("本机地址 · 免 Key", "Localhost · No Key"))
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
                        Text(vm.L("API Key：", "API Key:"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 82, alignment: .leading)
                        let keyPlaceholder = cfg.isLocalHostEndpoint
                            ? vm.L("本机服务可留空（如 Ollama / LM Studio）", "Optional for localhost (e.g. Ollama / LM Studio)")
                            : vm.L("粘贴该服务商的 API Key（sk-...）", "Paste provider API Key (sk-...)")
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
                        .help(revealApiKey ? vm.L("隐藏 API Key", "Hide API Key") : vm.L("显示 API Key", "Show API Key"))
                    }
                }

                Divider().background(Color.white.opacity(0.08))

                // Translation (MT) slot
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle(vm.L("使用此接口进行翻译与上下文语义回溯（MT）", "Use this endpoint for Translation & Lookback (MT)"), isOn: fieldBinding(\.useMt, default: true))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("POST /chat/completions")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    if cfg.useMt {
                        HStack(spacing: 8) {
                            Text(vm.L("翻译模型 ID：", "MT Model ID:"))
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.75))
                                .frame(width: 90, alignment: .leading)
                            TextField(vm.L("如 deepseek-chat、gpt-4o-mini、qwen-turbo、qwen2.5:7b", "e.g. deepseek-chat, gpt-4o-mini, qwen-turbo, qwen2.5:7b"), text: fieldBinding(\.mtModel, default: ""))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                    }
                }

                Divider().background(Color.white.opacity(0.08))

                // Speech Recognition (ASR) slot
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle(vm.L("使用此接口进行语音识别（ASR，可选）", "Use this endpoint for Speech Recognition (ASR, optional)"), isOn: fieldBinding(\.useAsr, default: false))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.white)
                        Spacer()
                        Text("POST /audio/transcriptions")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    if cfg.useAsr {
                        HStack(spacing: 8) {
                            Text(vm.L("ASR 模型 ID：", "ASR Model ID:"))
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.75))
                                .frame(width: 90, alignment: .leading)
                            TextField(vm.L("如 whisper-1、whisper-large-v3-turbo", "e.g. whisper-1, whisper-large-v3-turbo"), text: fieldBinding(\.asrModel, default: ""))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "desktopcomputer")
                                .font(.system(size: 11))
                                .foregroundColor(.cyan)
                            Text(vm.L(
                                "关闭云端识别时，将自动用本机「\(vm.localAsrShortName)」离线识别 + 此接口翻译（推荐 DeepSeek / Ollama / 百炼用户保持关闭）",
                                "When off, pairs local \"\(vm.localAsrShortName)\" ASR with this MT endpoint (recommended for DeepSeek / Ollama / DashScope)."
                            ))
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
                        Toggle(vm.L("接口异常或断网时自动无缝回退本地模型", "Auto-fallback to local models on error or disconnect"), isOn: fieldBinding(\.fallbackToLocal, default: true))
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.85))
                        Spacer()

                        Button(action: { vm.deleteCustomProvider(id: providerId) }) {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                Text(vm.L("删除接入", "Delete"))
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
                                Text(isTestingThis ? vm.L("测通中...", "Testing...") : vm.L("测试连接", "Test"))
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
    var isEn: Bool = false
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
                                .help(isEn ? "Jump to this timestamp in audio" : "跳转到该时间点回听录音")
                            } else {
                                Text(seg.formattedTime)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.4))
                                    .padding(.top, 2)
                            }
                            Text(seg.sourceBadge(isEn: isEn))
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
                                        Text(seg.revisionBadgeText(isEn: isEn))
                                            .font(.system(size: 9, weight: .semibold))
                                    }
                                    .foregroundColor(accentColor)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(accentColor.opacity(0.18))
                                    .cornerRadius(4)
                                }
                                .buttonStyle(.plain)
                                .help(isEn ? "Click to toggle before/after diff" : "点击收起修改前后对比")
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                if effectiveShowDiff, seg.hasSourceRevision, let prevSrc = seg.prevSourceText {
                                    HStack(alignment: .top, spacing: 4) {
                                        Text(isEn ? "Orig before:" : "原文前:")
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
                                    Text(isEn ? "Trans before:" : "译文前:")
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
                        .help(isEn ? "Refine translation with ±2 surrounding sentences" : "结合前后句（±2句）上下文重新语义精修此条译文")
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
                        .help(isEn ? "Edit original or translation (with optional context re-translation)" : "回溯修改原文或译文（支持改原文后自动重翻）")
                    }
                    if let onCopy {
                        if hasDistinctTranslation {
                            Button(action: {
                                onCopy(seg.translatedText)
                            }) {
                                Text(isEn ? "T" : "译")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(.cyan.opacity(0.85))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.cyan.opacity(0.14))
                                    .cornerRadius(3.5)
                            }
                            .buttonStyle(.plain)
                            .help(isEn ? "Copy translation only" : "仅复制本条译文")
                        }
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
                        .help(isEn ? "Copy bilingual subtitle" : "复制本条双语字幕")
                    }
                }
                .padding(.top, 2)
            }

            // Inline Retroactive Revision Editor for BOTH Original & Translation
            if isEditing, let onRevise {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isEn ? "Edit Original (Recognized Text)" : "修改原文（识别内容）")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.cyan.opacity(0.9))
                        TextField(isEn ? "Enter corrected original text..." : "输入修正后的原文...", text: $draftSource)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isEn ? "Edit Translation (leave blank to keep original only)" : "修改译文（翻译结果，留空则仅保留原文）")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.mint.opacity(0.9))
                        TextField(isEn ? "Enter corrected translation..." : "输入修正后的译文...", text: $draftTranslated)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                    }
                    HStack(spacing: 8) {
                        Button(isEn ? "Save" : "保存修改") {
                            onRevise(draftSource, draftTranslated, false)
                            isEditing = false
                        }
                        .buttonStyle(.bordered)
                        .disabled(isRevising || draftSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button(action: {
                            onRevise(draftSource, draftTranslated, true)
                            isEditing = false
                        }) {
                            Label(isEn ? "Save & Re-translate" : "保存并结合上下文重翻", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isRevising || draftSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Spacer()

                        Button(isEn ? "Cancel" : "取消") {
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
    var isEn: Bool = false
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
                    Text(ready ? (isEn ? "Ready · \(size)" : "已内置 · \(size)") : (isEn ? "Missing" : "未找到"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(ready ? .green : .yellow)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if recommended {
                        Text(isEn ? "Pick" : "推荐")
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

/// Native AppKit drag surface so dragging the floating toolbar or minimized pill moves
/// the window smoothly while keeping the subtitle text area 100% dedicated to text selection & Copy.
struct WindowDragSurface: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragView {
        DragView()
    }

    func updateNSView(_ nsView: DragView, context: Context) {}
}

/// Floating subtitle line wrapper that keeps native drag-to-select (`⌘C` copyable) AND
/// shows subtle 1-click Copy buttons (`译`/`T` and Bilingual) on hover.
struct FloatingSubtitleLineView: View {
    let seg: LiveSubtitle
    let fontSize: CGFloat
    let showOriginal: Bool
    let isCinema: Bool
    let isLatest: Bool
    let isEn: Bool
    let allowHoverActions: Bool
    let onCopyTranslation: () -> Void
    let onCopyBilingual: () -> Void

    @State private var isHovered: Bool = false

    private var hasDistinctTranslation: Bool {
        !seg.translatedText.isEmpty && seg.translatedText != seg.sourceText
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if isCinema {
                VStack(alignment: .center, spacing: 2) {
                    if showOriginal || !hasDistinctTranslation {
                        Text(seg.sourceText)
                            .font(.system(
                                size: hasDistinctTranslation ? max(12, fontSize - 1) : (fontSize + 1),
                                weight: hasDistinctTranslation ? .medium : .semibold
                            ))
                            .italic(seg.isDraft && !hasDistinctTranslation)
                            .foregroundColor(.white.opacity(isLatest ? (hasDistinctTranslation ? 0.90 : 0.98) : 0.72))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .shadow(color: .black.opacity(0.98), radius: 1.5, x: 0, y: 1)
                            .shadow(color: .black.opacity(0.90), radius: 5, x: 0, y: 2)
                            .shadow(color: .black.opacity(0.65), radius: 12, x: 0, y: 3)
                    }
                    if hasDistinctTranslation {
                        Text(seg.translatedText)
                            .font(.system(size: fontSize + 2, weight: isLatest ? .bold : .semibold))
                            .foregroundColor(.white.opacity(isLatest ? (seg.isDraft ? 0.96 : 1.0) : 0.82))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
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
            } else {
                VStack(alignment: .leading, spacing: 2.5) {
                    if showOriginal || !hasDistinctTranslation {
                        Text(seg.sourceText)
                            .font(.system(
                                size: hasDistinctTranslation ? (fontSize - 2) : fontSize,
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
                            .font(.system(size: fontSize, weight: .medium))
                            .foregroundColor(.white)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .padding(.trailing, (allowHoverActions && isHovered) ? 54 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if allowHoverActions && isHovered {
                HStack(spacing: 4) {
                    if hasDistinctTranslation {
                        Button(action: onCopyTranslation) {
                            Text(isEn ? "T" : "译")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.cyan)
                                .frame(width: 20, height: 20)
                                .background(Color(red: 0.08, green: 0.12, blue: 0.18).opacity(0.92))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.cyan.opacity(0.45), lineWidth: 0.8))
                                .cornerRadius(5)
                        }
                        .buttonStyle(.plain)
                        .help(isEn ? "Copy translation" : "复制此条译文")
                    }
                    Button(action: onCopyBilingual) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.92))
                            .frame(width: 20, height: 20)
                            .background(Color(red: 0.10, green: 0.12, blue: 0.16).opacity(0.92))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.22), lineWidth: 0.8))
                            .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help(isEn ? "Copy subtitle line" : "复制此条双语字幕")
                }
                .padding(.top, 2)
                .padding(.trailing, isCinema ? 6 : 2)
            }
        }
        .onHover { inside in
            isHovered = inside
        }
    }
}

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
                .help(vm.L("展开实时字幕悬浮窗", "Expand floating subtitle overlay"))
            }
            .padding(.horizontal, 12)
            .frame(width: 132, height: 40)
            .background(WindowDragSurface())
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
                Text(vm.L("⌥ 临时解锁", "⌥ Unlocked"))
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
                .frame(maxWidth: .infinity, minHeight: 20)
                .background(WindowDragSurface())

            Button(action: { vm.isImmersiveMode.toggle() }) {
                HStack(spacing: 3) {
                    Image(systemName: vm.isImmersiveMode ? "film.fill" : "film")
                        .font(.system(size: 10.5))
                    Text(vm.L("字幕", "Cinema"))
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
            .help(vm.isImmersiveMode
                  ? vm.L("切换回卡片模式（当前：沉浸式无框阴影字幕）", "Switch to card mode (currently immersive borderless cinema)")
                  : vm.L("切换为沉浸式字幕模式（无框透明 + 柔和文字阴影）", "Switch to immersive borderless subtitle mode"))

            Button(action: { vm.autoFollowLive.toggle() }) {
                HStack(spacing: 3) {
                    Image(systemName: vm.autoFollowLive ? "arrow.down.to.line.circle.fill" : "arrow.down.to.line")
                        .font(.system(size: 10.5))
                    Text(vm.L("实时", "Live"))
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
            .help(vm.autoFollowLive
                  ? vm.L("默认实时跟随正在说的内容（点击暂停滚动回看）", "Auto-following live speech (click to scroll history)")
                  : vm.L("点击恢复自动跟随最新字幕", "Click to resume auto-follow"))

            Button(action: { vm.toggleClickThrough() }) {
                Image(systemName: vm.isClickThrough ? "lock.fill" : "lock.open")
                    .font(.system(size: 12))
                    .foregroundColor(vm.isClickThrough ? .cyan : .white.opacity(0.78))
            }
            .buttonStyle(.plain)
            .help(vm.L("鼠标穿透锁定", "Click-through lock"))

            floatingCopyMenu

            moreActionsMenu

            Button(action: { vm.toggleStartStop() }) {
                Image(systemName: vm.isRunning ? "stop.circle.fill" : "play.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(vm.isRunning ? .red : .green)
            }
            .buttonStyle(.plain)
            .help(vm.isRunning ? vm.L("停止", "Stop") : vm.L("开始实时字幕", "Start live subtitles"))

            Button(action: { vm.setOverlayVisible(false) }) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.72))
            }
            .buttonStyle(.plain)
            .help(vm.L("隐藏悬浮窗（主界面或菜单栏可重新打开）", "Hide floating overlay (reopen from main window or menu bar)"))
        }
        .foregroundColor(.white.opacity(0.88))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            ZStack {
                vm.isImmersiveMode
                    ? Color(red: 0.06, green: 0.08, blue: 0.12).opacity(0.84)
                    : Color.white.opacity(0.08)
                WindowDragSurface()
            }
        )
    }

    private var floatingCopyMenu: some View {
        Menu {
            if let last = transcript.segments.last {
                let hasTr = !last.translatedText.isEmpty && last.translatedText != last.sourceText
                if hasTr {
                    Button(vm.L("复制最新一条译文", "Copy Latest Translation")) {
                        vm.copyToClipboard(last.translatedText, notice: vm.L("已复制最新译文", "Copied latest translation"))
                    }
                }
                Button(vm.L("复制最新一条双语", "Copy Latest Bilingual")) {
                    let txt = hasTr ? "\(last.sourceText)\n\(last.translatedText)" : last.sourceText
                    vm.copyToClipboard(txt, notice: vm.L("已复制最新字幕", "Copied latest subtitle"))
                }
                Divider()
            }
            Button(vm.L("复制全部译文", "Copy All Translations")) {
                vm.copySubtitles(transcript.segments, kind: .translationsOnly)
            }
            Button(vm.L("复制全部双语字幕", "Copy All Bilingual")) {
                vm.copySubtitles(transcript.segments, kind: .bilingual)
            }
            Button(vm.L("复制全部原文", "Copy All Originals")) {
                vm.copySubtitles(transcript.segments, kind: .originalsOnly)
            }
            Divider()
            Button(vm.L("复制 SRT 字幕内容", "Copy SRT Subtitle Text")) {
                vm.copySubtitles(transcript.segments, kind: .srt)
            }
        } label: {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 11.5))
                .foregroundColor(transcript.segments.isEmpty ? .white.opacity(0.35) : .white.opacity(0.86))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(transcript.segments.isEmpty)
        .help(vm.L("一键复制译文 / 双语 / SRT 字幕（正文也支持鼠标直接划选 ⌘C 复制）", "Copy translations, bilingual text, or SRT (text below is also directly selectable with ⌘C)"))
    }

    private func providerMenuLabel(_ item: ProviderListItem) -> String {
        let prefix = vm.activeProviderId == item.id ? "✓ " : ""
        let emoji: String = {
            if item.id == "local" { return "💻 " }
            if item.id == "siliconflow" { return "☁️ " }
            if item.id == "groq" { return "⚡ " }
            return item.isOnline ? "🔌 " : "🖥️ "
        }()
        let suffix = item.isReady ? "" : vm.L("（未配置 · 去填写）", " (Setup required)")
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
            Button(vm.L("➕ 新增自定义模型接入...", "➕ Add Custom Provider...")) {
                vm.editingProviderId = "__add_custom__"
                vm.selectedSettingsSubTab = .engine
                vm.showMainWindow(tab: .settings)
            }
            Button(vm.L("⚙️ 打开模型与 API 配置...", "⚙️ Open Model & API Settings...")) {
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
        .help(vm.L("当前推理引擎（点击一键切换已配置的方案，未配置项点击跳转填写且不影响当前方案）", "Active inference engine (click to switch configured providers)"))
    }

    private var captureModeMenu: some View {
        Menu {
            ForEach(CaptureModeOption.allCases) { opt in
                Button(opt.label(isEn: vm.isEnglish)) { vm.captureMode = opt }
            }
            Divider()
            Menu(vm.L("切换启用方案（本地 / 云端 / 自定义）", "Switch Engine (Local / Cloud / Custom)")) {
                ForEach(vm.allProviders) { item in
                    Button(providerMenuLabel(item)) {
                        vm.activateProvider(item.id)
                    }
                }
                Divider()
                Button(vm.L("➕ 新增自定义模型接入...", "➕ Add Custom Provider...")) {
                    vm.editingProviderId = "__add_custom__"
                    vm.selectedSettingsSubTab = .engine
                    vm.showMainWindow(tab: .settings)
                }
                Button(vm.L("⚙️ 配置云端 API Key 与模型...", "⚙️ Configure API Key & Models...")) {
                    vm.selectedSettingsSubTab = .engine
                    vm.showMainWindow(tab: .settings)
                }
            }
            Divider()
            Menu(vm.L("选择麦克风", "Select Microphone")) {
                Button(vm.selectedMicId == nil ? vm.L("✓ 系统默认麦克风", "✓ System Default Microphone") : vm.L("系统默认麦克风", "System Default Microphone")) {
                    vm.selectedMicId = nil
                }
                ForEach(vm.microphones) { mic in
                    Button(vm.selectedMicId == mic.id ? "✓ \(mic.name)" : mic.name) {
                        vm.selectedMicId = mic.id
                    }
                }
                Divider()
                Button(vm.L("刷新麦克风列表", "Refresh Microphones")) { vm.refreshMics() }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "waveform").font(.system(size: 10))
                Text(vm.captureMode.label(isEn: vm.isEnglish))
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
            case "zh": return vm.L("中文", "ZH")
            case "en": return "EN"
            case "ja": return vm.L("日文", "JA")
            case "ko": return vm.L("韩文", "KO")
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
                Text(vm.L("译→\(shortTarget)", "→\(shortTarget)"))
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
                    case 1: return vm.L("1 句（极简单句）", "1 line (Minimal)")
                    case 2: return vm.L("2 句（推荐 · 上文 + 当前）", "2 lines (Recommended · Context + Current)")
                    case 3: return vm.L("3 句（三句上下文）", "3 lines (3-sentence context)")
                    case 4: return vm.L("4 句（四句上下文）", "4 lines (4-sentence context)")
                    case 5: return vm.L("5 句（五句完整语境）", "5 lines (Extended context)")
                    default: return vm.L("6 句（六句长上下文）", "6 lines (Full context)")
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
            Button(vm.autoFollowLive
                   ? vm.L("📜 展开滚动历史（查看全部 60 句）", "📜 Scrollable History (up to 60 lines)")
                   : vm.L("✓ 滚动历史模式（点击恢复实时跟随）", "✓ History Scroll Mode (click to resume Live)")) {
                vm.autoFollowLive.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "text.justify.left").font(.system(size: 9.5))
                Text(vm.L("\(vm.subtitleContextLines)句", "\(vm.subtitleContextLines)L"))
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
        .help(vm.L("调节悬浮窗始终显示的上下文句数（默认 2 句，可调 1~6 句）", "Adjust always-visible context lines (1–6, default 2)"))
    }

    private var moreActionsMenu: some View {
        Menu {
            Button(vm.L("增大字幕字号 (A+)  当前 \(Int(vm.fontSize))pt", "Larger Font (A+)  Now \(Int(vm.fontSize))pt")) {
                vm.fontSize = min(30, vm.fontSize + 1)
            }
            Button(vm.L("减小字幕字号 (A-)", "Smaller Font (A-)")) {
                vm.fontSize = max(11, vm.fontSize - 1)
            }
            Divider()
            Button(vm.L("增加上下文句数 (+1)  当前 \(vm.subtitleContextLines) 句", "More Context Lines (+1)  Now \(vm.subtitleContextLines)")) {
                vm.subtitleContextLines = min(6, vm.subtitleContextLines + 1)
            }
            Button(vm.L("减少上下文句数 (-1)", "Fewer Context Lines (-1)")) {
                vm.subtitleContextLines = max(1, vm.subtitleContextLines - 1)
            }
            Divider()
            Button(vm.showOriginal ? vm.L("✓ 双语显示（原文 + 译文）", "✓ Bilingual (Original + Translation)") : vm.L("双语显示（原文 + 译文）", "Bilingual (Original + Translation)")) {
                vm.showOriginal = true
            }
            Button(!vm.showOriginal ? vm.L("✓ 仅显示译文", "✓ Translation Only") : vm.L("仅显示译文", "Translation Only")) {
                vm.showOriginal = false
            }
            Divider()
            Menu(vm.L("🌐 界面语言 (Language)", "🌐 Interface Language")) {
                ForEach(AppUILanguage.allCases) { lang in
                    Button(vm.appLanguage == lang ? "✓ \(lang.displayName)" : lang.displayName) {
                        vm.appLanguage = lang
                    }
                }
            }
            Divider()
            Button(vm.L("复制全部译文", "Copy All Translations")) {
                vm.copySubtitles(transcript.segments, kind: .translationsOnly)
            }
            .disabled(transcript.segments.isEmpty)
            Button(vm.L("复制 SRT 字幕内容", "Copy SRT Subtitle Text")) {
                vm.copySubtitles(transcript.segments, kind: .srt)
            }
            .disabled(transcript.segments.isEmpty)
            Divider()
            Button(vm.isExpanded ? vm.L("收起导出栏", "Hide Export Bar") : vm.L("展开导出栏（SRT / MD / WAV）", "Show Export Bar (SRT / MD / WAV)")) {
                vm.toggleExpanded()
            }
            Button(vm.L("收起为迷你悬浮胶囊", "Minimize to Floating Pill")) {
                vm.toggleMinimizedPill()
            }
            Divider()
            Button(vm.L("打开主界面与模型配置...", "Open Main Window & Settings...")) {
                vm.showMainWindow(tab: .settings)
            }
            Button(vm.L("查看历史记录...", "View History...")) {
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
        .help(vm.L("更多设置：字号 A+/A-、双语/仅译文、界面语言、导出、主界面", "More options: font size, bilingual, UI language, export, settings"))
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
                                    Text(vm.isRunning
                                         ? vm.L("正在监听，说话后自动显示无框双语字幕...", "Listening — borderless bilingual subtitles will appear as speech starts...")
                                         : vm.L("点击 ▶ 开始实时双语字幕", "Click ▶ to start live bilingual subtitles"))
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
                                        FloatingSubtitleLineView(
                                            seg: seg,
                                            fontSize: vm.fontSize,
                                            showOriginal: vm.showOriginal,
                                            isCinema: true,
                                            isLatest: isLatest,
                                            isEn: vm.isEnglish,
                                            allowHoverActions: !vm.isClickThrough,
                                            onCopyTranslation: {
                                                vm.copyToClipboard(seg.translatedText, notice: vm.L("已复制该条译文", "Copied translation"))
                                            },
                                            onCopyBilingual: {
                                                let txt = hasDistinctTranslation ? "\(seg.sourceText)\n\(seg.translatedText)" : seg.sourceText
                                                vm.copyToClipboard(txt, notice: vm.L("已复制该条字幕", "Copied subtitle"))
                                            }
                                        )
                                        .contextMenu {
                                            if hasDistinctTranslation {
                                                Button(vm.L("复制此条译文", "Copy Translation")) {
                                                    vm.copyToClipboard(seg.translatedText, notice: vm.L("已复制该条译文", "Copied translation"))
                                                }
                                            }
                                            Button(vm.L("复制此条双语字幕", "Copy Bilingual Line")) {
                                                let txt = hasDistinctTranslation ? "\(seg.sourceText)\n\(seg.translatedText)" : seg.sourceText
                                                vm.copyToClipboard(txt, notice: vm.L("已复制该条字幕", "Copied subtitle"))
                                            }
                                            Divider()
                                            Button(vm.L("复制全部译文", "Copy All Translations")) {
                                                vm.copySubtitles(transcript.segments, kind: .translationsOnly)
                                            }
                                            Button(vm.L("复制 SRT 字幕内容", "Copy SRT Subtitle Text")) {
                                                vm.copySubtitles(transcript.segments, kind: .srt)
                                            }
                                        }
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
                            Text(vm.isRunning
                                 ? vm.L("正在监听（\(vm.captureMode.label(isEn: false))），说话或播放声音后实时出字幕...", "Listening (\(vm.captureMode.label(isEn: true))) — speak or play audio to see live subtitles...")
                                 : vm.L("点击右上角 ▶ 开始实时字幕（拖拽四角可自由缩放）", "Click ▶ at top-right to start live subtitles (drag corners to resize)"))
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
                                FloatingSubtitleLineView(
                                    seg: seg,
                                    fontSize: vm.fontSize,
                                    showOriginal: vm.showOriginal,
                                    isCinema: false,
                                    isLatest: seg.id == visible.last?.id,
                                    isEn: vm.isEnglish,
                                    allowHoverActions: !vm.isClickThrough,
                                    onCopyTranslation: {
                                        vm.copyToClipboard(seg.translatedText, notice: vm.L("已复制该条译文", "Copied translation"))
                                    },
                                    onCopyBilingual: {
                                        let txt = hasDistinctTranslation ? "\(seg.sourceText)\n\(seg.translatedText)" : seg.sourceText
                                        vm.copyToClipboard(txt, notice: vm.L("已复制该条字幕", "Copied subtitle"))
                                    }
                                )
                                .contextMenu {
                                    if !seg.isDraft {
                                        Button(vm.L("修改此条原文 / 译文...", "Edit Original / Translation...")) {
                                            vm.openEditorForLiveSegment(seg.id)
                                        }
                                        if let sid = vm.activeSessionId, !seg.translatedText.isEmpty {
                                            Button(vm.L("结合上下文重翻此句", "Re-translate with Context")) {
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
                                    if hasDistinctTranslation {
                                        Button(vm.L("复制此条译文", "Copy Translation")) {
                                            vm.copyToClipboard(seg.translatedText, notice: vm.L("已复制该条译文", "Copied translation"))
                                        }
                                    }
                                    Button(vm.L("复制此条双语字幕", "Copy Bilingual Subtitle")) {
                                        let txt = hasDistinctTranslation ? "\(seg.sourceText)\n\(seg.translatedText)" : seg.sourceText
                                        vm.copyToClipboard(txt, notice: vm.L("已复制该条字幕", "Copied subtitle"))
                                    }
                                    Divider()
                                    Button(vm.L("复制全部译文", "Copy All Translations")) {
                                        vm.copySubtitles(transcript.segments, kind: .translationsOnly)
                                    }
                                    Button(vm.L("复制 SRT 字幕内容", "Copy SRT Subtitle Text")) {
                                        vm.copySubtitles(transcript.segments, kind: .srt)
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
                                Text(vm.L("回到当前正在说的内容", "Jump to Live"))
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
                HStack(spacing: 8) {
                    Button(vm.L("复制译文", "Copy Trans")) {
                        vm.copySubtitles(transcript.segments, kind: .translationsOnly)
                    }
                    .buttonStyle(.bordered)
                    .disabled(transcript.segments.isEmpty)
                    Button(vm.L("复制 SRT", "Copy SRT")) {
                        vm.copySubtitles(transcript.segments, kind: .srt)
                    }
                    .buttonStyle(.bordered)
                    .disabled(transcript.segments.isEmpty)
                    Button(vm.L("导出 SRT", "Export SRT")) { vm.exportSubtitlesWithPanel(format: .srt) }
                        .buttonStyle(.bordered)
                    Button(vm.L("导出 MD", "Export MD")) { vm.exportSubtitlesWithPanel(format: .markdown) }
                        .buttonStyle(.bordered)
                    Button(vm.L("导出 WAV", "Export WAV")) { vm.exportRecordingWithPanel() }
                        .buttonStyle(.bordered)
                    Spacer()
                    Text(vm.L("拖拽边角可调宽高", "Drag edges to resize"))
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
                            Text(vm.L("解锁", "Unlock"))
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundColor(.cyan)
                    }
                    .buttonStyle(.plain)
                    .help(vm.L("点击解除穿透锁定（或按住 Option ⌥ 临时操作整个悬浮窗）", "Click to unlock click-through (or hold Option ⌥ temporarily)"))

                    Divider()
                        .frame(height: 10)
                        .background(Color.white.opacity(0.25))

                    Button(action: { vm.showMainWindow(tab: .settings) }) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 10))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help(vm.L("打开主界面与模型配置", "Open Main Window & Settings"))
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
        .overlay(alignment: .bottom) {
            if let toast = hover.copyToast {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(.green)
                    Text(toast)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Color(red: 0.08, green: 0.11, blue: 0.15).opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.green.opacity(0.45), lineWidth: 0.9))
                .cornerRadius(12)
                .shadow(color: .black.opacity(0.45), radius: 8, x: 0, y: 2)
                .padding(.bottom, 8)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// Custom NSHostingView that accepts first mouse clicks even when the window is inactive,
/// eliminating macOS's "click once to focus, click again to toggle" double-click friction!
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Borderless non-activating floating panel that STILL accepts key focus for native text
/// drag-selection and direct `⌘C` / `⌘A` copy without yanking focus out of full-screen videos.
final class FloatingSubtitlePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && !ignoresMouseEvents && !isKeyWindow {
            makeKey()
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "c":
                if NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self) {
                    return true
                }
            case "a":
                if NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: self) {
                    return true
                }
            case "v":
                if NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self) {
                    return true
                }
            case "x":
                if NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self) {
                    return true
                }
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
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
        setupMainMenu()

        // 1) Main Dashboard Window (History, Audio Playback, Settings)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1060, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.minSize = NSSize(width: 960, height: 620)
        win.title = vm.L("BabelFloat — 实时双语字幕", "BabelFloat — Live Bilingual Subtitles")
        win.appearance = NSAppearance(named: .darkAqua)
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = FirstMouseHostingView(rootView: MainDashboardView(vm: vm))
        win.makeKeyAndOrderFront(nil)
        self.mainWindow = win
        self.vm.mainWindow = win
        self.vm.onUILanguageChanged = { [weak self] in
            self?.syncLocalizedChrome()
        }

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

        let p = FloatingSubtitlePanel(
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
        p.becomesKeyOnlyIfNeeded = false
        p.isMovableByWindowBackground = false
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
        let origLanguage = vm.appLanguage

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
            ("zh_01_live.png", {
                self.vm.appLanguage = .zh
                self.vm.transcriptStore.segments = sampleSegs
                self.vm.selectedTab = .live
            }, false),
            ("zh_02_float.png", {
                self.vm.appLanguage = .zh
                self.vm.isImmersiveMode = false
                self.vm.autoFollowLive = true
                self.vm.transcriptStore.segments = sampleSegs
                self.vm.subtitleContextLines = 2
                self.vm.hoverStore.isOverlayHovered = true
            }, true),
            ("en_01_live.png", {
                self.vm.appLanguage = .en
                self.vm.transcriptStore.segments = sampleSegs
                self.vm.selectedTab = .live
            }, false),
            ("en_02_float.png", {
                self.vm.appLanguage = .en
                self.vm.isImmersiveMode = false
                self.vm.autoFollowLive = true
                self.vm.transcriptStore.segments = sampleSegs
                self.vm.subtitleContextLines = 2
                self.vm.hoverStore.isOverlayHovered = true
            }, true),
            ("en_03_settings_engine.png", {
                self.vm.appLanguage = .en
                self.vm.selectedTab = .settings
                self.vm.selectedSettingsSubTab = .engine
            }, false),
            ("en_04_settings_hotwords.png", {
                self.vm.appLanguage = .en
                self.vm.selectedTab = .settings
                self.vm.selectedSettingsSubTab = .hotwords
            }, false),
            ("en_05_settings_overlay.png", {
                self.vm.appLanguage = .en
                self.vm.subtitleContextLines = 2
                self.vm.selectedTab = .settings
                self.vm.selectedSettingsSubTab = .overlay
            }, false),
            ("en_06_history.png", {
                self.vm.appLanguage = .en
                self.vm.selectedTab = .history
            }, false),
        ]

        func runStep(_ idx: Int) {
            guard idx < steps.count else {
                self.vm.transcriptStore.segments = origSegments
                self.vm.isImmersiveMode = origImmersive
                self.vm.subtitleContextLines = origLines
                self.vm.activeProviderId = origActive
                self.vm.editingProviderId = origEditing
                self.vm.appLanguage = origLanguage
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

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Quit BabelFloat", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            let img = NSImage(systemSymbolName: "captions.bubble.fill", accessibilityDescription: "BabelFloat")
            img?.isTemplate = true
            btn.image = img
        }
        rebuildMenuBar()
    }

    private func syncLocalizedChrome() {
        mainWindow?.title = vm.L("BabelFloat — 实时双语字幕", "BabelFloat — Live Bilingual Subtitles")
        rebuildMenuBar()
    }

    private func rebuildMenuBar() {
        guard statusItem != nil else { return }
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: vm.L("打开主界面（历史与配置）", "Open Main Window (History & Settings)"), action: #selector(openDashboard), keyEquivalent: "1"))
        menu.addItem(NSMenuItem(title: vm.L("显示 / 置顶悬浮字幕窗", "Show / Bring Overlay to Front"), action: #selector(showPanel), keyEquivalent: "2"))
        menu.addItem(NSMenuItem(title: vm.L("解锁鼠标穿透", "Unlock Click-Through"), action: #selector(unlockClickThrough), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: vm.L("切换界面语言：English", "Switch Language: 简体中文"), action: #selector(toggleUILanguage), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: vm.L("导出 SRT 字幕...", "Export SRT Subtitles..."), action: #selector(menuExportSrt), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: vm.L("导出 WAV 录音...", "Export WAV Audio..."), action: #selector(menuExportWav), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: vm.L("打开性能与诊断日志...", "Open Diagnostic Log..."), action: #selector(menuOpenLog), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: vm.L("重启 BabelFloat", "Restart BabelFloat"), action: #selector(restartApp), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: vm.L("退出 BabelFloat", "Quit BabelFloat"), action: #selector(quitApp), keyEquivalent: "q"))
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
    @objc private func toggleUILanguage() {
        vm.appLanguage = vm.isEnglish ? .zh : .en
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
