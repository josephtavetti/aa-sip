// Copied over the generated MainActivity by scripts/setup_platforms.py
// (the package line is replaced with the app's own).
package com.yourcompany.softphone

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Incoming-call notification for Avetti Talk (no third-party code):
 * a "call" notification with Decline / Answer that can open full screen
 * over the lock screen. The app plays its own ringtone, so the channel is
 * silent. Talks to Dart over the "avetti/call_alerts" channel.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingAction: Map<String, String>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "avetti/call_alerts")
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> {
                    show(
                        call.argument<String>("callId") ?: "",
                        call.argument<String>("title") ?: "Incoming call",
                        call.argument<String>("body") ?: ""
                    )
                    result.success(null)
                }
                "cancel" -> {
                    cancel(call.argument<String>("callId") ?: "")
                    result.success(null)
                }
                "takePendingAction" -> {
                    result.success(pendingAction)
                    pendingAction = null
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(i: Intent?) {
        val action = i?.getStringExtra(EXTRA_ACTION) ?: return
        val callId = i.getStringExtra(EXTRA_CALL) ?: return
        i.removeExtra(EXTRA_ACTION)
        if (action != "open") cancel(callId)
        val m = mapOf("action" to action, "callId" to callId)
        val ch = channel
        if (ch != null) ch.invokeMethod("action", m) else pendingAction = m
    }

    private fun manager() =
        getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun ensureChannel(m: NotificationManager) {
        if (m.getNotificationChannel(CHANNEL_ID) != null) return
        val c = NotificationChannel(CHANNEL_ID, "Incoming calls", NotificationManager.IMPORTANCE_HIGH)
        c.description = "Alerts for incoming calls"
        c.setSound(null, null) // the app plays its own ringtone
        c.enableVibration(true)
        c.vibrationPattern = longArrayOf(0, 600, 400, 600, 1600)
        c.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        m.createNotificationChannel(c)
    }

    private fun intentFor(action: String, callId: String, request: Int): PendingIntent {
        val i = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_ACTION, action)
            putExtra(EXTRA_CALL, callId)
        }
        return PendingIntent.getActivity(
            this, request, i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun show(callId: String, title: String, body: String) {
        val m = manager()
        ensureChannel(m)
        val id = notificationId(callId)
        val open = intentFor("open", callId, id * 4)
        val noIcon: Icon? = null
        val n = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(Notification.CATEGORY_CALL)
            .setOngoing(true)
            .setAutoCancel(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(open)
            .setFullScreenIntent(open, true)
            .addAction(Notification.Action.Builder(noIcon, "Decline", intentFor("decline", callId, id * 4 + 1)).build())
            .addAction(Notification.Action.Builder(noIcon, "Answer", intentFor("answer", callId, id * 4 + 2)).build())
            .build()
        m.notify(id, n)
    }

    private fun cancel(callId: String) = manager().cancel(notificationId(callId))

    private fun notificationId(callId: String) = (callId.hashCode() and 0x3fffffff) % 100000 + 1000

    companion object {
        const val CHANNEL_ID = "incoming_calls"
        const val EXTRA_ACTION = "avetti_action"
        const val EXTRA_CALL = "avetti_call"
    }
}
