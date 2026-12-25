package io.github.kungfubrot.openfitbike

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Lets the app receive the heart rate with the screen off. Android stops apps in the background
 * unless they show a notification. The Bluetooth connection itself lives in the Dart code.
 */
class PulseService : Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    // A value comes every second, so the processor would hardly sleep anyway. This makes sure that
    // each one is handled. The lock ends with the service.
    @SuppressLint("WakelockTimeout")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = notification(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(ID, notification)
            }
        } catch (_: RuntimeException) {
            // Android refuses it, for example because the app has just left the screen.
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        if (awake == null) {
            val power = getSystemService(Context.POWER_SERVICE) as PowerManager
            awake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "OpenHikeAndBike:pulse").apply { acquire() }
        }
        // Without the Dart code there is nothing to receive, so Android need not start it again.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        awake?.release()
        awake = null
        super.onDestroy()
    }

    companion object {
        private const val ID = 4720
        private const val CHANNEL = "pulse"
        private var running = false

        /** What the notification says, in the language of the app. */
        private var texts: Map<*, *> = emptyMap<String, String>()

        /** Shows [texts], or ends the service when they are null. */
        fun show(context: Context, texts: Map<*, *>?) {
            val service = Intent(context, PulseService::class.java)
            if (texts == null) {
                context.stopService(service)
                return
            }
            this.texts = texts
            if (running) {
                val manager = manager(context)
                // Swiped away by the user: the service goes on, and the notification stays away.
                if (manager.activeNotifications.any { it.id == ID }) {
                    manager.notify(ID, notification(context))
                }
                return
            }
            // Android asks for this permission before it allows a service for a Bluetooth device.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                return
            }
            AppEngine.activity?.requestNotifications()
            try {
                context.startService(service)
            } catch (_: IllegalStateException) {
                // Not on the screen. The next try comes when the app is opened.
            }
        }

        private fun manager(context: Context) =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        private fun notification(context: Context): Notification {
            manager(context).createNotificationChannel(
                // Low: no sound, no pop-up.
                NotificationChannel(CHANNEL, "${texts["channel"]}", NotificationManager.IMPORTANCE_LOW),
            )
            val open = PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            return Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle("${texts["title"]}")
                .setContentText("${texts["text"]}")
                .setContentIntent(open)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .build()
        }
    }
}
