package com.flutterframe.flutter_frame

import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Low-frequency bring-up diagnostics only; frame pixels never cross MethodChannel. */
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
            else -> result.notImplemented()
        }
    }
}
