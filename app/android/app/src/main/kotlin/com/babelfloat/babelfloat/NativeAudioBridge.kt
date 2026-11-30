package com.babelfloat.babelfloat

import android.util.Log

/**
 * Direct JNI bridge into `libbabel_bridge.so` (`Java_com_babelfloat_babelfloat_NativeAudioBridge_nativePushAudio`).
 * Allows Kotlin's background foreground service to stream 16 kHz mono f32 PCM
 * directly into the Rust ASR/MT pipeline without waking the Flutter UI thread.
 */
object NativeAudioBridge {
    private const val TAG = "BabelFloat"

    @Volatile
    private var loaded: Boolean = false

    @Volatile
    var lastLoadError: String? = null
        private set

    fun ensureLoaded(): Boolean {
        if (loaded) return true
        for (dep in listOf("c++_shared", "onnxruntime", "sherpa-onnx-c-api")) {
            try {
                System.loadLibrary(dep)
            } catch (e: UnsatisfiedLinkError) {
                Log.w(TAG, "Optional native preload failed for $dep: ${e.message}")
            }
        }
        return try {
            System.loadLibrary("babel_bridge")
            loaded = true
            lastLoadError = null
            true
        } catch (e: UnsatisfiedLinkError) {
            lastLoadError = e.message ?: e.toString()
            Log.e(TAG, "Failed to load libbabel_bridge.so", e)
            false
        }
    }

    @JvmStatic
    external fun nativePushAudio(sourceKind: Int, pcm: FloatArray, len: Int)
}
