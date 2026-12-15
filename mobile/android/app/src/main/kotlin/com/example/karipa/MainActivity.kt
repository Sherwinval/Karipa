package com.example.karipa

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val connectivity by lazy { getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager }
    private var callback: ConnectivityManager.NetworkCallback? = null

    private fun isOnline(): Boolean {
        val network = connectivity.activeNetwork ?: return false
        val capabilities = connectivity.getNetworkCapabilities(network) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "karipa/workout").setMethodCallHandler { call, result ->
            if (call.method != "requestNotifications") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (Build.VERSION.SDK_INT >= 33 &&
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 301)
            }
            result.success(null)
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

    private fun stopConnectivityMonitor() {
        callback?.let(connectivity::unregisterNetworkCallback)
        callback = null
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        stopConnectivityMonitor()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
