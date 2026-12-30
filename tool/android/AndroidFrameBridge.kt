package com.flutterframe.flutter_frame

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Bounded first Android frame-extraction adapter.
 *
 * MediaMetadataRetriever may return a nearby frame rather than one with the
 * exact requested PTS. The bridge reports timestampIsExact=false accordingly.
 * This is a seek/extraction baseline, not a real-time MediaCodec playback loop.
 */
internal class AndroidFrameBridge : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL_NAME = "com.flutterframe/media_frames"
        private const val MAX_QUEUE_DEPTH = 8
        private const val MAX_DIMENSION = 4096
        private const val DEFAULT_JPEG_QUALITY = 92
    }

    private data class Session(
        val path: String,
        val retriever: MediaMetadataRetriever,
        val durationUs: Long,
        val sourceWidth: Int,
        val sourceHeight: Int,
        val rotationDegrees: Int
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val sessions = mutableMapOf<String, Session>()
    private val workers = ThreadPoolExecutor(
        1, 1, 0L, TimeUnit.MILLISECONDS,
        ArrayBlockingQueue(MAX_QUEUE_DEPTH),
        ThreadPoolExecutor.AbortPolicy()
    )

    @Volatile private var disposed = false

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) {
            result.error("provider_disposed", "Android frame provider is disposed.", null)
            return
        }
        when (call.method) {
            "openAsset" -> {
                val assetId = call.argument<String>("assetId")
                val path = call.argument<String>("path")
                if (assetId.isNullOrBlank() || path.isNullOrBlank()) {
                    result.error("invalid_arguments", "assetId and path are required.", null)
                    return
                }
                execute(result) { openAsset(assetId, path) }
            }
            "decodeFrame" -> {
                val assetId = call.argument<String>("assetId")
                val timeUs = call.argument<Number>("timeUs")?.toLong()
                val maxWidth = call.argument<Number>("maxWidth")?.toInt()
                val maxHeight = call.argument<Number>("maxHeight")?.toInt()
                val quality = call.argument<Number>("jpegQuality")?.toInt() ?: DEFAULT_JPEG_QUALITY
                if (assetId.isNullOrBlank() || timeUs == null ||
                    maxWidth == null || maxHeight == null
                ) {
                    result.error("invalid_arguments", "assetId, timeUs, maxWidth and maxHeight are required.", null)
                    return
                }
                if (timeUs < 0 || maxWidth !in 1..MAX_DIMENSION ||
                    maxHeight !in 1..MAX_DIMENSION || quality !in 50..100
                ) {
                    result.error("invalid_arguments", "Frame request is outside supported bounds.", null)
                    return
                }
                execute(result) { decodeFrame(assetId, timeUs, maxWidth, maxHeight, quality) }
            }
            "closeAsset" -> {
                val assetId = call.argument<String>("assetId")
                if (assetId.isNullOrBlank()) {
                    result.error("invalid_arguments", "assetId is required.", null)
                    return
                }
                execute(result) {
                    closeAsset(assetId)
                    true
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun execute(result: MethodChannel.Result, operation: () -> Any?) {
        try {
            workers.execute {
                try {
                    val value = operation()
                    mainHandler.post { result.success(value) }
                } catch (error: Throwable) {
                    val message = error.message ?: error.javaClass.simpleName
                    mainHandler.post { result.error("frame_provider_error", message, null) }
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error(
                "frame_queue_full",
                "The Android frame queue is full. Retry after current work settles.",
                null
            )
        }
    }

    private fun openAsset(assetId: String, rawPath: String): Map<String, Any> {
        if (!File(rawPath).isAbsolute) {
            throw IllegalArgumentException("Only app-owned absolute file paths are supported.")
        }
        val file = File(rawPath).canonicalFile
        if (!file.isFile || !file.canRead()) {
            throw IllegalArgumentException("Imported video file is missing or unreadable.")
        }
        val existing = sessions[assetId]
        if (existing?.path == file.path) return metadata(existing)
        closeAsset(assetId)

        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(file.path)
            val durationUs = (retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_DURATION
            )?.toLongOrNull() ?: 0L) * 1000L
            val width = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH
            )?.toIntOrNull() ?: 0
            val height = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT
            )?.toIntOrNull() ?: 0
            val rotation = retriever.extractMetadata(
                MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION
            )?.toIntOrNull() ?: 0
            val session = Session(file.path, retriever, durationUs, width, height, rotation)
            sessions[assetId] = session
            return metadata(session)
        } catch (error: Throwable) {
            retriever.release()
            throw error
        }
    }

    private fun metadata(session: Session): Map<String, Any> = mapOf(
        "durationUs" to session.durationUs,
        "sourceWidth" to session.sourceWidth,
        "sourceHeight" to session.sourceHeight,
        "rotationDegrees" to session.rotationDegrees
    )

    private fun decodeFrame(
        assetId: String,
        requestedTimeUs: Long,
        maxWidth: Int,
        maxHeight: Int,
        jpegQuality: Int
    ): Map<String, Any> {
        val session = sessions[assetId]
            ?: throw IllegalStateException("Video asset has not been opened.")
        val targetTimeUs = if (session.durationUs > 0L) {
            requestedTimeUs.coerceIn(0L, (session.durationUs - 1L).coerceAtLeast(0L))
        } else {
            requestedTimeUs
        }
        val extracted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            session.retriever.getScaledFrameAtTime(
                targetTimeUs,
                MediaMetadataRetriever.OPTION_CLOSEST,
                maxWidth,
                maxHeight
            )
        } else {
            session.retriever.getFrameAtTime(
                targetTimeUs,
                MediaMetadataRetriever.OPTION_CLOSEST
            )
        } ?: throw IllegalStateException("No video frame could be extracted at this position.")

        val bitmap = scaleDown(extracted, maxWidth, maxHeight)
        val outputWidth = bitmap.width
        val outputHeight = bitmap.height
        val encoded = try {
            ByteArrayOutputStream().use { output ->
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, jpegQuality, output)) {
                    throw IllegalStateException("JPEG frame encoding failed.")
                }
                output.toByteArray()
            }
        } finally {
            if (bitmap !== extracted) bitmap.recycle()
            extracted.recycle()
        }
        return mapOf(
            "bytes" to encoded,
            "timestampUs" to targetTimeUs,
            "timestampIsExact" to false,
            "width" to outputWidth,
            "height" to outputHeight,
            "durationUs" to session.durationUs
        )
    }

    private fun scaleDown(bitmap: Bitmap, maxWidth: Int, maxHeight: Int): Bitmap {
        val scale = min(
            1.0,
            min(maxWidth.toDouble() / bitmap.width, maxHeight.toDouble() / bitmap.height)
        )
        if (scale >= 1.0) return bitmap
        val width = (bitmap.width * scale).roundToInt().coerceAtLeast(1)
        val height = (bitmap.height * scale).roundToInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(bitmap, width, height, true)
    }

    private fun closeAsset(assetId: String) {
        sessions.remove(assetId)?.retriever?.release()
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        workers.shutdown()

        // Never release a retriever while its worker may still be using it.
        // Cleanup waits off the UI thread until all accepted work has settled.
        Thread({
            try {
                workers.awaitTermination(Long.MAX_VALUE, TimeUnit.NANOSECONDS)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                return@Thread
            }
            sessions.values.forEach { session ->
                try { session.retriever.release() } catch (_: Throwable) { }
            }
            sessions.clear()
        }, "FlutterFrameMediaCleanup").apply {
            isDaemon = true
            start()
        }
    }
}
