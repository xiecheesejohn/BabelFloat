package com.babelfloat.babelfloat

/**
 * Direct JNI bridge into `libbabel_bridge.so` (`Java_com_babelfloat_babelfloat_NativeAudioBridge_nativePushAudio`).
 * Allows Kotlin's background foreground service to stream 16 kHz mono f32 PCM
 * directly into the Rust ASR/MT pipeline without waking the Flutter UI thread.
 */
object NativeAudioBridge {
    @Volatile
    private var loaded: Boolean = false

    fun ensureLoaded(): Boolean {
        if (loaded) return true
        return try {
            System.loadLibrary("babel_bridge")
            loaded = true
            true
        } catch (_: UnsatisfiedLinkError) {
            false
        }
    }

    @JvmStatic
    external fun nativePushAudio(sourceKind: Int, pcm: FloatArray, len: Int)
}
