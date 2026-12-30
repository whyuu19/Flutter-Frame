package com.flutterframe.flutter_frame

/** Thin JNI declarations. Native handles are opaque IDs, never native pointers. */
internal object NativeRendererJni {
    init {
        System.loadLibrary("flutter_frame_renderer")
    }

    external fun nativeCreateEngine(): Long
    external fun nativeDestroyEngine(handle: Long): Boolean
    external fun nativeRenderReferenceFrame(
        handle: Long,
        width: Int,
        height: Int,
        frameIndex: Long,
        backgroundArgb: Int
    ): Long
    external fun nativeGetDiagnostics(handle: Long): String?
    external fun nativeRendererVersion(): String
}
