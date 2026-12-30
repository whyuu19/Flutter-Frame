package com.flutterframe.flutter_frame

import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Serial owner for the native engine lifecycle. The engine is created lazily
 * by diagnostics so the existing MediaCodec/JPEG Preview path stays untouched.
 */
internal class NativeRendererHost : AutoCloseable {
    companion object {
        private const val THREAD_NAME = "FlutterFrameNativeRenderer"
        private const val TEST_WIDTH = 96
        private const val TEST_HEIGHT = 64
        private const val TEST_BACKGROUND = 0xff101820.toInt()
    }

    private val renderThread = HandlerThread(THREAD_NAME).apply { start() }
    private val renderHandler = Handler(renderThread.looper)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val closed = AtomicBoolean(false)

    // Accessed only on renderThread.
    private var nativeHandle: Long = 0L

    fun runCpuReferenceSelfTest(callback: (Result<Map<String, Any>>) -> Unit) {
        dispatch(callback) {
            val handle = ensureEngine()
            val first = NativeRendererJni.nativeRenderReferenceFrame(
                handle, TEST_WIDTH, TEST_HEIGHT, 12L, TEST_BACKGROUND
            )
            val repeat = NativeRendererJni.nativeRenderReferenceFrame(
                handle, TEST_WIDTH, TEST_HEIGHT, 12L, TEST_BACKGROUND
            )
            val nextFrame = NativeRendererJni.nativeRenderReferenceFrame(
                handle, TEST_WIDTH, TEST_HEIGHT, 13L, TEST_BACKGROUND
            )
            check(first != 0L && first == repeat) {
                "CPU reference output was not deterministic."
            }
            check(nextFrame != 0L && nextFrame != first) {
                "Frame identity did not affect reference output."
            }

            val nativeDiagnostics = NativeRendererJni.nativeGetDiagnostics(handle)
                ?: error("Native engine handle became invalid during diagnostics.")
            mapOf(
                "ok" to true,
                "backend" to "cpu-reference",
                "deterministic" to true,
                "frameIdentityChangesOutput" to true,
                "checksum" to java.lang.Long.toUnsignedString(first),
                "diagnosticsJson" to nativeDiagnostics
            )
        }
    }

    fun getDiagnostics(callback: (Result<Map<String, Any>>) -> Unit) {
        dispatch(callback) {
            val handle = ensureEngine()
            val version = NativeRendererJni.nativeRendererVersion()
            val diagnostics = NativeRendererJni.nativeGetDiagnostics(handle)
                ?: error("Native engine diagnostics are unavailable for this handle.")
            mapOf(
                "ok" to true,
                "version" to version,
                "backend" to "cpu-reference",
                "gpuEnabled" to false,
                "diagnosticsJson" to diagnostics
            )
        }
    }

    private fun ensureEngine(): Long {
        if (nativeHandle != 0L) return nativeHandle
        val created = NativeRendererJni.nativeCreateEngine()
        check(created > 0L) { "Native renderer could not allocate an engine handle." }
        nativeHandle = created
        return created
    }

    private fun dispatch(
        callback: (Result<Map<String, Any>>) -> Unit,
        operation: () -> Map<String, Any>
    ) {
        if (closed.get()) {
            deliver(callback, Result.failure(IllegalStateException("Native renderer host is closed.")))
            return
        }
        val accepted = renderHandler.post {
            if (closed.get()) {
                deliver(callback, Result.failure(IllegalStateException("Native renderer host is closed.")))
            } else {
                val outcome = runCatching(operation)
                deliver(callback, outcome)
            }
        }
        if (!accepted) {
            deliver(callback, Result.failure(IllegalStateException("Native render thread is unavailable.")))
        }
    }

    private fun deliver(
        callback: (Result<Map<String, Any>>) -> Unit,
        outcome: Result<Map<String, Any>>
    ) {
        mainHandler.post { callback(outcome) }
    }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        val accepted = renderHandler.post {
            val handle = nativeHandle
            nativeHandle = 0L
            if (handle > 0L) {
                runCatching { NativeRendererJni.nativeDestroyEngine(handle) }
            }
            renderThread.quitSafely()
        }
        if (!accepted) renderThread.quitSafely()
    }
}
