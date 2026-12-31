package com.flutterframe.flutter_frame

import android.hardware.HardwareBuffer
import android.view.Surface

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
    external fun nativeAttachSurface(handle: Long, surface: Surface): Boolean
    external fun nativeDetachSurface(handle: Long): Boolean
    external fun nativeRenderGpuFrame(handle: Long, frameIndex: Long): Boolean
    external fun nativeSetGpuBudget(handle: Long, budgetBytes: Long): Boolean
    external fun nativeTrimGpuResources(handle: Long): Boolean
    external fun nativeImportHardwareBuffer(
        handle: Long,
        hardwareBuffer: HardwareBuffer
    ): Long
    external fun nativeRenderImportedFrame(handle: Long, resourceId: Long): Boolean
    external fun nativeReleaseGpuResource(handle: Long, resourceId: Long): Boolean
    external fun nativePinGpuResource(handle: Long, resourceId: Long): Boolean
    external fun nativeUnpinGpuResource(handle: Long, resourceId: Long): Boolean
    external fun nativeGetDiagnostics(handle: Long): String?
    external fun nativeRendererVersion(): String
}
