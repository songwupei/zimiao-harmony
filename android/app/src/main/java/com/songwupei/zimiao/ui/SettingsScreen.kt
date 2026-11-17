package com.songwupei.zimiao.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songwupei.zimiao.AppViewModel
import com.songwupei.zimiao.data.RegionMode
import com.songwupei.zimiao.data.ThemeMode

@Composable
fun SettingsScreen(vm: AppViewModel, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    val version = vm.dataVersion
    val counts = vm.dict.counts
    val visible = if (version >= 0) vm.dict.visibleChars.size else 0

    Column(modifier.fillMaxSize().background(p.pageBg)) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "‹", fontSize = 30.sp, color = p.textPrimary,
                modifier = Modifier.clickable { vm.back() }.padding(horizontal = 10.dp),
            )
            Text("设置", fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
        }
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp),
        ) {
            SectionTitle("主题")
            Hint("默认跟随系统。选浅色或深色后，应用不再随系统切换。")
            Segmented(
                options = listOf("跟随系统" to ThemeMode.SYSTEM, "浅色" to ThemeMode.LIGHT, "深色" to ThemeMode.DARK),
                selected = vm.themeMode,
            ) { vm.setTheme(it) }

            SectionTitle("字形标准", top = 26.dp)
            Hint("默认跟随系统地区。只影响「繁 / 正体」的标注，搜索两边都认；界面语言不变。")
            Segmented(
                options = listOf("跟随系统" to RegionMode.AUTO, "大陆" to RegionMode.CN, "台湾" to RegionMode.TW),
                selected = vm.regionMode,
            ) { vm.setRegion(it) }
            if (vm.regionMode == RegionMode.AUTO) {
                Text(
                    "当前跟随系统：${vm.regionLabel}", fontSize = 13.sp, color = p.textSecondary,
                    modifier = Modifier.padding(top = 8.dp),
                )
            }

            SectionTitle("字库范围", top = 28.dp)
            Hint("默认只开有分笔笔顺的字，保证查到的每个字都能播放笔顺、进入练习。" +
                "默认字库也包含常用繁体字（如「國」「學」），列表里可以按「字形」筛选；" +
                "扩展字库用来查生僻字，属于可选功能。")
            Column(
                Modifier.fillMaxWidth().background(p.cardBg, RoundedCornerShape(12.dp))
                    .border(1.dp, p.hairline, RoundedCornerShape(12.dp)),
            ) {
                TierRow(
                    title = "扩展字库",
                    desc = "基本区无笔顺字 + 扩展 A 区，共 ${counts.base + counts.extA} 字",
                    checked = vm.tier1,
                ) { vm.setTier(1, it) }
                Box(Modifier.fillMaxWidth().height(1.dp).background(p.hairline))
                TierRow(
                    title = "扩展 B 区字库（实验）",
                    desc = "再加 ${counts.extB} 字，只可查字",
                    checked = vm.tier2,
                ) { vm.setTier(2, it) }
            }
            Text(
                "当前可用 $visible 字：默认 ${counts.strokes} 字有分笔笔顺；" +
                    "扩展 A 区 ${counts.extA} 字可查、可整字描红；扩展 B 区 ${counts.extB} 字只可查字。",
                fontSize = 13.sp, color = p.textPrimary, lineHeight = 21.sp,
                modifier = Modifier.fillMaxWidth().padding(top = 14.dp)
                    .background(p.cardBg, RoundedCornerShape(10.dp))
                    .border(1.dp, p.hairline, RoundedCornerShape(10.dp))
                    .padding(14.dp),
            )
            if (vm.tier2) {
                Text(
                    "提示：扩展 B 区的字在多数设备上会显示成方框 □，这是系统字体缺字，不是应用出错。",
                    fontSize = 13.sp, color = p.vermilion, lineHeight = 20.sp,
                    modifier = Modifier.fillMaxWidth().padding(top = 10.dp)
                        .background(p.cardBg, RoundedCornerShape(10.dp))
                        .border(1.dp, p.hairline, RoundedCornerShape(10.dp))
                        .padding(14.dp),
                )
            }

            SectionTitle("查字记录", top = 28.dp)
            Hint("查过的字会自动记在本机，方便回看。关掉只停止新增，已有记录不删。")
            Column(
                Modifier.fillMaxWidth().background(p.cardBg, RoundedCornerShape(12.dp))
                    .border(1.dp, p.hairline, RoundedCornerShape(12.dp)),
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(16.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text("记录查字历史", fontSize = 16.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
                        Text(
                            "只保存在本机；可随时在「查字记录」里清空或导出。",
                            fontSize = 13.sp, color = p.textSecondary, lineHeight = 20.sp,
                            modifier = Modifier.padding(top = 4.dp),
                        )
                    }
                    Switch(
                        checked = vm.historyEnabled,
                        onCheckedChange = { vm.updateHistoryEnabled(it) },
                        colors = SwitchDefaults.colors(checkedTrackColor = p.ink),
                    )
                }
                Box(Modifier.fillMaxWidth().height(1.dp).background(p.hairline))
                Row(
                    Modifier.fillMaxWidth().clickable { vm.openHistory() }.padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("查看查字记录", fontSize = 15.sp, color = p.textPrimary, modifier = Modifier.weight(1f))
                    Text("›", fontSize = 20.sp, color = p.textSecondary)
                }
            }

            Spacer(Modifier.height(40.dp))
        }
    }
}

@Composable
private fun SectionTitle(text: String, top: androidx.compose.ui.unit.Dp = 8.dp) {
    val p = LocalPalette.current
    Text(
        text, fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary,
        modifier = Modifier.padding(top = top, bottom = 6.dp),
    )
}

@Composable
private fun Hint(text: String) {
    val p = LocalPalette.current
    Text(
        text, fontSize = 13.sp, color = p.textSecondary, lineHeight = 21.sp,
        modifier = Modifier.padding(bottom = 12.dp),
    )
}

@Composable
private fun <T> Segmented(options: List<Pair<String, T>>, selected: T, onSelect: (T) -> Unit) {
    val p = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().background(p.cardBg, RoundedCornerShape(10.dp))
            .border(1.dp, p.hairline, RoundedCornerShape(10.dp)).padding(3.dp),
    ) {
        options.forEach { (label, value) ->
            val isSelected = value == selected
            Box(
                Modifier.weight(1f).height(34.dp)
                    .background(
                        if (isSelected) p.ink else androidx.compose.ui.graphics.Color.Transparent,
                        RoundedCornerShape(8.dp),
                    )
                    .clickable { onSelect(value) },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    label, fontSize = 14.sp,
                    fontWeight = if (isSelected) FontWeight.Medium else FontWeight.Normal,
                    color = if (isSelected) p.onInk else p.textSecondary,
                )
            }
        }
    }
}

@Composable
private fun TierRow(title: String, desc: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    val p = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().padding(16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 16.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
            Text(
                desc, fontSize = 13.sp, color = p.textSecondary,
                modifier = Modifier.padding(top = 4.dp),
            )
        }
        Switch(
            checked = checked,
            onCheckedChange = onChange,
            colors = SwitchDefaults.colors(checkedTrackColor = p.ink),
        )
    }
}
