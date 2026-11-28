package com.songwupei.zimiao.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

/**
 * 全量字义 JSON 的解析回归。
 *
 * all.json 是 tools/export-lexicon.mjs 的生成物（.gitignore），
 * 在本机/发布机上存在时才跑；缺失时跳过，不阻塞普通单元测试。
 */
class LexiconParseTest {
    private val root = File("../..")
    private val all = File(root, "entry/src/main/resources/rawfile/lexicon/all.json")
    private val level1 = File(root, "entry/src/main/resources/rawfile/lexicon/level1.json")

    @Test
    fun allJsonParsesFullCorpus() {
        assumeTrue("all.json 不存在，跳过（生成物）", all.exists())
        val map = parseLexicon(all.readText())
        assertEquals(9574, map.size)

        // 一级字老内容不变
        assertEquals("刚长出来的植物，也指某些动物的幼体。", map.getValue("苗").gloss)
        assertEquals(listOf("树苗", "幼苗", "火苗", "苗头"), map.getValue("苗").words)

        // 1.4.3 新增：草稿简释 + 新增组词
        assertTrue(map.getValue("亨").gloss.contains("顺利"))
        assertEquals(listOf("亨通", "时亨运泰"), map.getValue("亨").words)
        assertEquals("古代骑兵随身带的小鼓。", map.getValue("鼙").gloss)
        assertEquals(listOf("鼓鼙", "惊鼙"), map.getValue("鼙").words)

        // 新字多数没有组词，UI 应按空列表隐藏「组词」
        assertTrue(map.getValue("㐌").words.isEmpty())
    }

    @Test
    fun level1EntriesUnchangedInAllJson() {
        assumeTrue("all.json/level1.json 缺失，跳过", all.exists() && level1.exists())
        val full = parseLexicon(all.readText())
        val basic = parseLexicon(level1.readText())
        assertEquals(3500, basic.size)
        for ((char, entry) in basic) {
            assertEquals("$char 的简释/组词被改动", entry, full[char])
        }
    }
}
