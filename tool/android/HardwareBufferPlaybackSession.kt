package com.flutterframe.flutter_frame

import android.graphics.PixelFormat
import android.hardware.HardwareBuffer
import android.media.Image
import android.media.ImageReader
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.SystemClock
import java.io.File

/**
 * Persistent surface-output decoder for the native Preview pipeline.
 * The returned frame owns its Image until native import has retained its
 * own AHardwareBuffer reference. This seam does not encode JPEG.
 *
 * Consumed by NativeHardwareBufferPlaybackBridge; output remains unverified on physical devices.
 */
internal class HardwareBufferPlaybackSession private constructor(
    private val extractor: MediaExtractor,
    private val codec: MediaCodec,
    private val reader: ImageReader,
    val durationUs: Long,
    val sourceWidth: Int,
    val sourceHeight: Int,
    val rotationDegrees: Int,
    private var firstFrameFloorUs: Long
) : AutoCloseable {
    val outputWidth: Int get() = reader.width
    val outputHeight: Int get() = reader.height
    companion object {
        private const val MAX_WAIT_MS = 750L
        private const val MAX_DIMENSION = 4096

        fun open(path: String, startUs: Long)
            : HardwareBufferPlaybackSession {
            require(startUs >= 0L)
            check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                "GPU-sampled ImageReader output requires Android 10 or newer."
            }
            val file = File(path).canonicalFile
            require(file.isFile && file.canRead()) { "Video file is unreadable." }

            val extractor = MediaExtractor()
            var codec: MediaCodec? = null
            var reader: ImageReader? = null
            var started = false
            try {
                extractor.setDataSource(file.path)
                var track = -1
                var format: MediaFormat? = null
                for (index in 0 until extractor.trackCount) {
                    val candidate = extractor.getTrackFormat(index)
                    val mime = candidate.getString(MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith("video/")) {
                        track = index
                        format = candidate
                        break
                    }
                }
                val video = format ?: error("Video track was not found.")
                val mime = video.getString(MediaFormat.KEY_MIME)
                    ?: error("Video MIME type is missing.")
                val duration = if (video.containsKey(MediaFormat.KEY_DURATION)) {
                    video.getLong(MediaFormat.KEY_DURATION).coerceAtLeast(0L)
                } else 0L
                val width = video.getInteger(MediaFormat.KEY_WIDTH)
                val height = video.getInteger(MediaFormat.KEY_HEIGHT)
                require(width in 2..MAX_DIMENSION && height in 2..MAX_DIMENSION) {
                    "Video dimensions are outside the supported native Preview bounds."
                }
                val rotation = normalizeRotation(
                    if (video.containsKey(MediaFormat.KEY_ROTATION)) {
                        video.getInteger(MediaFormat.KEY_ROTATION)
                    } else 0
                )
                val target = if (duration > 0L) {
                    startUs.coerceIn(0L, (duration - 1L).coerceAtLeast(0L))
                } else startUs
                extractor.selectTrack(track)
                if (target > 0L) extractor.seekTo(target, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

                reader = ImageReader.newInstance(
                    width, height, PixelFormat.RGBA_8888, 3,
                    HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE
                )
                val created = MediaCodec.createDecoderByType(mime)
                codec = created
                created.configure(video, reader.surface, null, 0)
                created.start()
                started = true
                return HardwareBufferPlaybackSession(
                    extractor, created, reader, duration, width, height, rotation, target
                )
            } catch (error: Throwable) {
                if (codec != null) {
                    if (started) runCatching { codec.stop() }
                    runCatching { codec.release() }
                }
                reader?.close()
                runCatching { extractor.release() }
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

    private val info = MediaCodec.BufferInfo()
    private var inputEos = false
    private var extractorEos = false
    private var outputEos = false
    private var closed = false

    @Synchronized
    fun nextFrame(cancelled: () -> Boolean): HardwareBufferDecodedFrame? {
        check(!closed) { "Decoder session is closed." }
        if (outputEos) return null
        val startedAt = SystemClock.elapsedRealtime()
        while (SystemClock.elapsedRealtime() - startedAt < MAX_WAIT_MS) {
            if (cancelled()) return null
            if (!inputEos) {
                val index = codec.dequeueInputBuffer(0L)
                if (index >= 0) {
                    val input = codec.getInputBuffer(index) ?: error("Input buffer unavailable.")
                    input.clear()
                    val size = if (extractorEos) -1 else extractor.readSampleData(input, 0)
                    val pts = if (size >= 0) extractor.sampleTime else -1L
                    if (size < 0 || pts < 0L) {
                        codec.queueInputBuffer(index, 0, 0, 0L,
                            MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputEos = true
                    } else {
                        codec.queueInputBuffer(index, 0, size, pts, 0)
                        if (!extractor.advance()) extractorEos = true
                    }
                }
            }
            val output = codec.dequeueOutputBuffer(info, 10_000L)
            if (output >= 0) {
                val pts = info.presentationTimeUs
                val pixels = info.size > 0
                val eos = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                if (pixels && pts >= firstFrameFloorUs) {
                    codec.releaseOutputBuffer(output, true)
                    val image = awaitImage(cancelled, startedAt) ?: return null
                    val imagePtsUs = image.timestamp / 1_000L
                    if (imagePtsUs < firstFrameFloorUs) {
                        image.close()
                        continue
                    }
                    firstFrameFloorUs = 0L
                    val buffer = image.hardwareBuffer
                    if (buffer == null) {
                        image.close()
                        error("ImageReader did not expose a GPU HardwareBuffer.")
                    }
                    return HardwareBufferDecodedFrame(
                        image, buffer, imagePtsUs, image.width, image.height,
                        image.cropRect.left, image.cropRect.top,
                        image.cropRect.right, image.cropRect.bottom, rotationDegrees
                    )
                }
                codec.releaseOutputBuffer(output, false)
                if (eos) {
                    outputEos = true
                    return null
                }
            } else if (output == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                // Surface output format is owned by ImageReader.
            }
        }
        error("HardwareBuffer decoder exceeded its frame wait budget.")
    }

    private fun awaitImage(cancelled: () -> Boolean, startedAt: Long): Image? {
        while (SystemClock.elapsedRealtime() - startedAt < MAX_WAIT_MS) {
            if (cancelled()) return null
            reader.acquireLatestImage()?.let { return it }
            Thread.sleep(1L)
        }
        error("ImageReader did not publish the decoded frame in time.")
    }

    @Synchronized
    fun seekTo(timeUs: Long) {
        check(!closed)
        require(timeUs >= 0L)
        val target = if (durationUs > 0L) {
            timeUs.coerceIn(0L, (durationUs - 1L).coerceAtLeast(0L))
        } else timeUs
        extractor.seekTo(target, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        codec.flush()
        while (true) (reader.acquireNextImage() ?: break).close()
        inputEos = false
        extractorEos = false
        outputEos = false
        firstFrameFloorUs = target
    }

    @Synchronized
    override fun close() {
        if (closed) return
        closed = true
        runCatching { codec.stop() }
        runCatching { codec.release() }
        reader.close()
        runCatching { extractor.release() }
    }
}

/** Keeps the Image alive until the native importer retains its own buffer ref. */
internal class HardwareBufferDecodedFrame internal constructor(
    private val image: Image,
    val hardwareBuffer: HardwareBuffer,
    val presentationTimeUs: Long,
    val width: Int,
    val height: Int,
    val cropLeft: Int,
    val cropTop: Int,
    val cropRight: Int,
    val cropBottom: Int,
    val rotationDegrees: Int
) : AutoCloseable {
    private var closed = false
    @Synchronized
    override fun close() {
        if (closed) return
        closed = true
        image.close()
    }
}
