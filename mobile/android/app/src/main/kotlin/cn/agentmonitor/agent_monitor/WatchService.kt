package cn.agentmonitor.agent_monitor

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/** Keeps the live Flutter polling engine eligible to run while an explicitly
 * followed turn is being fetched. No connection credentials leave that engine. */
class WatchService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val watchdog = Runnable { finishWatch("syncExpired") }
    private val notices by lazy { WatchNotifications(this) }
    private var card: WatchCard? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action?.startsWith(STOP) == true) {
            if (card?.target?.tag(this)?.let { intent.action == STOP + it } == true) finishWatch("stopped")
            if (card == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        val request = pending
        pending = null
        if (request == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        try {
            display(request.card)
            instance = this
            if (request.cancelled || !notices.usable(WatchNotifications.RUNNING)) finishWatch("stopped")
            request.reply(if (request.cancelled) "stopped" else null)
        } catch (_: RuntimeException) {
            finishWatch("startRestricted")
            request.reply("startRestricted")
        }
        return START_NOT_STICKY
    }

    private fun display(next: WatchCard) {
        if (card != next) {
            val notification = notices.running(next)
            if (card != null)
                getSystemService(android.app.NotificationManager::class.java)
                    .notify(WatchNotifications.RUNNING_ID, notification)
            else if (Build.VERSION.SDK_INT >= 29)
                startForeground(WatchNotifications.RUNNING_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            else startForeground(WatchNotifications.RUNNING_ID, notification)
            card = next
        }
        handler.removeCallbacks(watchdog)
        handler.postDelayed(watchdog, 90_000)
    }

    private fun finishWatch(reason: String?) {
        val target = card?.target
        if (reason != null && target != null) {
            getSharedPreferences(PREFS, MODE_PRIVATE).edit().putString(PAUSE, reason).apply()
        }
        card = null
        handler.removeCallbacks(watchdog)
        if (instance === this) instance = null
        @Suppress("DEPRECATION")
        stopForeground(true)
        stopSelf()
        if (target != null && reason != null) onStopped?.invoke(target, reason)
        MainActivity.releaseDetachedWatch()
    }

    override fun onTimeout(startId: Int, fgsType: Int) = finishWatch("systemTimeout")

    override fun onDestroy() {
        if (card != null) finishWatch("serviceStopped")
        MainActivity.releaseDetachedWatch()
        handler.removeCallbacks(watchdog)
        super.onDestroy()
    }

    companion object {
        internal const val STOP = "cn.agentmonitor.watch.STOP."
        private const val PREFS = "watch_state"
        private const val PAUSE = "pause"
        internal fun pauseReason(context: Context) =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(PAUSE, null)
        private data class Start(val card: WatchCard, val reply: (String?) -> Unit, var cancelled: Boolean = false)
        private var pending: Start? = null
        private var instance: WatchService? = null
        internal var onStopped: ((WatchTarget, String) -> Unit)? = null
        internal val active: WatchTarget? get() = instance?.card?.target
        internal val startingOrActive: Boolean get() = pending != null || active != null

        internal fun show(context: Context, next: WatchCard, userStart: Boolean, reply: (String?) -> Unit) {
            val current = instance
            if (current != null) {
                try {
                    current.display(next)
                    reply(null)
                } catch (_: RuntimeException) {
                    current.finishWatch("startRestricted")
                    reply("startRestricted")
                }
                return
            }
            if (!userStart) { reply("notWatching"); return }
            if (pending != null) { reply("starting"); return }
            pending = Start(next, reply)
            try {
                context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(PAUSE).apply()
                val intent = Intent(context, WatchService::class.java)
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
            } catch (_: RuntimeException) {
                pending = null
                reply("startRestricted")
            }
        }

        internal fun clear(target: WatchTarget? = null) {
            pending?.let { if (target == null || target.sameSession(it.card.target)) it.cancelled = true }
            val current = instance ?: return
            if (target == null || active?.sameSession(target) == true) current.finishWatch(null)
        }
    }
}
