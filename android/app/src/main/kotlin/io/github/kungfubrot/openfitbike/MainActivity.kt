package io.github.kungfubrot.openfitbike

import android.Manifest
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// The health plugin needs a FragmentActivity to show the Health Connect permission dialog.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "openfitbike/system")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Asks for the recording notification. Recording also works when this is denied.
                    "requestNotifications" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4711)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
