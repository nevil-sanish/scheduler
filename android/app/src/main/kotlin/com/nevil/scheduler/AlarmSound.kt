package com.nevil.scheduler

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/**
 * Plays an alarm's ringtone on the alarm stream, looping, at the alarm's own volume,
 * until it is stopped from the ring screen. Started by the alarm receiver so the
 * sound does not depend on the Flutter screen coming up.
 */
object AlarmSound {
    private var player: MediaPlayer? = null
    private var vibrator: Vibrator? = null

    fun start(ctx: Context, uri: String?, volume: Double, vibrate: Boolean) {
        if (player != null) return
        val source = uri?.let(Uri::parse)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        try {
            player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                setDataSource(ctx, source)
                isLooping = true
                val v = volume.coerceIn(0.05, 1.0).toFloat()
                setVolume(v, v)
                prepare()
                start()
            }
        } catch (_: Exception) {
            player?.release()
            player = null
        }
        if (vibrate) {
            val vib = if (Build.VERSION.SDK_INT >= 31) {
                ctx.getSystemService(VibratorManager::class.java).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                ctx.getSystemService(Vibrator::class.java)
            }
            vib?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 600, 600), 0))
            vibrator = vib
        }
    }

    fun stop() {
        player?.run {
            try {
                stop()
            } catch (_: Exception) {
            }
            release()
        }
        player = null
        vibrator?.cancel()
        vibrator = null
    }

    fun title(ctx: Context, uri: String?): String {
        val u = uri?.let(Uri::parse) ?: return "Default alarm"
        return RingtoneManager.getRingtone(ctx, u)?.getTitle(ctx) ?: "Ringtone"
    }
}
