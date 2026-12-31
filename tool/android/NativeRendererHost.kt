package com.flutterframe.flutter_frame

import android.app.Activity
import android.app.ActivityManager
import android.hardware.HardwareBuffer
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import io.flutter.view.TextureRegistry
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Serial owner for native renderer, EGL context, GPU resources and imported
 * HardwareBuffers. Imported frames are released after the native render fence.
 */
internal class NativeRendererHost(
    activity: Activity,
    textureRegistry: TextureRegistry
) : AutoCloseable {
    companion object {
        private const val THREAD_NAME = "FlutterFrameNativeRenderer"
        private const val TEST_WIDTH = 96
        private const val TEST_HEIGHT = 64
        private const val TEST_BACKGROUND = 0xff101820.toInt()
        private const val MAX_OUTPUT_DIMENSION = 4096
    }

    private val renderThread = HandlerThread(THREAD_NAME).apply { start() }
    private val renderHandler = Handler(renderThread.looper)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val closed = AtomicBoolean(false)
    private val textureReleased = AtomicBoolean(false)
    private val producerReleased = AtomicBoolean(false)
    private val surfaceProducer = textureRegistry.createSurfaceProducer(
        TextureRegistry.SurfaceLifecycle.resetInBackground
    )
    private val gpuBudgetBytes: Long = calculateGpuBudget(activity)

    // Accessed only on renderThread.
    private var nativeHandle: Long = 0L
    private var lastFrameIndex = 0L
    private var surfaceAttached = false

    init {
        surfaceProducer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() {
                attachCurrentSurface()
            }

            override fun onSurfaceCleanup() {
                dispatchNoResult {
                    val handle = nativeHandle
                    if (handle > 0L) NativeRendererJni.nativeDetachSurface(handle)
                    surfaceAttached = false
                }
            }
        })
    }

    private fun calculateGpuBudget(activity: Activity): Long {
        val manager = activity.getSystemService(Activity.ACTIVITY_SERVICE) as ActivityManager
        val memoryClassBytes = manager.memoryClass.toLong() * 1024L * 1024L
        val divisor = if (manager.isLowRamDevice) 32L else 16L
        return (memoryClassBytes / divisor).coerceAtLeast(1L)
    }

    fun createOutputTexture(
        width: Int,
        height: Int,
        callback: (Result<Map<String, Any>>) -> Unit
    ) {
        validateOutputSize(width, height)
        check(!textureReleased.get()) { "Flutter output texture has already been released." }
        surfaceProducer.setSize(width, height)
        val surface = surfaceProducer.surface
        dispatch(callback) {
            val handle = ensureEngine()
            if (!NativeRendererJni.nativeAttachSurface(handle, surface)) {
                surfaceAttached = false
                error("OpenGL ES 3 could not attach the Flutter output surface.")
            }
            surfaceAttached = true
            if (!NativeRendererJni.nativeRenderGpuFrame(handle, lastFrameIndex)) {
                surfaceAttached = false
                NativeRendererJni.nativeDetachSurface(handle)
                error("Initial OpenGL ES test frame could not be presented.")
            }
            mapOf(
                "ok" to true,
                "textureId" to surfaceProducer.id(),
                "width" to width,
                "height" to height,
                "backend" to "opengles3"
            )
        }
    }

    fun resizeOutputTexture(
        width: Int,
        height: Int,
        callback: (Result<Map<String, Any>>) -> Unit
    ) {
        validateOutputSize(width, height)
        check(!textureReleased.get()) { "Flutter output texture has already been released." }
        surfaceProducer.setSize(width, height)
        val surface = surfaceProducer.surface
        dispatch(callback) {
            val handle = ensureEngine()
            if (!NativeRendererJni.nativeAttachSurface(handle, surface)) {
                surfaceAttached = false
                error("OpenGL ES surface resize/recreation failed.")
            }
            surfaceAttached = true
            if (!NativeRendererJni.nativeRenderGpuFrame(handle, lastFrameIndex)) {
                surfaceAttached = false
                NativeRendererJni.nativeDetachSurface(handle)
                error("OpenGL ES could not redraw after surface resize.")
            }
            mapOf("ok" to true, "textureId" to surfaceProducer.id(),
                "width" to width, "height" to height)
        }
    }

    fun renderGpuTestFrame(
        frameIndex: Long,
        callback: (Result<Map<String, Any>>) -> Unit
    ) {
        require(frameIndex >= 0L) { "Frame index must be non-negative." }
        dispatch(callback) {
            val handle = ensureEngine()
            check(surfaceAttached) { "Flutter output surface is not currently available." }
            if (!NativeRendererJni.nativeRenderGpuFrame(handle, frameIndex)) {
                surfaceAttached = false
                NativeRendererJni.nativeDetachSurface(handle)
                error("OpenGL ES frame rendering or GPU fence completion failed; JPEG Preview remains available.")
            }
            lastFrameIndex = frameIndex
            mapOf("ok" to true, "frameIndex" to frameIndex,
                "backend" to "opengles3", "presented" to true)
        }
    }

    fun releaseOutputTexture(callback: (Result<Map<String, Any>>) -> Unit) {
        if (textureReleased.compareAndSet(false, true)) {
            surfaceProducer.setCallback(null)
        }
        dispatch(callback) {
            val handle = nativeHandle
            if (handle > 0L && surfaceAttached) {
                NativeRendererJni.nativeDetachSurface(handle)
                surfaceAttached = false
            }
            // Queue the Flutter texture release on the platform thread after
            // native EGL detach has completed.
            if (producerReleased.compareAndSet(false, true)) {
                mainHandler.post { surfaceProducer.release() }
            }
            mapOf("ok" to true, "released" to true)
        }
    }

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
            mapOf(
                "ok" to true,
                "backend" to "cpu-reference",
                "deterministic" to true,
                "frameIdentityChangesOutput" to true,
                "checksum" to java.lang.Long.toUnsignedString(first)
            )
        }
    }

    fun getDiagnostics(callback: (Result<Map<String, Any>>) -> Unit) {
        dispatch(callback) {
            val handle = ensureEngine()
            val diagnostics = NativeRendererJni.nativeGetDiagnostics(handle)
                ?: error("Native engine diagnostics are unavailable for this handle.")
            mapOf(
                "ok" to true,
                "version" to NativeRendererJni.nativeRendererVersion(),
                "textureId" to surfaceProducer.id(),
                "gpuBudgetBytes" to gpuBudgetBytes,
                "diagnosticsJson" to diagnostics
            )
        }
    }

    /**
     * The caller must keep the Image/HardwareBuffer owner alive until this
     * callback completes. JNI then acquires its own AHardwareBuffer reference.
     */
    fun importHardwareBuffer(
        hardwareBuffer: HardwareBuffer,
        callback: (Result<Long>) -> Unit
    ) {
        dispatchValue(callback) {
            val handle = ensureEngine()
            check(surfaceAttached) { "A GPU surface must be attached before buffer import." }
            val resourceId = NativeRendererJni.nativeImportHardwareBuffer(handle, hardwareBuffer)
            check(resourceId > 0L) {
                "HardwareBuffer import is unsupported for this buffer format/driver or GPU budget."
            }
            resourceId
        }
    }

    /** Imports a decoded Image, renders its GPU texture, then releases the Image. */
    fun presentHardwareBuffer(
        frame: HardwareBufferDecodedFrame,
        callback: (Result<Map<String, Any>>) -> Unit
    ) {
        val accepted = renderHandler.post {
            var importedId = 0L
            var pinned = false
            val outcome = try {
                check(!closed.get()) { "Native renderer host is closed." }
                val handle = ensureEngine()
                check(surfaceAttached) { "Flutter output surface is not available." }
                importedId = NativeRendererJni.nativeImportHardwareBuffer(handle, frame.hardwareBuffer)
                check(importedId > 0L) {
                    "HardwareBuffer import is unsupported for this format/driver or GPU budget."
                }
                check(NativeRendererJni.nativePinGpuResource(handle, importedId)) {
                    "Imported GPU frame could not be pinned."
                }
                pinned = true
                check(NativeRendererJni.nativeRenderImportedFrame(handle, importedId)) {
                    "Native renderer could not present the imported video frame."
                }
                check(NativeRendererJni.nativeUnpinGpuResource(handle, importedId)) {
                    "GPU frame could not be unpinned after its render fence completed."
                }
                pinned = false
                check(NativeRendererJni.nativeReleaseGpuResource(handle, importedId)) {
                    "GPU frame could not be released after presentation."
                }
                val presentedId = importedId
                importedId = 0L
                Result.success(mapOf(
                    "ok" to true,
                    "presented" to true,
                    "resourceId" to presentedId,
                    "timestampUs" to frame.presentationTimeUs,
                    "width" to frame.width,
                    "height" to frame.height,
                    "rotationDegrees" to frame.rotationDegrees
                ))
            } catch (error: Throwable) {
                if (importedId > 0L) {
                    val handle = nativeHandle
                    if (handle > 0L) {
                        if (pinned) NativeRendererJni.nativeUnpinGpuResource(handle, importedId)
                        NativeRendererJni.nativeReleaseGpuResource(handle, importedId)
                    }
                }
                Result.failure(error)
            } finally {
                frame.close()
            }
            deliver(callback, outcome)
        }
        if (!accepted) {
            frame.close()
            deliver(callback, Result.failure(IllegalStateException("Native render thread is unavailable.")))
        }
    }

    fun releaseGpuResource(resourceId: Long, callback: (Result<Boolean>) -> Unit) {
        dispatchValue(callback) {
            val handle = ensureEngine()
            NativeRendererJni.nativeReleaseGpuResource(handle, resourceId)
        }
    }

    fun pinGpuResource(resourceId: Long, callback: (Result<Boolean>) -> Unit) {
        dispatchValue(callback) {
            NativeRendererJni.nativePinGpuResource(ensureEngine(), resourceId)
        }
    }

    fun unpinGpuResource(resourceId: Long, callback: (Result<Boolean>) -> Unit) {
        dispatchValue(callback) {
            NativeRendererJni.nativeUnpinGpuResource(ensureEngine(), resourceId)
        }
    }

    fun trimGpuResources(callback: (Result<Map<String, Any>>) -> Unit) {
        dispatch(callback) {
            val handle = ensureEngine()
            check(NativeRendererJni.nativeTrimGpuResources(handle)) {
                "GPU resource trimming could not complete."
            }
            mapOf("ok" to true, "trimmed" to true)
        }
    }

    fun onMemoryTrim(level: Int) {
        if (level >= 10) {
            dispatchNoResult {
                val handle = nativeHandle
                if (handle > 0L) NativeRendererJni.nativeTrimGpuResources(handle)
            }
        }
    }

    private fun attachCurrentSurface() {
        if (closed.get() || textureReleased.get()) return
        val surface = runCatching { surfaceProducer.surface }.getOrNull() ?: return
        dispatchNoResult {
            val handle = ensureEngine()
            if (NativeRendererJni.nativeAttachSurface(handle, surface)) {
                surfaceAttached = true
                if (!NativeRendererJni.nativeRenderGpuFrame(handle, lastFrameIndex)) {
                    surfaceAttached = false
                }
            } else {
                surfaceAttached = false
            }
        }
    }

    private fun ensureEngine(): Long {
        if (nativeHandle != 0L) return nativeHandle
        val created = NativeRendererJni.nativeCreateEngine()
        check(created > 0L) { "Native renderer could not allocate an engine handle." }
        nativeHandle = created
        check(NativeRendererJni.nativeSetGpuBudget(created, gpuBudgetBytes)) {
            "Native renderer could not configure its GPU resource budget."
        }
        return created
    }

    private fun validateOutputSize(width: Int, height: Int) {
        require(width in 1..MAX_OUTPUT_DIMENSION && height in 1..MAX_OUTPUT_DIMENSION) {
            "Native output dimensions must be within 1..$MAX_OUTPUT_DIMENSION."
        }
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
                deliver(callback, runCatching(operation))
            }
        }
        if (!accepted) deliver(callback,
            Result.failure(IllegalStateException("Native render thread is unavailable.")))
    }

    private fun <T> dispatchValue(callback: (Result<T>) -> Unit, operation: () -> T) {
        if (closed.get()) {
            deliverValue(callback, Result.failure(IllegalStateException("Native renderer host is closed.")))
            return
        }
        val accepted = renderHandler.post {
            val outcome = if (closed.get()) {
                Result.failure(IllegalStateException("Native renderer host is closed."))
            } else {
                runCatching(operation)
            }
            deliverValue(callback, outcome)
        }
        if (!accepted) deliverValue(callback,
            Result.failure(IllegalStateException("Native render thread is unavailable.")))
    }

    private fun dispatchNoResult(operation: () -> Unit) {
        if (closed.get()) return
        renderHandler.post {
            if (!closed.get()) runCatching(operation)
        }
    }

    private fun deliver(
        callback: (Result<Map<String, Any>>) -> Unit,
        outcome: Result<Map<String, Any>>
    ) {
        mainHandler.post { callback(outcome) }
    }

    private fun <T> deliverValue(callback: (Result<T>) -> Unit, outcome: Result<T>) {
        mainHandler.post { callback(outcome) }
    }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        if (textureReleased.compareAndSet(false, true)) {
            surfaceProducer.setCallback(null)
        }
        val accepted = renderHandler.post {
            val handle = nativeHandle
            nativeHandle = 0L
            if (handle > 0L) {
                runCatching { NativeRendererJni.nativeDetachSurface(handle) }
                runCatching { NativeRendererJni.nativeDestroyEngine(handle) }
            }
            if (producerReleased.compareAndSet(false, true)) {
                mainHandler.post { surfaceProducer.release() }
            }
            renderThread.quitSafely()
        }
        if (!accepted) {
            if (producerReleased.compareAndSet(false, true)) {
                mainHandler.post { surfaceProducer.release() }
            }
            renderThread.quitSafely()
        }
    }
}
