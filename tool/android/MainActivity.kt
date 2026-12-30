package com.flutterframe.flutter_frame

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var frameBridge: AndroidFrameBridge? = null
    private var nativeRendererHost: NativeRendererHost? = null
    private var nativeRendererChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        frameBridge?.dispose()
        val bridge = AndroidFrameBridge()
        frameBridge = bridge
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AndroidFrameBridge.CHANNEL_NAME
        ).setMethodCallHandler(bridge)

        nativeRendererChannel?.setMethodCallHandler(null)
        nativeRendererHost?.close()
        val rendererHost = NativeRendererHost()
        nativeRendererHost = rendererHost
        nativeRendererChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NativeRendererControlBridge.CHANNEL_NAME
        ).also { channel ->
            channel.setMethodCallHandler(NativeRendererControlBridge(rendererHost))
        }
    }

    override fun onDestroy() {
        nativeRendererChannel?.setMethodCallHandler(null)
        nativeRendererChannel = null
        nativeRendererHost?.close()
        nativeRendererHost = null

        frameBridge?.dispose()
        frameBridge = null
        super.onDestroy()
    }
}
