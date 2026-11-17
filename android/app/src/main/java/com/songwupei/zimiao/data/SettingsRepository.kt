package com.songwupei.zimiao.data

import android.content.Context
import android.content.SharedPreferences

enum class ThemeMode(val key: String) {
    SYSTEM("system"), LIGHT("light"), DARK("dark");

    companion object {
        fun of(key: String?): ThemeMode = entries.firstOrNull { it.key == key } ?: SYSTEM
    }
}

enum class RegionMode(val key: String) {
    AUTO("auto"), CN("cn"), TW("tw");

    companion object {
        fun of(key: String?): RegionMode = entries.firstOrNull { it.key == key } ?: AUTO
    }
}

/** 只存本机的设置：主题 / 字形标准 / 字库范围 / 记录开关 / 配速 */
class SettingsRepository(context: Context) {
    private val prefs: SharedPreferences =
        context.getSharedPreferences("zimiao-settings", Context.MODE_PRIVATE)

    var themeMode: ThemeMode
        get() = ThemeMode.of(prefs.getString("theme", null))
        set(value) = prefs.edit().putString("theme", value.key).apply()

    var regionMode: RegionMode
        get() = RegionMode.of(prefs.getString("region", null))
        set(value) = prefs.edit().putString("region", value.key).apply()

    /** 二号包含一号：tier2 为 true 时必然也算 tier1 */
    var tier2: Boolean
        get() = prefs.getBoolean("tier2", false)
        set(value) {
            prefs.edit().putBoolean("tier2", value).putBoolean("tier1", value || tier1).apply()
        }

    var tier1: Boolean
        get() = prefs.getBoolean("tier1", false) || tier2
        set(value) {
            prefs.edit().putBoolean("tier1", value).putBoolean("tier2", if (value) tier2 else false).apply()
        }

    var historyEnabled: Boolean
        get() = prefs.getBoolean("historyEnabled", true)
        set(value) = prefs.edit().putBoolean("historyEnabled", value).apply()

    var speed: Float
        get() = normalizeSpeed(prefs.getFloat("speed", 1f))
        set(value) = prefs.edit().putFloat("speed", normalizeSpeed(value)).apply()

    /** Android 没有平台托管的隐私声明，首启在本机记一次同意 */
    var privacyAccepted: Boolean
        get() = prefs.getBoolean("privacyAccepted", false)
        set(value) = prefs.edit().putBoolean("privacyAccepted", value).apply()

    companion object {
        val SPEED_LEVELS = listOf(0.5f, 1f, 1.5f, 2f)

        fun normalizeSpeed(v: Float): Float =
            SPEED_LEVELS.firstOrNull { kotlin.math.abs(it - v) < 0.001f } ?: 1f
    }
}
