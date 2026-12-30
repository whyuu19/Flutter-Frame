package com.flutterframe.flutter_frame

import android.content.ComponentCallbacks2
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var frameBridge: AndroidFrameBridge? = null
    private var nativeRendererHost: NativeRendererHost? = null
    private var nativeRendererChannel: MethodChannel? = null
    private var flutterRenderer: FlutterRenderer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterRenderer = flutterEngine.renderer

        frameBridge?.dispose()
        val bridge = AndroidFrameBridge()
        frameBridge = bridge
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AndroidFrameBridge.CHANNEL_NAME
        ).setMethodCallHandler(bridge)

        nativeRendererChannel?.setMethodCallHandler(null)
        nativeRendererHost?.close()
        val rendererHost = NativeRendererHost(this, flutterEngine.renderer)
        nativeRendererHost = rendererHost
        nativeRendererChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NativeRendererControlBridge.CHANNEL_NAME
        ).also { channel ->
            channel.setMethodCallHandler(NativeRendererControlBridge(rendererHost))
        }
    }

    override fun onTrimMemory(level: Int) {
        flutterRenderer?.onTrimMemory(level)
        nativeRendererHost?.onMemoryTrim(level)
        super.onTrimMemory(level)
    }

    override fun onLowMemory() {
        flutterRenderer?.onTrimMemory(ComponentCallbacks2.TRIM_MEMORY_COMPLETE)
        nativeRendererHost?.onMemoryTrim(ComponentCallbacks2.TRIM_MEMORY_COMPLETE)
        super.onLowMemory()
    }

    override fun onResume() {
        super.onResume()
        flutterRenderer?.restoreSurfaceProducers()
    }

    override fun onDestroy() {
        nativeRendererChannel?.setMethodCallHandler(null)
        nativeRendererChannel = null
        nativeRendererHost?.close()
        nativeRendererHost = null

        frameBridge?.dispose()
        frameBridge = null
        flutterRenderer = null
        super.onDestroy()
    }
}
