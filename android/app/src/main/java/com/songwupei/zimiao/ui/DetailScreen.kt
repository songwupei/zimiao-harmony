package com.songwupei.zimiao.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songwupei.zimiao.AppViewModel
import com.songwupei.zimiao.data.CharMeta
import com.songwupei.zimiao.data.CharStrokeData
import com.songwupei.zimiao.data.PoemLine
import com.songwupei.zimiao.data.SettingsRepository
import com.songwupei.zimiao.data.VariantChip
import kotlin.math.min

@Composable
fun DetailScreen(vm: AppViewModel, char: String, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    var loaded by remember(char) { mutableStateOf(false) }
    var failed by remember(char) { mutableStateOf(false) }
    var data by remember(char) { mutableStateOf<CharStrokeData?>(null) }
    var pinyin by remember(char) { mutableStateOf("") }
    var radical by remember(char) { mutableStateOf("") }
    var radicalMain by remember(char) { mutableStateOf("") }
    var strokeCount by remember(char) { mutableIntStateOf(0) }
    var tghz by remember(char) { mutableIntStateOf(0) }
    var noStrokes by remember(char) { mutableStateOf(false) }
    var glyphRisk by remember(char) { mutableStateOf(false) }

    var drawn by remember(char) { mutableIntStateOf(0) }
    var current by remember(char) { mutableIntStateOf(0) }
    var stopToken by remember(char) { mutableIntStateOf(0) }
    var playToken by remember(char) { mutableIntStateOf(0) }
    var playing by remember(char) { mutableStateOf(false) }
    var speed by remember(char) { mutableStateOf(vm.speed) }
    var tab by remember(char) { mutableIntStateOf(0) }

    var gloss by remember(char) { mutableStateOf("") }
    var words by remember(char) { mutableStateOf<List<String>>(emptyList()) }
    var poems by remember(char) { mutableStateOf<List<PoemLine>>(emptyList()) }
    var chips by remember(char) { mutableStateOf<List<VariantChip>>(emptyList()) }
    var twOnlyNoStandard by remember(char) { mutableStateOf(false) }
    var variantSummary by remember(char) { mutableStateOf("") }
    var variantNote by remember(char) { mutableStateOf("") }
    var tradOnly by remember(char) { mutableStateOf(false) }
    var traditionalOf by remember(char) { mutableStateOf("") }
    var tradForms by remember(char) { mutableStateOf<List<String>>(emptyList()) }

    LaunchedEffect(char, vm.ready) {
        if (!vm.ready) return@LaunchedEffect
        loaded = false
        failed = false
        val dict = vm.dict
        val meta: CharMeta? = dict.getMeta(char)
        val supplement = vm.variants.supplementOf(char)
        if (meta == null && !dict.hasStrokeData(char) && supplement == null) {
            failed = true
            return@LaunchedEffect
        }
        if (meta != null) {
            pinyin = meta.pinyin
            radical = meta.radical
            radicalMain = meta.radicalMain
        } else if (supplement != null) {
            pinyin = supplement.pinyin
            radical = supplement.radical
            radicalMain = supplement.radical
            glyphRisk = true
        }
        strokeCount = dict.getStrokeCount(char).let { if (it == 0) supplement?.strokeCount ?: 0 else it }
        tghz = dict.getTghzLevel(char)
        glyphRisk = glyphRisk || dict.mayLackGlyph(char)
        if (!dict.hasStrokeData(char)) {
            noStrokes = true
            loaded = true
        } else {
            data = dict.loadChar(char)
            if (data == null) {
                failed = true
                return@LaunchedEffect
            }
            noStrokes = false
            loaded = true
        }
        vm.recordView(char)
        val lex = vm.lexicon.get(char)
        if (lex != null) {
            gloss = lex.gloss
            words = lex.words
        }
        poems = vm.poems.get(char)
        val region = vm.region
        chips = vm.variants.chips(char, region)
        val view = vm.variants.view(char, region)
        val item = vm.variants.traditionalOf(char)
        if (item != null) {
            // 只有“这个字形本身不是规范字、又只属于台湾标准”时才提示；
            // 尸 这类规范字不再误报“无大陆规范字”。
            twOnlyNoStandard = item.simplifiedCn.isEmpty() && item.twRoles.isNotEmpty() &&
                (view == null || char != view.standard)
        }
        if (view == null) {
            variantSummary = if (twOnlyNoStandard) "台湾标准字，无大陆规范字" else ""
            variantNote = ""
        } else {
            val trad = view.cnTrad.map { it.char }
            val tw = view.twStandard.map { it.char }
                .sortedBy { if (it == view.standard) 0 else 1 }
            variantSummary = buildString {
                append("大陆：").append(view.standard)
                if (trad.isNotEmpty()) append("（繁体 ").append(trad.joinToString("、")).append("）")
                append("｜台湾：").append(if (tw.isEmpty()) "—" else tw.joinToString("、"))
            }
            val noteText = when (view.conflict) {
                "glyph_diff" -> "两岸写法略有不同。"
                "classification_diff" -> {
                    val overlap = view.cnVariants.map { it.char }.filter { it in tw }
                    if (overlap.isNotEmpty()) "${overlap.joinToString("、")} 在大陆算异体，在台湾算标准字。"
                    else "两岸对字形的分类不同。"
                }
                "trad_variant_diff" -> "两岸对繁体/异体的归类不同。"
                "partial" -> "两岸只是部分对应。"
                "tw_only" -> "这是台湾标准字，大陆规范字表里没有对应字。"
                "cn_only" -> "这是大陆规范字，台湾没有对应标准字。"
                else -> ""
            }
            variantNote = if (view.twShared) {
                if (noteText.isEmpty()) "两岸通用。" else "$noteText 两岸通用。"
            } else noteText
        }
        tradOnly = vm.variants.isTraditionalOnly(char)
        if (tradOnly) traditionalOf = vm.variants.legacySimplifiedForm(char)
        else tradForms = vm.variants.legacyFamily(char).drop(1)
    }

    fun play() {
        if (data == null) return
        playing = true
        drawn = 0
        current = 0
        // 只递增 playToken：playToken 变化本身就会取消旧动画。
        // 再动 stopToken 会让停止副作用在开播后把 animIndex 清成 -1。
        playToken++
    }

    fun reset() {
        playing = false
        drawn = 0
        current = 0
        stopToken++
    }

    fun prev() {
        if (playing || drawn == 0) return
        stopToken++
        drawn--
    }

    fun next() {
        if (playing || drawn >= data?.strokes?.size.orZero()) return
        stopToken++
        drawn++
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
            Text(char, fontSize = 22.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
            Text(
                if (pinyin.isNotEmpty()) pinyin else "",
                fontSize = 12.sp, color = p.textSecondary,
                modifier = Modifier.padding(start = 10.dp),
            )
            Spacer(Modifier.weight(1f))
            if (data != null) {
                Text(
                    "练习", fontSize = 14.sp, color = p.vermilion,
                    modifier = Modifier.clickable { vm.openPractice(char) }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
            if (vm.dict.canTrace(char)) {
                Text(
                    "描红", fontSize = 14.sp, color = p.textPrimary,
                    modifier = Modifier.clickable { vm.openTrace(char) }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
        }

        when {
            failed -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("这个字暂时没有笔画数据", fontSize = 16.sp, color = p.textSecondary)
            }
            !loaded -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = p.ink)
            }
            else -> {
                val hasExtras = gloss.isNotEmpty() || poems.isNotEmpty()
                BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                    val twoPane = maxWidth >= 840.dp && maxHeight >= 500.dp
                    if (twoPane) {
                        Row(Modifier.fillMaxSize().padding(horizontal = 20.dp)) {
                            BoardSection(
                                modifier = Modifier.weight(1f),
                                char = char, data = data, noStrokes = noStrokes,
                                pinyin = pinyin, radical = radical, radicalMain = radicalMain,
                                strokeCount = strokeCount, tghz = tghz, glyphRisk = glyphRisk,
                                drawn = drawn, current = current, stopToken = stopToken,
                                playToken = playToken, speed = speed,
                                onStart = { current = it },
                                onDone = { drawn = it + 1 },
                                onFinished = { playing = false },
                            )
                            Column(
                                Modifier.width(320.dp).fillMaxSize()
                                    .verticalScroll(rememberScrollState())
                                    .padding(start = 16.dp),
                            ) {
                                Controls(
                                    total = data?.strokes?.size ?: 0, drawn = drawn, playing = playing,
                                    speed = speed, onPrev = ::prev, onNext = ::next,
                                    onPlay = ::play, onReset = ::reset,
                                    onSpeed = { speed = it; vm.updateSpeed(it) },
                                )
                                PracticeButton(onClick = { vm.openPractice(char) })
                                if (hasExtras) Meaning(vm, char, gloss, words, poems, chips, variantSummary, variantNote)
                            }
                        }
                    } else {
                        Column(Modifier.fillMaxSize()) {
                            if (hasExtras) {
                                TabBar(tab, onSelect = { nextTab ->
                                    if (tab != nextTab && playing) {
                                        playing = false
                                        stopToken++
                                    }
                                    tab = nextTab
                                })
                            }
                            if (hasExtras && tab == 1) {
                                Column(
                                    Modifier.fillMaxSize().verticalScroll(rememberScrollState())
                                        .padding(horizontal = 20.dp),
                                ) {
                                    Meaning(vm, char, gloss, words, poems, chips, variantSummary, variantNote)
                                }
                            } else {
                                BoardSection(
                                    modifier = Modifier.weight(1f),
                                    char = char, data = data, noStrokes = noStrokes,
                                    pinyin = pinyin, radical = radical, radicalMain = radicalMain,
                                    strokeCount = strokeCount, tghz = tghz, glyphRisk = glyphRisk,
                                    drawn = drawn, current = current, stopToken = stopToken,
                                    playToken = playToken, speed = speed,
                                    onStart = { current = it },
                                    onDone = { drawn = it + 1 },
                                    onFinished = { playing = false },
                                )
                                Column(Modifier.padding(horizontal = 20.dp)) {
                                    Controls(
                                        total = data?.strokes?.size ?: 0, drawn = drawn, playing = playing,
                                        speed = speed, onPrev = ::prev, onNext = ::next,
                                        onPlay = ::play, onReset = ::reset,
                                        onSpeed = { speed = it; vm.updateSpeed(it) },
                                    )
                                    PracticeButton(onClick = { vm.openPractice(char) })
                                    if (noStrokes) {
                                        Text(
                                            "共 $strokeCount 画，暂无分笔笔顺；可以点右上角「描红」照着写。",
                                            fontSize = 13.sp, color = p.textSecondary,
                                            modifier = Modifier.padding(bottom = 12.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun Int?.orZero(): Int = this ?: 0

@Composable
private fun BoardSection(
    modifier: Modifier,
    char: String,
    data: CharStrokeData?,
    noStrokes: Boolean,
    pinyin: String,
    radical: String,
    radicalMain: String,
    strokeCount: Int,
    tghz: Int,
    glyphRisk: Boolean,
    drawn: Int,
    current: Int,
    stopToken: Int,
    playToken: Int,
    speed: Float,
    onStart: (Int) -> Unit,
    onDone: (Int) -> Unit,
    onFinished: () -> Unit,
) {
    val p = LocalPalette.current
    Column(modifier.fillMaxSize()) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (pinyin.isNotEmpty()) {
                    Text(pinyin, fontSize = 13.sp, color = p.textSecondary)
                }
                if (radical.isNotEmpty()) {
                    Text(
                        "· ${radicalLabelText(radical, radicalMain)}",
                        fontSize = 13.sp, color = p.textSecondary,
                        modifier = Modifier.padding(start = 6.dp),
                    )
                }
                if (strokeCount > 0) {
                    Text(
                        "· ${strokeCount} 画", fontSize = 13.sp, color = p.textSecondary,
                        modifier = Modifier.padding(start = 6.dp),
                    )
                }
            }
            Text(
                when {
                    tghz == 1 -> "一级字（常用）"
                    tghz == 2 -> "二级字（通用）"
                    tghz == 3 -> "三级字（较生僻）"
                    else -> "未收入《通用规范汉字表》"
                },
                fontSize = 12.sp, color = p.textSecondary,
                modifier = Modifier.padding(top = 3.dp),
            )
            if (glyphRisk) {
                Text(
                    "系统字体可能没有这个字的字形，格子里可能显示成方框。",
                    fontSize = 12.sp, color = p.vermilion,
                    modifier = Modifier.padding(top = 4.dp),
                )
            }
        }
        BoxWithConstraints(Modifier.fillMaxWidth().weight(1f)) {
            val side = min(min(maxWidth.value, maxHeight.value) * 0.94f, 520f).coerceAtLeast(140f).dp
            Box(Modifier.size(side).align(Alignment.Center)) {
                TianZiGe()
                if (data != null) {
                    StrokeCanvas(
                        data = data, drawn = drawn, playToken = playToken,
                        stopToken = stopToken, speed = speed,
                        onStrokeStart = onStart, onStrokeDone = onDone,
                        onPlayFinished = onFinished,
                    )
                } else if (noStrokes) {
                    Text(
                        char,
                        fontSize = (side.value * 0.72f).sp,
                        color = p.guideFaint,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.align(Alignment.Center),
                    )
                }
            }
        }
    }
}

private fun radicalLabelText(radical: String, main: String): String =
    if (main.isNotEmpty() && main != radical) "$radical（$main）" else radical

@Composable
private fun TabBar(tab: Int, onSelect: (Int) -> Unit) {
    val p = LocalPalette.current
    Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp)) {
        listOf("笔顺", "字义").forEachIndexed { idx, label ->
            Text(
                label, fontSize = 15.sp,
                fontWeight = if (tab == idx) FontWeight.Medium else FontWeight.Normal,
                color = if (tab == idx) p.textPrimary else p.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.weight(1f).clickable { onSelect(idx) }
                    .padding(vertical = 8.dp),
            )
        }
    }
    Box(Modifier.fillMaxWidth().padding(horizontal = 20.dp).height(1.dp).background(p.hairline))
}

@Composable
private fun Controls(
    total: Int,
    drawn: Int,
    playing: Boolean,
    speed: Float,
    onPrev: () -> Unit,
    onNext: () -> Unit,
    onPlay: () -> Unit,
    onReset: () -> Unit,
    onSpeed: (Float) -> Unit,
) {
    val p = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().padding(vertical = 6.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        ActionText("上一笔", enabled = !playing && drawn > 0, onClick = onPrev)
        ActionText(if (playing) "播放中" else "播放", enabled = total > 0, onClick = onPlay)
        ActionText("下一笔", enabled = !playing && drawn < total, onClick = onNext)
        ActionText("重置", enabled = drawn > 0 || playing, onClick = onReset)
    }
    Text(
        if (total > 0) "第 ${min(drawn + if (playing) 1 else 0, total).coerceAtLeast(if (drawn > 0) drawn else 1)} / $total 笔"
        else "共 0 笔",
        fontSize = 12.sp, color = p.textSecondary,
        textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth(),
    )
    Row(
        Modifier.fillMaxWidth().padding(top = 10.dp, bottom = 10.dp)
            .background(p.cardBg, RoundedCornerShape(10.dp))
            .border(1.dp, p.hairline, RoundedCornerShape(10.dp)).padding(3.dp),
    ) {
        SettingsRepository.SPEED_LEVELS.forEach { level ->
            val selected = kotlin.math.abs(speed - level) < 0.001f
            Box(
                Modifier.weight(1f).height(30.dp)
                    .background(if (selected) p.ink else androidx.compose.ui.graphics.Color.Transparent, RoundedCornerShape(8.dp))
                    .clickable { onSpeed(level) },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    "${level}×", fontSize = 13.sp,
                    color = if (selected) p.onInk else p.textSecondary,
                )
            }
        }
    }
}

/** 底部主入口：和鸿蒙一致，练习按钮常驻在笔顺控制下方 */
@Composable
private fun PracticeButton(onClick: () -> Unit) {
    val p = LocalPalette.current
    Box(
        Modifier.fillMaxWidth()
            .padding(top = 4.dp, bottom = 12.dp)
            .border(1.5.dp, p.ink, RoundedCornerShape(10.dp))
            .clickable(onClick = onClick)
            .padding(vertical = 13.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text("开始练习", fontSize = 16.sp, color = p.ink)
    }
}

@Composable
private fun ActionText(label: String, enabled: Boolean, onClick: () -> Unit) {
    val p = LocalPalette.current
    Text(
        label, fontSize = 14.sp,
        color = if (enabled) p.textPrimary else p.textSecondary.copy(alpha = 0.45f),
        modifier = Modifier.clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Meaning(
    vm: AppViewModel,
    char: String,
    gloss: String,
    words: List<String>,
    poems: List<PoemLine>,
    chips: List<VariantChip>,
    variantSummary: String,
    variantNote: String,
) {
    val p = LocalPalette.current
    Column(Modifier.fillMaxWidth().widthIn(max = 720.dp).padding(bottom = 24.dp)) {
        if (chips.size > 1 || variantSummary.isNotEmpty() || variantNote.isNotEmpty()) {
            val regionName = if (vm.region == "tw") "台湾" else "大陆"
            Section("字形 · $regionName")
            ZCard {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    chips.forEach { chip ->
                        Row(
                            Modifier.border(1.dp, p.hairline, RoundedCornerShape(8.dp))
                                .clickable(enabled = chip.char != char) { vm.openDetail(chip.char) }
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(chip.label, fontSize = 10.sp, color = p.vermilion)
                            Text(
                                chip.char, fontSize = 20.sp, color = p.textPrimary,
                                modifier = Modifier.padding(start = 5.dp),
                            )
                        }
                    }
                }
                if (variantSummary.isNotEmpty()) {
                    Text(
                        variantSummary, fontSize = 13.sp, color = p.textPrimary,
                        lineHeight = 20.sp, modifier = Modifier.padding(top = 8.dp),
                    )
                }
                if (variantNote.isNotEmpty()) {
                    Text(
                        variantNote, fontSize = 12.sp, color = p.textSecondary,
                        lineHeight = 18.sp, modifier = Modifier.padding(top = 4.dp),
                    )
                }
            }
        }
        if (gloss.isNotEmpty()) {
            Section("意思")
            ZCard { Text(gloss, fontSize = 15.sp, color = p.textPrimary, lineHeight = 24.sp) }
        }
        if (words.isNotEmpty()) {
            Section("组词")
            ZCard {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    words.forEach { word ->
                        Text(
                            word, fontSize = 14.sp, color = p.textPrimary,
                            modifier = Modifier.background(p.pageBg, RoundedCornerShape(6.dp))
                                .border(1.dp, p.hairline, RoundedCornerShape(6.dp))
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                        )
                    }
                }
            }
        }
        if (poems.isNotEmpty()) {
            Section("名句")
            ZCard {
                poems.forEachIndexed { idx, poem ->
                    if (idx > 0) Spacer(Modifier.height(12.dp))
                    Text(poem.text, fontSize = 15.sp, color = p.textPrimary, lineHeight = 24.sp)
                    Text(
                        "—— ${poem.dynasty}·${poem.author}《${poem.title}》",
                        fontSize = 12.sp, color = p.textSecondary,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun Section(title: String) {
    val p = LocalPalette.current
    Text(
        title, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = p.textPrimary,
        modifier = Modifier.padding(top = 16.dp, bottom = 8.dp),
    )
}

@Composable
private fun ZCard(content: @Composable () -> Unit) {
    val p = LocalPalette.current
    Column(
        Modifier.fillMaxWidth().background(p.cardBg, RoundedCornerShape(12.dp))
            .border(1.dp, p.hairline, RoundedCornerShape(12.dp))
            .padding(14.dp),
    ) { content() }
}

