package cn.agentmonitor.agent_monitor

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.util.Base64
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONArray
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

internal data class WatchTarget(val values: List<String>) {
    fun sameSession(other: WatchTarget) = values.take(4) == other.values.take(4)
    fun asMap(): Map<String, String> = fields.zip(values).toMap()
    fun bundle() = Bundle().apply { asMap().forEach { (k, v) -> putString(k, v) } }

    // MainActivity is also the public launcher. Accept only routes issued for one
    // of this installation's own notification PendingIntents, including cold starts.
    fun tag(context: Context, parts: List<String> = values): String {
        val prefs = context.getSharedPreferences("watch_intents", Context.MODE_PRIVATE)
        val stored = prefs.getString("key", null)
        val key = if (stored != null) Base64.decode(stored, Base64.NO_WRAP) else {
            val fresh = ByteArray(32).also { SecureRandom().nextBytes(it) }
            check(prefs.edit().putString("key", Base64.encodeToString(fresh, Base64.NO_WRAP)).commit())
            fresh
        }
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(key, "HmacSHA256"))
        return Base64.encodeToString(mac.doFinal(JSONArray(parts).toString().toByteArray()), Base64.URL_SAFE or Base64.NO_WRAP)
    }

    fun sessionTag(context: Context) = "session." + tag(context, values.take(4))

    companion object {
        val fields = listOf("deviceId", "toolId", "projectId", "sessionId", "turnId")
        fun from(get: (String) -> String?): WatchTarget? {
            val ids = fields.map { key -> get(key)?.takeIf { it.isNotBlank() && it.length <= 512 } ?: return null }
            return WatchTarget(ids)
        }
    }
}

internal data class WatchCard(val target: WatchTarget, val title: String, val body: String, val confirmedRunning: Boolean)

internal data class WatchOpen(
    val target: WatchTarget,
    val completion: Boolean? = null,
    val batch: String? = null,
    val through: Long = 0,
    val order: Int? = null,
    val count: Int = 1,
) {
    fun bundle() = target.bundle().apply {
        completion?.let { putBoolean("completion", it) }
        batch?.let { putString("batch", it) }
        putLong("through", through)
        order?.let { putInt("turnOrder", it) }
        putInt("completedCount", count)
    }

    fun asMap(): Map<String, Any> = buildMap {
        putAll(target.asMap())
        completion?.let { put("completion", it) }
        order?.let { put("turnOrder", it) }
        if (completion == true) put("completedCount", count)
    }

    fun signature(context: Context) = target.tag(context, when (completion) {
        null -> target.values
        false -> target.values + "live"
        true -> target.values + listOf("completed", batch.orEmpty(), through.toString(), order.toString(), count.toString())
    })

    companion object {
        fun from(bundle: Bundle): WatchOpen? {
            val target = WatchTarget.from(bundle::getString) ?: return null
            val completion = if (bundle.containsKey("completion")) bundle.getBoolean("completion") else null
            return WatchOpen(target, completion, bundle.getString("batch"), bundle.getLong("through"),
                if (bundle.containsKey("turnOrder")) bundle.getInt("turnOrder") else null,
                bundle.getInt("completedCount", 1))
        }
    }
}

internal class WatchNotifications(private val context: Context) {
    private val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    init { updateChannelNames() }

    fun updateChannelNames() {
        val strings = WatchLocale.resources(context)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannels(listOf(
                NotificationChannel(RUNNING, strings.getString(R.string.watch_channel_running), NotificationManager.IMPORTANCE_LOW),
                NotificationChannel(COMPLETED, strings.getString(R.string.watch_channel_completed), NotificationManager.IMPORTANCE_DEFAULT),
            ))
        }
    }

    private fun enabled() = NotificationManagerCompat.from(context).areNotificationsEnabled()
    private fun channelEnabled(id: String) = Build.VERSION.SDK_INT < 26 ||
        manager.getNotificationChannel(id)?.importance?.let { it > NotificationManager.IMPORTANCE_NONE } == true
    fun usable(id: String) = enabled() && channelEnabled(id)
    private fun canPromote() = Build.VERSION.SDK_INT >= 36 && manager.canPostPromotedNotifications()

    fun capabilities(reason: String? = null): Map<String, Any?> {
        val on = enabled()
        val running = on && channelEnabled(RUNNING)
        val completed = on && channelEnabled(COMPLETED)
        val promoted = Build.VERSION.SDK_INT >= 36 && WatchService.active != null &&
            manager.activeNotifications.any { it.id == RUNNING_ID && it.tag == null &&
                it.notification.flags and Notification.FLAG_PROMOTED_ONGOING != 0 }
        val permissionMissing = Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        val pause = WatchService.pauseReason(context)
        return mapOf("enabled" to on, "runningEnabled" to running, "completedEnabled" to completed,
            "promotedSupported" to (Build.VERSION.SDK_INT >= 36), "canPromote" to (running && canPromote()),
            "promoted" to promoted, "watching" to (WatchService.active != null),
            "huaweiSettings" to listOf(Build.MANUFACTURER, Build.BRAND).any {
                it.equals("HUAWEI", true) || it.equals("HONOR", true)
            }, "paused" to (pause == "stopped" || pause == "systemTimeout"),
            "reason" to (reason ?: when {
                permissionMissing -> "permissionDenied"
                !on -> "notificationsDisabled"
                !running -> "runningChannelDisabled"
                !completed -> "completedChannelDisabled"
                else -> pause
            }))
    }

    fun running(card: WatchCard): Notification = build(card, WatchOpen(card.target, completion = false))

    fun completed(card: WatchCard, snapshot: WatchOpen): Notification = build(card, snapshot)

    private fun build(card: WatchCard, snapshot: WatchOpen): Notification {
        val running = snapshot.completion != true
        val strings = WatchLocale.resources(context)
        val id = if (running) RUNNING else COMPLETED
        val signature = card.target.tag(context)
        val flags = PendingIntent.FLAG_IMMUTABLE
        val open = Intent(context, MainActivity::class.java)
            .setAction(context.packageName + ".watch.OPEN." + snapshot.signature(context))
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(TARGET, snapshot.bundle())
        val publicCard = NotificationCompat.Builder(context, id).setSmallIcon(R.drawable.ic_watch_notification)
            .setContentTitle(strings.getString(R.string.app_name))
            .setContentText(strings.getString(if (running) R.string.watch_private_running else R.string.watch_private_completed))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC).build()
        val b = NotificationCompat.Builder(context, id)
            .setSmallIcon(R.drawable.ic_watch_notification)
            .setContentTitle(card.title).setContentText(card.body).setShowWhen(false)
            .setContentIntent(PendingIntent.getActivity(context, 0, open, flags))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE).setPublicVersion(publicCard)
            .setOnlyAlertOnce(true).setOngoing(running)
        if (running) {
            val stop = Intent(context, WatchService::class.java).setAction(WatchService.STOP + signature)
            val stopIntent = PendingIntent.getService(context, 0, stop, flags)
            b.setSilent(true).setCategory(NotificationCompat.CATEGORY_STATUS)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
                .addAction(0, strings.getString(R.string.watch_pause), stopIntent).setDeleteIntent(stopIntent)
            if (card.confirmedRunning) b.setColor(0xff196746.toInt())
            if (card.confirmedRunning && Build.VERSION.SDK_INT >= 36 && canPromote()) {
                b.setShortCriticalText(strings.getString(R.string.watch_running)).setRequestPromotedOngoing(true)
                if (!b.build().hasPromotableCharacteristics()) b.setRequestPromotedOngoing(false)
            }
        } else {
            val dismiss = Intent(open).setClass(context, CompletionDismissed::class.java)
            b.setDeleteIntent(PendingIntent.getBroadcast(context, 0, dismiss, flags))
                .setStyle(NotificationCompat.BigTextStyle().bigText(card.body))
        }
        return b.build()
    }

    companion object {
        const val RUNNING = "watch_running"
        const val COMPLETED = "watch_completed"
        const val RUNNING_ID = 41001
        const val COMPLETED_ID = 41002
        const val TARGET = "clovertap.watch.target"

        fun fromIntent(context: Context, intent: Intent?): WatchOpen? {
            val prefix = context.packageName + ".watch.OPEN."
            if (intent?.action?.startsWith(prefix) != true) return null
            val data = intent.getBundleExtra(TARGET) ?: return null
            val target = WatchOpen.from(data) ?: return null
            return target.takeIf { intent.action == prefix + target.signature(context) }
        }
    }
}
