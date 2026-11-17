package com.songwupei.zimiao.domain

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import com.songwupei.zimiao.data.GLYPH_OFFSET_Y
import com.songwupei.zimiao.data.GLYPH_SIZE
import kotlin.math.hypot

/** 字形坐标点（1024×1024，y 轴朝上） */
data class GPt(val x: Float, val y: Float)

/** 屏幕像素坐标 → 字形坐标 */
fun toGlyph(x: Float, y: Float, size: Float): GPt {
    val s = size / GLYPH_SIZE
    return GPt(x / s, (size - y) / s - GLYPH_OFFSET_Y)
}

/** 字形坐标 → 屏幕像素坐标 */
fun toScreen(gx: Float, gy: Float, size: Float): Offset {
    val s = size / GLYPH_SIZE
    return Offset(gx * s, size - (gy + GLYPH_OFFSET_Y) * s)
}

fun PolylineLength(points: List<GPt>): Float {
    var len = 0f
    for (i in 1 until points.size) {
        val a = points[i - 1]
        val b = points[i]
        len += hypot(b.x - a.x, b.y - a.y)
    }
    return len
}

/** 取中线从头到 progress 的一段折线，末点按弧长插值 */
fun prefixUpTo(points: List<GPt>, progress: Float): List<GPt> {
    if (points.isEmpty()) return emptyList()
    if (progress <= 0f) return listOf(points.first())
    if (progress >= 1f) return points
    val total = PolylineLength(points)
    if (total <= 0f) return listOf(points.first())
    val target = total * progress
    val out = ArrayList<GPt>()
    out.add(points.first())
    var acc = 0f
    for (i in 1 until points.size) {
        val prev = points[i - 1]
        val cur = points[i]
        val dx = cur.x - prev.x
        val dy = cur.y - prev.y
        val seg = hypot(dx, dy)
        if (acc + seg >= target && seg > 0f) {
            val t = (target - acc) / seg
            out.add(GPt(prev.x + dx * t, prev.y + dy * t))
            return out
        }
        acc += seg
        out.add(cur)
    }
    return out
}

/** 把 SVG path（M/L/Q/C/Z，绝对坐标）解析成屏幕坐标的 Compose Path */
fun buildPath(strokes: List<String>, size: Float): List<Path> =
    strokes.map { d -> parseSvgPath(d, size) }

private fun parseSvgPath(d: String, size: Float): Path {
    val path = Path()
    var i = 0
    var op = ""
    val nums = ArrayList<Float>(8)
    fun emit(o: String, n: List<Float>) {
        when (o) {
            "M", "L" -> {
                var k = 0
                while (k + 1 < n.size) {
                    val p = toScreen(n[k], n[k + 1], size)
                    if (k == 0 && o == "M") path.moveTo(p.x, p.y) else path.lineTo(p.x, p.y)
                    k += 2
                }
            }
            "Q" -> {
                var k = 0
                while (k + 3 < n.size) {
                    val c = toScreen(n[k], n[k + 1], size)
                    val p = toScreen(n[k + 2], n[k + 3], size)
                    path.quadraticTo(c.x, c.y, p.x, p.y)
                    k += 4
                }
            }
            "C" -> {
                var k = 0
                while (k + 5 < n.size) {
                    val c1 = toScreen(n[k], n[k + 1], size)
                    val c2 = toScreen(n[k + 2], n[k + 3], size)
                    val p = toScreen(n[k + 4], n[k + 5], size)
                    path.cubicTo(c1.x, c1.y, c2.x, c2.y, p.x, p.y)
                    k += 6
                }
            }
            "Z" -> path.close()
        }
    }

    while (i < d.length) {
        val c = d[i]
        if (c == ' ' || c == ',' || c == '\n' || c == '\t' || c == '\r') {
            i++
            continue
        }
        if (c in 'A'..'Z' || c in 'a'..'z') {
            if (op.isNotEmpty()) emit(op, nums)
            op = c.uppercaseChar().toString()
            nums.clear()
            i++
            continue
        }
        var j = i
        if (d[j] == '-' || d[j] == '+') j++
        while (j < d.length && ((d[j] in '0'..'9') || d[j] == '.')) j++
        nums.add(d.substring(i, j).toFloat())
        i = j
    }
    if (op.isNotEmpty()) emit(op, nums)
    return path
}


/**
 * 把中线从头到 progress 的一段直接写进复用 Path（无中间 List 分配）。
 * 用于逐笔动画的运笔遮罩，每帧调用。
 */
fun buildPrefixPath(median: List<GPt>, progress: Float, size: Float, path: Path) {
    path.reset()
    if (median.isEmpty()) return
    val total = PolylineLength(median)
    val p0 = toScreen(median[0].x, median[0].y, size)
    path.moveTo(p0.x, p0.y)
    if (progress >= 1f || total <= 0f) {
        for (i in 1 until median.size) {
            val p = toScreen(median[i].x, median[i].y, size)
            path.lineTo(p.x, p.y)
        }
        if (median.size == 1) path.lineTo(p0.x, p0.y)
        return
    }
    val target = total * progress.coerceIn(0f, 1f)
    var acc = 0f
    for (i in 1 until median.size) {
        val prev = median[i - 1]
        val cur = median[i]
        val dx = cur.x - prev.x
        val dy = cur.y - prev.y
        val seg = hypot(dx, dy)
        if (acc + seg >= target && seg > 0f) {
            val t = (target - acc) / seg
            val p = toScreen(prev.x + dx * t, prev.y + dy * t, size)
            path.lineTo(p.x, p.y)
            return
        }
        acc += seg
        val p = toScreen(cur.x, cur.y, size)
        path.lineTo(p.x, p.y)
    }
}

/** 屏幕坐标折线 → Compose Path */
fun tracePath(points: List<GPt>, size: Float): Path {
    val path = Path()
    if (points.isEmpty()) return path
    val p0 = toScreen(points[0].x, points[0].y, size)
    path.moveTo(p0.x, p0.y)
    if (points.size == 1) {
        path.lineTo(p0.x, p0.y)
        return path
    }
    for (i in 1 until points.size) {
        val p = toScreen(points[i].x, points[i].y, size)
        path.lineTo(p.x, p.y)
    }
    return path
}

object AnimTiming {
    const val ANIM_MIN_MS = 350f
    const val ANIM_MAX_MS = 1100f
    const val ANIM_MS_PER_UNIT = 1.2f
    const val ANIM_SCALED_MIN_MS = 200f
    const val ANIM_SCALED_MAX_MS = 2400f

    fun strokeDuration(medianLen: Float, speed: Float): Long {
        val base = minOf(ANIM_MAX_MS, maxOf(ANIM_MIN_MS, medianLen * ANIM_MS_PER_UNIT))
        val scaled = base / maxOf(0.25f, speed)
        return minOf(ANIM_SCALED_MAX_MS, maxOf(ANIM_SCALED_MIN_MS, scaled)).toLong()
    }
}
