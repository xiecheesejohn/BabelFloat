import Cocoa
import Darwin
import FlutterMacOS
import ScreenCaptureKit
import AVFoundation

private typealias PushExternalAudioFn = @convention(c) (Int32, UnsafePointer<Float>, Int) -> Void

/// Native macOS bridge providing:
/// 1. Floating always-on-top overlay window styling (including full-screen video overlay & click-through)
/// 2. macOS 13+ ScreenCaptureKit system audio capture (zero virtual sound card needed!)
///    forwarding 16 kHz mono f32 frames to Rust `babel_push_external_audio(0, ptr, len)`.
@available(macOS 13.0, *)
final class BabelMacNativeBridge: NSObject, SCStreamOutput {
    private var scStream: SCStream?
    private weak var window: NSWindow?
    private var pushAudioFn: PushExternalAudioFn?

    init(window: NSWindow?) {
        self.window = window
        super.init()
        resolveRustAudioSink()
    }

    private func resolveRustAudioSink() {
        let candidates = [
            Bundle.main.privateFrameworksPath.map { "\($0)/libbabel_bridge.dylib" },
            "libbabel_bridge.dylib"
        ].compactMap { $0 }

        for path in candidates {
            if let handle = dlopen(path, RTLD_NOW | RTLD_GLOBAL),
               let sym = dlsym(handle, "babel_push_external_audio") {
                pushAudioFn = unsafeBitCast(sym, to: PushExternalAudioFn.self)
                return
            }
        }
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "babel_push_external_audio") {
            pushAudioFn = unsafeBitCast(sym, to: PushExternalAudioFn.self)
        }
    }

    func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: "com.babelfloat/native", binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else { return }
            switch call.method {
            case "showFloatingOverlay":
                self.configureFloatingStyle(alwaysOnTop: true)
                result(true)
            case "setOverlayClickThrough":
                let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool ?? false
                DispatchQueue.main.async {
                    self.window?.ignoresMouseEvents = enabled
                }
                result(true)
            case "startSystemAudioCapture":
                Task {
                    do {
                        try await self.startScreenCaptureAudio()
                        result(true)
                    } catch {
                        result(FlutterError(code: "SCKIT_ERR", message: error.localizedDescription, details: nil))
                    }
                }
            case "stopSystemAudioCapture":
                Task {
                    await self.stopScreenCaptureAudio()
                    result(true)
                }
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private func configureFloatingStyle(alwaysOnTop: Bool) {
        DispatchQueue.main.async {
            guard let win = self.window else { return }
            win.level = alwaysOnTop ? .floating : .normal
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.isOpaque = false
            win.backgroundColor = .clear
        }
    }

    private func startScreenCaptureAudio() async throws {
        await stopScreenCaptureAudio()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else {
            throw NSError(domain: "BabelFloat", code: -1, userInfo: [NSLocalizedDescriptionKey: "No display found"])
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 16000
        config.channelCount = 1
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "com.babelfloat.sckit.audio"))
        try await stream.startCapture()
        self.scStream = stream
    }

    private func stopScreenCaptureAudio() async {
        if let stream = scStream {
            try? await stream.stopCapture()
            scStream = nil
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        var blockBuffer: CMBlockBuffer?
        var audioBufferList = AudioBufferList()
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return }
        let buf = audioBufferList.mBuffers
        guard let mData = buf.mData, buf.mDataByteSize > 0 else { return }
        let sampleCount = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
        let ptr = mData.assumingMemoryBound(to: Float.self)
        pushAudioFn?(0, ptr, sampleCount)
    }
}
