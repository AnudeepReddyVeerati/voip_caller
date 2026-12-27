package com.example.voip_caller

import android.os.PowerManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var earLock: PowerManager.WakeLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "voip_caller/device")
            .setMethodCallHandler { call, result ->
                val on = call.arguments as? Boolean ?: false
                when (call.method) {
                    "keepScreenOn" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (on) window.addFlags(flag) else window.clearFlags(flag)
                        result.success(null)
                    }
                    "earSensor" -> {
                        setEarSensor(on)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Blanks the screen while something is close to it, like your ear. */
    private fun setEarSensor(on: Boolean) {
        if (on) {
            if (earLock?.isHeld == true) return
            val power = getSystemService(POWER_SERVICE) as PowerManager
            val level = PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK
            if (!power.isWakeLockLevelSupported(level)) return
            earLock = power.newWakeLock(level, "voip_caller:ear").apply {
                acquire(4 * 60 * 60 * 1000L)
            }
        } else {
            earLock?.let { if (it.isHeld) it.release() }
            earLock = null
        }
    }

    override fun onDestroy() {
        setEarSensor(false)
        super.onDestroy()
    }
}
