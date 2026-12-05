package cn.agentmonitor.agent_monitor

import android.Manifest
import android.content.Context
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class WatchBridge(private val context: Context, private val channel: MethodChannel) {
    var activity: MainActivity? = null
    private val notices = WatchNotifications(context)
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
                "capabilities" -> result.success(notices.capabilities())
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

    private fun show(call: MethodCall, result: MethodChannel.Result) {
        val target = WatchTarget.from { call.argument<String>(it) }
        if (target == null) { result.error("target", "Incomplete notification target", null); return }
        val running = call.method == "showRunning"
        val confirmed = call.argument<Boolean>("confirmedRunning") != false
        val generic = running && !confirmed
        val title = if (generic) "三叶窗 · 后台关注中" else call.argument<String>("title")?.trim()?.take(64)?.takeIf { it.isNotEmpty() }
            ?: if (running) "轮次运行中" else "关注的轮次已有结果"
        val count = (call.argument<Number>("followedCount")?.toInt() ?: 1).coerceAtLeast(0)
        val body = when {
            generic && call.argument<Boolean>("toolWatch") == true && count == 0 -> "已关注工具，等待新会话"
            generic && count > 1 -> "正在同步 ${count} 个关注的会话"
            generic -> "正在同步会话，等待轮次结果"
            else -> call.argument<String>("body")?.trim()?.take(120)?.takeIf { it.isNotEmpty() } ?: "点按查看对应轮次"
        }
        val card = WatchCard(target, title, body, confirmed)
        if (!running) {
            notices.completed(card)
            result.success(notices.capabilities())
        } else if (!notices.usable(WatchNotifications.RUNNING)) {
            WatchService.clear()
            result.success(notices.capabilities())
        } else {
            val userStart = call.argument<Boolean>("userInitiated") == true && activity?.watchVisible == true
            WatchService.show(context, card, userStart) { reason -> result.success(notices.capabilities(reason)) }
        }
    }

    companion object { const val PERMISSION = 4120 }
}
