package com.songwupei.zimiao.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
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
import com.songwupei.zimiao.data.GLYPH_SIZE
import com.songwupei.zimiao.domain.GPt
import com.songwupei.zimiao.domain.toGlyph
import com.songwupei.zimiao.domain.toScreen
import com.songwupei.zimiao.domain.tracePath
import kotlin.math.hypot
import kotlin.math.min

@Composable
fun TraceScreen(vm: AppViewModel, char: String, modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    var traces by remember(char) { mutableStateOf<List<List<GPt>>>(emptyList()) }
    var current by remember(char) { mutableStateOf<List<GPt>>(emptyList()) }
    var hasInk by remember(char) { mutableStateOf(false) }
    val strokeCount = vm.dict.getStrokeCount(char)

    Column(modifier.fillMaxSize().background(p.pageBg)) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                "‹", fontSize = 30.sp, color = p.textPrimary,
                modifier = Modifier.clickable { vm.back() }.padding(horizontal = 10.dp),
            )
            Text("描红 · ", fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
            GlyphText(char, fontSize = 20.sp, fontWeight = FontWeight.Medium, color = p.textPrimary)
        }
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 8.dp)) {
            val sideDp = min(min(maxWidth.value, maxHeight.value) * 0.94f, 520f)
                .coerceAtLeast(140f).dp
            val sidePx = with(LocalDensity.current) { sideDp.toPx() }
            Column(Modifier.fillMaxSize()) {
                Text(
                    if (strokeCount > 0) "照着灰色字描一遍（共 $strokeCount 画）" else "照着灰色字描一遍",
                    fontSize = 15.sp, color = p.textSecondary, textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
                )
                Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                    Box(
                        Modifier.size(sideDp).pointerInput(sidePx) {
                            awaitEachGesture {
                                val down = awaitFirstDown(requireUnconsumed = false)
                                down.consume()
                                val points = mutableListOf(toGlyph(down.position.x, down.position.y, sidePx))
                                current = points.toList()
                                while (true) {
                                    val event = awaitPointerEvent()
                                    if (event.changes.size > 1) {
                                        current = emptyList()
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
                                if (current.isNotEmpty()) {
                                    traces = traces + listOf(current)
                                    hasInk = true
                                }
                                current = emptyList()
                            }
                        },
                    ) {
                        TianZiGe()
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            GlyphText(
                                char, fontSize = (sideDp.value * 0.72f).sp,
                                color = p.guideFaint, textAlign = TextAlign.Center,
                            )
                        }
                        Canvas(Modifier.fillMaxSize()) {
                            if (sidePx <= 0f) return@Canvas
                            val width = 34f * sidePx / GLYPH_SIZE
                            fun draw(trace: List<GPt>, color: Color) {
                                if (trace.isEmpty()) return
                                if (trace.size == 1) {
                                    val o = toScreen(trace[0].x, trace[0].y, sidePx)
                                    drawCircle(color, width / 2, o)
                                    return
                                }
                                drawPath(
                                    tracePath(trace, sidePx), color,
                                    style = Stroke(width, cap = StrokeCap.Round, join = StrokeJoin.Round),
                                )
                            }
                            for (t in traces) draw(t, p.ink)
                            draw(current, p.ink)
                        }
                    }
                }
                Box(
                    Modifier.fillMaxWidth().height(46.dp)
                        .background(p.cardBg, RoundedCornerShape(8.dp))
                        .border(1.dp, p.hairline, RoundedCornerShape(8.dp))
                        .clickable(enabled = hasInk) {
                            traces = emptyList()
                            current = emptyList()
                            hasInk = false
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        "清除", fontSize = 16.sp,
                        color = if (hasInk) p.textPrimary else p.textSecondary.copy(alpha = 0.4f),
                    )
                }
            }
        }
    }
}
