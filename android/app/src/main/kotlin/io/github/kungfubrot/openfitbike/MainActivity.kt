package io.github.kungfubrot.openfitbike

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

// The health plugin needs a FragmentActivity to show the Health Connect permission dialog.
class MainActivity : FlutterFragmentActivity() {
    private var stepsAnswer: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val steps = StepCounter(applicationContext)
        EventChannel(messenger, "openfitbike/steps").setStreamHandler(steps)
        MethodChannel(messenger, "openfitbike/system").setMethodCallHandler { call, result ->
            when (call.method) {
                // Asks for the recording notification. Recording also works when this is denied.
                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATIONS)
                    }
                    result.success(null)
                }
                "prepareSteps" -> prepareSteps(steps, result)
                else -> result.notImplemented()
            }
        }
    }

    /** Answers whether steps can be counted, after asking for the permission if needed. */
    private fun prepareSteps(steps: StepCounter, result: MethodChannel.Result) {
        val permission = Manifest.permission.ACTIVITY_RECOGNITION
        when {
            !steps.available -> result.success(false)
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED ->
                result.success(true)
            else -> {
                // Only one question at a time.
                stepsAnswer?.success(false)
                stepsAnswer = result
                requestPermissions(arrayOf(permission), STEPS)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != STEPS) return
        stepsAnswer?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        stepsAnswer = null
    }

    private companion object {
        const val NOTIFICATIONS = 4711
        const val STEPS = 4712
    }
}
