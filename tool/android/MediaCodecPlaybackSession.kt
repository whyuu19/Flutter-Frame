package com.flutterframe.flutter_frame

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.SystemClock
import java.io.File

/**
 * Persistent synchronous MediaCodec decoder for sequential Preview frames.
 *
 * The extractor and codec live across nextFrame() calls. This is intentionally
 * a bounded pull API: Flutter may request one frame at a time, and must not
 * pipeline requests for the same session. Output is still JPEG for the
 * existing Flutter Preview path; this is a bring-up backend, not proof of
 * realtime presentation throughput.
 */
internal class MediaCodecPlaybackSession private constructor(
    private val extractor: MediaExtractor,
    private val codec: MediaCodec,
    val durationUs: Long,
    val sourceWidth: Int,
    val sourceHeight: Int,
    val rotationDegrees: Int,
    initialFrameFloorUs: Long
) : AutoCloseable {
    companion object {
        private const val MAX_FRAME_WAIT_MS = 1_500L

        fun open(rawPath: String, startTimeUs: Long): MediaCodecPlaybackSession {
            if (startTimeUs < 0L) {
                throw IllegalArgumentException("Playback start time must be non-negative.")
            }
            val file = File(rawPath).canonicalFile
            if (!file.isFile || !file.canRead()) {
                throw IllegalArgumentException("Imported video file is missing or unreadable.")
            }

            val extractor = MediaExtractor()
            var codec: MediaCodec? = null
            var codecStarted = false
            try {
                extractor.setDataSource(file.path)
                var selectedTrack = -1
                var format: MediaFormat? = null
                for (index in 0 until extractor.trackCount) {
                    val candidate = extractor.getTrackFormat(index)
                    val mime = candidate.getString(MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith("video/")) {
                        selectedTrack = index
                        format = candidate
                        break
                    }
                }
                val videoFormat = format
                    ?: throw IllegalArgumentException("The imported file has no video track.")
                val mime = videoFormat.getString(MediaFormat.KEY_MIME)
                    ?: throw IllegalArgumentException("Video track has no codec MIME type.")
                val durationUs = if (videoFormat.containsKey(MediaFormat.KEY_DURATION)) {
                    videoFormat.getLong(MediaFormat.KEY_DURATION).coerceAtLeast(0L)
                } else {
                    0L
                }
                val width = if (videoFormat.containsKey(MediaFormat.KEY_WIDTH)) {
                    videoFormat.getInteger(MediaFormat.KEY_WIDTH)
                } else {
                    0
                }
                val height = if (videoFormat.containsKey(MediaFormat.KEY_HEIGHT)) {
                    videoFormat.getInteger(MediaFormat.KEY_HEIGHT)
                } else {
                    0
                }
                val rotation = normalizeRotation(
                    if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                        videoFormat.getInteger(MediaFormat.KEY_ROTATION)
                    } else {
                        0
                    }
                )

                extractor.selectTrack(selectedTrack)
                val targetTimeUs = if (durationUs > 0L) {
                    startTimeUs.coerceIn(0L, (durationUs - 1L).coerceAtLeast(0L))
                } else {
                    startTimeUs
                }
                if (targetTimeUs > 0L) {
                    extractor.seekTo(targetTimeUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                }

                val createdCodec = try {
                    MediaCodec.createDecoderByType(mime)
                } catch (error: Exception) {
                    throw IllegalArgumentException("No Android decoder is available for $mime.", error)
                }
                codec = createdCodec
                createdCodec.configure(videoFormat, null, null, 0)
                createdCodec.start()
                codecStarted = true

                return MediaCodecPlaybackSession(
                    extractor = extractor,
                    codec = createdCodec,
                    durationUs = durationUs,
                    sourceWidth = width,
                    sourceHeight = height,
                    rotationDegrees = rotation,
                    initialFrameFloorUs = targetTimeUs
                )
            } catch (error: Throwable) {
                if (codec != null) {
                    if (codecStarted) {
                        try { codec.stop() } catch (_: Exception) { }
                    }
                    try { codec.release() } catch (_: Exception) { }
                }
                try { extractor.release() } catch (_: Exception) { }
                throw error
            }
        }

        private fun normalizeRotation(value: Int): Int {
            val normalized = ((value % 360) + 360) % 360
            return if (normalized == 0 || normalized == 90 ||
                normalized == 180 || normalized == 270
            ) normalized else 0
        }
    }

    private val bufferInfo = MediaCodec.BufferInfo()
    private var inputEosQueued = false
    private var extractorExhausted = false
    private var outputEos = false
    private var firstFrameNotBeforeUs: Long? = initialFrameFloorUs
    private var closed = false

    /**
     * Returns exactly one decoded output frame, null when cancelled, or a map
     * with endOfStream=true after the decoder drains. Does not recreate codec.
     */
    fun nextFrame(
        maxWidth: Int,
        maxHeight: Int,
        jpegQuality: Int,
        cancelled: () -> Boolean
    ): Map<String, Any>? {
        ensureOpen()
        if (maxWidth !in 1..4096 || maxHeight !in 1..4096 ||
            jpegQuality !in 50..100
        ) {
            throw IllegalArgumentException("Playback frame output bounds are invalid.")
        }
        if (outputEos) return endOfStream()
        val startedAt = SystemClock.elapsedRealtime()

        while (SystemClock.elapsedRealtime() - startedAt <= MAX_FRAME_WAIT_MS) {
            if (cancelled()) return null

            if (!inputEosQueued) {
                val inputIndex = codec.dequeueInputBuffer(0L)
                if (inputIndex >= 0) {
                    val inputBuffer = codec.getInputBuffer(inputIndex)
                        ?: throw IllegalStateException("Decoder input buffer is unavailable.")
                    inputBuffer.clear()
                    val sampleSize = extractor.readSampleData(inputBuffer, 0)
                    if (sampleSize < 0) {
                        extractorExhausted = true
                        codec.queueInputBuffer(
                            inputIndex, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                        )
                        inputEosQueued = true
                    } else {
                        val sampleTimeUs = extractor.sampleTime
                        if (sampleTimeUs < 0L) {
                            codec.queueInputBuffer(
                                inputIndex, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputEosQueued = true
                            extractorExhausted = true
                        } else {
                            codec.queueInputBuffer(inputIndex, 0, sampleSize, sampleTimeUs, 0)
                            if (!extractor.advance()) extractorExhausted = true
                        }
                    }
                }
            }

            val outputIndex = codec.dequeueOutputBuffer(bufferInfo, 10_000L)
            when {
                outputIndex >= 0 -> {
                    var encoded: Map<String, Any>? = null
                    try {
                        if (bufferInfo.size > 0 && bufferInfo.presentationTimeUs >= 0L) {
                            val frameFloor = firstFrameNotBeforeUs
                            if (frameFloor == null || bufferInfo.presentationTimeUs >= frameFloor) {
                                encoded = MediaCodecFrameDecoder.encodeOutputFrame(
                                    codec = codec,
                                    outputIndex = outputIndex,
                                    presentationTimeUs = bufferInfo.presentationTimeUs,
                                    maxWidth = maxWidth,
                                    maxHeight = maxHeight,
                                    jpegQuality = jpegQuality,
                                    rotationDegrees = rotationDegrees
                                )
                                firstFrameNotBeforeUs = null
                            }
                        }
                        if (bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            outputEos = true
                        }
                    } finally {
                        codec.releaseOutputBuffer(outputIndex, false)
                    }

                    if (encoded != null) return encoded
                    if (outputEos) return endOfStream()
                }
                outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> Unit
                outputIndex == MediaCodec.INFO_TRY_AGAIN_LATER -> Unit
                else -> Unit
            }

            if (extractorExhausted && inputEosQueued && outputEos) {
                return endOfStream()
            }
        }

        throw IllegalStateException("Persistent decoder did not produce a frame within its time budget.")
    }

    /** Resets the same codec/extractor pair to a new source timestamp. */
    fun seekTo(requestedTimeUs: Long) {
        ensureOpen()
        if (requestedTimeUs < 0L) {
            throw IllegalArgumentException("Playback seek time must be non-negative.")
        }
        val targetTimeUs = if (durationUs > 0L) {
            requestedTimeUs.coerceIn(0L, (durationUs - 1L).coerceAtLeast(0L))
        } else {
            requestedTimeUs
        }
        extractor.seekTo(targetTimeUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        codec.flush()
        inputEosQueued = false
        extractorExhausted = false
        outputEos = false
        firstFrameNotBeforeUs = targetTimeUs
    }

    override fun close() {
        if (closed) return
        closed = true
        try { codec.stop() } catch (_: Exception) { }
        try { codec.release() } catch (_: Exception) { }
        try { extractor.release() } catch (_: Exception) { }
    }

    private fun endOfStream(): Map<String, Any> = mapOf(
        "endOfStream" to true,
        "durationUs" to durationUs
    )

    private fun ensureOpen() {
        if (closed) throw IllegalStateException("Playback decoder session is closed.")
    }
}
