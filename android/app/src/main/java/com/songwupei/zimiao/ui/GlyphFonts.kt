package com.songwupei.zimiao.ui

import android.content.Context
import android.graphics.Typeface
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.font.FontFamily
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * 单字字形字体（只给字头/列表/描红用，不换 UI 正文）。
 *
 * 三档按需加载：
 *  - 默认：LXGW-base.ttf（基础区 20,945）
 *  - 扩展 A：+ LXGW-extA.ttf（6,561）
 *  - 扩展 B：+ Plangothic-ExtB.ttf（42,720）
 *
 * 字体缺失/损坏时返回 null，调用方回退系统字体；不影响笔顺功能。
 */
object GlyphFonts {
    private const val TAG = "ZimiaoFonts"
    private const val BASE = "fonts/LXGW-base.ttf"
    private const val EXT_A = "fonts/LXGW-extA.ttf"
    private const val EXT_B = "fonts/Plangothic-ExtB.ttf"

    @Volatile private var base: Typeface? = null
    @Volatile private var extA: Typeface? = null
    @Volatile private var extB: Typeface? = null

    private val families = HashMap<Typeface, FontFamily>()
    private val loadMutex = Mutex()

    private var versionState by mutableIntStateOf(0)

    /** GlyphText 读这个值来订阅“字体加载完成”，从而重组。 */
    val version: Int get() = versionState

    /** 加载到指定档位；重复调用安全（已加载的会跳过，并发调用串行）。 */
    suspend fun ensureTier(context: Context, tier: Int) = loadMutex.withLock {
        val app = context.applicationContext
        if (base == null) base = load(app, BASE)
        if (tier >= 1 && extA == null) extA = load(app, EXT_A)
        if (tier >= 2 && extB == null) extB = load(app, EXT_B)
        versionState++
    }

    /** 按码位选字体；扩展 C 及以后返回 null，走系统字体。 */
    fun typefaceFor(char: String): Typeface? {
        if (char.isEmpty()) return null
        val cp = char.codePointAt(0)
        return when {
            cp in 0x20000..0x2A6DF -> extB ?: base
            cp in 0x3400..0x4DBF -> extA ?: base
            cp in 0x2E80..0x2FFF -> base
            cp in 0x4E00..0x9FFF -> base
            cp < 0x2E80 -> null
            else -> null
        }
    }

    fun family(typeface: Typeface): FontFamily =
        synchronized(families) {
            families.getOrPut(typeface) { FontFamily(typeface) }
        }

    private suspend fun load(context: Context, path: String): Typeface? =
        withContext(Dispatchers.IO) {
            try {
                Typeface.createFromAsset(context.assets, path)
            } catch (e: Exception) {
                Log.w(TAG, "字体加载失败：$path（${e.message}）")
                null
            }
        }
}
