package com.roboparty.rpo_controller

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.roboparty.rpo_controller/platform"
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val prefs = getSharedPreferences("rpo_controller_prefs", Context.MODE_PRIVATE)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "loadPrefs" -> {
                        val data = hashMapOf<String, Any>(
                            "host" to (prefs.getString("host", "192.168.12.1") ?: "192.168.12.1"),
                            "port" to prefs.getInt("port", 8765),
                            "speedGear" to prefs.getInt("speedGear", 1),
                            "swapSticks" to prefs.getBoolean("swapSticks", false),
                        )
                        result.success(data)
                    }
                    "savePrefs" -> {
                        val host = call.argument<String>("host") ?: "192.168.12.1"
                        val port = call.argument<Int>("port") ?: 8765
                        val speedGear = call.argument<Int>("speedGear") ?: 1
                        val swapSticks = call.argument<Boolean>("swapSticks") ?: false
                        prefs.edit()
                            .putString("host", host)
                            .putInt("port", port)
                            .putInt("speedGear", speedGear)
                            .putBoolean("swapSticks", swapSticks)
                            .apply()
                        result.success(true)
                    }
                    "acquireMulticastLock" -> {
                        try {
                            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                            if (multicastLock == null) {
                                multicastLock = wm.createMulticastLock("rpo_lan_discover").apply {
                                    setReferenceCounted(false)
                                }
                            }
                            multicastLock?.acquire()
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "releaseMulticastLock" -> {
                        try {
                            if (multicastLock?.isHeld == true) {
                                multicastLock?.release()
                            }
                        } catch (_: Exception) {}
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
