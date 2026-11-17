package com.songwupei.zimiao.ui

import android.app.Activity
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.Alignment
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.material3.Text
import androidx.core.view.WindowCompat
import com.songwupei.zimiao.AppViewModel
import com.songwupei.zimiao.Screen
import com.songwupei.zimiao.data.ThemeMode

@Composable
fun App(vm: AppViewModel) {
    val systemDark = isSystemInDarkTheme()
    val dark = when (vm.themeMode) {
        ThemeMode.LIGHT -> false
        ThemeMode.DARK -> true
        ThemeMode.SYSTEM -> systemDark
    }
    ZimiaoTheme(dark) {
        val view = LocalView.current
        val context = LocalContext.current
        SideEffect {
            val activity = context as? Activity ?: return@SideEffect
            val controller = WindowCompat.getInsetsController(activity.window, view)
            controller.isAppearanceLightStatusBars = !dark
            controller.isAppearanceLightNavigationBars = !dark
        }
        if (!vm.privacyAccepted) {
            PrivacyGate(vm) { (context as? Activity)?.finish() }
        } else {
            MainNav(vm)
        }
    }
}

@Composable
private fun MainNav(vm: AppViewModel) {
    val top = vm.stack.lastOrNull()
    BackHandler(enabled = top != null) { vm.back() }
    Box(Modifier.fillMaxSize().background(LocalPalette.current.pageBg)) {
        Box(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
            BoxWithConstraints(Modifier.fillMaxSize()) {
                // 宽屏分栏：左字表常驻，右栏详情；其余页面仍整页覆盖
                val wide = maxWidth >= 840.dp && maxHeight >= 500.dp
                if (wide && (top == null || top is Screen.Detail)) {
                    Row(Modifier.fillMaxSize()) {
                        Box(Modifier.width(300.dp).fillMaxHeight()) {
                            ListScreen(vm)
                        }
                        Box(Modifier.weight(1f).fillMaxHeight()) {
                            if (top is Screen.Detail) {
                                DetailScreen(vm, top.char)
                            } else {
                                SplitPlaceholder()
                            }
                        }
                    }
                } else {
                    when (top) {
                        null -> ListScreen(vm)
                        is Screen.Detail -> DetailScreen(vm, top.char)
                        is Screen.Practice -> PracticeScreen(vm, top.char)
                        is Screen.Trace -> TraceScreen(vm, top.char)
                        Screen.History -> HistoryScreen(vm)
                        Screen.Settings -> SettingsScreen(vm)
                        Screen.About -> AboutScreen(vm)
                        Screen.Privacy -> PrivacyScreen(vm)
                        Screen.List -> ListScreen(vm)
                    }
                }
            }
        }
    }
}

@Composable
private fun SplitPlaceholder() {
    val p = LocalPalette.current
    Column(
        Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = androidx.compose.foundation.layout.Arrangement.Center,
    ) {
        Text("从左边挑一个字", fontSize = 17.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
        Text(
            "选中后这里显示笔顺，也能进练习", fontSize = 13.sp, color = p.textSecondary,
            modifier = Modifier.padding(top = 10.dp),
        )
    }
}
