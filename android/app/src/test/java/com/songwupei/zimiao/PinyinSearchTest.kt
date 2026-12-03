package com.songwupei.zimiao

import com.songwupei.zimiao.ui.pinyinMatches
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 拼音搜索回归：数据里的空格只分隔多音字读音，不能把一条坏串的中间空格
 * 当成两个读音。历史 bug：`biāo` 被写成 `bia o`，搜 biao 找不到骉。
 */
class PinyinSearchTest {
    @Test
    fun corruptedIntraSyllableSpaceStillMatches() {
        assertTrue(pinyinMatches("bia o", "biao"))
    }

    @Test
    fun multiReadingMatchesEitherReading() {
        assertTrue(pinyinMatches("le liao", "le"))
        assertTrue(pinyinMatches("le liao", "liao"))
        assertTrue(pinyinMatches("qian gan", "gan"))
    }

    @Test
    fun queryWhitespaceIsIgnored() {
        assertTrue(pinyinMatches("le liao", "le liao"))
        assertTrue(pinyinMatches("le liao", " liao "))
    }

    @Test
    fun unrelatedSyllableDoesNotMatch() {
        assertFalse(pinyinMatches("biao", "bian"))
        assertFalse(pinyinMatches("", "biao"))
        assertFalse(pinyinMatches("biao", ""))
    }
}
