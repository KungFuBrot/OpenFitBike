package io.github.kungfubrot.openfitbike

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The one Flutter engine, which runs the app's Dart code. Normally it ends with the screen. While
 * a tour is recorded or the heart rate comes in, it goes on when the app is swiped away, and the
 * screen finds everything as it was when it opens again.
 */
object AppEngine {
    const val ID = "openfitbike"

    /** The screen, null while there is none. */
    var activity: MainActivity? = null

    /** Whether there is something to do without the screen. */
    var keepAlive = false
        private set

    /** Speaks with the Dart code, null while the engine does not run. */
    private var system: MethodChannel? = null

    /** Files from other apps that the Dart code has not taken yet. */
    private val files = mutableListOf<Map<String, Any?>>()

    fun start(context: Context) {
        if (FlutterEngineCache.getInstance().contains(ID)) return
        val app = context.applicationContext
        val engine = FlutterEngine(app)
        val messenger = engine.dartExecutor.binaryMessenger
        val steps = StepCounter(app)
        EventChannel(messenger, "openfitbike/steps").setStreamHandler(steps)
        system = MethodChannel(messenger, "openfitbike/system").apply {
            setMethodCallHandler { call, result -> answer(app, steps, call, result) }
        }
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ID, engine)
    }

    fun end() {
        val engine = FlutterEngineCache.getInstance().get(ID) ?: return
        FlutterEngineCache.getInstance().remove(ID)
        system = null
        engine.destroy()
    }

    /** Keeps [received] until the Dart code takes it, which may only just be starting. */
    fun receive(received: List<Map<String, Any?>>) {
        files += received
        system?.invokeMethod("filesArrived", null)
    }

    private fun answer(app: Context, steps: StepCounter, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Asks for the recording notification. Recording also works when this is denied.
            "requestNotifications" -> {
                activity?.requestNotifications()
                result.success(null)
            }
            "prepareSteps" -> activity?.prepareSteps(steps, result) ?: result.success(false)
            "keepAlive" -> {
                keepAlive = call.arguments == true
                result.success(null)
            }
            "showPulse" -> {
                PulseService.show(app, call.arguments as Map<*, *>?)
                result.success(null)
            }
            "batteryUnrestricted" -> {
                val power = app.getSystemService(Context.POWER_SERVICE) as PowerManager
                result.success(power.isIgnoringBatteryOptimizations(app.packageName))
            }
            "askBatteryUnrestricted" -> result.success(
                open(
                    Intent(
                        Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                        Uri.parse("package:${app.packageName}"),
                    ),
                ),
            )
            "openHealthConnect" -> result.success(
                open(
                    Intent(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            "android.health.connect.action.HEALTH_HOME_SETTINGS"
                        } else {
                            "androidx.health.ACTION_HEALTH_CONNECT_SETTINGS"
                        },
                    ),
                ),
            )
            "takeFiles" -> {
                result.success(files.toList())
                files.clear()
            }
            "appName" -> result.success(appName(app, call.arguments as String))
            else -> result.notImplemented()
        }
    }

    /** The name of an installed app, null when there is none or it cannot be seen. */
    private fun appName(app: Context, packageName: String): String? = try {
        val packages = app.packageManager
        packages.getApplicationLabel(packages.getApplicationInfo(packageName, 0)).toString()
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    private fun open(intent: Intent): Boolean {
        val screen = activity ?: return false
        return try {
            screen.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }
}
