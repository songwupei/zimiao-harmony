package com.songwupei.zimiao.ui

import android.content.Context
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songwupei.zimiao.AppViewModel
import com.songwupei.zimiao.data.HistoryRow
import com.songwupei.zimiao.data.backupFileName
import com.songwupei.zimiao.data.formatClock
import com.songwupei.zimiao.data.levelText
import com.songwupei.zimiao.data.reportFileName
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.OffsetDateTime

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HistoryScreen(vm: AppViewModel, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val version = vm.historyVersion
    val rows = remember(version) { vm.history.rows(vm::metaOf) }
    val groups = remember(rows) { vm.history.groups(rows, System.currentTimeMillis()) }
    var showExport by remember { mutableStateOf(false) }
    var showClear by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    var pendingCsv by remember { mutableStateOf("") }
    var pendingTxt by remember { mutableStateOf("") }
    var pendingJson by remember { mutableStateOf("") }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    val createCsv = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("text/csv")
    ) { uri -> if (uri != null) writeText(context, uri, pendingCsv, "CSV 已导出") }
    val createTxt = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("text/plain")
    ) { uri -> if (uri != null) writeText(context, uri, pendingTxt, "TXT 已导出") }
    val createJson = rememberLauncherForActivityResult(
        ActivityResultContracts.CreateDocument("application/json")
    ) { uri -> if (uri != null) writeText(context, uri, pendingJson, "备份已导出") }
    val openJson = rememberLauncherForActivityResult(
        ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val text = withContext(Dispatchers.IO) {
                    runCatching {
                        context.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
                    }.getOrNull() ?: ""
                }
                val parsed = vm.history.parseBackup(text)
                if (!parsed.ok) {
                    message = parsed.error
                    return@launch
                }
                val merged = vm.history.mergeImport(parsed)
                message = if (merged.ok) {
                    val parts = mutableListOf<String>()
                    if (merged.added > 0) parts.add("新增 ${merged.added} 字")
                    if (merged.updated > 0) parts.add("更新 ${merged.updated} 字")
                    if (merged.dropped > 0) parts.add("超出上限未保留 ${merged.dropped} 字")
                    if (parts.isEmpty()) "导入完成：记录没有变化" else "导入完成：${parts.joinToString("，")}"
                } else merged.error
                vm.bumpHistory()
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
            Text("查字记录", fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
            Spacer(Modifier.weight(1f))
            if (rows.isNotEmpty()) {
                Text(
                    "导出", fontSize = 14.sp, color = p.textPrimary,
                    modifier = Modifier.clickable { showExport = true }.padding(10.dp),
                )
                Text(
                    "导入", fontSize = 14.sp, color = p.textPrimary,
                    modifier = Modifier.clickable {
                        openJson.launch(arrayOf("application/json", "text/plain", "application/octet-stream"))
                    }.padding(10.dp),
                )
                Text(
                    "清空", fontSize = 14.sp, color = p.vermilion,
                    modifier = Modifier.clickable { showClear = true }.padding(10.dp),
                )
            }
        }

        if (rows.isEmpty()) {
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("还没有查字记录", fontSize = 16.sp, color = p.textSecondary)
                    Text(
                        "打开一个字，这里就会记下来", fontSize = 13.sp, color = p.textSecondary,
                        modifier = Modifier.padding(top = 8.dp),
                    )
                    Text(
                        "从备份恢复", fontSize = 14.sp, color = p.vermilion,
                        modifier = Modifier.padding(top = 20.dp).clickable {
                            openJson.launch(arrayOf("application/json", "text/plain", "application/octet-stream"))
                        },
                    )
                }
            }
        } else {
            LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 16.dp)) {
                for (group in groups) {
                    item(key = "g-${group.key}") {
                        Text(
                            group.title, fontSize = 13.sp, color = p.textSecondary,
                            modifier = Modifier.padding(top = 14.dp, bottom = 6.dp),
                        )
                    }
                    items(group.rows.size) { idx ->
                        val row = group.rows[idx]
                        HistoryRowItem(vm, row)
                    }
                }
                item { Spacer(Modifier.height(24.dp)) }
            }
        }
    }

    if (showExport) {
        ModalBottomSheet(
            onDismissRequest = { showExport = false },
            sheetState = sheetState,
            containerColor = p.cardBg,
        ) {
            val now = System.currentTimeMillis()
            Column(Modifier.fillMaxWidth().padding(bottom = 28.dp)) {
                Text(
                    "导出查字记录", fontSize = 17.sp, fontWeight = FontWeight.Medium,
                    color = p.textPrimary, modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                )
                ExportRow("CSV 表格", "Excel / WPS 直接打开，带 UTF-8 BOM") {
                    pendingCsv = vm.history.csv(rows)
                    createCsv.launch(reportFileName("csv", now))
                    showExport = false
                }
                ExportRow("TXT 文本", "适合打印或发给别人看") {
                    pendingTxt = vm.history.txt(rows, now)
                    createTxt.launch(reportFileName("txt", now))
                    showExport = false
                }
                ExportRow("JSON 备份", "换设备时用「导入」恢复，鸿蒙版字苗也能读") {
                    val appVersion = runCatching {
                        context.packageManager.getPackageInfo(context.packageName, 0).versionName
                    }.getOrNull() ?: "1.4.0"
                    pendingJson = vm.history.buildBackupJson(
                        vm.history.records(), appVersion, "android",
                        OffsetDateTime.now().toString(), vm.history.currentKeep(),
                    )
                    createJson.launch(backupFileName(now))
                    showExport = false
                }
            }
        }
    }

    if (showClear) {
        AlertDialog(
            onDismissRequest = { showClear = false },
            title = { Text("清空查字记录？") },
            text = { Text("清空后不能恢复；已导出的报表和备份不受影响。") },
            confirmButton = {
                TextButton(onClick = {
                    vm.clearHistory()
                    showClear = false
                }) { Text("清空", color = p.vermilion) }
            },
            dismissButton = {
                TextButton(onClick = { showClear = false }) { Text("取消") }
            },
            containerColor = p.cardBg,
        )
    }

    if (message.isNotEmpty()) {
        AlertDialog(
            onDismissRequest = { message = "" },
            title = { Text("导入") },
            text = { Text(message) },
            confirmButton = { TextButton(onClick = { message = "" }) { Text("知道了") } },
            containerColor = p.cardBg,
        )
    }
}

@Composable
private fun HistoryRowItem(vm: AppViewModel, row: HistoryRow) {
    val p = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().clickable { vm.openDetail(row.char) }
            .padding(vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        GlyphText(foldCompatChar(row.char), fontSize = 26.sp, color = p.textPrimary,
            modifier = Modifier.width(52.dp))
        Column(Modifier.weight(1f)) {
            Text(
                if (row.known) {
                    listOfNotNull(
                        row.pinyin.takeIf { it.isNotEmpty() },
                        row.radical.takeIf { it.isNotEmpty() }?.let { "${it}部" },
                        levelText(row.level),
                    ).joinToString(" · ")
                } else {
                    "不在当前字库范围"
                },
                fontSize = 13.sp, color = p.textSecondary,
            )
            Text(
                "查看 ${row.count} 次", fontSize = 12.sp, color = p.textSecondary,
                modifier = Modifier.padding(top = 3.dp),
            )
        }
        Text(formatClock(row.at), fontSize = 12.sp, color = p.textSecondary)
        Text(
            "删除", fontSize = 12.sp, color = p.vermilion,
            modifier = Modifier.padding(start = 12.dp).clickable { vm.removeHistory(row.char) },
        )
    }
}

@Composable
private fun ExportRow(title: String, desc: String, onClick: () -> Unit) {
    val p = LocalPalette.current
    Column(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 20.dp, vertical = 12.dp),
    ) {
        Text(title, fontSize = 16.sp, color = p.textPrimary)
        Text(desc, fontSize = 12.sp, color = p.textSecondary, modifier = Modifier.padding(top = 3.dp))
    }
}

private fun writeText(context: Context, uri: Uri, text: String, okMessage: String) {
    runCatching {
        context.contentResolver.openOutputStream(uri)?.use { it.write(text.toByteArray(Charsets.UTF_8)) }
    }.onSuccess {
        Toast.makeText(context, okMessage, Toast.LENGTH_SHORT).show()
    }.onFailure {
        Toast.makeText(context, "写入失败：${it.message}", Toast.LENGTH_SHORT).show()
    }
}
