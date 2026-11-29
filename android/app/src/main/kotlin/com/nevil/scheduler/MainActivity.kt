package com.nevil.scheduler

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var launchPayload: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        launchPayload = intent?.getStringExtra(Takeover.EXTRA_PAYLOAD)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "scheduler/takeover").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        @Suppress("UNCHECKED_CAST")
                        val raw = call.argument<List<Map<String, Any>>>("items") ?: emptyList()
                        Takeover.schedule(context, raw.map {
                            (it["at"] as Number).toLong() to (it["payload"] as String)
                        })
                        result.success(null)
                    }
                    "launchPayload" -> {
                        result.success(launchPayload)
                        launchPayload = null
                    }
                    "canOverlay" -> result.success(Takeover.canOverlay(context))
                    "canExact" -> result.success(Takeover.canExact(context))
                    "openOverlaySettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(null)
                    }
                    "openBatterySettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                        )
                        result.success(null)
                    }
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra(Takeover.EXTRA_PAYLOAD)?.let { channel?.invokeMethod("open", it) }
    }
}
