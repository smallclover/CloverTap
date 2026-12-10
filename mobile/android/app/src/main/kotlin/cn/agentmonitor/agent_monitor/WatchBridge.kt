package cn.agentmonitor.agent_monitor

import android.Manifest
import android.content.Context
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class WatchBridge(private val context: Context, private val channel: MethodChannel) {
    var activity: MainActivity? = null
    private val notices = WatchNotifications(context)
    private val completions = CompletionNotifications(context, notices)
    private var permissionReply: MethodChannel.Result? = null
    private val stopped: (WatchTarget, String) -> Unit = { target, reason ->
        channel.invokeMethod("watchStopped", target.asMap() + ("reason" to reason))
    }

    init {
        WatchService.onStopped = stopped
        channel.setMethodCallHandler(::handle)
    }

    fun openAvailable() = channel.invokeMethod("openAvailable", null)

    fun detach(owner: MainActivity) {
        if (activity !== owner) return
        activity = null
        permissionReply?.success(notices.capabilities("activityClosed"))
        permissionReply = null
    }

    fun dispose() {
        if (WatchService.onStopped === stopped) {
            WatchService.onStopped = null
        }
        permissionReply?.success(notices.capabilities("activityClosed"))
        permissionReply = null
        channel.setMethodCallHandler(null)
    }

    fun permissionResult() {
        permissionReply?.success(notices.capabilities())
        permissionReply = null
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "setDisplayLocale" -> {
                    WatchLocale.update(context, call.argument<String>("preference"), call.argument<String>("language"))
                    notices.updateChannelNames()
                    result.success(null)
                }
                "capabilities" -> result.success(notices.capabilities())
                "backgroundStatus" -> {
                    val status = notices.capabilities()
                    val batteryExempt = if (Build.VERSION.SDK_INT >= 23) {
                        context.getSystemService(PowerManager::class.java)
                            ?.isIgnoringBatteryOptimizations(context.packageName)
                    } else null
                    result.success(mapOf(
                        "watching" to status["watching"],
                        "paused" to status["paused"],
                        "batteryExempt" to batteryExempt
                    ))
                }
                "openBatterySettings" -> result.success(openBatterySettings())
                "requestPermission" -> {
                    val activity = activity ?: run { result.success(notices.capabilities("activityClosed")); return }
                    if (Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        if (permissionReply != null || !activity.watchVisible) { result.success(notices.capabilities()); return }
                        permissionReply = result
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION)
                    } else result.success(notices.capabilities())
                }
                "takeOpen" -> result.success(activity?.takeWatchOpen()?.asMap())
                "openSettings" -> {
                    val activity = activity ?: run { result.error("activityClosed", "Open the app first", null); return }
                    val id = when (call.argument<String>("channel")) {
                        "running" -> WatchNotifications.RUNNING
                        "completed" -> WatchNotifications.COMPLETED
                        else -> null
                    }
                    val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + activity.packageName))
                    val settings = if (Build.VERSION.SDK_INT >= 26) {
                        val action = if (id == null) Settings.ACTION_APP_NOTIFICATION_SETTINGS else Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS
                        Intent(action).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                            .putExtra(Settings.EXTRA_CHANNEL_ID, id)
                    } else fallback
                    try { activity.startActivity(settings) } catch (_: ActivityNotFoundException) { activity.startActivity(fallback) }
                    result.success(null)
                }
                "clearRunning" -> {
                    val target = WatchTarget.from { call.argument<String>(it) }
                    if (call.arguments != null && (call.arguments as? Map<*, *>)?.isNotEmpty() == true && target == null) {
                        result.error("target", "Incomplete notification target", null); return
                    }
                    WatchService.clear(target)
                    MainActivity.releaseDetachedWatch()
                    result.success(null)
                }
                "showRunning", "showCompleted" -> show(call, result)
                else -> result.notImplemented()
            }
        } catch (_: RuntimeException) {
            if (permissionReply === result) permissionReply = null
            result.error("notificationUnavailable", "Android could not complete the notification request", null)
        }
    }

    private fun openBatterySettings(): Boolean {
        val owner = activity ?: return false
        val appDetails = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", owner.packageName, null)
        )
        val options = if (Build.VERSION.SDK_INT >= 23) {
            listOf(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS), appDetails)
        } else listOf(appDetails)
        for (option in options) {
            try {
                owner.startActivity(option)
                return true
            } catch (_: ActivityNotFoundException) {
                // Try the app details page if the phone has no battery list.
            } catch (_: SecurityException) {
                // Some Android builds restrict the battery list to system apps.
            }
        }
        return false
    }

    private fun show(call: MethodCall, result: MethodChannel.Result) {
        val target = WatchTarget.from { call.argument<String>(it) }
        if (target == null) { result.error("target", "Incomplete notification target", null); return }
        val running = call.method == "showRunning"
        val strings = WatchLocale.resources(context)
        if (!running) {
            val turns = call.argument<List<Map<String, Any?>>>("turns").orEmpty().mapNotNull { row ->
                val turn = (row["turnId"] as? String)?.takeIf { it.isNotBlank() && it.length <= 512 }
                    ?: return@mapNotNull null
                CompletionTurn(turn, (row["turnOrder"] as? Number)?.toInt()?.takeIf { it >= 0 },
                    (row["updatedAt"] as? Number)?.toLong())
            }
            if (turns.isEmpty()) { result.error("target", "Missing completed turns", null); return }
            val title = call.argument<String>("title")?.trim()?.take(160)?.takeIf { it.isNotEmpty() }
                ?: strings.getString(R.string.watch_untitled)
            val source = call.argument<String>("source")?.trim()?.take(160).orEmpty()
            val legacyTurns = call.argument<List<String>>("legacyTurns").orEmpty()
            completions.post(target, title, source, turns, legacyTurns)
            result.success(notices.capabilities())
            return
        }
        val confirmed = call.argument<Boolean>("confirmedRunning") != false
        val generic = !confirmed
        val title = if (generic) strings.getString(R.string.watch_background) else call.argument<String>("title")?.trim()?.take(64)?.takeIf { it.isNotEmpty() }
            ?: strings.getString(R.string.watch_turn_running)
        val count = (call.argument<Number>("followedCount")?.toInt() ?: 1).coerceAtLeast(0)
        val body = when {
            generic && call.argument<Boolean>("toolWatch") == true && count == 0 -> strings.getString(R.string.watch_waiting_tool)
            generic && count > 1 -> strings.getString(R.string.watch_sync_sessions, count)
            generic -> strings.getString(R.string.watch_sync)
            else -> call.argument<String>("body")?.trim()?.take(120)?.takeIf { it.isNotEmpty() } ?: strings.getString(R.string.watch_view)
        }
        val card = WatchCard(target, title, body, confirmed)
        if (!notices.usable(WatchNotifications.RUNNING)) {
            WatchService.clear()
            result.success(notices.capabilities())
        } else {
            val userStart = call.argument<Boolean>("userInitiated") == true && activity?.watchVisible == true
            WatchService.show(context, card, userStart) { reason -> result.success(notices.capabilities(reason)) }
        }
    }

    companion object { const val PERMISSION = 4120 }
}
