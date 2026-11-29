package com.songwupei.zimiao.ui

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.TextUnit

/**
 * 单字字形文本：按字符选择内置字体，UI 正文仍用系统字体。
 *
 * 用法仅限“一个汉字”的显示；不要把整句说明传进来。
 */
@Composable
fun GlyphText(
    char: String,
    fontSize: TextUnit,
    color: Color,
    modifier: Modifier = Modifier,
    fontWeight: FontWeight? = null,
    textAlign: TextAlign? = null,
) {
    val version = GlyphFonts.version
    val typeface = remember(char, version) { GlyphFonts.typefaceFor(char) }
    Text(
        text = char,
        modifier = modifier,
        color = color,
        fontSize = fontSize,
        fontFamily = typeface?.let { GlyphFonts.family(it) },
        fontWeight = fontWeight,
        textAlign = textAlign,
    )
}
