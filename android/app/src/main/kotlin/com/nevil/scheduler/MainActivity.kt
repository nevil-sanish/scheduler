package com.nevil.scheduler

import android.content.Intent
import android.media.RingtoneManager
import android.os.PowerManager
import org.json.JSONObject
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
                        val raw = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                        Takeover.schedule(context, raw.map { m ->
                            JSONObject().apply { m.forEach { (k, v) -> if (v != null) put(k, v) } }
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
                    "playAlarm" -> {
                        AlarmSound.start(
                            context,
                            call.argument<String>("sound"),
                            call.argument<Double>("volume") ?: 0.8,
                            call.argument<Boolean>("vibrate") ?: true,
                        )
                        result.success(null)
                    }
                    "stopAlarm" -> {
                        AlarmSound.stop()
                        result.success(null)
                    }
                    "pickRingtone" -> {
                        pendingPick = result
                        val current = call.argument<String>("current")
                        startActivityForResult(
                            Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
                                .putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
                                .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                                .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
                                .putExtra(
                                    RingtoneManager.EXTRA_RINGTONE_EXISTING_URI,
                                    current?.let(Uri::parse) ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
                                ),
                            PICK_RINGTONE,
                        )
                    }
                    "ignoresBattery" -> result.success(
                        getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
                    )
                    "requestIgnoreBattery" -> {
                        try {
                            startActivity(
                                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")),
                            )
                        } catch (_: Exception) {
                            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private var pendingPick: MethodChannel.Result? = null

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_RINGTONE) return
        val r = pendingPick ?: return
        pendingPick = null
        if (resultCode != RESULT_OK) return r.success(null)
        @Suppress("DEPRECATION")
        val uri = data?.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
        r.success(mapOf("uri" to uri?.toString(), "title" to AlarmSound.title(this, uri?.toString())))
    }

    companion object {
        private const val PICK_RINGTONE = 4101
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra(Takeover.EXTRA_PAYLOAD)?.let { channel?.invokeMethod("open", it) }
    }
}
