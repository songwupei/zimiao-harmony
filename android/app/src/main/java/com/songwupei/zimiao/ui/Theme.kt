package com.songwupei.zimiao.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

/** 练字本调色板：浅色纸墨、深色砚台，语义与鸿蒙版一致 */
data class ZPalette(
    val pageBg: Color,
    val cardBg: Color,
    val hairline: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val ink: Color,
    val onInk: Color,
    val vermilion: Color,
    val gridLine: Color,
    val gridBorder: Color,
    val guideFaint: Color,
    val guideActive: Color,
    val isDark: Boolean,
)

val LightPalette = ZPalette(
    pageBg = Color(0xFFFAFAF7),
    cardBg = Color(0xFFFFFFFF),
    hairline = Color(0xFFE4E1D9),
    textPrimary = Color(0xFF23211E),
    textSecondary = Color(0xFF7A766E),
    ink = Color(0xFF23211E),
    onInk = Color(0xFFFFFFFF),
    vermilion = Color(0xFFC4392A),
    gridLine = Color(0xFFA9C7B3),
    gridBorder = Color(0xFF86AE92),
    guideFaint = Color(0xFFE7E4DD),
    guideActive = Color(0xFFD99A8B),
    isDark = false,
)

val DarkPalette = ZPalette(
    pageBg = Color(0xFF17171A),
    cardBg = Color(0xFF202024),
    hairline = Color(0xFF33333A),
    textPrimary = Color(0xFFE9E6E0),
    textSecondary = Color(0xFF98948C),
    ink = Color(0xFFE9E6E0),
    onInk = Color(0xFF17171A),
    vermilion = Color(0xFFDE5A3C),
    gridLine = Color(0xFF3F6350),
    gridBorder = Color(0xFF557F64),
    guideFaint = Color(0xFF2C2C31),
    guideActive = Color(0xFF7A4032),
    isDark = true,
)

val LocalPalette = staticCompositionLocalOf { LightPalette }

@Composable
fun ZimiaoTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val p = if (dark) DarkPalette else LightPalette
    val scheme = if (dark) {
        darkColorScheme(
            primary = p.ink,
            onPrimary = p.onInk,
            secondary = p.vermilion,
            onSecondary = Color.White,
            background = p.pageBg,
            onBackground = p.textPrimary,
            surface = p.cardBg,
            onSurface = p.textPrimary,
            surfaceVariant = p.cardBg,
            onSurfaceVariant = p.textSecondary,
            outline = p.hairline,
            outlineVariant = p.hairline,
        )
    } else {
        lightColorScheme(
            primary = p.ink,
            onPrimary = p.onInk,
            secondary = p.vermilion,
            onSecondary = Color.White,
            background = p.pageBg,
            onBackground = p.textPrimary,
            surface = p.cardBg,
            onSurface = p.textPrimary,
            surfaceVariant = p.cardBg,
            onSurfaceVariant = p.textSecondary,
            outline = p.hairline,
            outlineVariant = p.hairline,
        )
    }
    CompositionLocalProvider(LocalPalette provides p) {
        MaterialTheme(colorScheme = scheme, content = content)
    }
}
