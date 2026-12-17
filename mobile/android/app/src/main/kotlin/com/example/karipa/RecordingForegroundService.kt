package com.example.karipa

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

/** Keeps the app's Geolocator stream running using a single location foreground notification. */
class RecordingForegroundService : Service() {
    companion object {
        private const val NOTIFICATION_ID = 401
        var onAction: ((String, String) -> Unit)? = null
    }

    private var session: String? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            "start" -> {
                val id = intent.getStringExtra("session") ?: return START_NOT_STICKY
                try {
                    startForeground(NOTIFICATION_ID, buildNotification(intent, id))
                    session = id
                    keepCpuAwake()
                    onAction?.invoke("started", id)
                } catch (error: SecurityException) {
                    Log.w("RecordingService", "Could not start location foreground service", error)
                    onAction?.invoke("unavailable", id)
                    stopSelf()
                }
            }
            "update" -> {
                val id = session
                if (id != null && id == intent.getStringExtra("session")) {
                    notifications.notify(NOTIFICATION_ID, buildNotification(intent, id))
                }
            }
            "pause", "resume" -> {
                val id = session
                if (id != null && id == intent.getStringExtra("session")) {
                    onAction?.invoke(intent.action!!, id)
                }
            }
        }
        if (session == null) stopSelf(startId)
        return START_NOT_STICKY
    }

    @SuppressLint("WakelockTimeout") // Released when this recording service is destroyed.
    private fun keepCpuAwake() {
        if (wakeLock != null) return
        wakeLock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Karipa:ActiveRecording")
            .apply { acquire() }
    }

    private fun buildNotification(intent: Intent, session: String): Notification {
        val channelId = intent.getStringExtra("channelId")!!
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(
                NotificationChannel(channelId, "Active recording", NotificationManager.IMPORTANCE_LOW)
                    .apply {
                        setSound(null, null)
                        enableVibration(false)
                    }
            )
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        val body = intent.getStringExtra("body")
        val action = intent.getStringExtra("action")!!
        return builder
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentTitle(intent.getStringExtra("title"))
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setShowWhen(false)
            .setOngoing(intent.getBooleanExtra("ongoing", true))
            .setAutoCancel(intent.getBooleanExtra("autoCancel", false))
            .setOnlyAlertOnce(intent.getBooleanExtra("onlyAlertOnce", true))
            .setContentIntent(recordingIntent("open", session, openActivity = true))
            .addAction(notificationAction(intent.getStringExtra("actionLabel")!!, action, session))
            .addAction(notificationAction("Stop", "stop", session, openActivity = true))
            .build().apply {
                if (intent.getBooleanExtra("noClear", true)) flags = flags or Notification.FLAG_NO_CLEAR
            }
    }

    private fun notificationAction(
        label: String, action: String, session: String, openActivity: Boolean = false,
    ): Notification.Action {
        val builder = Notification.Action.Builder(
            null, label, recordingIntent(action, session, openActivity),
        )
        if (Build.VERSION.SDK_INT >= 31) builder.setAuthenticationRequired(false)
        return builder.build()
    }

    private fun recordingIntent(action: String, session: String, openActivity: Boolean): PendingIntent {
        val intent = Intent(this, if (openActivity) MainActivity::class.java else javaClass)
            .setAction(action)
            .putExtra("session", session)
        // Keep commands distinct across sessions without sending Flutter a deep link.
        val requestCode = session.hashCode()
        return if (openActivity) {
            intent.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            PendingIntent.getActivity(this, requestCode, intent, PendingIntent.FLAG_IMMUTABLE)
        } else {
            PendingIntent.getService(this, requestCode, intent, PendingIntent.FLAG_IMMUTABLE)
        }
    }

    override fun onDestroy() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        wakeLock?.release()
        super.onDestroy()
    }
}
