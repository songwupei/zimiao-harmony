package com.songwupei.zimiao.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.ui.window.Dialog
import androidx.compose.material3.Surface
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songwupei.zimiao.AppViewModel
import com.songwupei.zimiao.data.Assets
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable
fun AboutScreen(vm: AppViewModel, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    val context = LocalContext.current
    var strokeNotice by remember { mutableStateOf("") }
    var dictNotice by remember { mutableStateOf("") }
    var fontNotice by remember { mutableStateOf("") }
    var ofl by remember { mutableStateOf("") }
    var arphic by remember { mutableStateOf("") }
    var unicode by remember { mutableStateOf("") }
    var lgpl by remember { mutableStateOf("") }
    val version = remember {
        runCatching {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            "${info.versionName} (${info.longVersionCode})"
        }.getOrNull() ?: "1.4.0"
    }
    LaunchedEffect(Unit) {
        withContext(Dispatchers.IO) {
            fun read(path: String): String = runCatching { Assets.text(context, path) }.getOrDefault("")
            strokeNotice = read("licenses/STROKE-DATA-NOTICE.txt")
            dictNotice = read("licenses/DICTIONARY-NOTICE.txt")
            fontNotice = read("licenses/FONT-NOTICE.txt")
            ofl = read("licenses/OFL-LXGW.txt")
            arphic = read("licenses/ARPHICPL.TXT")
            unicode = read("licenses/UNICODE-LICENSE.txt")
            lgpl = read("licenses/LGPL.txt")
        }
    }

    Column(modifier.fillMaxSize().background(p.pageBg)) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "‹", fontSize = 30.sp, color = p.textPrimary,
                modifier = Modifier.clickable { vm.back() }.padding(horizontal = 10.dp),
            )
            Text("关于", fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
        }
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp),
        ) {
            Row(verticalAlignment = Alignment.Bottom) {
                Text("字苗", fontSize = 28.sp, fontWeight = FontWeight.Bold, color = p.textPrimary)
                Text(
                    "汉字笔顺学习", fontSize = 13.sp, color = p.textSecondary,
                    modifier = Modifier.padding(start = 10.dp, bottom = 4.dp),
                )
            }
            Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("版本 $version", fontSize = 12.sp, color = p.textSecondary)
                Text(
                    "隐私政策", fontSize = 12.sp, color = p.textPrimary,
                    modifier = Modifier.padding(start = 14.dp)
                        .clickable { vm.openPrivacy() }
                        .padding(4.dp),
                )
            }
            AboutSection("笔画数据来源与改动说明", strokeNotice)
            AboutSection("部首、拼音、规范级别、简释、组词与名句数据来源", dictNotice)
            AboutSection("字体来源与许可", fontNotice)
            AboutSection("SIL Open Font License 全文（霞鹜文楷/遍黑体）", ofl, small = true)
            AboutSection("Arphic Public License 全文", arphic, small = true)
            AboutSection("Unicode License 全文（Unihan 数据）", unicode, small = true)
            AboutSection("LGPL-3.0 全文", lgpl, small = true)
            Spacer(Modifier.height(32.dp))
        }
    }
}

@Composable
private fun AboutSection(title: String, body: String, small: Boolean = false) {
    val p = LocalPalette.current
    Text(
        title, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = p.textPrimary,
        modifier = Modifier.padding(top = 18.dp, bottom = 8.dp),
    )
    SelectionContainer {
        Text(
            body, fontSize = if (small) 11.sp else 12.sp,
            color = p.textSecondary,
            lineHeight = if (small) 16.sp else 18.sp,
            modifier = Modifier.fillMaxWidth().padding(start = 12.dp, top = 2.dp, bottom = 2.dp),
        )
    }
}

@Composable
fun PrivacyScreen(vm: AppViewModel, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    val context = LocalContext.current
    var text by remember { mutableStateOf("") }
    LaunchedEffect(Unit) {
        withContext(Dispatchers.IO) {
            text = runCatching {
                Assets.text(context, "licenses/PRIVACY-POLICY-ANDROID.txt")
            }.getOrElse {
                runCatching { Assets.text(context, "licenses/PRIVACY-POLICY.txt") }.getOrDefault("")
            }
        }
    }
    Column(modifier.fillMaxSize().background(p.pageBg)) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "‹", fontSize = 30.sp, color = p.textPrimary,
                modifier = Modifier.clickable { vm.back() }.padding(horizontal = 10.dp),
            )
            Text("隐私政策", fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
        }
        SelectionContainer(Modifier.weight(1f)) {
            Text(
                text, fontSize = 13.sp, color = p.textPrimary, lineHeight = 21.sp,
                modifier = Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                    .padding(horizontal = 20.dp, vertical = 8.dp),
            )
        }
    }
}

/** 首启隐私门槛：浮动弹窗，正文可展开滚动，按钮始终在弹窗底部 */
@Composable
fun PrivacyGate(vm: AppViewModel, onDecline: () -> Unit) {
    val p = LocalPalette.current
    val context = LocalContext.current
    var text by remember { mutableStateOf("") }
    var showFull by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        withContext(Dispatchers.IO) {
            text = runCatching {
                Assets.text(context, "licenses/PRIVACY-POLICY-ANDROID.txt")
            }.getOrElse {
                runCatching { Assets.text(context, "licenses/PRIVACY-POLICY.txt") }.getOrDefault("")
            }
        }
    }
    Box(
        Modifier.fillMaxSize().background(p.pageBg),
        contentAlignment = Alignment.Center,
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text("字苗", fontSize = 40.sp, fontWeight = FontWeight.Bold, color = p.textPrimary)
            Text(
                "汉字笔顺学习", fontSize = 14.sp, color = p.textSecondary,
                modifier = Modifier.padding(top = 8.dp),
            )
        }
    }
    Dialog(onDismissRequest = {}) {
        Surface(
            shape = RoundedCornerShape(16.dp),
            color = p.cardBg,
        ) {
            Column(Modifier.widthIn(max = 560.dp).padding(20.dp)) {
                Text("欢迎使用字苗", fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
                Text(
                    "完全离线、零权限，不收集任何信息。", fontSize = 14.sp,
                    color = p.textPrimary, modifier = Modifier.padding(top = 10.dp),
                )
                Text(
                    "开始前，请阅读并同意《隐私政策》。", fontSize = 13.sp,
                    color = p.textSecondary, modifier = Modifier.padding(top = 6.dp),
                )
                if (showFull) {
                    SelectionContainer(
                        Modifier.fillMaxWidth().heightIn(max = 360.dp).padding(top = 10.dp),
                    ) {
                        Text(
                            text, fontSize = 12.sp, color = p.textSecondary, lineHeight = 19.sp,
                            modifier = Modifier.fillMaxWidth()
                                .verticalScroll(rememberScrollState())
                                .padding(end = 6.dp),
                        )
                    }
                } else {
                    Text(
                        "查看隐私政策全文", fontSize = 13.sp, color = p.vermilion,
                        modifier = Modifier.padding(top = 10.dp)
                            .clickable { showFull = true }
                            .padding(vertical = 6.dp),
                    )
                }
                Row(
                    Modifier.fillMaxWidth().padding(top = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        Modifier.weight(1f).height(48.dp)
                            .background(p.ink, RoundedCornerShape(8.dp))
                            .clickable { vm.acceptPrivacy() },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("同意并继续", fontSize = 16.sp, color = p.onInk)
                    }
                    Text(
                        "暂不同意", fontSize = 14.sp, color = p.textSecondary,
                        modifier = Modifier.padding(start = 12.dp)
                            .clickable(onClick = onDecline).padding(8.dp),
                    )
                }
            }
        }
    }
}
