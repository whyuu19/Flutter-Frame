package com.flutterframe.flutter_frame

import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Low-frequency renderer lifecycle and diagnostics control; pixels never use MethodChannel. */
internal class NativeRendererControlBridge(
    private val rendererHost: NativeRendererHost
) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL_NAME = "com.flutterframe/native_renderer"
        private const val TAG = "FlutterFrameRenderer"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val callback: (Result<Map<String, Any>>) -> Unit = { outcome ->
            outcome.fold(
                onSuccess = result::success,
                onFailure = { error ->
                    Log.e(TAG, "Native renderer command failed: " + error.message, error)
                    result.error(
                        "native_renderer_error",
                        error.message ?: error.javaClass.simpleName,
                        null
                    )
                }
            )
        }

        when (call.method) {
            "runCpuReferenceSelfTest" -> rendererHost.runCpuReferenceSelfTest(callback)
            "getDiagnostics" -> rendererHost.getDiagnostics(callback)
            "createOutputTexture" -> {
                val width = call.argument<Number>("width")?.toInt() ?: 0
                val height = call.argument<Number>("height")?.toInt() ?: 0
                runCatching { rendererHost.createOutputTexture(width, height, callback) }
                    .onFailure { result.error("invalid_dimensions", it.message, null) }
            }
            "resizeOutputTexture" -> {
                val width = call.argument<Number>("width")?.toInt() ?: 0
                val height = call.argument<Number>("height")?.toInt() ?: 0
                runCatching { rendererHost.resizeOutputTexture(width, height, callback) }
                    .onFailure { result.error("invalid_dimensions", it.message, null) }
            }
            "renderGpuTestFrame" -> {
                val frameIndex = call.argument<Number>("frameIndex")?.toLong()
                if (frameIndex == null || frameIndex < 0L) {
                    result.error("invalid_frame", "A non-negative frameIndex is required.", null)
                } else {
                    rendererHost.renderGpuTestFrame(frameIndex, callback)
                }
            }
            "trimGpuResources" -> rendererHost.trimGpuResources(callback)
            "releaseOutputTexture" -> rendererHost.releaseOutputTexture(callback)
            else -> result.notImplemented()
        }
    }
}
