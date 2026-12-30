package com.selfuse.reader.light_novel_reader

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "light_novel_reader/effects"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "vibrate" -> {
                        val duration = (call.argument<Int>("durationMs") ?: 20).toLong().coerceIn(5L, 200L)
                        val amplitude = (call.argument<Int>("amplitude") ?: 128).coerceIn(1, 255)
                        triggerVibration(duration, amplitude)
                        result.success(true)
                    }
                    "hasAmplitudeControl" -> {
                        val vib = getVibrator()
                        val hasAmp = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && vib != null) {
                            vib.hasAmplitudeControl()
                        } else {
                            false
                        }
                        result.success(hasAmp)
                    }
                    "getRefreshRateInfo" -> {
                        result.success(readRefreshRateInfo())
                    }
                    "setPreferredRefreshRate" -> {
                        val targetHz = (call.argument<Number>("targetHz")?.toFloat() ?: 0f)
                        applyPreferredRefreshRate(targetHz)
                        result.success(readRefreshRateInfo())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun getVibrator(): Vibrator? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
            vm?.defaultVibrator
        } else {
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    }

    @Suppress("DEPRECATION")
    private fun triggerVibration(durationMs: Long, amplitude: Int) {
        val vib = getVibrator() ?: return
        if (!vib.hasVibrator()) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val amp = if (vib.hasAmplitudeControl()) amplitude else VibrationEffect.DEFAULT_AMPLITUDE
                vib.vibrate(VibrationEffect.createOneShot(durationMs, amp))
            } else {
                vib.vibrate(durationMs)
            }
        } catch (_: Throwable) {
            // Ignore hardware/OEM restrictions safely
        }
    }

    @Suppress("DEPRECATION")
    private fun readRefreshRateInfo(): Map<String, Any> {
        val d = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            windowManager.defaultDisplay
        }
        val currentHz = d?.refreshRate?.toDouble() ?: 60.0
        val modes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && d != null) {
            d.supportedModes.map { it.refreshRate.toDouble() }.distinct().sorted()
        } else {
            listOf(currentHz)
        }
        val maxHz = modes.maxOrNull() ?: currentHz
        return mapOf(
            "currentHz" to currentHz,
            "maxHz" to maxHz,
            "supportedRates" to modes,
            "requestedHz" to (window.attributes.preferredRefreshRate.toDouble()),
        )
    }

    @Suppress("DEPRECATION")
    private fun applyPreferredRefreshRate(targetHz: Float) {
        runOnUiThread {
            try {
                val attrs = window.attributes
                attrs.preferredRefreshRate = if (targetHz < 0f) {
                    val info = readRefreshRateInfo()
                    (info["maxHz"] as? Double)?.toFloat() ?: 120f
                } else {
                    targetHz
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    val d = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay
                    if (d != null && attrs.preferredRefreshRate > 0f) {
                        val best = d.supportedModes.minByOrNull {
                            kotlin.math.abs(it.refreshRate - attrs.preferredRefreshRate)
                        }
                        if (best != null) {
                            attrs.preferredDisplayModeId = best.modeId
                        }
                    } else if (attrs.preferredRefreshRate == 0f) {
                        attrs.preferredDisplayModeId = 0
                    }
                }
                window.attributes = attrs
            } catch (_: Throwable) {
                // Safe no-op on restricted devices
            }
        }
    }
}
