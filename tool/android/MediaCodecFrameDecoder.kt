package com.flutterframe.flutter_frame

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.Image
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.SystemClock
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * One-shot, timestamp-aware Android video frame decoder.
 *
 * The returned timestamp is copied from MediaCodec.BufferInfo.presentationTimeUs.
 * This decoder is intentionally a random-access extraction path, not a realtime
 * playback loop. It seeks to the previous sync sample and decodes forward.
 */
internal object MediaCodecFrameDecoder {
    private const val DEQUEUE_TIMEOUT_US = 10_000L
    private const val MAX_DECODE_WALL_TIME_MS = 15_000L
    private const val MAX_DECODED_OUTPUT_FRAMES = 1_200
    private const val MAX_FRAME_PIXELS = 50_000_000L

    private data class EncodedImage(
        val bytes: ByteArray,
        val width: Int,
        val height: Int
    )

    private data class Candidate(
        val bytes: ByteArray,
        val width: Int,
        val height: Int,
        val presentationTimeUs: Long
    )

    fun decode(
        rawPath: String,
        requestedTimeUs: Long,
        maxWidth: Int,
        maxHeight: Int,
        jpegQuality: Int,
        cancelled: () -> Boolean
    ): Map<String, Any>? {
        val file = File(rawPath).canonicalFile
        if (!file.isFile || !file.canRead()) {
            throw IllegalArgumentException("Imported video file is missing or unreadable.")
        }

        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        var codecStarted = false
        try {
            extractor.setDataSource(file.path)
            val trackIndex = findVideoTrack(extractor)
            if (trackIndex < 0) {
                throw IllegalArgumentException("The imported file has no supported video track.")
            }

            extractor.selectTrack(trackIndex)
            val format = extractor.getTrackFormat(trackIndex)
            val mime = format.getString(MediaFormat.KEY_MIME)
                ?: throw IllegalArgumentException("Video track does not declare a codec MIME type.")
            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION).coerceAtLeast(0L)
            } else {
                0L
            }
            val rotationDegrees = if (format.containsKey(MediaFormat.KEY_ROTATION)) {
                normalizeRotation(format.getInteger(MediaFormat.KEY_ROTATION))
            } else {
                0
            }
            val targetTimeUs = if (durationUs > 0L) {
                requestedTimeUs.coerceIn(0L, (durationUs - 1L).coerceAtLeast(0L))
            } else {
                requestedTimeUs
            }

            extractor.seekTo(targetTimeUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            if (cancelled()) return null

            codec = try {
                MediaCodec.createDecoderByType(mime)
            } catch (error: Exception) {
                throw IllegalArgumentException("No Android decoder is available for $mime.", error)
            }
            codec.configure(format, null, null, 0)
            codec.start()
            codecStarted = true

            val bufferInfo = MediaCodec.BufferInfo()
            var inputEosQueued = false
            var extractorExhausted = false
            var outputEos = false
            var decodedFrames = 0
            val startedAt = SystemClock.elapsedRealtime()
            var bestBefore: Candidate? = null
            var selected: Candidate? = null

            while (!outputEos && selected == null) {
                if (cancelled()) return null
                if (SystemClock.elapsedRealtime() - startedAt > MAX_DECODE_WALL_TIME_MS) {
                    throw IllegalStateException("Frame decode exceeded its time budget.")
                }

                if (!inputEosQueued) {
                    val inputIndex = codec.dequeueInputBuffer(DEQUEUE_TIMEOUT_US)
                    if (inputIndex >= 0) {
                        val inputBuffer = codec.getInputBuffer(inputIndex)
                            ?: throw IllegalStateException("Decoder input buffer is unavailable.")
                        inputBuffer.clear()
                        if (extractorExhausted) {
                            codec.queueInputBuffer(
                                inputIndex, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputEosQueued = true
                        } else {
                            val sampleSize = extractor.readSampleData(inputBuffer, 0)
                            val sampleTimeUs = extractor.sampleTime
                            if (sampleSize < 0 || sampleTimeUs < 0L) {
                                codec.queueInputBuffer(
                                    inputIndex, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                )
                                inputEosQueued = true
                            } else {
                                // MediaFormat from MediaExtractor already carries codec-specific
                                // data (csd-0/csd-1), which MediaCodec submits after start().
                                // Ordinary compressed samples therefore use no extra flags.
                                codec.queueInputBuffer(
                                    inputIndex, 0, sampleSize, sampleTimeUs, 0
                                )
                                if (!extractor.advance()) extractorExhausted = true
                            }
                        }
                    }
                }

                val outputIndex = codec.dequeueOutputBuffer(bufferInfo, DEQUEUE_TIMEOUT_US)
                when {
                    outputIndex >= 0 -> {
                        try {
                            if (bufferInfo.size > 0) {
                                decodedFrames++
                                if (decodedFrames > MAX_DECODED_OUTPUT_FRAMES) {
                                    throw IllegalStateException(
                                        "Frame decode exceeded its decoded-frame budget."
                                    )
                                }
                                val ptsUs = bufferInfo.presentationTimeUs
                                if (ptsUs >= 0L) {
                                    when {
                                        ptsUs == targetTimeUs -> {
                                            selected = encodeCandidate(
                                                codec, outputIndex, ptsUs,
                                                maxWidth, maxHeight, jpegQuality
                                            )
                                        }
                                        ptsUs < targetTimeUs -> {
                                            val previous = bestBefore
                                            if (previous == null ||
                                                targetTimeUs - ptsUs <
                                                targetTimeUs - previous.presentationTimeUs
                                            ) {
                                                bestBefore = encodeCandidate(
                                                    codec, outputIndex, ptsUs,
                                                    maxWidth, maxHeight, jpegQuality
                                                )
                                            }
                                        }
                                        else -> {
                                            val previous = bestBefore
                                            selected = if (
                                                previous == null ||
                                                ptsUs - targetTimeUs <
                                                targetTimeUs - previous.presentationTimeUs
                                            ) {
                                                encodeCandidate(
                                                    codec, outputIndex, ptsUs,
                                                    maxWidth, maxHeight, jpegQuality
                                                )
                                            } else {
                                                previous
                                            }
                                        }
                                    }
                                }
                            }
                        } finally {
                            codec.releaseOutputBuffer(outputIndex, false)
                        }

                        if (bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            outputEos = true
                        }
                    }
                    outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        // The decoder may announce its concrete output color format here.
                        // getOutputImage() below is the supported flexible YUV access path.
                    }
                    outputIndex == MediaCodec.INFO_TRY_AGAIN_LATER -> Unit
                    else -> Unit
                }
            }

            if (selected == null) selected = bestBefore
            val frame = selected
                ?: throw IllegalStateException("The decoder produced no video frame for this request.")
            if (cancelled()) return null

            return mapOf(
                "bytes" to frame.bytes,
                "timestampUs" to frame.presentationTimeUs,
                "timestampIsExact" to true,
                "width" to frame.width,
                "height" to frame.height,
                "rotationDegrees" to rotationDegrees,
                "durationUs" to durationUs
            )
        } finally {
            if (codec != null) {
                if (codecStarted) {
                    try { codec.stop() } catch (_: Exception) { }
                }
                try { codec.release() } catch (_: Exception) { }
            }
            try { extractor.release() } catch (_: Exception) { }
        }
    }

    internal fun encodeOutputFrame(
        codec: MediaCodec,
        outputIndex: Int,
        presentationTimeUs: Long,
        maxWidth: Int,
        maxHeight: Int,
        jpegQuality: Int,
        rotationDegrees: Int
    ): Map<String, Any> {
        val candidate = encodeCandidate(
            codec,
            outputIndex,
            presentationTimeUs,
            maxWidth,
            maxHeight,
            jpegQuality
        )
        return mapOf(
            "bytes" to candidate.bytes,
            "timestampUs" to candidate.presentationTimeUs,
            "timestampIsExact" to true,
            "width" to candidate.width,
            "height" to candidate.height,
            "rotationDegrees" to rotationDegrees
        )
    }

    private fun encodeCandidate(
        codec: MediaCodec,
        outputIndex: Int,
        presentationTimeUs: Long,
        maxWidth: Int,
        maxHeight: Int,
        jpegQuality: Int
    ): Candidate {
        val image = codec.getOutputImage(outputIndex)
            ?: throw IllegalStateException(
                "This Android decoder did not expose a readable YUV output image."
            )
        val encoded = try {
            encodeImage(image, maxWidth, maxHeight, jpegQuality)
        } finally {
            image.close()
        }
        return Candidate(
            bytes = encoded.bytes,
            width = encoded.width,
            height = encoded.height,
            presentationTimeUs = presentationTimeUs
        )
    }

    private fun findVideoTrack(extractor: MediaExtractor): Int {
        for (index in 0 until extractor.trackCount) {
            val format = extractor.getTrackFormat(index)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith("video/")) return index
        }
        return -1
    }

    private fun normalizeRotation(rotation: Int): Int {
        val normalized = ((rotation % 360) + 360) % 360
        return if (normalized in listOf(0, 90, 180, 270)) normalized else 0
    }

    private fun encodeImage(
        image: Image,
        maxWidth: Int,
        maxHeight: Int,
        quality: Int
    ): EncodedImage {
        if (image.format != ImageFormat.YUV_420_888) {
            throw IllegalStateException("Unsupported decoder image format: ${image.format}.")
        }
        val crop = image.cropRect
        val left = crop.left + (crop.left % 2)
        val top = crop.top + (crop.top % 2)
        val width = ((crop.right - left) / 2) * 2
        val height = ((crop.bottom - top) / 2) * 2
        if (width <= 0 || height <= 0) {
            throw IllegalStateException("Decoder returned an empty cropped frame.")
        }
        if (width.toLong() * height.toLong() > MAX_FRAME_PIXELS) {
            throw IllegalStateException("Decoded frame exceeds the safe pixel budget.")
        }

        val scale = min(
            1.0,
            min(maxWidth.toDouble() / width, maxHeight.toDouble() / height)
        )
        // YUV 4:2:0 requires even output dimensions. Keep the original size
        // when it already fits, otherwise sample directly into a bounded NV21
        // buffer instead of encoding/decoding a full-resolution JPEG first.
        val outputWidth = if (scale < 1.0) {
            max(2, ((width * scale).toInt() / 2) * 2).coerceAtMost(width)
        } else {
            width
        }
        val outputHeight = if (scale < 1.0) {
            max(2, ((height * scale).toInt() / 2) * 2).coerceAtMost(height)
        } else {
            height
        }
        val scaleX = width.toDouble() / outputWidth
        val scaleY = height.toDouble() / outputHeight

        val planes = image.planes
        if (planes.size < 3) {
            throw IllegalStateException("Decoder returned incomplete YUV planes.")
        }
        val yPlane = planes[0]
        val uPlane = planes[1]
        val vPlane = planes[2]
        val nv21 = ByteArray(outputWidth * outputHeight * 3 / 2)
        var output = 0

        for (row in 0 until outputHeight) {
            val sourceY = (row * scaleY).toInt().coerceIn(0, height - 1)
            for (column in 0 until outputWidth) {
                val sourceX = (column * scaleX).toInt().coerceIn(0, width - 1)
                nv21[output++] = planeByte(yPlane, left + sourceX, top + sourceY)
            }
        }
        for (row in 0 until outputHeight step 2) {
            val sourceY = (row * scaleY).toInt().coerceIn(0, height - 1)
            val chromaY = (top + sourceY) / 2
            for (column in 0 until outputWidth step 2) {
                val sourceX = (column * scaleX).toInt().coerceIn(0, width - 1)
                val chromaX = (left + sourceX) / 2
                nv21[output++] = planeByte(vPlane, chromaX, chromaY)
                nv21[output++] = planeByte(uPlane, chromaX, chromaY)
            }
        }

        val jpeg = ByteArrayOutputStream()
        val yuv = YuvImage(nv21, ImageFormat.NV21, outputWidth, outputHeight, null)
        if (!yuv.compressToJpeg(
                Rect(0, 0, outputWidth, outputHeight),
                quality,
                jpeg
            )
        ) {
            throw IllegalStateException("Could not encode decoder output as JPEG.")
        }
        return EncodedImage(jpeg.toByteArray(), outputWidth, outputHeight)
    }

    private fun planeByte(plane: Image.Plane, x: Int, y: Int): Byte {
        val buffer: ByteBuffer = plane.buffer
        val index = buffer.position() + y * plane.rowStride + x * plane.pixelStride
        if (index < buffer.position() || index >= buffer.limit()) {
            throw IllegalStateException("Decoder returned an invalid YUV plane layout.")
        }
        return buffer.get(index)
    }
}
