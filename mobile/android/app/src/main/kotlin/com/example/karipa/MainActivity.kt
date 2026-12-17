package com.example.karipa

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val WORKOUT_NOTIFICATION_PERMISSION = 301
    }

    private val connectivity by lazy { getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager }
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var workoutChannel: MethodChannel? = null
    private var workoutSession: String? = null
    private var requestedNotifications = false

    private fun isOnline(): Boolean {
        val network = connectivity.activeNetwork ?: return false
        val capabilities = connectivity.getNetworkCapabilities(network) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        workoutChannel = MethodChannel(messenger, "karipa/workout").apply {
            setMethodCallHandler(::handleWorkoutCall)
        }
        RecordingForegroundService.onAction = { action, session ->
            if (session == workoutSession) {
                if (action == "started") requestWorkoutNotifications()
                else workoutChannel?.invokeMethod(action, session)
            }
        }
        MethodChannel(messenger, "karipa/connectivity").setMethodCallHandler { call, result ->
            if (call.method == "isOnline") result.success(isOnline()) else result.notImplemented()
        }
        EventChannel(messenger, "karipa/connectivity/events").setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    val listener = object : ConnectivityManager.NetworkCallback() {
                        private fun publish() = runOnUiThread {
                            if (callback === this) events.success(isOnline())
                        }

                        override fun onAvailable(network: Network) = publish()
                        override fun onLost(network: Network) = publish()
                        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = publish()
                    }
                    callback = listener
                    connectivity.registerDefaultNetworkCallback(listener)
                    events.success(isOnline())
                }

                override fun onCancel(arguments: Any?) = stopConnectivityMonitor()
            }
        )
    }

    private fun handleWorkoutCall(call: MethodCall, result: MethodChannel.Result) {
        val session = call.argument<String>("session")
        val service = Intent(this, RecordingForegroundService::class.java)
        when (call.method) {
            "start", "update" -> {
                if (call.method == "start") workoutSession = session
                if (session == workoutSession) {
                    service.action = call.method
                    service.putExtra("session", session)
                    for (key in listOf("title", "body", "action", "actionLabel", "channelId")) {
                        service.putExtra(key, call.argument<String>(key))
                    }
                    for (key in listOf("ongoing", "noClear", "autoCancel", "onlyAlertOnce")) {
                        service.putExtra(key, call.argument<Boolean>(key) == true)
                    }
                    try {
                        startService(service)
                    } catch (error: IllegalStateException) {
                        result.error("service_start_failed", error.message, null)
                        return
                    } catch (error: SecurityException) {
                        result.error("location_permission_required", error.message, null)
                        return
                    }
                }
            }
            "stop" -> if (session == workoutSession) {
                workoutSession = null
                stopService(service)
            }
            else -> {
                result.notImplemented()
                return
            }
        }
        result.success(null)
    }

    private fun requestWorkoutNotifications() {
        if (Build.VERSION.SDK_INT >= 33 && !requestedNotifications &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestedNotifications = true
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS), WORKOUT_NOTIFICATION_PERMISSION,
            )
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == WORKOUT_NOTIFICATION_PERMISSION &&
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        ) {
            workoutSession?.let { workoutChannel?.invokeMethod("refresh", it) }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val action = intent.action
        val session = intent.getStringExtra("session")
        if (session == workoutSession && session != null &&
            (action == "open" || action == "stop")
        ) {
            workoutChannel?.invokeMethod(action, session)
        }
    }

    private fun stopConnectivityMonitor() {
        callback?.let(connectivity::unregisterNetworkCallback)
        callback = null
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        stopConnectivityMonitor()
        workoutChannel?.setMethodCallHandler(null)
        workoutChannel = null
        RecordingForegroundService.onAction = null
        stopService(Intent(this, RecordingForegroundService::class.java))
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
