package com.songwupei.zimiao.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songwupei.zimiao.AppViewModel
import com.songwupei.zimiao.data.CharMeta
import com.songwupei.zimiao.data.VariantChip
import com.songwupei.zimiao.data.VariantForm
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

data class StrokeSection(val stroke: Int, val chars: List<String>)

data class Facets(
    val radicalList: List<String> = emptyList(),
    val radicalCounts: Map<String, Int> = emptyMap(),
    val tghzCounts: Map<String, Int> = emptyMap(),
    val variantCounts: Map<String, Int> = emptyMap(),
    val strokeCounts: Map<Int, Int> = emptyMap(),
    val strokeChoices: List<Int> = emptyList(),
)

data class ListUi(
    val sections: List<StrokeSection> = emptyList(),
    val batchInfo: String = "",
    val batchMissing: List<String> = emptyList(),
    val chips: List<VariantChip> = emptyList(),
    val facets: Facets = Facets(),
    val total: Int = 0,
    val shown: Int = 0,
    val hasBatch: Boolean = false,
)

/** 预计算：按 笔画 → 部首 → 码点 排好序的全量字表 + 部首标签 */
private class SortedBase(
    val sorted: List<String> = emptyList(),
    val labels: Map<String, String> = emptyMap(),
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ListScreen(vm: AppViewModel, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    var keyword by remember { mutableStateOf("") }
    var filterRadical by remember { mutableStateOf("") }
    var filterTghz by remember { mutableStateOf("") }
    var filterVariant by remember { mutableStateOf("") }
    var sheetMode by remember { mutableStateOf("") }
    var jumpStroke by remember { mutableStateOf<Int?>(null) }
    var radicalKeyword by remember { mutableStateOf("") }
    var showSheet by remember { mutableStateOf(false) }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val listState = rememberLazyListState()

    val version = vm.dataVersion
    val ready = vm.ready
    val base by produceState(SortedBase(), version, ready) {
        value = if (!ready) SortedBase() else withContext(Dispatchers.Default) { buildBase(vm) }
    }
    val ui = remember(keyword, filterRadical, filterTghz, filterVariant, version, ready, base) {
        if (!ready) ListUi() else computeList(vm, base, keyword, filterRadical, filterTghz, filterVariant)
    }
    val batch = splitHanChars(keyword.trim()).size >= 2
    val hasFilter = keyword.trim().isNotEmpty() || filterRadical.isNotEmpty() ||
        filterTghz.isNotEmpty() || filterVariant.isNotEmpty()

    val titleCollapsed by remember {
        derivedStateOf {
            listState.firstVisibleItemIndex > 0 || listState.firstVisibleItemScrollOffset > 40
        }
    }

    Column(modifier.fillMaxSize().background(p.pageBg)) {
        Column(
            Modifier.fillMaxWidth().weight(1f).widthIn(max = 840.dp)
                .align(Alignment.CenterHorizontally),
        ) {
            AnimatedVisibility(visible = !titleCollapsed) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 14.dp).padding(top = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("字苗", fontSize = 28.sp, fontWeight = FontWeight.Bold, color = p.textPrimary)
                    Text(
                        "汉字笔顺学习", fontSize = 13.sp, color = p.textSecondary,
                        modifier = Modifier.padding(start = 8.dp, top = 8.dp),
                    )
                }
            }

            Box(
                Modifier.fillMaxWidth().padding(horizontal = 14.dp).padding(top = 10.dp)
                    .height(44.dp),
            ) {
                BasicTextField(
                    value = keyword,
                    onValueChange = {
                        keyword = it
                        if (splitHanChars(it.trim()).size >= 2) {
                            filterRadical = ""
                            filterTghz = ""
                            filterVariant = ""
                        }
                    },
                    singleLine = true,
                    textStyle = TextStyle(fontSize = 17.sp, color = p.textPrimary),
                    cursorBrush = SolidColor(p.ink),
                    modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                    decorationBox = { inner ->
                        Box {
                            if (keyword.isEmpty()) {
                                Text("查字 / 拼音 / 多个汉字（如 兔子）", fontSize = 17.sp, color = p.textSecondary)
                            }
                            inner()
                        }
                    },
                )
                Box(
                    Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(1.5.dp)
                        .background(p.hairline),
                )
            }

            if (!batch && ui.chips.size > 1) {
                VariantHint(ui.chips) { vm.openDetail(it) }
            }

            if (!batch) {
                LazyRow(
                    Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    item {
                        FilterChip("笔画 ▾", false) {
                            sheetMode = "stroke"; showSheet = true
                        }
                    }
                    item {
                        FilterChip(
                            if (filterRadical.isEmpty()) "部首 ▾" else "部首 ${base.labels[filterRadical] ?: filterRadical}",
                            filterRadical.isNotEmpty(),
                        ) { sheetMode = "radical"; radicalKeyword = ""; showSheet = true }
                    }
                    item {
                        FilterChip(
                            if (filterTghz.isEmpty()) "级别 ▾" else tghzShortName(filterTghz),
                            filterTghz.isNotEmpty(),
                        ) { sheetMode = "tghz"; showSheet = true }
                    }
                    item {
                        FilterChip(
                            if (filterVariant.isEmpty()) "字形 ▾" else variantName(filterVariant),
                            filterVariant.isNotEmpty(),
                        ) { sheetMode = "variant"; showSheet = true }
                    }
                }
            } else {
                Text(
                    ui.batchInfo,
                    fontSize = 12.sp,
                    color = p.textSecondary,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                )
                if (ui.batchMissing.isNotEmpty()) {
                    Text(
                        "未收录：${ui.batchMissing.joinToString(" ")}",
                        fontSize = 12.sp,
                        color = p.vermilion,
                        modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 6.dp),
                    )
                }
            }

            Box(Modifier.weight(1f).fillMaxWidth()) {
                when {
                    !vm.ready || (base.sorted.isEmpty() && vm.dict.visibleChars.isNotEmpty()) ->
                        CircularProgressIndicator(
                            Modifier.align(Alignment.Center), color = p.ink,
                        )
                    vm.loadError.isNotEmpty() -> Text(
                        vm.loadError, color = p.vermilion,
                        modifier = Modifier.align(Alignment.Center).padding(24.dp),
                    )
                    ui.sections.isEmpty() -> Text(
                        if (hasFilter) "没有找到字" else "字库为空",
                        fontSize = 15.sp, color = p.textSecondary,
                        modifier = Modifier.align(Alignment.Center),
                    )
                    else -> SectionList(
                        ui.sections, listState, vm, jumpStroke,
                        onJumpDone = { jumpStroke = null },
                    ) { vm.openDetail(it) }
                }
            }
        }

        ListBottomBar(
            countText = if (hasFilter || batch) "找到 ${ui.shown} 字" else "共 ${ui.total} 字",
            onHistory = vm::openHistory,
            onSettings = vm::openSettings,
            onAbout = vm::openAbout,
        )
    }

    if (showSheet) {
        ModalBottomSheet(
            onDismissRequest = { showSheet = false },
            sheetState = sheetState,
            containerColor = p.cardBg,
        ) {
            SheetContent(
                mode = sheetMode,
                facets = ui.facets,
                labels = base.labels,
                filterRadical = filterRadical,
                filterTghz = filterTghz,
                filterVariant = filterVariant,
                radicalKeyword = radicalKeyword,
                onRadicalKeyword = { radicalKeyword = it },
                onPickRadical = { filterRadical = it; showSheet = false },
                onPickTghz = { filterTghz = it; showSheet = false },
                onPickVariant = { filterVariant = it; showSheet = false },
                onPickStroke = { jumpStroke = it; showSheet = false },
            )
        }
    }
}

/* ================= 数据 ================= */

private fun buildBase(vm: AppViewModel): SortedBase {
    val dict = vm.dict
    // 可见字表只来自 dict 当前档。traditional 角色层（34,994）只做简繁映射，
    // 不在这里追加：49 个 supplement 是兼容汉字/Ext C，没拼音/笔画、字体也常没字形。
    val all = ArrayList<String>(dict.visibleChars.size)
    for (i in dict.visibleChars.indices) all.add(dict.visibleChars[i])

    class Entry(val ch: String, val stroke: Int, val main: String, val form: String, val cp: Int)

    val entries = ArrayList<Entry>(all.size)
    val formCounts = HashMap<String, HashMap<String, Int>>()
    for (ch in all) {
        val meta = metaFor(vm, ch)
        val main = radicalMainOf(meta)
        val form = meta?.radical ?: ""
        val stroke = strokeOf(vm, ch)
        entries.add(Entry(ch, stroke, main, form, ch.codePointAt(0)))
        if (main.isNotEmpty() && form.isNotEmpty()) {
            val forms = formCounts.getOrPut(main) { HashMap() }
            forms[form] = (forms[form] ?: 0) + 1
        }
    }

    val labels = HashMap<String, String>(formCounts.size * 2)
    for ((main, forms) in formCounts) {
        val best = forms.maxByOrNull { it.value }?.key ?: ""
        labels[main] = if (best.isNotEmpty() && best != main) "$main（$best）" else main
    }

    val mains = entries.map { it.main }.filter { it.isNotEmpty() }.distinct()
    val order = mains.sortedWith(
        compareBy<String> { strokeOf(vm, it) }.thenBy { it.codePointAt(0) }
    ).withIndex().associate { it.value to it.index }

    entries.sortWith(
        compareBy<Entry> { it.stroke }
            .thenBy { order[it.main] ?: 999 }
            .thenBy { it.cp }
    )
    return SortedBase(entries.map { it.ch }, labels)
}

private fun strokeOf(vm: AppViewModel, ch: String): Int {
    val n = vm.dict.getStrokeCount(ch)
    if (n > 0) return n
    return vm.variants.supplementOf(ch)?.strokeCount ?: 0
}

private fun computeList(
    vm: AppViewModel,
    base: SortedBase,
    keywordRaw: String,
    filterRadical: String,
    filterTghz: String,
    filterVariant: String,
): ListUi {
    val kw = keywordRaw.trim()
    val han = splitHanChars(kw)
    if (base.sorted.isEmpty()) return ListUi()

    if (han.size >= 2) {
        val seen = LinkedHashSet<String>()
        for (ch in han) seen.add(ch)
        val order = seen.take(100)
        val valid = ArrayList<String>()
        val missing = ArrayList<String>()
        val dict = vm.dict
        for (ch in order) {
            val meta = metaFor(vm, ch)
            if (dict.getCharTier(ch) > dict.tier) {
                missing.add(ch); continue
            }
            if (meta == null && !dict.hasStrokeData(ch)) {
                missing.add(ch); continue
            }
            valid.add(ch)
        }
        val parts = ArrayList<String>()
        parts.add("输入 ${han.size} 字")
        parts.add("找到 ${valid.size} 字")
        if (seen.size < han.size) parts.add("重复 ${han.size - seen.size} 字已合并")
        if (missing.isNotEmpty()) parts.add("未收录 ${missing.size} 字")
        if (seen.size > 100) parts.add("只取前 100 个")
        return ListUi(
            sections = listOf(StrokeSection(-1, valid)),
            batchInfo = parts.joinToString(" · "),
            batchMissing = missing,
            total = base.sorted.size,
            shown = valid.size,
            hasBatch = true,
        )
    }

    val byPinyin = isAsciiLetters(kw)
    val py = normalizeSearch(kw)
    val kwMatch = if (!byPinyin && han.size == 1) han[0] else kw
    val family: Set<String> = if (!byPinyin && kw.isNotEmpty() && han.size == 1) {
        if (vm.variants.hasNewData) vm.variants.familyOf(han[0], vm.region).toSet()
        else vm.variants.legacyFamily(han[0]).toSet()
    } else emptySet()

    val radicalCounter = HashMap<String, Int>()
    val tghzCounter = HashMap<String, Int>()
    val variantCounter = HashMap<String, Int>()
    val strokeCounter = HashMap<Int, Int>()

    val filtered = ArrayList<String>()
    for (ch in base.sorted) {
        val meta = metaFor(vm, ch)
        val main = radicalMainOf(meta)
        val level = vm.dict.getTghzLevel(ch).toString()
        val roles = variantRoles(vm, ch)
        val passRadical = filterRadical.isEmpty() || main == filterRadical
        val passTghz = filterTghz.isEmpty() || level == filterTghz
        val passVariant = filterVariant.isEmpty() || roles.contains(filterVariant)
        val passKeyword = matchesKeyword(vm, ch, kwMatch, py, byPinyin, family)

        if (passTghz && passVariant && passKeyword && main.isNotEmpty()) {
            radicalCounter[main] = (radicalCounter[main] ?: 0) + 1
        }
        if (passRadical && passVariant && passKeyword) {
            tghzCounter[level] = (tghzCounter[level] ?: 0) + 1
        }
        if (passRadical && passTghz && passKeyword) {
            for (role in roles) variantCounter[role] = (variantCounter[role] ?: 0) + 1
        }
        if (passRadical && passTghz && passVariant && passKeyword) {
            val s = strokeOf(vm, ch)
            strokeCounter[s] = (strokeCounter[s] ?: 0) + 1
        }
        if (passRadical && passTghz && passVariant && passKeyword) filtered.add(ch)
    }

    if (!byPinyin && han.size == 1 && filtered.size > 1) {
        val exact = filtered.filter { it == kw }
        if (exact.isNotEmpty()) {
            val rest = filtered.filter { it != kw }
            filtered.clear(); filtered.addAll(exact); filtered.addAll(rest)
        }
    }

    val sections = ArrayList<StrokeSection>()
    var currentStroke = Int.MIN_VALUE
    var bucket = ArrayList<String>()
    fun flush() {
        if (bucket.isNotEmpty()) {
            sections.add(StrokeSection(currentStroke, bucket))
            bucket = ArrayList()
        }
    }
    for (ch in filtered) {
        val s = strokeOf(vm, ch)
        if (s != currentStroke) { flush(); currentStroke = s }
        bucket.add(ch)
    }
    flush()

    val radicals = radicalCounter.keys.sortedWith(
        compareByDescending<String> { radicalCounter[it] ?: 0 }.thenBy { it.codePointAt(0) }
    )

    val chips = if (!byPinyin && kw.isNotEmpty() && han.size == 1) {
        if (vm.variants.hasNewData) {
            vm.variants.chips(han[0], vm.region)
        } else {
            val fam = vm.variants.legacyFamily(han[0])
            if (fam.size > 1) {
                val inputIsTrad = vm.variants.isTraditionalOnly(fam[0])
                fam.mapIndexed { idx, ch ->
                    VariantChip(ch, if (idx == 0) (if (inputIsTrad) "繁" else "简") else (if (inputIsTrad) "简" else "繁"))
                }
            } else emptyList()
        }
    } else emptyList()

    return ListUi(
        sections = sections,
        chips = chips,
        facets = Facets(
            radicals, radicalCounter, tghzCounter, variantCounter,
            strokeCounter, strokeCounter.keys.sorted(),
        ),
        total = base.sorted.size,
        shown = filtered.size,
    )
}

private fun matchesKeyword(
    vm: AppViewModel,
    ch: String,
    kw: String,
    py: String,
    byPinyin: Boolean,
    family: Set<String>,
): Boolean {
    if (kw.isEmpty()) return true
    if (byPinyin) {
        val meta = metaFor(vm, ch) ?: return false
        return meta.pinyinSearch.split(' ').any { it.isNotEmpty() && it.contains(py) }
    }
    if (family.isNotEmpty()) return family.contains(ch)
    return ch.contains(kw)
}

fun metaFor(vm: AppViewModel, ch: String): CharMeta? {
    vm.dict.getMeta(ch)?.let { return it }
    val sup = vm.variants.supplementOf(ch) ?: return null
    return CharMeta(
        pinyin = sup.pinyin,
        pinyinSearch = normalizeSearch(sup.pinyin),
        radical = sup.radical,
        radicalMain = sup.radical,
        radicalStandard = false,
    )
}

fun variantRoles(vm: AppViewModel, ch: String): List<String> {
    val out = ArrayList<String>(2)
    if (vm.variants.hasNewData) {
        val view = vm.variants.view(ch, vm.region)
        if (view != null) {
            if (ch != view.standard && hasForm(view.primary, ch)) out.add("trad")
            else if (ch != view.standard && hasForm(view.other, ch)) out.add("other")
            if (hasForm(view.cnVariants, ch)) out.add("variant")
            if (ch == view.standard) out.add("simp")
        }
        if (vm.variants.isTwVariant(ch)) out.add("tw")
        if (out.isEmpty()) out.add("simp")
    } else {
        out.add(if (vm.variants.isTraditionalOnly(ch)) "trad" else "simp")
    }
    return out
}

fun badgeText(vm: AppViewModel, ch: String): String {
    val roles = variantRoles(vm, ch)
    return when {
        roles.contains("trad") -> if (vm.region == "tw") "正" else "繁"
        roles.contains("other") -> if (vm.region == "tw") "陆" else "台"
        roles.contains("variant") -> "异"
        else -> ""
    }
}

private fun hasForm(forms: List<VariantForm>, ch: String): Boolean = forms.any { it.char == ch }

fun tghzName(key: String): String = when (key) {
    "1" -> "一级（常用）"
    "2" -> "二级（通用）"
    "3" -> "三级（较生僻）"
    else -> "未收入"
}

fun tghzShortName(key: String): String = when (key) {
    "1" -> "一级"
    "2" -> "二级"
    "3" -> "三级"
    else -> "未收入"
}

fun variantName(key: String): String = when (key) {
    "trad" -> "繁体字"
    "variant" -> "异体"
    "tw" -> "台湾异体"
    else -> "规范字"
}

/** 1 → 一，21 → 二十一 */
fun cnNumber(n: Int): String {
    if (n <= 0) return "$n"
    val digits = "零一二三四五六七八九"
    return when {
        n < 10 -> "${digits[n]}"
        n == 10 -> "十"
        n < 20 -> "十${digits[n - 10]}"
        n < 100 -> {
            val tens = n / 10
            val ones = n % 10
            if (ones == 0) "${digits[tens]}十" else "${digits[tens]}十${digits[ones]}"
        }
        else -> "$n"
    }
}

fun strokeSectionTitle(stroke: Int): String = if (stroke < 0) "批量查字" else "${cnNumber(stroke)}画"

/* ================= 列表 ================= */

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun SectionList(
    sections: List<StrokeSection>,
    state: androidx.compose.foundation.lazy.LazyListState,
    vm: AppViewModel,
    jumpStroke: Int?,
    onJumpDone: () -> Unit,
    onClick: (String) -> Unit,
) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val hPad = 12.dp
        val avail = (maxWidth - hPad * 2).coerceAtLeast(0.dp)
        val columns = ((avail.value / 56f).roundToInt()).coerceIn(4, 12)
        val cell = minOf(avail.value / columns, 68f).dp
        val font = (cell.value * 30f / 56f).coerceIn(20f, 34f).sp
        val gridWidth = cell * columns.toFloat()

        // 笔画定位：算出该段在 LazyColumn 里的 item 下标再滚过去
        androidx.compose.runtime.LaunchedEffect(jumpStroke, sections, columns) {
            val targetStroke = jumpStroke ?: return@LaunchedEffect
            var index = 0
            var target = -1
            for (sec in sections) {
                if (sec.stroke == targetStroke) { target = index; break }
                index += 1 + (sec.chars.size + columns - 1) / columns
            }
            if (target >= 0) state.animateScrollToItem(target)
            onJumpDone()
        }

        LazyColumn(
            state = state,
            modifier = Modifier.fillMaxSize(),
        ) {
            sections.forEach { section ->
                stickyHeader(key = "h-${section.stroke}") {
                    SectionHeader(strokeSectionTitle(section.stroke), section.chars.size)
                }
                val rows = section.chars.chunked(columns)
                items(rows.size, key = { i -> "${section.stroke}-$i" }) { idx ->
                    val row = rows[idx]
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
                        Row(Modifier.width(gridWidth)) {
                            for (ch in row) {
                                CharCell(ch, cell, font, vm, onClick)
                            }
                        }
                    }
                }
            }
            item { Spacer(Modifier.height(24.dp)) }
        }
    }
}

@Composable
private fun SectionHeader(title: String, count: Int) {
    val p = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().background(p.pageBg)
            .padding(horizontal = 16.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            title, fontSize = 13.sp, fontWeight = FontWeight.Medium,
            color = p.textPrimary,
        )
        Text(
            " · $count 字", fontSize = 11.sp, color = p.textSecondary,
            modifier = Modifier.padding(start = 2.dp),
        )
        Spacer(Modifier.weight(1f))
    }
}

@Composable
private fun CharCell(
    ch: String,
    cell: androidx.compose.ui.unit.Dp,
    font: androidx.compose.ui.unit.TextUnit,
    vm: AppViewModel,
    onClick: (String) -> Unit,
) {
    val p = LocalPalette.current
    Box(Modifier.size(cell).clickable { onClick(ch) }) {
        GlyphText(
            ch, fontSize = font, color = p.textPrimary,
            modifier = Modifier.align(Alignment.Center),
        )
        val badge = badgeText(vm, ch)
        if (badge.isNotEmpty()) {
            Text(
                badge, fontSize = 9.sp, color = p.vermilion,
                modifier = Modifier.align(Alignment.TopEnd).padding(top = 3.dp, end = 5.dp),
            )
        }
    }
}

@Composable
private fun ListBottomBar(
    countText: String,
    onHistory: () -> Unit,
    onSettings: () -> Unit,
    onAbout: () -> Unit,
) {
    val p = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().background(p.cardBg)
            .border(width = 0.5.dp, color = p.hairline)
            .padding(horizontal = 16.dp, vertical = 8.dp).padding(bottom = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(countText, fontSize = 12.sp, color = p.textSecondary, modifier = Modifier.weight(1f))
        BottomAction("记录", onHistory)
        BottomAction("设置", onSettings)
        BottomAction("关于", onAbout)
    }
}

@Composable
private fun BottomAction(label: String, onClick: () -> Unit) {
    val p = LocalPalette.current
    Text(
        label, fontSize = 14.sp, color = p.textPrimary,
        modifier = Modifier.clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 6.dp),
    )
}

/* ================= 筛选面板 ================= */

@Composable
private fun SheetContent(
    mode: String,
    facets: Facets,
    labels: Map<String, String>,
    filterRadical: String,
    filterTghz: String,
    filterVariant: String,
    radicalKeyword: String,
    onRadicalKeyword: (String) -> Unit,
    onPickRadical: (String) -> Unit,
    onPickTghz: (String) -> Unit,
    onPickVariant: (String) -> Unit,
    onPickStroke: (Int) -> Unit,
) {
    val p = LocalPalette.current
    Column(Modifier.fillMaxWidth().padding(bottom = 24.dp)) {
        Text(
            when (mode) {
                "stroke" -> "按笔画定位"
                "radical" -> "按部首"
                "tghz" -> "按规范级别"
                else -> "按字形"
            },
            fontSize = 17.sp, fontWeight = FontWeight.Medium, color = p.textPrimary,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp),
        )
        if (mode == "radical") {
            BasicTextField(
                value = radicalKeyword,
                onValueChange = onRadicalKeyword,
                singleLine = true,
                textStyle = TextStyle(fontSize = 15.sp, color = p.textPrimary),
                modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 6.dp)
                    .background(p.pageBg, RoundedCornerShape(8.dp)).padding(10.dp),
                decorationBox = { inner ->
                    Box {
                        if (radicalKeyword.isEmpty()) {
                            Text("找部首（如 水、氵、手）", fontSize = 15.sp, color = p.textSecondary)
                        }
                        inner()
                    }
                },
            )
        }
        val filteredRadicals = facets.radicalList.filter {
            radicalKeyword.isEmpty() || it.contains(radicalKeyword) ||
                (labels[it] ?: "").contains(radicalKeyword)
        }
        LazyColumn(Modifier.fillMaxWidth().height(420.dp)) {
            when (mode) {
                "stroke" -> items(facets.strokeChoices) { n ->
                    SheetRow(
                        title = "${cnNumber(n)}画",
                        count = facets.strokeCounts[n] ?: 0,
                        selected = false,
                    ) { onPickStroke(n) }
                }
                "radical" -> items(filteredRadicals) { main ->
                    SheetRow(
                        title = labels[main] ?: main,
                        count = facets.radicalCounts[main] ?: 0,
                        selected = filterRadical == main,
                    ) { onPickRadical(main) }
                }
                "tghz" -> {
                    item { SheetRow("不限", 0, filterTghz.isEmpty()) { onPickTghz("") } }
                    items(listOf("1", "2", "3", "0")) { key ->
                        SheetRow(tghzName(key), facets.tghzCounts[key] ?: 0, filterTghz == key) { onPickTghz(key) }
                    }
                }
                else -> {
                    item { SheetRow("不限", 0, filterVariant.isEmpty()) { onPickVariant("") } }
                    items(listOf("simp", "trad", "variant", "tw")) { key ->
                        SheetRow(variantName(key), facets.variantCounts[key] ?: 0, filterVariant == key) { onPickVariant(key) }
                    }
                }
            }
        }
    }
}

@Composable
private fun SheetRow(title: String, count: Int, selected: Boolean, onClick: () -> Unit) {
    val p = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick)
            .padding(horizontal = 20.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            title, fontSize = 15.sp,
            color = if (selected) p.vermilion else p.textPrimary,
            modifier = Modifier.weight(1f),
        )
        if (count > 0) Text("$count", fontSize = 12.sp, color = p.textSecondary)
        if (selected) Text(" ✓", fontSize = 15.sp, color = p.vermilion)
    }
}

/* ================= 简繁提示 ================= */

@Composable
private fun VariantHint(chips: List<VariantChip>, onClick: (String) -> Unit) {
    val p = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("简繁", fontSize = 11.sp, color = p.textSecondary, modifier = Modifier.padding(end = 6.dp))
        chips.forEachIndexed { idx, chip ->
            if (idx == 1) Text("⇄", fontSize = 12.sp, color = p.textSecondary, modifier = Modifier.padding(end = 6.dp))
            Row(
                Modifier.padding(end = 6.dp)
                    .border(1.dp, if (idx == 0) p.hairline else p.vermilion, RoundedCornerShape(6.dp))
                    .background(p.cardBg, RoundedCornerShape(6.dp))
                    .clickable(enabled = idx != 0) { onClick(chip.char) }
                    .padding(horizontal = 7.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(chip.label, fontSize = 9.sp, color = if (idx == 0) p.textSecondary else p.vermilion)
                GlyphText(
                    chip.char, fontSize = 18.sp,
                    color = if (idx == 0) p.textPrimary else p.vermilion,
                    modifier = Modifier.padding(start = 3.dp),
                )
            }
        }
    }
}

@Composable
private fun FilterChip(label: String, active: Boolean, onClick: () -> Unit) {
    val p = LocalPalette.current
    Text(
        label, fontSize = 13.sp,
        color = if (active) p.onInk else p.textPrimary,
        modifier = Modifier.background(if (active) p.ink else p.cardBg, RoundedCornerShape(8.dp))
            .border(1.dp, if (active) p.ink else p.hairline, RoundedCornerShape(8.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp),
    )
}
