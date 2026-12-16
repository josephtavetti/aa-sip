// Copied next to MainActivity by scripts/setup_platforms.py
// (the package line is replaced with the app's own).
package com.yourcompany.softphone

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

/**
 * Keeps Avetti Talk running while it is in the background so Android does
 * not pause or freeze it: the SIP connection to Twilio stays open and
 * incoming calls can ring. Shows a quiet, permanent "ready for calls"
 * notification, which Android requires for this.
 */
class KeepAliveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = notification()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, n)
        }
        return START_NOT_STICKY
    }

    // The app was swiped away: its SIP engine is gone, so is this service.
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    private fun notification(): Notification {
        val m = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (m.getNotificationChannel(CHANNEL_ID) == null) {
            val c = NotificationChannel(CHANNEL_ID, "Ready for calls", NotificationManager.IMPORTANCE_LOW)
            c.description = "Keeps Avetti Talk connected so incoming calls can ring"
            c.setShowBadge(false)
            m.createNotificationChannel(c)
        }
        val open = PendingIntent.getActivity(
            this, 7,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("Avetti Talk is ready for calls")
            .setContentText("Tap to open")
            .setOngoing(true)
            .setShowWhen(false)
            .setContentIntent(open)
            .build()
    }

    companion object {
        const val CHANNEL_ID = "ready_for_calls"
        const val NOTIFICATION_ID = 42
    }
}
