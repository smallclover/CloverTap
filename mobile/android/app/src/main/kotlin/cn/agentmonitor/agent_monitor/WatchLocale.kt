package cn.agentmonitor.agent_monitor

import android.app.LocaleManager
import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.os.LocaleList
import java.util.Locale

/** Uses the language resolved by Flutter for notifications, including services
 * without an Activity. Android 13+ can also localize the system app label. */
internal object WatchLocale {
    private const val PREFS = "watch_display"
    private const val LANGUAGE = "language"

    fun update(context: Context, preference: String?, language: String?) {
        require(preference in setOf("system", "zh", "en", "ja"))
        require(language in setOf("zh", "en", "ja"))
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(LANGUAGE, language).apply()
        if (Build.VERSION.SDK_INT >= 33) {
            val manager = context.getSystemService(LocaleManager::class.java)
            val locales = when (preference) {
                "system" -> LocaleList.getEmptyLocaleList()
                "zh" -> LocaleList(Locale.SIMPLIFIED_CHINESE)
                else -> LocaleList.forLanguageTags(preference)
            }
            if (manager.applicationLocales != locales) manager.applicationLocales = locales
        }
    }

    fun resources(context: Context): android.content.res.Resources {
        val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(LANGUAGE, null)
        val locale = when (saved) {
            "zh" -> Locale.SIMPLIFIED_CHINESE
            "en" -> Locale.ENGLISH
            "ja" -> Locale.JAPANESE
            else -> return context.resources
        }
        val config = Configuration(context.resources.configuration)
        config.setLocale(locale)
        return context.createConfigurationContext(config).resources
    }
}
