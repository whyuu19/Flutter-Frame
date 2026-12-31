package com.flutterframe.flutter_frame

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Bounded control bridge for MediaCodec -> ImageReader -> HardwareBuffer ->
 * JNI/GLES -> Flutter SurfaceProducer texture. Pixel buffers never cross
 * MethodChannel; only frame metadata and status do.
 */
internal class NativeHardwareBufferPlaybackBridge(
    private val rendererHost: NativeRendererHost
) : MethodChannel.MethodCallHandler, AutoCloseable {
    companion object {
        const val CHANNEL_NAME = "com.flutterframe/native_preview"
        private const val TAG = "FlutterFrameNativePreview"
        private const val MAX_SESSIONS = 1
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val disposed = AtomicBoolean(false)
    private val workers = ThreadPoolExecutor(
        1, 1, 0L, TimeUnit.MILLISECONDS,
        ArrayBlockingQueue(2),
        ThreadPoolExecutor.AbortPolicy()
    )
    // Session access is serialized on workers.
    private val sessions = mutableMapOf<String, HardwareBufferPlaybackSession>()
    private val activeRequests = ConcurrentHashMap<String, String>()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed.get()) {
            result.error("preview_disposed", "Native Preview bridge is disposed.", null)
            return
        }
        when (call.method) {
            "startHardwarePlaybackSession" -> {
                val sessionId = call.argument<String>("sessionId")
                val path = call.argument<String>("path")
                val startUs = call.argument<Number>("startTimeUs")?.toLong() ?: 0L
                if (sessionId.isNullOrBlank() || path.isNullOrBlank() || startUs < 0L) {
                    result.error("invalid_arguments", "sessionId, path and valid startTimeUs are required.", null)
                    return
                }
                submit(result) {
                    check(!sessions.containsKey(sessionId)) { "Native playback session already exists." }
                    check(sessions.size < MAX_SESSIONS) { "Only one native HardwareBuffer session is supported." }
                    val decoder = HardwareBufferPlaybackSession.open(path, startUs)
                    sessions[sessionId] = decoder
                    mapOf(
                        "durationUs" to decoder.durationUs,
                        "sourceWidth" to decoder.sourceWidth,
                        "sourceHeight" to decoder.sourceHeight,
                        "width" to decoder.outputWidth,
                        "height" to decoder.outputHeight,
                        "rotationDegrees" to decoder.rotationDegrees
                    )
                }
            }
            "nextHardwarePlaybackFrame" -> nextFrame(call, result)
            "seekHardwarePlaybackSession" -> {
                val sessionId = call.argument<String>("sessionId")
                val timeUs = call.argument<Number>("timeUs")?.toLong()
                if (sessionId.isNullOrBlank() || timeUs == null || timeUs < 0L) {
                    result.error("invalid_arguments", "sessionId and non-negative timeUs are required.", null)
                    return
                }
                submit(result) {
                    val decoder = sessions[sessionId]
                        ?: throw IllegalStateException("Native playback session is not open.")
                    decoder.seekTo(timeUs)
                    true
                }
            }
            "closeHardwarePlaybackSession" -> {
                val sessionId = call.argument<String>("sessionId")
                if (sessionId.isNullOrBlank()) {
                    result.error("invalid_arguments", "sessionId is required.", null)
                    return
                }
                submit(result) {
                    sessions.remove(sessionId)?.close()
                    true
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun nextFrame(call: MethodCall, result: MethodChannel.Result) {
        val sessionId = call.argument<String>("sessionId")
        val requestId = call.argument<String>("requestId")
        if (sessionId.isNullOrBlank() || requestId.isNullOrBlank()) {
            result.error("invalid_arguments", "sessionId and requestId are required.", null)
            return
        }
        if (activeRequests.putIfAbsent(sessionId, requestId) != null) {
            result.error("preview_frame_busy", "Only one frame request may be active per session.", null)
            return
        }
        try {
            workers.execute {
                try {
                    val decoder = sessions[sessionId]
                        ?: throw IllegalStateException("Native playback session is not open.")
                    val frame = decoder.nextFrame { disposed.get() }
                    if (frame == null) {
                        mainHandler.post {
                            activeRequests.remove(sessionId, requestId)
                            result.success(mapOf("endOfStream" to true))
                        }
                    } else {
                        val metadata = mapOf(
                            "endOfStream" to false,
                            "timestampUs" to frame.presentationTimeUs,
                            "timestampIsExact" to true,
                            "width" to frame.width,
                            "height" to frame.height,
                            "rotationDegrees" to frame.rotationDegrees
                        )
                        rendererHost.presentHardwareBuffer(frame) { outcome ->
                            activeRequests.remove(sessionId, requestId)
                            outcome.fold(
                                onSuccess = { result.success(metadata) },
                                onFailure = { error ->
                                    Log.e(TAG, "Native frame presentation failed: " + error.message, error)
                                    result.error("native_preview_present_failed",
                                        error.message ?: "Native frame presentation failed.", null)
                                }
                            )
                        }
                    }
                } catch (error: Throwable) {
                    activeRequests.remove(sessionId, requestId)
                    Log.e(TAG, "HardwareBuffer frame request failed: " + error.message, error)
                    mainHandler.post {
                        result.error("native_preview_decode_failed",
                            error.message ?: error.javaClass.simpleName, null)
                    }
                }
            }
        } catch (error: Throwable) {
            activeRequests.remove(sessionId, requestId)
            result.error("preview_queue_full", error.message, null)
        }
    }

    private fun submit(result: MethodChannel.Result, operation: () -> Any?) {
        try {
            workers.execute {
                try {
                    val value = operation()
                    mainHandler.post { result.success(value) }
                } catch (error: Throwable) {
                    Log.e(TAG, "Native Preview command failed: " + error.message, error)
                    mainHandler.post {
                        result.error("native_preview_command_failed",
                            error.message ?: error.javaClass.simpleName, null)
                    }
                }
            }
        } catch (error: Throwable) {
            result.error("preview_queue_full", error.message, null)
        }
    }

    override fun close() {
        if (!disposed.compareAndSet(false, true)) return
        workers.shutdown()
        Thread({
            try {
                workers.awaitTermination(5, TimeUnit.SECONDS)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
            sessions.values.forEach { runCatching { it.close() } }
            sessions.clear()
            activeRequests.clear()
        }, "FlutterFrameNativePreviewCleanup").apply {
            isDaemon = true
            start()
        }
    }
}
