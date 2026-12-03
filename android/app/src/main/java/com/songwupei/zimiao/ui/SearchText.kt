package com.songwupei.zimiao.ui

import com.songwupei.zimiao.data.CharMeta
import java.text.Normalizer

/** 搜索词归一化：去声调小写、v→u（与 tools/lib/pinyin.mjs 的 stripTone 一致） */
fun normalizeSearch(s: String): String =
    Normalizer.normalize(s, Normalizer.Form.NFD)
        .replace(Regex("\\p{M}+"), "")
        .lowercase()
        .replace('v', 'u')

/**
 * 拼音匹配：先去掉所有空白再包含匹配。
 *
 * 数据里的空格只分隔多音字读音（le liao）；旧数据有 "bia o" 这种坏串，
 * 按空格切会漏掉 biao。去空白后两种数据都能命中，和桌面 normPinyin 同口径。
 */
fun pinyinMatches(search: String, needle: String): Boolean {
    val haystack = search.filterNot { it.isWhitespace() }
    val query = needle.filterNot { it.isWhitespace() }
    return query.isNotEmpty() && haystack.contains(query)
}

fun isAsciiLetters(s: String): Boolean {
    for (c in s) {
        val ok = (c in 'a'..'z') || (c in 'A'..'Z') || c == ' '
        if (!ok) return false
    }
    return s.trim().isNotEmpty()
}

private fun isHanCodePoint(cp: Int): Boolean =
    (cp in 0x3400..0x4DBF) || (cp in 0x4E00..0x9FFF) ||
        (cp in 0xF900..0xFAFF) || (cp in 0x20000..0x3FFFF)

/** 兼容汉字区：U+F900–FAFF / U+2F800–2FA1F */
private fun isCompatIdeograph(char: String): Boolean {
    if (char.isEmpty()) return false
    val cp = char.codePointAt(0)
    return cp in 0xF900..0xFAFF || cp in 0x2F800..0x2FA1F
}

/**
 * 兼容汉字 → 统一字（输入 龜 查 龜）。
 * 只接受 NFKC 后仍是一个汉字的结果，避免把 ㍿ 之类折成多字。
 */
fun foldCompatChar(char: String): String {
    if (!isCompatIdeograph(char)) return char
    val folded = Normalizer.normalize(char, Normalizer.Form.NFKC)
    if (folded.codePointCount(0, folded.length) != 1) return char
    return if (isHanCodePoint(folded.codePointAt(0))) folded else char
}

/** 按码点拆输入里的汉字；扩展 B 是代理对，不能按 UTF-16 单元拆 */
fun splitHanChars(s: String): List<String> {
    val out = ArrayList<String>()
    var i = 0
    while (i < s.length) {
        val cp = s.codePointAt(i)
        if (isHanCodePoint(cp)) {
            val n = if (cp > 0xFFFF) 2 else 1
            out.add(foldCompatChar(s.substring(i, i + n)))
            i += n
        } else {
            i++
        }
    }
    return out
}

fun radicalMainOf(meta: CharMeta?): String {
    if (meta == null) return ""
    return if (meta.radicalMain.isNotEmpty()) meta.radicalMain else meta.radical
}
