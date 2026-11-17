package com.songwupei.zimiao.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

data class CharMeta(
    val pinyin: String,
    val pinyinSearch: String,
    val radical: String,
    val radicalMain: String,
    val radicalStandard: Boolean,
)

data class DictCounts(
    val base: Int = 0,
    val strokes: Int = 0,
    val extA: Int = 0,
    val extB: Int = 0,
)

/**
 * 字库加载器（对应鸿蒙版 StrokeDataLoader）。
 *
 * 字表一次加载，扩展包按设置按需加载；单字数据按码点分片惰性加载 + LRU。
 * 可见字表三档：0 = 9,574（全部可练）；1 = 27,506；2 = 70,226。
 */
class DictRepository(private val context: Context) {
    companion object {
        private const val BUCKET_BITS = 6
        private const val MAX_CACHED_SHARDS = 8
        private const val ORIGIN_EXT_A = 1
        private const val ORIGIN_EXT_B = 2
    }

    private val lock = Any()
    private val mutex = Mutex()

    private val metas = HashMap<String, CharMeta>()
    private val strokeCountMap = HashMap<String, Int>()
    private val strokeChars = HashSet<String>()
    private val origins = HashMap<String, Int>()
    private val tghzLevels = HashMap<String, Int>()

    private var baseChars: List<String> = emptyList()
    private var baseStrokeCounts: List<Int> = emptyList()
    private var baseHasStrokes: List<Int> = emptyList()
    private var extAChars: List<String> = emptyList()
    private var extAStrokeCounts: List<Int> = emptyList()
    private var extBChars: List<String> = emptyList()
    private var extBStrokeCounts: List<Int> = emptyList()

    @Volatile
    var visibleChars: List<String> = emptyList()
        private set

    @Volatile
    var visibleStrokeCounts: IntArray = IntArray(0)
        private set

    @Volatile
    var tier: Int = 0
        private set

    @Volatile
    var ready: Boolean = false
        private set

    var counts: DictCounts = DictCounts()
        private set

    private var extALoaded = false
    private var extBLoaded = false

    private val shards = object : LinkedHashMap<String, Map<String, CharStrokeData>>(8, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Map<String, CharStrokeData>>?): Boolean =
            size > MAX_CACHED_SHARDS
    }

    suspend fun ensureIndex() {
        if (ready) return
        mutex.withLock {
            if (ready) return
            withContext(Dispatchers.IO) { readIndex() }
        }
    }

    private fun readIndex() {
        val pack = Assets.json.decodeFromString<DictPack>(Assets.text(context, "strokes/dict.json"))
        val mains = pack.radicalMains ?: emptyList()
        val sources = pack.radicalSources ?: ""
        val tghz = pack.tghz ?: ""
        baseChars = pack.chars
        baseStrokeCounts = pack.strokeCounts
        baseHasStrokes = pack.hasStrokes

        var withStrokes = 0
        for (i in pack.chars.indices) {
            val ch = pack.chars[i]
            metas[ch] = CharMeta(
                pinyin = pack.pinyin[i],
                pinyinSearch = pack.pinyinSearch[i],
                radical = pack.radicals[i],
                radicalMain = if (mains.size == pack.count) mains[i] else pack.radicals[i],
                radicalStandard = if (sources.length == pack.count) sources[i] == '0' else false,
            )
            strokeCountMap[ch] = pack.strokeCounts[i]
            if (i < tghz.length) {
                val level = tghz[i] - '0'
                if (level in 1..3) tghzLevels[ch] = level
            }
            if (pack.hasStrokes[i] == 1) {
                strokeChars.add(ch)
                withStrokes++
            }
        }
        counts = DictCounts(
            base = pack.chars.size,
            strokes = withStrokes,
            extA = 0,
            extB = 0,
        )
        try {
            val m = Assets.json.decodeFromString<DictManifest>(
                Assets.text(context, "strokes/dict-manifest.json")
            )
            counts = DictCounts(m.base, m.strokes, m.extA, m.extB)
        } catch (_: Exception) {
            // 老包/数据不完整：按实际加载结果算
        }
        tier = 0
        rebuildVisible()
        ready = true
    }

    /** 应用「字库范围」两个开关；只在级别变化时重建可见字表 */
    suspend fun applyTiers(tier1: Boolean, tier2: Boolean) {
        ensureIndex()
        val level = if (tier2) 2 else if (tier1) 1 else 0
        mutex.withLock {
            if (level >= ORIGIN_EXT_A && !extALoaded) {
                withContext(Dispatchers.IO) { loadPack("strokes/dict-ext-a.json", ORIGIN_EXT_A) }
            }
            if (level >= ORIGIN_EXT_B && !extBLoaded) {
                withContext(Dispatchers.IO) { loadPack("strokes/dict-ext-b.json", ORIGIN_EXT_B) }
            }
            if (level == tier && visibleChars.isNotEmpty()) return
            tier = level
            rebuildVisible()
        }
    }

    private fun loadPack(path: String, origin: Int) {
        val pack = Assets.json.decodeFromString<DictPack>(Assets.text(context, path))
        val mains = pack.radicalMains ?: emptyList()
        val sources = pack.radicalSources ?: ""
        val tghz = pack.tghz ?: ""
        val chars = ArrayList<String>(pack.count)
        val counts = ArrayList<Int>(pack.count)
        for (i in pack.chars.indices) {
            val ch = pack.chars[i]
            if (metas.containsKey(ch)) continue
            metas[ch] = CharMeta(
                pinyin = pack.pinyin[i],
                pinyinSearch = pack.pinyinSearch[i],
                radical = pack.radicals[i],
                radicalMain = if (mains.size == pack.count) mains[i] else pack.radicals[i],
                radicalStandard = if (sources.length == pack.count) sources[i] == '0' else false,
            )
            strokeCountMap[ch] = pack.strokeCounts[i]
            origins[ch] = origin
            if (i < tghz.length) {
                val level = tghz[i] - '0'
                if (level in 1..3) tghzLevels[ch] = level
            }
            chars.add(ch)
            counts.add(pack.strokeCounts[i])
        }
        if (origin == ORIGIN_EXT_A) {
            extAChars = chars
            extAStrokeCounts = counts
            extALoaded = true
        } else {
            extBChars = chars
            extBStrokeCounts = counts
            extBLoaded = true
        }
    }

    private fun rebuildVisible() {
        val chars = ArrayList<String>(baseChars.size)
        val counts = ArrayList<Int>(baseChars.size)
        for (i in baseChars.indices) {
            if (tier == 0 && baseHasStrokes[i] != 1) continue
            chars.add(baseChars[i])
            counts.add(baseStrokeCounts[i])
        }
        if (tier >= ORIGIN_EXT_A) {
            chars.addAll(extAChars)
            counts.addAll(extAStrokeCounts)
        }
        if (tier >= ORIGIN_EXT_B) {
            chars.addAll(extBChars)
            counts.addAll(extBStrokeCounts)
        }
        visibleChars = chars
        visibleStrokeCounts = counts.toIntArray()
    }

    fun getMeta(char: String): CharMeta? = metas[char]

    fun getStrokeCount(char: String): Int = strokeCountMap[char] ?: 0

    fun hasStrokeData(char: String): Boolean = strokeChars.contains(char)

    fun getCharTier(char: String): Int = origins[char] ?: 0

    fun getTghzLevel(char: String): Int = tghzLevels[char] ?: 0

    fun mayLackGlyph(char: String): Boolean = origins[char] == ORIGIN_EXT_B

    fun canTrace(char: String): Boolean =
        strokeChars.contains(char) || (metas.containsKey(char) && getCharTier(char) != ORIGIN_EXT_B)

    suspend fun loadChar(char: String): CharStrokeData? {
        ensureIndex()
        if (char.isEmpty() || !strokeChars.contains(char)) return null
        val cp = char.codePointAt(0)
        val base = (cp shr BUCKET_BITS) shl BUCKET_BITS
        val name = "b" + base.toString(16)
        synchronized(lock) {
            shards[name]?.let { return it[char] }
        }
        val map = withContext(Dispatchers.IO) { loadShard(name) }
        synchronized(lock) { shards[name] = map }
        return map[char]
    }

    private fun loadShard(name: String): Map<String, CharStrokeData> {
        val json = Assets.json.decodeFromString<ShardJson>(Assets.text(context, "strokes/$name.json"))
        val map = HashMap<String, CharStrokeData>(json.chars.size * 2)
        for (i in json.chars.indices) {
            map[json.chars[i]] = json.data[i]
        }
        return map
    }
}
