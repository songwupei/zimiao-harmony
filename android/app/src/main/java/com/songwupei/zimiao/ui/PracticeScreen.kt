package com.songwupei.zimiao.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.songwupei.zimiao.AppViewModel
import com.songwupei.zimiao.data.CharStrokeData
import com.songwupei.zimiao.data.GLYPH_SIZE
import com.songwupei.zimiao.domain.AnimTiming
import com.songwupei.zimiao.domain.GPt
import com.songwupei.zimiao.domain.PolylineLength
import com.songwupei.zimiao.domain.StrokeScorer
import com.songwupei.zimiao.domain.buildPath
import com.songwupei.zimiao.domain.prefixUpTo
import com.songwupei.zimiao.domain.toGlyph
import com.songwupei.zimiao.domain.toScreen
import com.songwupei.zimiao.domain.tracePath
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

private const val PRACTICE_INK_WIDTH = 34f

@Composable
fun PracticeScreen(vm: AppViewModel, char: String, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    var loaded by remember(char) { mutableStateOf(false) }
    var failed by remember(char) { mutableStateOf(false) }
    var data by remember(char) { mutableStateOf<CharStrokeData?>(null) }
    var medians by remember(char) { mutableStateOf<List<List<GPt>>>(emptyList()) }

    var progress by remember(char) { mutableIntStateOf(0) }
    var doneTraces by remember(char) { mutableStateOf<List<List<GPt>>>(emptyList()) }
    var pending by remember(char) { mutableStateOf<List<List<GPt>>>(emptyList()) }
    var current by remember(char) { mutableStateOf<List<GPt>>(emptyList()) }
    var finished by remember(char) { mutableStateOf(false) }
    var hint by remember(char) { mutableStateOf("可以整字一起提交，也可以一笔一提交") }
    var praise by remember(char) { mutableStateOf(false) }
    var demoRunning by remember(char) { mutableStateOf(false) }
    var demoPoint by remember(char) { mutableStateOf<GPt?>(null) }
    var demoTick by remember(char) { mutableIntStateOf(0) }
    var speed by remember(char) { mutableStateOf(vm.speed) }
    val scope = rememberCoroutineScope()
    var demoJob by remember(char) { mutableStateOf<Job?>(null) }

    LaunchedEffect(char, vm.ready) {
        if (!vm.ready) return@LaunchedEffect
        val d = vm.dict.loadChar(char)
        if (d == null) {
            failed = true
            return@LaunchedEffect
        }
        data = d
        medians = d.medians.map { m -> m.map { GPt(it[0].toFloat(), it[1].toFloat()) } }
        loaded = true
    }

    fun cancelStroke() {
        current = emptyList()
    }

    fun startDemo(index: Int) {
        demoJob?.cancel()
        if (index < 0 || index >= medians.size || finished) return
        demoRunning = true
        demoJob = scope.launch {
            val median = medians[index]
            val len = PolylineLength(median)
            val base = max(600f, min(1500f, len * 1.8f))
            val duration = max(200f, min(2400f, base / max(0.25f, speed))).toLong()
            demoTick++
            var elapsed = 0L
            var last = System.currentTimeMillis()
            while (elapsed < duration) {
                delay(16)
                val now = System.currentTimeMillis()
                elapsed += now - last
                last = now
                val t = (elapsed.toFloat() / duration).coerceIn(0f, 1f)
                val pts = prefixUpTo(median, t)
                demoPoint = pts.lastOrNull()
            }
            demoPoint = null
            demoRunning = false
        }
    }

    fun stopDemo() {
        demoJob?.cancel()
        demoJob = null
        demoRunning = false
        demoPoint = null
    }

    fun endStroke(points: List<GPt>) {
        val target = progress + pending.size
        val minPts = if (target < medians.size && StrokeScorer.isDot(medians[target])) 1 else 2
        if (points.size >= minPts) {
            pending = pending + listOf(points)
        }
        current = emptyList()
    }

    fun submit() {
        stopDemo()
        if (pending.isEmpty()) {
            hint = "先在田字格里写一笔"
            praise = false
            return
        }
        if (data == null) return
        var accepted = 0
        var failAt = -1
        var failHint = ""
        for (i in pending.indices) {
            val target = progress + i
            if (target >= medians.size) break
            val minPts = if (StrokeScorer.isDot(medians[target])) 1 else 3
            if (pending[i].size < minPts) {
                failAt = target
                failHint = "这一笔太短了，重新写一下"
                break
            }
            val r = StrokeScorer.evaluate(pending[i], medians[target])
            if (!r.pass) {
                failAt = target
                failHint = r.hint
                break
            }
            accepted++
        }
        if (accepted == 0) {
            hint = "第 ${failAt + 1} 笔：$failHint。点「回退」清掉重写"
            praise = false
            scope.launch {
                delay(350)
                startDemo(failAt)
            }
            return
        }
        val settled = pending.take(accepted)
        doneTraces = doneTraces + settled
        progress += accepted
        pending = pending.drop(accepted)
        if (progress >= medians.size) {
            finished = true
            pending = emptyList()
            hint = "「$char」写完了！"
            praise = true
        } else if (pending.isNotEmpty()) {
            hint = "前 $progress 笔对了，第 ${failAt + 1} 笔：$failHint。点「回退」重写"
            praise = false
            scope.launch {
                delay(300)
                startDemo(progress)
            }
        } else {
            hint = "对了，继续写第 ${progress + 1} 笔"
            praise = true
        }
    }

    fun back() {
        stopDemo()
        current = emptyList()
        praise = false
        if (pending.isNotEmpty()) {
            pending = emptyList()
            hint = "清掉了还没提交的笔迹"
        } else if (progress > 0) {
            progress -= 1
            doneTraces = if (doneTraces.isNotEmpty()) doneTraces.dropLast(1) else doneTraces
            finished = false
            hint = "退回第 ${progress + 1} 笔，重写这一笔"
        } else {
            hint = ""
        }
    }

    fun again() {
        stopDemo()
        progress = 0
        doneTraces = emptyList()
        pending = emptyList()
        current = emptyList()
        finished = false
        hint = ""
        praise = false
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
            Text("写「$char」", fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
        }

        when {
            failed -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("这个字暂时没有笔画数据", fontSize = 16.sp, color = p.textSecondary)
            }
            !loaded -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = p.ink)
            }
            else -> {
                BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 8.dp)) {
                    val sideDp = min(min(maxWidth.value, maxHeight.value) * 0.94f, 520f)
                        .coerceAtLeast(140f).dp
                    val density = LocalDensity.current
                    val sidePx = with(density) { sideDp.toPx() }
                    val paths = remember(data, sidePx) {
                        buildPath(data?.strokes ?: emptyList(), sidePx)
                    }
                    Column(Modifier.fillMaxSize()) {
                        Text(
                            if (finished) "完成 ${medians.size} / ${medians.size} 笔"
                            else if (pending.isNotEmpty()) "已写 ${progress + pending.size} / ${medians.size} 笔"
                            else "第 ${progress + 1} / ${medians.size} 笔",
                            fontSize = 15.sp, color = p.textSecondary,
                            textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth(),
                        )
                        Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                            Box(
                                Modifier.size(sideDp)
                                    .pointerInput(sidePx, finished) {
                                        awaitEachGesture {
                                            val down = awaitFirstDown(requireUnconsumed = false)
                                            down.consume()
                                            stopDemo()
                                            val points = mutableListOf(
                                                toGlyph(down.position.x, down.position.y, sidePx)
                                            )
                                            current = points.toList()
                                            hint = ""
                                            praise = false
                                            var cancelled = false
                                            while (true) {
                                                val event = awaitPointerEvent()
                                                if (event.changes.size > 1) {
                                                    cancelled = true
                                                    break
                                                }
                                                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                                                if (change.pressed) {
                                                    change.consume()
                                                    val g = toGlyph(change.position.x, change.position.y, sidePx)
                                                    val last = points.last()
                                                    if (hypot(g.x - last.x, g.y - last.y) >= 2f) {
                                                        points.add(g)
                                                        current = points.toList()
                                                    }
                                                } else {
                                                    change.consume()
                                                    break
                                                }
                                            }
                                            if (cancelled) {
                                                current = emptyList()
                                                hint = "用一根手指写，一次写一笔"
                                                praise = false
                                            } else {
                                                endStroke(points)
                                            }
                                        }
                                    },
                            ) {
                                TianZiGe()
                                Canvas(Modifier.fillMaxSize()) {
                                    if (sidePx <= 0f) return@Canvas
                                    val scale = sidePx / GLYPH_SIZE
                                    val target = progress + pending.size
                                    // 淡灰底图：整字，当前目标笔稍深
                                    for (i in paths.indices) {
                                        drawPath(paths[i], if (i == target) p.guideActive else p.guideFaint)
                                    }
                                    val inkWidth = PRACTICE_INK_WIDTH * scale
                                    fun drawTrace(trace: List<GPt>, color: Color) {
                                        if (trace.isEmpty()) return
                                        if (trace.size == 1) {
                                            val o = toScreen(trace[0].x, trace[0].y, sidePx)
                                            drawCircle(color, inkWidth / 2, o)
                                            return
                                        }
                                        drawPath(
                                            tracePath(trace, sidePx), color,
                                            style = Stroke(inkWidth, cap = StrokeCap.Round, join = StrokeJoin.Round),
                                        )
                                    }
                                    for (trace in doneTraces) drawTrace(trace, p.ink)
                                    // 当前笔的起笔点：朱砂小点
                                    if (!finished && target < medians.size) {
                                        val m = medians[target]
                                        if (m.isNotEmpty()) {
                                            val o = toScreen(m[0].x, m[0].y, sidePx)
                                            drawCircle(p.vermilion.copy(alpha = 0.22f), 26f * scale, o)
                                            drawCircle(p.vermilion, 12f * scale, o)
                                        }
                                    }
                                    for (trace in pending) drawTrace(trace, p.vermilion)
                                    drawTrace(current, p.vermilion)
                                    demoPoint?.let { point ->
                                        val o = toScreen(point.x, point.y, sidePx)
                                        val r = max(5f, inkWidth * 0.55f)
                                        drawCircle(p.vermilion.copy(alpha = 0.22f), r * 2.1f, o)
                                        drawCircle(p.vermilion, r, o)
                                    }
                                }
                            }
                        }
                        Text(
                            if (hint.isEmpty()) " " else hint,
                            fontSize = 14.sp,
                            color = if (praise) p.vermilion else p.textSecondary,
                            textAlign = TextAlign.Center,
                            maxLines = 2,
                            modifier = Modifier.fillMaxWidth().height(40.dp).padding(top = 6.dp),
                        )
                        if (finished) {
                            Row(Modifier.fillMaxWidth().padding(bottom = 12.dp)) {
                                OutlinedButton("回退", Modifier.weight(1f), enabled = progress > 0) { back() }
                                Spacer(Modifier.width(10.dp))
                                FilledButton("再练一遍", Modifier.weight(1f)) { again() }
                            }
                        } else {
                            Row(Modifier.fillMaxWidth().padding(bottom = 12.dp)) {
                                FilledButton("提交", Modifier.weight(1f), enabled = pending.isNotEmpty()) { submit() }
                                Spacer(Modifier.width(8.dp))
                                OutlinedButton(
                                    "回退", Modifier.weight(1f),
                                    enabled = pending.isNotEmpty() || progress > 0,
                                ) { back() }
                                Spacer(Modifier.width(8.dp))
                                OutlinedButton(
                                    if (demoRunning) "停止" else "看示范", Modifier.weight(1f),
                                ) {
                                    if (demoRunning) stopDemo() else startDemo(progress)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun FilledButton(
    label: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    val p = LocalPalette.current
    Box(
        modifier.height(46.dp)
            .background(if (enabled) p.ink else p.hairline, RoundedCornerShape(8.dp))
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, fontSize = 16.sp, color = if (enabled) p.onInk else p.textSecondary)
    }
}

@Composable
private fun OutlinedButton(
    label: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    val p = LocalPalette.current
    Box(
        modifier.height(46.dp)
            .background(p.cardBg, RoundedCornerShape(8.dp))
            .border(1.dp, p.hairline, RoundedCornerShape(8.dp))
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, fontSize = 16.sp, color = if (enabled) p.textPrimary else p.textSecondary.copy(alpha = 0.4f))
    }
}
