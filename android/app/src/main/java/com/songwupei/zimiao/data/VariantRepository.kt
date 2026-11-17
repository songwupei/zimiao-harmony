package com.songwupei.zimiao.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

data class VariantChip(val char: String, val label: String)

data class VariantView(
    val input: String,
    val standard: String,
    val inputLabel: String,
    val primary: List<VariantForm>,
    val other: List<VariantForm>,
    val cnTrad: List<VariantForm>,
    val cnVariants: List<VariantForm>,
    val cnAliases: List<VariantForm>,
    val twStandard: List<VariantForm>,
    val conflict: String,
    val twShared: Boolean,
)

/**
 * 简繁关系索引 + 34,994 繁体角色层（对应鸿蒙版 VariantIndex /
 * TraditionalIndex / VariantLoader）。
 *
 * 地区只影响「主字形 / 角标」，搜索两边都认；新数据缺失时回退旧
 * variants.json（2,595 组）。
 */
class VariantRepository(private val context: Context) {
    private val mutex = Mutex()

    private val byStandard = HashMap<String, VariantEntry>()
    private val searchMap = HashMap<String, MutableList<String>>()
    private val twOnlyChars = HashSet<String>()

    private val traditional = HashMap<String, TraditionalChar>()
    private val supplements = HashMap<String, TraditionalSupplement>()
    private val skip = HashSet<String>()
    private var charsetNames: List<String> = emptyList()
    private var traditionalCount = 0
    private var twVariantTotal = 0

    private val legacySimpToTrad = HashMap<String, MutableList<String>>()
    private val legacyTradToSimp = HashMap<String, String>()
    private val legacyTradOnly = HashSet<String>()

    @Volatile
    var hasNewData: Boolean = false
        private set

    @Volatile
    var ready: Boolean = false
        private set

    suspend fun ensureLoaded() {
        if (ready) return
        mutex.withLock {
            if (ready) return
            withContext(Dispatchers.IO) { read() }
        }
    }

    private fun read() {
        try {
            val json = Assets.json.decodeFromString<VariantRegionJson>(
                Assets.text(context, "strokes/variants-region.json")
            )
            for (entry in json.entries) {
                byStandard[entry.standard] = entry
                addSearch(entry.standard, entry.standard)
                for (f in entry.cnTrad) addSearch(f.char, entry.standard)
                for (f in entry.cnVariants) addSearch(f.char, entry.standard)
                for (f in entry.cnAliases) addSearch(f.char, entry.standard)
                for (f in entry.twStandard) addSearch(f.char, entry.standard)
            }
            for (item in json.twOnly) twOnlyChars.add(item.char)
            hasNewData = byStandard.isNotEmpty()
        } catch (_: Exception) {
            hasNewData = false
        }
        loadLegacy()
        loadTraditional()
        ready = true
    }

    private fun addSearch(form: String, standard: String) {
        if (form.isEmpty()) return
        val list = searchMap.getOrPut(form) { ArrayList(2) }
        if (!list.contains(standard)) list.add(standard)
    }

    private fun loadLegacy() {
        try {
            val json = Assets.json.decodeFromString<VariantLegacyJson>(
                Assets.text(context, "strokes/variants.json")
            )
            for (pair in json.pairs) {
                if (pair.size != 2 || pair[0].isEmpty() || pair[1].isEmpty()) continue
                val list = legacySimpToTrad.getOrPut(pair[0]) { ArrayList(2) }
                if (!list.contains(pair[1])) list.add(pair[1])
            }
            for (pair in json.traditionalOnly) {
                if (pair.size != 2 || pair[0].isEmpty() || pair[1].isEmpty()) continue
                legacyTradOnly.add(pair[0])
                legacyTradToSimp.putIfAbsent(pair[0], pair[1])
            }
        } catch (_: Exception) {
            // 旧数据也读不到：简繁标注整体缺席，笔画/字义不受影响
        }
    }

    private fun loadTraditional() {
        try {
            val root = JSONObject(Assets.text(context, "strokes/traditional-library.json"))
            charsetNames = root.optJSONArray("charsets")?.toStringList() ?: emptyList()
            traditionalCount = root.optInt("count", 0)
            twVariantTotal = root.optInt("twVariantCount", 0)
            root.optJSONArray("skip")?.toStringList()?.forEach { skip.add(it) }
            val chars = root.optJSONArray("chars") ?: JSONArray()
            for (i in 0 until chars.length()) {
                val row = chars.optJSONArray(i) ?: continue
                val char = row.optString(0, "")
                if (char.isEmpty()) continue
                val cnRoles = row.optJSONArray(1)?.toStringList() ?: emptyList()
                val twRoles = row.optJSONArray(2)?.toStringList() ?: emptyList()
                val twVariant = row.optInt(3, 0) == 1
                val mask = row.optInt(4, 0)
                val charsets = ArrayList<String>()
                for (k in charsetNames.indices) {
                    if (mask and (1 shl k) != 0) charsets.add(charsetNames[k])
                }
                val simplifiedCn = row.optJSONArray(5)?.toStringList() ?: emptyList()
                val simplifiedTw = row.optJSONArray(6)?.toStringList() ?: emptyList()
                val hasGloss = row.optInt(7, 0) == 1
                traditional[char] = TraditionalChar(
                    char, cnRoles, twRoles, twVariant, charsets,
                    simplifiedCn, simplifiedTw, hasGloss,
                )
            }
            val sup = root.optJSONArray("supplement") ?: JSONArray()
            for (i in 0 until sup.length()) {
                val o = sup.optJSONObject(i) ?: continue
                val char = o.optString("char", "")
                if (char.isEmpty()) continue
                supplements[char] = TraditionalSupplement(
                    char = char,
                    codepoint = o.optString("codepoint", ""),
                    pinyin = o.optString("pinyin", ""),
                    bopomofo = o.optString("bopomofo", ""),
                    strokeCount = o.optInt("strokeCount", 0),
                    radical = o.optString("radical", ""),
                    reason = o.optString("reason", ""),
                )
            }
        } catch (_: Exception) {
            // 繁体角色层缺失：列表只有规范字/繁体两层旧标注
        }
    }

    // ---------- 1.4.0 关系索引 ----------

    fun standardsOf(char: String): List<String> = searchMap[char] ?: emptyList()

    fun entryOf(char: String): VariantEntry? {
        byStandard[char]?.let { return it }
        for (standard in standardsOf(char)) {
            byStandard[standard]?.let { return it }
        }
        return null
    }

    fun view(char: String, region: String): VariantView? {
        val entry = entryOf(char) ?: return null
        val tw = region == "tw"
        return VariantView(
            input = char,
            standard = entry.standard,
            inputLabel = labelOf(char, region),
            primary = if (tw) entry.twStandard else entry.cnTrad,
            other = if (tw) entry.cnTrad else entry.twStandard,
            cnTrad = entry.cnTrad,
            cnVariants = entry.cnVariants,
            cnAliases = entry.cnAliases,
            twStandard = entry.twStandard,
            conflict = entry.conflict,
            twShared = entry.twShared,
        )
    }

    /** 搜索提示芯片：输入字形 + 主字形/另一地区/异体/别名 */
    fun chips(char: String, region: String): List<VariantChip> {
        val view = view(char, region) ?: return emptyList()
        val out = ArrayList<VariantChip>()
        out.add(VariantChip(char, view.inputLabel))
        val seen = HashSet<String>()
        seen.add(char)
        fun push(forms: List<VariantForm>, label: String) {
            for (form in forms) {
                if (seen.add(form.char)) out.add(VariantChip(form.char, label))
            }
        }
        push(view.primary, if (region == "tw") "正" else "繁")
        push(view.other, if (region == "tw") "陆" else "台")
        push(view.cnVariants, "异")
        push(view.cnAliases, "常")
        return out
    }

    fun familyOf(char: String, region: String): List<String> = chips(char, region).map { it.char }

    fun labelOf(char: String, region: String): String {
        val entry = entryOf(char) ?: return ""
        if (entry.standard == char) return "简"
        val inTrad = hasForm(entry.cnTrad, char)
        val inTw = hasForm(entry.twStandard, char)
        val inVariant = hasForm(entry.cnVariants, char)
        val inAlias = hasForm(entry.cnAliases, char)
        if (region == "tw") {
            if (inTw) return "正"
            if (inTrad) return "陆"
        } else {
            if (inTrad) return "繁"
            if (inTw) return "台"
        }
        if (inVariant) return "异"
        if (inAlias) return "常"
        return ""
    }

    private fun hasForm(forms: List<VariantForm>, char: String): Boolean = forms.any { it.char == char }

    // ---------- 旧数据回退 ----------

    fun legacyFamily(char: String): List<String> {
        val out = ArrayList<String>()
        out.add(char)
        if (legacyTradOnly.contains(char)) {
            legacyTradToSimp[char]?.let { if (it != char) out.add(it) }
            return out
        }
        legacySimpToTrad[char]?.forEach { if (it != char) out.add(it) }
        return out
    }

    fun isTraditionalOnly(char: String): Boolean = legacyTradOnly.contains(char)

    fun legacySimplifiedForm(char: String): String = legacyTradToSimp[char] ?: ""

    // ---------- 繁体角色层 ----------

    fun traditionalOf(char: String): TraditionalChar? = traditional[char]

    fun isTwVariant(char: String): Boolean = traditional[char]?.twVariantMember == true

    fun supplementOf(char: String): TraditionalSupplement? = supplements[char]

    fun supplementChars(): List<String> = supplements.keys.toList()

    fun isSkipped(char: String): Boolean = skip.contains(char)

    fun traditionalCount(): Int = traditionalCount

    fun twVariantCount(): Int = twVariantTotal

    fun traditionalVisibleCount(): Int = traditional.size
}

private fun JSONArray.toStringList(): List<String> {
    val out = ArrayList<String>(length())
    for (i in 0 until length()) out.add(optString(i, ""))
    return out
}
