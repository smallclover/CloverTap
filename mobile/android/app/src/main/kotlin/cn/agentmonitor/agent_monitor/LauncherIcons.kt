package cn.agentmonitor.agent_monitor

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED
import android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED
import android.content.pm.PackageManager.DONT_KILL_APP
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class LauncherIcons(context: Context) : MethodChannel.MethodCallHandler {
    private val manager = context.packageManager
    private val white = ComponentName(context, "${context.packageName}.WhiteLauncher")
    private val black = ComponentName(context, "${context.packageName}.BlackLauncher")

    private fun enabled(component: ComponentName) = when (manager.getComponentEnabledSetting(component)) {
        COMPONENT_ENABLED_STATE_DEFAULT -> component == white
        COMPONENT_ENABLED_STATE_ENABLED -> true
        else -> false
    }

    private fun select(dark: Boolean) {
        val next = if (dark) black else white
        val previous = if (dark) white else black
        if (enabled(next) && !enabled(previous)) return
        if (Build.VERSION.SDK_INT >= 33) {
            manager.setComponentEnabledSettings(listOf(
                PackageManager.ComponentEnabledSetting(next, COMPONENT_ENABLED_STATE_ENABLED, DONT_KILL_APP),
                PackageManager.ComponentEnabledSetting(previous, COMPONENT_ENABLED_STATE_DISABLED, DONT_KILL_APP)
            ))
        } else {
            // Keep at least one launchable entry throughout a legacy two-call switch.
            val original = manager.getComponentEnabledSetting(next)
            manager.setComponentEnabledSetting(next, COMPONENT_ENABLED_STATE_ENABLED, DONT_KILL_APP)
            try {
                manager.setComponentEnabledSetting(previous, COMPONENT_ENABLED_STATE_DISABLED, DONT_KILL_APP)
            } catch (failure: RuntimeException) {
                manager.setComponentEnabledSetting(next, original, DONT_KILL_APP)
                throw failure
            }
        }
    }

    fun current(): Boolean {
        val dark = enabled(black)
        // Repair an interrupted pre-33 switch, including when the app restarts.
        if (enabled(white) == dark) select(dark)
        return dark
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getDarkIcon" -> result.success(current())
                "setDarkIcon" -> {
                    val dark = call.arguments as? Boolean
                        ?: return result.error("argument", "Expected a boolean", null)
                    select(dark)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (failure: RuntimeException) {
            result.error("launcher_icon", failure.message, null)
        }
    }
}
