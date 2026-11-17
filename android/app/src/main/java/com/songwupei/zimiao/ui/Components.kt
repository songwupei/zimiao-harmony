package com.songwupei.zimiao.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.unit.dp
import com.songwupei.zimiao.data.CharStrokeData
import com.songwupei.zimiao.domain.AnimTiming
import com.songwupei.zimiao.domain.GPt
import com.songwupei.zimiao.domain.PolylineLength
import com.songwupei.zimiao.domain.buildPath
import com.songwupei.zimiao.domain.buildPrefixPath
import com.songwupei.zimiao.domain.prefixUpTo
import com.songwupei.zimiao.domain.tracePath
import androidx.compose.runtime.withFrameNanos
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.math.max
import kotlin.math.min

private const val MASK_ENABLED = true

/** 田字格：外框 + 十字虚线，铺满父容器 */
@Composable
fun TianZiGe(modifier: Modifier = Modifier) {
    val p = LocalPalette.current
    Canvas(modifier.fillMaxSize()) {
        val w = size.width
        val h = size.height
        val border = 1.4.dp.toPx()
        drawRect(
            color = p.gridBorder,
            topLeft = Offset(border / 2, border / 2),
            size = Size(w - border, h - border),
            style = Stroke(width = border),
        )
        val dash = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 6.dp.toPx()))
        drawLine(p.gridLine, Offset(w / 2, 0f), Offset(w / 2, h), 1.dp.toPx(), pathEffect = dash)
        drawLine(p.gridLine, Offset(0f, h / 2), Offset(w, h / 2), 1.dp.toPx(), pathEffect = dash)
    }
}

/**
 * 笔顺画布：已完成笔画落墨，当前笔朱砂；用沿中线推进的粗折线做
 * destination-in 遮罩，画出“正在写”的过程。
 */
@Composable
fun StrokeCanvas(
    data: CharStrokeData,
    drawn: Int,
    playToken: Int,
    stopToken: Int,
    speed: Float,
    modifier: Modifier = Modifier,
    onStrokeStart: (Int) -> Unit = {},
    onStrokeDone: (Int) -> Unit = {},
    onPlayFinished: () -> Unit = {},
) {
    val p = LocalPalette.current
    var canvasSize by remember { mutableStateOf(Size.Zero) }
    val medians = remember(data) {
        data.medians.map { m -> m.map { GPt(it[0].toFloat(), it[1].toFloat()) } }
    }
    val paths = remember(data, canvasSize) {
        val built = if (canvasSize.minDimension <= 0f) emptyList()
        else buildPath(data.strokes, canvasSize.minDimension)
        built
    }
    val medianLens = remember(data) { medians.map { PolylineLength(it) } }
    val bandPath = remember { Path() }
    var animIndex by remember { mutableStateOf(-1) }
    var progress by remember { mutableFloatStateOf(0f) }
    var playing by remember { mutableStateOf(false) }
    val speedState = rememberUpdatedState(speed)

    LaunchedEffect(playToken, paths.size) {
        if (playToken == 0 || paths.isEmpty()) return@LaunchedEffect
        playing = true
        for (i in paths.indices) {
            if (!playing) break
            animIndex = i
            progress = 0f
            onStrokeStart(i)
            val len = PolylineLength(medians[i])
            var duration = AnimTiming.strokeDuration(len, speedState.value).toFloat().coerceAtLeast(1f)
            var elapsed = 0f
            var last = System.nanoTime()
            var speedNow = speedState.value
            while (elapsed < duration) {
                if (!playing) return@LaunchedEffect
                // 优先跟 vsync（withFrameNanos）；兼容层不续帧时退回 34ms 定时，
                // 保证动画不会整段卡死，同时正常设备上是逐帧平滑的。
                val frame = withTimeoutOrNull(34) { withFrameNanos { it } }
                val now = frame ?: System.nanoTime()
                elapsed += (now - last) / 1_000_000f
                last = now
                val ns = speedState.value
                if (ns != speedNow) {
                    // 播放中切配速：当前这一笔按新速度从头重播
                    speedNow = ns
                    duration = AnimTiming.strokeDuration(len, ns).toFloat().coerceAtLeast(1f)
                    elapsed = 0f
                }
                progress = (elapsed / duration).coerceIn(0f, 1f)
            }
            progress = 1f
            onStrokeDone(i)
        }
        animIndex = -1
        progress = 0f
        playing = false
        onPlayFinished()
    }

    LaunchedEffect(stopToken) {
        if (stopToken > 0) {
            playing = false
            animIndex = -1
            progress = 0f
        }
    }

    androidx.compose.foundation.layout.Box(modifier.fillMaxSize()) {
    Canvas(Modifier.fillMaxSize().onSizeChanged { canvasSize = Size(it.width.toFloat(), it.height.toFloat()) }) {
        val n = min(drawn, paths.size)
        for (i in 0 until n) drawPath(paths[i], p.ink)

        val idx = animIndex
        if (idx in paths.indices && paths.isNotEmpty()) {
            val side = size.minDimension
            val bandUnits = min(150f, max(64f, medianLens[idx] * 0.9f))
            val bandPx = bandUnits * side / 1024f
            if (!MASK_ENABLED) {
                // 降级：直接填当前笔，不经过 saveLayer
                drawPath(paths[idx], p.vermilion)
            } else {
                drawIntoCanvas { canvas ->
                    canvas.saveLayer(Rect(Offset.Zero, size), Paint())
                    drawPath(paths[idx], p.vermilion)
                    if (progress < 0.93f) {
                        buildPrefixPath(medians[idx], progress, side, bandPath)
                        drawPath(
                            bandPath, Color.Black,
                            style = Stroke(width = bandPx, cap = StrokeCap.Round, join = StrokeJoin.Round),
                            blendMode = BlendMode.DstIn,
                        )
                    }
                    canvas.restore()
                }
            }
        }
    }
    }
}
