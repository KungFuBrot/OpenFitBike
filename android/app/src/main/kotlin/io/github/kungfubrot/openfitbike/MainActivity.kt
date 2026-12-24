package io.github.kungfubrot.openfitbike

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodChannel

// The health plugin needs a FragmentActivity to show the Health Connect permission dialog.
class MainActivity : FlutterFragmentActivity() {
    private var stepsAnswer: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // First, because the Flutter view looks for its engine while the screen is created.
        AppEngine.start(this)
        AppEngine.activity = this
        super.onCreate(savedInstanceState)
    }

    override fun getCachedEngineId() = AppEngine.ID

    override fun shouldDestroyEngineWithHost() = false

    override fun onDestroy() {
        super.onDestroy()
        // When the app was opened again at once, the new screen already uses the engine.
        if (AppEngine.activity !== this) return
        AppEngine.activity = null
        if (isFinishing && !AppEngine.keepAlive) AppEngine.end()
    }

    fun requestNotifications() {
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(permission), NOTIFICATIONS)
        }
    }

    /** Answers whether steps can be counted, after asking for the permission if needed. */
    fun prepareSteps(steps: StepCounter, result: MethodChannel.Result) {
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
