package com.nevil.scheduler

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject

/**
 * Exact alarms that bring the app's screen to the front when a schedule fires.
 * The notification plugin covers the locked screen (full-screen intent); this
 * covers an unlocked screen, which Android only allows with "Display over other apps".
 * Pending alarms are kept in prefs so they survive a reboot.
 */
object Takeover {
    const val EXTRA_PAYLOAD = "scheduler_payload"
    private const val PREFS = "scheduler_takeover"
    private const val KEY = "pending"

    /** Each item has "at" and "payload"; clock alarms also carry "sound", "volume" and "vibrate". */
    fun schedule(ctx: Context, items: List<JSONObject>) {
        cancelAll(ctx)
        val now = System.currentTimeMillis()
        val keep = JSONArray()
        items.filter { it.getLong("at") > now }.forEachIndexed { i, o ->
            set(ctx, i, o.getLong("at"), o.getString("payload"))
            keep.put(o)
        }
        prefs(ctx).edit().putString(KEY, keep.toString()).apply()
    }

    fun restore(ctx: Context) {
        val arr = JSONArray(prefs(ctx).getString(KEY, "[]"))
        schedule(ctx, (0 until arr.length()).map { arr.getJSONObject(it) })
    }

    /** The stored entry for [payload], to read an alarm's sound settings when it fires. */
    fun entry(ctx: Context, payload: String): JSONObject? {
        val arr = JSONArray(prefs(ctx).getString(KEY, "[]"))
        return (0 until arr.length()).map { arr.getJSONObject(it) }.firstOrNull { it.optString("payload") == payload }
    }

    fun cancelAll(ctx: Context) {
        val arr = JSONArray(prefs(ctx).getString(KEY, "[]"))
        val am = ctx.getSystemService(AlarmManager::class.java)
        for (i in 0 until arr.length()) am.cancel(pending(ctx, i, null))
        prefs(ctx).edit().putString(KEY, "[]").apply()
    }

    fun canOverlay(ctx: Context) = Settings.canDrawOverlays(ctx)

    fun canExact(ctx: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            ctx.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()

    private fun set(ctx: Context, index: Int, at: Long, payload: String) {
        val am = ctx.getSystemService(AlarmManager::class.java)
        val pi = pending(ctx, index, payload)
        if (canExact(ctx)) {
            am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
        } else {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
        }
    }

    private fun pending(ctx: Context, index: Int, payload: String?): PendingIntent {
        val i = Intent(ctx, TakeoverReceiver::class.java).setAction("takeover_$index")
        if (payload != null) i.putExtra(EXTRA_PAYLOAD, payload)
        return PendingIntent.getBroadcast(
            ctx, 7000 + index, i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}

class TakeoverReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val payload = intent.getStringExtra(Takeover.EXTRA_PAYLOAD) ?: return
        if (payload.startsWith("alarm:")) {
            val e = Takeover.entry(ctx, payload)
            AlarmSound.start(
                ctx,
                e?.optString("sound")?.takeIf { it.isNotEmpty() },
                e?.optDouble("volume", 0.8) ?: 0.8,
                e?.optBoolean("vibrate", true) ?: true,
            )
        }
        if (!Takeover.canOverlay(ctx)) return
        val open = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(Takeover.EXTRA_PAYLOAD, payload)
        ctx.startActivity(open)
    }
}

class TakeoverBootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        Takeover.restore(ctx)
    }
}
