package com.flutterframe.flutter_frame

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var frameBridge: AndroidFrameBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        frameBridge?.dispose()
        val bridge = AndroidFrameBridge()
        frameBridge = bridge
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AndroidFrameBridge.CHANNEL_NAME
        ).setMethodCallHandler(bridge)
    }

    override fun onDestroy() {
        frameBridge?.dispose()
        frameBridge = null
        super.onDestroy()
    }
}
