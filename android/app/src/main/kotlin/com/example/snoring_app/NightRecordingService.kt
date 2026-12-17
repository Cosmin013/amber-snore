package com.example.snoring_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * Foreground service that runs while a night is being recorded.
 *
 * The audio itself is captured by the Flutter side; this service only tells
 * Android that the app is using the microphone on purpose, so recording keeps
 * going when the screen locks or another app is opened. It also holds a
 * partial wake lock so the CPU keeps analysing audio with the screen off.
 */
class NightRecordingService : Service() {

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                buildNotification(),
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                } else {
                    0
                },
            )
        } catch (e: Exception) {
            // E.g. started while the app was in the background, or the
            // microphone permission was revoked.
            Log.w(TAG, "Could not start foreground service", e)
            stopSelf()
            return START_NOT_STICKY
        }
        isRunning = true
        acquireWakeLock()
        // Recording lives in the Flutter engine; if the process dies there is
        // nothing to resume, so don't restart.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        isRunning = false
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        super.onDestroy()
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "amber:night").apply {
            setReferenceCounted(false)
            // Safety net in case the night is never stopped.
            acquire(MAX_NIGHT_MS)
        }
    }

    private fun buildNotification(): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    getString(R.string.night_channel_name),
                    // Low: shown in the shade, but never makes a sound.
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = getString(R.string.night_channel_description)
                    setShowBadge(false)
                },
            )
        }
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_amber)
            .setColor(ContextCompat.getColor(this, R.color.amber))
            .setContentTitle(getString(R.string.night_notification_title))
            .setContentText(getString(R.string.night_notification_text))
            .setContentIntent(openApp)
            .setOngoing(true)
            .setSilent(true)
            .setShowWhen(true)
            .setUsesChronometer(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .build()
    }

    companion object {
        private const val TAG = "NightRecordingService"
        private const val CHANNEL_ID = "night_recording"
        private const val NOTIFICATION_ID = 1
        private const val MAX_NIGHT_MS = 14L * 60 * 60 * 1000

        /** True while the service is in the foreground. Main thread only. */
        var isRunning = false
            private set

        fun start(context: Context) {
            ContextCompat.startForegroundService(
                context,
                Intent(context, NightRecordingService::class.java),
            )
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, NightRecordingService::class.java))
        }
    }
}
