package com.songwupei.zimiao.data

import android.content.Context
import android.util.Log
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

data class LexEntry(val gloss: String, val words: List<String>)

private const val TAG = "ZimiaoLexicon"

/** 把 all.json / level1.json 解析成按字索引的表；数组按下标与 chars 对齐。 */
internal fun parseLexicon(text: String): Map<String, LexEntry> {
    val json = Assets.json.decodeFromString<LexiconJson>(text)
    val map = HashMap<String, LexEntry>(json.count * 2)
    for (i in json.chars.indices) {
        map[json.chars[i]] = LexEntry(json.glosses[i], json.words[i])
    }
    return map
}

/**
 * 9,574 个可见字的简释与组词（约 700KB，启动时预读，详情页不闪）。
 *
 * 优先读 all.json（全量字义，含 6,072 条 draft），读不到回退 level1.json
 * （3,500 个一级字）。与鸿蒙版 LexiconLoader 同一套候选顺序。
 */
class LexiconRepository(private val context: Context) {
    private val mutex = Mutex()
    private var entries: Map<String, LexEntry> = emptyMap()

    @Volatile
    var ready: Boolean = false
        private set

    suspend fun ensureLoaded() {
        if (ready) return
        mutex.withLock {
            if (ready) return
            withContext(Dispatchers.IO) {
                for (path in listOf("lexicon/all.json", "lexicon/level1.json")) {
                    try {
                        val map = parseLexicon(Assets.text(context, path))
                        entries = map
                        Log.i(TAG, "字义加载：$path，${map.size} 条")
                        break
                    } catch (e: Exception) {
                        // 读不到或 JSON 损坏：换下一个候选；全失败时不显示字义，笔顺照常
                        Log.w(TAG, "字义加载失败：$path（${e.message}）")
                    }
                }
                ready = true
            }
        }
    }

    fun get(char: String): LexEntry? = entries[char]
}

/** 1,285 个字关联的 2,062 句诗词名句 */
class PoemRepository(private val context: Context) {
    private val mutex = Mutex()
    private var entries: Map<String, List<PoemLine>> = emptyMap()

    @Volatile
    var ready: Boolean = false
        private set

    suspend fun ensureLoaded() {
        if (ready) return
        mutex.withLock {
            if (ready) return
            withContext(Dispatchers.IO) {
                try {
                    val json = Assets.json.decodeFromString<PoemJson>(
                        Assets.text(context, "lexicon/poem-lines.json")
                    )
                    val map = HashMap<String, List<PoemLine>>(json.count * 2)
                    for (i in json.chars.indices) map[json.chars[i]] = json.lines[i]
                    entries = map
                } catch (_: Exception) {
                    entries = emptyMap()
                }
                ready = true
            }
        }
    }

    fun get(char: String): List<PoemLine> = entries[char] ?: emptyList()
}
