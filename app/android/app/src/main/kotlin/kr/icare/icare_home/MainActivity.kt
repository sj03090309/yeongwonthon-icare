package kr.icare.icare_home

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var deviceBridge: DeviceBridgePlugin? = null
    private var collectionBridge: CollectionBridgePlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deviceBridge = DeviceBridgePlugin(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        collectionBridge = CollectionBridgePlugin(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        deviceBridge?.close()
        deviceBridge = null
        collectionBridge?.close()
        collectionBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
