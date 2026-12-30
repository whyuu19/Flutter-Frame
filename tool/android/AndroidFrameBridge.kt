package com.flutterframe.flutter_frame

import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Android frame-provider bridge.
 *
 * Metadata is indexed with MediaExtractor. Every frame request is decoded by
 * MediaCodec and returns the actual output presentation timestamp. Work is
 * serialized on a bounded worker and can be cooperatively cancelled.
 */
internal class AndroidFrameBridge : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL_NAME = "com.flutterframe/media_frames"
        private const val TAG = "FlutterFrameMedia"
        private const val MAX_QUEUE_DEPTH = 8
        private const val MAX_PLAYBACK_SESSIONS = 2
        private const val MAX_DIMENSION = 4096
        private const val DEFAULT_JPEG_QUALITY = 92
    }

    private data class Session(
        val path: String,
        val durationUs: Long,
        val sourceWidth: Int,
        val sourceHeight: Int,
        val rotationDegrees: Int
    )

    private data class PlaybackDecoder(
        val assetId: String,
        val decoder: MediaCodecPlaybackSession
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val sessions = mutableMapOf<String, Session>()
    private val playbackSessions = mutableMapOf<String, PlaybackDecoder>()
    private val playbackSessionAssets = ConcurrentHashMap<String, String>()
    private val activePlaybackRequests = ConcurrentHashMap<String, String>()
    private val activeRequests = ConcurrentHashMap<String, AtomicBoolean>()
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
                val requestId = call.argument<String>("requestId")
                val timeUs = call.argument<Number>("timeUs")?.toLong()
                val maxWidth = call.argument<Number>("maxWidth")?.toInt()
                val maxHeight = call.argument<Number>("maxHeight")?.toInt()
                val quality = call.argument<Number>("jpegQuality")?.toInt() ?: DEFAULT_JPEG_QUALITY
                if (assetId.isNullOrBlank() || requestId.isNullOrBlank() || timeUs == null ||
                    maxWidth == null || maxHeight == null
                ) {
                    result.error(
                        "invalid_arguments",
                        "assetId, requestId, timeUs, maxWidth and maxHeight are required.",
                        null
                    )
                    return
                }
                if (timeUs < 0 || maxWidth !in 1..MAX_DIMENSION ||
                    maxHeight !in 1..MAX_DIMENSION || quality !in 50..100
                ) {
                    result.error("invalid_arguments", "Frame request is outside supported bounds.", null)
                    return
                }
                val receivedAtMs = SystemClock.elapsedRealtime()
                Log.i(
                    TAG,
                    "decode_request request_id=$requestId asset_id=$assetId " +
                        "target_us=$timeUs queue_depth=${workers.queue.size}"
                )
                val cancellation = AtomicBoolean(false)
                if (activeRequests.putIfAbsent(requestId, cancellation) != null) {
                    result.error("duplicate_request", "Frame request ID is already active.", null)
                    return
                }
                execute(
                    result,
                    onRejected = {
                        activeRequests.remove(requestId, cancellation)
                        Log.e(
                            TAG,
                            "decode_rejected request_id=$requestId asset_id=$assetId " +
                                "target_us=$timeUs reason=queue_full"
                        )
                    }
                ) {
                    val workerStartedAtMs = SystemClock.elapsedRealtime()
                    try {
                        val decoded = if (cancellation.get() || disposed) {
                            null
                        } else {
                            val session = sessions[assetId]
                                ?: throw IllegalStateException("Video asset has not been opened.")
                            MediaCodecFrameDecoder.decode(
                                session.path,
                                timeUs,
                                maxWidth,
                                maxHeight,
                                quality
                            ) { cancellation.get() || disposed }
                        }
                        val finishedAtMs = SystemClock.elapsedRealtime()
                        val queueWaitMs = workerStartedAtMs - receivedAtMs
                        val workerTimeMs = finishedAtMs - workerStartedAtMs
                        if (decoded == null) {
                            Log.i(
                                TAG,
                                "decode_cancelled request_id=$requestId asset_id=$assetId " +
                                    "target_us=$timeUs queue_wait_ms=$queueWaitMs " +
                                    "worker_ms=$workerTimeMs total_ms=${finishedAtMs - receivedAtMs}"
                            )
                        } else {
                            val actualPtsUs =
                                (decoded["timestampUs"] as? Number)?.toLong()
                            val deltaUs = actualPtsUs?.minus(timeUs)
                            Log.i(
                                TAG,
                                "decode_complete request_id=$requestId asset_id=$assetId " +
                                    "target_us=$timeUs actual_pts_us=$actualPtsUs " +
                                    "delta_us=$deltaUs queue_wait_ms=$queueWaitMs " +
                                    "decode_ms=$workerTimeMs total_ms=${finishedAtMs - receivedAtMs} " +
                                    "output=${decoded["width"]}x${decoded["height"]} " +
                                    "rotation=${decoded["rotationDegrees"]}"
                            )
                        }
                        decoded
                    } catch (error: Throwable) {
                        val failedAtMs = SystemClock.elapsedRealtime()
                        Log.e(
                            TAG,
                            "decode_failed request_id=$requestId asset_id=$assetId " +
                                "target_us=$timeUs queue_wait_ms=${workerStartedAtMs - receivedAtMs} " +
                                "worker_ms=${failedAtMs - workerStartedAtMs} " +
                                "error=${error.message ?: error.javaClass.simpleName}",
                            error
                        )
                        throw error
                    } finally {
                        activeRequests.remove(requestId, cancellation)
                    }
                }
            }
            "startPlaybackSession" -> {
                val assetId = call.argument<String>("assetId")
                val sessionId = call.argument<String>("sessionId")
                val startTimeUs = call.argument<Number>("startTimeUs")?.toLong() ?: 0L
                if (assetId.isNullOrBlank() || sessionId.isNullOrBlank() || startTimeUs < 0L) {
                    result.error(
                        "invalid_arguments",
                        "assetId, sessionId and a non-negative startTimeUs are required.",
                        null
                    )
                    return
                }
                execute(result) {
                    if (playbackSessions.containsKey(sessionId)) {
                        throw IllegalStateException("Playback session ID is already active.")
                    }
                    if (playbackSessions.size >= MAX_PLAYBACK_SESSIONS) {
                        throw IllegalStateException(
                            "The Android playback session limit ($MAX_PLAYBACK_SESSIONS) is reached."
                        )
                    }
                    val asset = sessions[assetId]
                        ?: throw IllegalStateException("Video asset has not been opened.")
                    val decoder = MediaCodecPlaybackSession.open(asset.path, startTimeUs)
                    playbackSessions[sessionId] = PlaybackDecoder(assetId, decoder)
                    playbackSessionAssets[sessionId] = assetId
                    Log.i(
                        TAG,
                        "playback_session_started session_id=$sessionId asset_id=$assetId " +
                            "start_us=$startTimeUs duration_us=${decoder.durationUs} " +
                            "source=${decoder.sourceWidth}x${decoder.sourceHeight}"
                    )
                    mapOf(
                        "durationUs" to decoder.durationUs,
                        "sourceWidth" to decoder.sourceWidth,
                        "sourceHeight" to decoder.sourceHeight,
                        "rotationDegrees" to decoder.rotationDegrees
                    )
                }
            }
            "nextPlaybackFrame" -> {
                val sessionId = call.argument<String>("sessionId")
                val requestId = call.argument<String>("requestId")
                val maxWidth = call.argument<Number>("maxWidth")?.toInt()
                val maxHeight = call.argument<Number>("maxHeight")?.toInt()
                val quality = call.argument<Number>("jpegQuality")?.toInt() ?: DEFAULT_JPEG_QUALITY
                if (sessionId.isNullOrBlank() || requestId.isNullOrBlank() ||
                    maxWidth == null || maxHeight == null
                ) {
                    result.error(
                        "invalid_arguments",
                        "sessionId, requestId, maxWidth and maxHeight are required.",
                        null
                    )
                    return
                }
                if (maxWidth !in 1..MAX_DIMENSION || maxHeight !in 1..MAX_DIMENSION ||
                    quality !in 50..100
                ) {
                    result.error(
                        "invalid_arguments",
                        "Playback frame output bounds are invalid.",
                        null
                    )
                    return
                }
                if (activePlaybackRequests.putIfAbsent(sessionId, requestId) != null) {
                    result.error(
                        "playback_frame_busy",
                        "Only one next-frame request may be active per playback session.",
                        null
                    )
                    return
                }
                val cancellation = AtomicBoolean(false)
                if (activeRequests.putIfAbsent(requestId, cancellation) != null) {
                    activePlaybackRequests.remove(sessionId, requestId)
                    result.error("duplicate_request", "Frame request ID is already active.", null)
                    return
                }
                val receivedAtMs = SystemClock.elapsedRealtime()
                execute(
                    result,
                    onRejected = {
                        activeRequests.remove(requestId, cancellation)
                        activePlaybackRequests.remove(sessionId, requestId)
                    }
                ) {
                    val workerStartedAtMs = SystemClock.elapsedRealtime()
                    try {
                        val playback = playbackSessions[sessionId]
                            ?: throw IllegalStateException("Playback decoder session is not open.")
                        val decoded = if (cancellation.get() || disposed) {
                            null
                        } else {
                            playback.decoder.nextFrame(
                                maxWidth,
                                maxHeight,
                                quality
                            ) { cancellation.get() || disposed }
                        }
                        val finishedAtMs = SystemClock.elapsedRealtime()
                        if (decoded == null) {
                            Log.i(
                                TAG,
                                "playback_frame_cancelled session_id=$sessionId request_id=$requestId " +
                                    "elapsed_ms=${finishedAtMs - receivedAtMs}"
                            )
                        } else if (decoded["endOfStream"] == true) {
                            Log.i(
                                TAG,
                                "playback_end_of_stream session_id=$sessionId request_id=$requestId " +
                                    "elapsed_ms=${finishedAtMs - receivedAtMs}"
                            )
                        } else {
                            Log.i(
                                TAG,
                                "playback_frame_ready session_id=$sessionId request_id=$requestId " +
                                    "pts_us=${decoded["timestampUs"]} " +
                                    "elapsed_ms=${finishedAtMs - receivedAtMs} " +
                                    "output=${decoded["width"]}x${decoded["height"]}"
                            )
                        }
                        decoded
                    } catch (error: Throwable) {
                        Log.e(
                            TAG,
                            "playback_frame_failed session_id=$sessionId request_id=$requestId " +
                                "error=${error.message ?: error.javaClass.simpleName}",
                            error
                        )
                        throw error
                    } finally {
                        activeRequests.remove(requestId, cancellation)
                        activePlaybackRequests.remove(sessionId, requestId)
                    }
                }
            }
            "seekPlaybackSession" -> {
                val sessionId = call.argument<String>("sessionId")
                val timeUs = call.argument<Number>("timeUs")?.toLong()
                if (sessionId.isNullOrBlank() || timeUs == null || timeUs < 0L) {
                    result.error(
                        "invalid_arguments",
                        "sessionId and a non-negative timeUs are required.",
                        null
                    )
                    return
                }
                activePlaybackRequests[sessionId]?.let { requestId ->
                    activeRequests[requestId]?.set(true)
                }
                execute(result) {
                    val playback = playbackSessions[sessionId]
                        ?: throw IllegalStateException("Playback decoder session is not open.")
                    playback.decoder.seekTo(timeUs)
                    Log.i(TAG, "playback_session_seek session_id=$sessionId time_us=$timeUs")
                    true
                }
            }
            "closePlaybackSession" -> {
                val sessionId = call.argument<String>("sessionId")
                if (sessionId.isNullOrBlank()) {
                    result.error("invalid_arguments", "sessionId is required.", null)
                    return
                }
                activePlaybackRequests[sessionId]?.let { requestId ->
                    activeRequests[requestId]?.set(true)
                }
                execute(result) {
                    closePlaybackSession(sessionId)
                    true
                }
            }
            "cancelFrame" -> {
                val requestId = call.argument<String>("requestId")
                if (requestId.isNullOrBlank()) {
                    result.error("invalid_arguments", "requestId is required.", null)
                    return
                }
                val cancellation = activeRequests[requestId]
                cancellation?.set(true)
                Log.i(
                    TAG,
                    "decode_cancel_requested request_id=$requestId active=${cancellation != null}"
                )
                result.success(cancellation != null)
            }
            "closeAsset" -> {
                val assetId = call.argument<String>("assetId")
                if (assetId.isNullOrBlank()) {
                    result.error("invalid_arguments", "assetId is required.", null)
                    return
                }
                playbackSessionAssets.entries
                    .filter { it.value == assetId }
                    .forEach { entry ->
                        activePlaybackRequests[entry.key]?.let { requestId ->
                            activeRequests[requestId]?.set(true)
                        }
                    }
                execute(result) {
                    closeAsset(assetId)
                    true
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun execute(
        result: MethodChannel.Result,
        onRejected: () -> Unit = {},
        operation: () -> Any?
    ) {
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
            onRejected()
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

        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(file.path)
            var videoFormat: MediaFormat? = null
            for (index in 0 until extractor.trackCount) {
                val candidate = extractor.getTrackFormat(index)
                val mime = candidate.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("video/")) {
                    videoFormat = candidate
                    break
                }
            }
            val format = videoFormat
                ?: throw IllegalArgumentException("The imported file has no video track.")
            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION).coerceAtLeast(0L)
            } else {
                0L
            }
            val width = if (format.containsKey(MediaFormat.KEY_WIDTH)) {
                format.getInteger(MediaFormat.KEY_WIDTH)
            } else {
                0
            }
            val height = if (format.containsKey(MediaFormat.KEY_HEIGHT)) {
                format.getInteger(MediaFormat.KEY_HEIGHT)
            } else {
                0
            }
            val rotation = if (format.containsKey(MediaFormat.KEY_ROTATION)) {
                format.getInteger(MediaFormat.KEY_ROTATION)
            } else {
                0
            }
            val session = Session(file.path, durationUs, width, height, rotation)
            sessions[assetId] = session
            return metadata(session)
        } finally {
            extractor.release()
        }
    }

    private fun metadata(session: Session): Map<String, Any> = mapOf(
        "durationUs" to session.durationUs,
        "sourceWidth" to session.sourceWidth,
        "sourceHeight" to session.sourceHeight,
        "rotationDegrees" to session.rotationDegrees
    )

    private fun closePlaybackSession(sessionId: String) {
        val playback = playbackSessions.remove(sessionId)
        playbackSessionAssets.remove(sessionId)
        playback?.decoder?.close()
        if (playback != null) {
            Log.i(TAG, "playback_session_closed session_id=$sessionId asset_id=${playback.assetId}")
        }
    }

    private fun closeAsset(assetId: String) {
        val sessionIds = playbackSessions
            .filterValues { it.assetId == assetId }
            .keys
            .toList()
        sessionIds.forEach { closePlaybackSession(it) }
        sessions.remove(assetId)
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        activeRequests.values.forEach { it.set(true) }
        workers.shutdown()

        // All sessions are metadata-only. Wait for queued decoder workers before
        // clearing them, so no in-flight operation loses its source path.
        Thread({
            try {
                workers.awaitTermination(Long.MAX_VALUE, TimeUnit.NANOSECONDS)
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
                return@Thread
            }
            playbackSessions.keys.toList().forEach { closePlaybackSession(it) }
            sessions.clear()
            activePlaybackRequests.clear()
            playbackSessionAssets.clear()
            activeRequests.clear()
        }, "FlutterFrameMediaCleanup").apply {
            isDaemon = true
            start()
        }
    }
}
