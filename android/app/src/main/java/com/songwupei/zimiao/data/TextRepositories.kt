package com.songwupei.zimiao.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

data class LexEntry(val gloss: String, val words: List<String>)

/** 3500 个一级字的简释与组词（约 330KB，列表页就预读，详情页不闪） */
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
                try {
                    val json = Assets.json.decodeFromString<LexiconJson>(
                        Assets.text(context, "lexicon/level1.json")
                    )
                    val map = HashMap<String, LexEntry>(json.count * 2)
                    for (i in json.chars.indices) {
                        map[json.chars[i]] = LexEntry(json.glosses[i], json.words[i])
                    }
                    entries = map
                } catch (_: Exception) {
                    entries = emptyMap()
                }
                ready = true
            }
        }
    }

    fun get(char: String): LexEntry? = entries[char]
}

/** 1283 个字关联的 2059 句诗词名句 */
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
