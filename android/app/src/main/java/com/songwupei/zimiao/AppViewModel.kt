package com.songwupei.zimiao

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.songwupei.zimiao.data.DictRepository
import com.songwupei.zimiao.data.HistoryMeta
import com.songwupei.zimiao.data.HistoryRepository
import com.songwupei.zimiao.data.LexiconRepository
import com.songwupei.zimiao.data.PoemRepository
import com.songwupei.zimiao.data.RegionMode
import com.songwupei.zimiao.data.SettingsRepository
import com.songwupei.zimiao.data.ThemeMode
import com.songwupei.zimiao.data.VariantRepository
import com.songwupei.zimiao.ui.GlyphFonts
import kotlinx.coroutines.launch
import java.util.Locale

sealed class Screen {
    data object List : Screen()
    data class Detail(val char: String) : Screen()
    data class Practice(val char: String) : Screen()
    data class Trace(val char: String) : Screen()
    data object Settings : Screen()
    data object History : Screen()
    data object About : Screen()
    data object Privacy : Screen()
}

class AppViewModel(app: Application) : AndroidViewModel(app) {
    val settings = SettingsRepository(app)
    val dict = DictRepository(app)
    val variants = VariantRepository(app)
    val lexicon = LexiconRepository(app)
    val poems = PoemRepository(app)
    val history = HistoryRepository(app, settings)

    var themeMode by mutableStateOf(settings.themeMode)
        private set
    var regionMode by mutableStateOf(settings.regionMode)
        private set
    var tier1 by mutableStateOf(settings.tier1)
        private set
    var tier2 by mutableStateOf(settings.tier2)
        private set
    var historyEnabled by mutableStateOf(settings.historyEnabled)
        private set
    var privacyAccepted by mutableStateOf(settings.privacyAccepted)
        private set
    var speed by mutableStateOf(settings.speed)
        private set

    var ready by mutableStateOf(false)
        private set
    var loadError by mutableStateOf("")
        private set

    /** 字库换档 / 字形标准变化后自增，列表据此重算 */
    var dataVersion by mutableIntStateOf(0)
        private set
    var historyVersion by mutableIntStateOf(0)
        private set

    val stack = mutableStateListOf<Screen>()

    /** 当前地区：auto 跟随系统（zh-Hant / TW/HK/MO → 台湾） */
    val region: String
        get() = when (regionMode) {
            RegionMode.CN -> "cn"
            RegionMode.TW -> "tw"
            RegionMode.AUTO -> {
                val locale = Locale.getDefault()
                val tag = locale.toLanguageTag().lowercase()
                if (tag.contains("hant") || tag.contains("-tw") || tag.contains("-hk") ||
                    tag.contains("-mo")
                ) "tw" else "cn"
            }
        }

    val regionLabel: String get() = if (region == "tw") "台湾" else "大陆"

    init {
        viewModelScope.launch { loadAll() }
    }

    private suspend fun loadAll() {
        try {
            dict.ensureIndex()
            dict.applyTiers(tier1, tier2)
            // 默认档只加载基础字体；扩展 A 一并加载，扩展 B 等首屏后再加载
            GlyphFonts.ensureTier(getApplication(), if (tier1) 1 else 0)
            variants.ensureLoaded()
            lexicon.ensureLoaded()
            poems.ensureLoaded()
            history.ensureLoaded()
            historyVersion++
            dataVersion++
            ready = true
            if (tier2) {
                // 扩展 B 的 42,720 字形较大，放到首屏之后加载；加载完再刷一次列表
                viewModelScope.launch {
                    GlyphFonts.ensureTier(getApplication(), 2)
                    dataVersion++
                }
            }
        } catch (e: Exception) {
            loadError = e.message ?: "字库加载失败"
            ready = true
        }
    }

    fun openDetail(char: String) {
        val ch = com.songwupei.zimiao.ui.foldCompatChar(char)
        if (ch.isNotEmpty()) stack.add(Screen.Detail(ch))
    }

    fun openPractice(char: String) {
        val ch = com.songwupei.zimiao.ui.foldCompatChar(char)
        if (ch.isNotEmpty()) stack.add(Screen.Practice(ch))
    }

    fun openTrace(char: String) {
        val ch = com.songwupei.zimiao.ui.foldCompatChar(char)
        if (ch.isNotEmpty()) stack.add(Screen.Trace(ch))
    }

    fun openSettings() = stack.add(Screen.Settings)
    fun openHistory() = stack.add(Screen.History)
    fun openAbout() = stack.add(Screen.About)
    fun openPrivacy() = stack.add(Screen.Privacy)

    fun back(): Boolean {
        if (stack.isNotEmpty()) {
            stack.removeAt(stack.lastIndex)
            return true
        }
        return false
    }

    fun setTheme(mode: ThemeMode) {
        themeMode = mode
        settings.themeMode = mode
    }

    fun setRegion(mode: RegionMode) {
        regionMode = mode
        settings.regionMode = mode
        dataVersion++
    }

    fun setTier(which: Int, on: Boolean) {
        if (which == 1) {
            tier1 = on
            if (!on) tier2 = false
        } else {
            tier2 = on
            if (on) tier1 = true
        }
        settings.tier1 = tier1
        settings.tier2 = tier2
        viewModelScope.launch {
            // 先把目标档字体装好，避免切到扩展 B 时整屏方框闪一下
            GlyphFonts.ensureTier(getApplication(), if (tier2) 2 else if (tier1) 1 else 0)
            dict.applyTiers(tier1, tier2)
            dataVersion++
        }
    }

    fun acceptPrivacy() {
        privacyAccepted = true
        settings.privacyAccepted = true
    }

    fun bumpHistory() {
        historyVersion++
    }

    fun updateHistoryEnabled(on: Boolean) {
        historyEnabled = on
        settings.historyEnabled = on
        historyVersion++
    }

    fun updateSpeed(value: Float) {
        speed = SettingsRepository.normalizeSpeed(value)
        settings.speed = speed
    }

    fun recordView(char: String) {
        if (!historyEnabled) return
        val ch = com.songwupei.zimiao.ui.foldCompatChar(char)
        viewModelScope.launch {
            history.record(ch)
            historyVersion++
        }
    }

    fun removeHistory(char: String) {
        viewModelScope.launch {
            history.remove(char)
            historyVersion++
        }
    }

    fun clearHistory() {
        viewModelScope.launch {
            history.clear()
            historyVersion++
        }
    }

    fun metaOf(char: String): HistoryMeta? {
        val meta = dict.getMeta(char)
        if (meta != null) {
            return HistoryMeta(meta.pinyin, meta.radical, dict.getStrokeCount(char), dict.getTghzLevel(char))
        }
        val sup = variants.supplementOf(char) ?: return null
        return HistoryMeta(sup.pinyin, sup.radical, sup.strokeCount, 0)
    }
}
