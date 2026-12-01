package bid.stephen.aitutor

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var audio: DeviceAudio? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        audio = DeviceAudio(this)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "bid.stephen.aitutor/device_audio",
        ).setMethodCallHandler { call, reply -> audio?.handle(call, reply) }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        audio?.permissionResult(code)
    }

    override fun onPause() {
        audio?.stopAll()
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "bid.stephen.aitutor/device_audio",
        ).setMethodCallHandler(null)
        audio?.close()
        audio = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
