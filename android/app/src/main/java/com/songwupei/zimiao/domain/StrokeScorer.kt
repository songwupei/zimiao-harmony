package com.songwupei.zimiao.domain

import com.songwupei.zimiao.data.GLYPH_SIZE
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

object StrokeFailReason {
    const val NONE = 0
    const val TOO_SHORT = 1
    const val ENDPOINT = 2
    const val REVERSED = 3
    const val INCOMPLETE = 4
    const val SCRIBBLE = 5
    const val OFF_TRACK = 6
    const val NOT_CLOSE = 7
}

data class ScoreResult(
    val pass: Boolean,
    val score: Int,
    val avgDist: Float,
    val hint: String,
    val reason: Int = StrokeFailReason.NONE,
    val praise: Boolean = false,
)

/**
 * 手写评分 v2：结构硬门 + 软分（与鸿蒙版 StrokeScorer.ets 同一套判据）。
 * 容忍手抖，不容忍涂画：锚点、覆盖率、离群点、长度比、回退率、方向。
 */
object StrokeScorer {
    private const val GLYPH = GLYPH_SIZE
    private const val PASS_RATIO = 0.115f
    private const val ZERO_RATIO = 0.25f
    private const val RESAMPLE_STEP = 16f
    private const val COVER_STEP = 12f
    private const val COVER_RATIO = 0.075f
    private const val COVER_MIN = 0.90f
    private const val POS_TOL_MIN = 45f
    private const val POS_TOL_LEN_RATIO = 0.18f
    private const val POS_TOL_LEN_PAD = 15f
    private const val ENDPOINT_RATIO = 0.12f
    private const val P95_RATIO = 0.10f
    private const val P95_LEN_RATIO = 0.22f
    private const val P95_LEN_PAD = 25f
    private const val P95_MIN = 60f
    private const val MAX_RATIO = 0.25f
    private const val LEN_RATIO_MAX = 2.0f
    private const val LEN_RATIO_MAX_DOT = 2.4f
    private const val BACKTRACK_MAX = 0.25f
    private const val DOT_LEN = 160f
    private const val SMOOTH_STEP = 8f
    private const val SMOOTH_WINDOW_MIN = 5
    private const val SMOOTH_WINDOW_MAX = 13
    private const val DIRECTION_MIN_SPAN = 120f
    private const val DIRECTION_START_RATIO = 0.6f
    private const val DIRECTION_COS = -0.35f

    fun evaluate(userPts: List<GPt>, median: List<GPt>): ScoreResult {
        if (median.size < 2) {
            return ScoreResult(false, 0, GLYPH, "这一笔没有标准笔画数据", StrokeFailReason.TOO_SHORT)
        }
        val dot = isDot(median)
        val minPts = if (dot) 1 else 3
        if (userPts.size < minPts) {
            return ScoreResult(false, 0, GLYPH, "这一笔太短了，重新写一下", StrokeFailReason.TOO_SHORT)
        }
        if (dot && userPts.size == 1) {
            val tapDist = distToPolyline(userPts[0], median)
            if (tapDist <= GLYPH * 0.10f) {
                val tapScore = (100 - tapDist / (GLYPH * 0.10f) * 35).toInt()
                return ScoreResult(
                    true, tapScore, tapDist,
                    if (tapDist <= GLYPH * 0.06f) "这一笔很漂亮" else "写对了，继续",
                    StrokeFailReason.NONE, tapDist <= GLYPH * 0.06f,
                )
            }
            return ScoreResult(
                false, 40, tapDist, "点的位置不太对，点在灰色笔画上",
                StrokeFailReason.OFF_TRACK, false,
            )
        }

        val medianLen = PolylineLength(median)
        val d1 = meanPointToPolyline(userPts, median)
        val d2 = meanPointToPolyline(resample(median, RESAMPLE_STEP), userPts)
        val avg = (d1 + d2) / 2f
        val ratio = if (medianLen > 0f) avg / GLYPH else 1f
        val rawScore = (max(0f, min(1f, 1f - ratio / ZERO_RATIO)) * 100).toInt()

        val startGap = dist(userPts.first(), median.first())
        val endGap = dist(userPts.last(), median.last())
        val endTol = if (dot) GLYPH * 0.15f else min(
            GLYPH * ENDPOINT_RATIO,
            max(POS_TOL_MIN, medianLen * POS_TOL_LEN_RATIO + POS_TOL_LEN_PAD),
        )
        val coverTol = min(
            GLYPH * COVER_RATIO,
            max(POS_TOL_MIN, medianLen * POS_TOL_LEN_RATIO + POS_TOL_LEN_PAD),
        )
        val p95Tol = min(
            GLYPH * P95_RATIO,
            max(P95_MIN, medianLen * P95_LEN_RATIO + P95_LEN_PAD),
        )
        val maxTol = if (dot) GLYPH * 0.20f else GLYPH * MAX_RATIO

        val smoothWindow = if (dot) 3 else smoothWindow(medianLen)
        val smoothTrace = smooth(resample(userPts, SMOOTH_STEP), smoothWindow)
        val userLen = PolylineLength(smoothTrace)
        val lenRatio = if (medianLen > 0f) userLen / medianLen else 0f
        val backtrack = if (dot) 0f else backtrackRatio(smoothTrace, median, medianLen)

        val distances = userPts.map { distToPolyline(it, median) }
        val p95 = percentile(distances, 0.95f)
        val maxDist = distances.maxOrNull() ?: 0f
        val coverage = coverage(median, userPts, coverTol)
        val reversed = if (dot) false else isReversed(userPts, median)

        if (lenRatio > (if (dot) LEN_RATIO_MAX_DOT else LEN_RATIO_MAX) ||
            (!dot && backtrack > BACKTRACK_MAX)
        ) {
            return ScoreResult(
                false, min(rawScore, 55), avg, "不要来回涂，一笔顺着灰色笔画写",
                StrokeFailReason.SCRIBBLE, false,
            )
        }
        if (reversed) {
            return ScoreResult(
                false, min(rawScore, 55), avg, "笔顺反了：这一笔要从另一头起笔",
                StrokeFailReason.REVERSED, false,
            )
        }
        if (startGap > endTol || endGap > endTol) {
            val hint: String
            var reason = StrokeFailReason.ENDPOINT
            if (startGap > endTol && endGap > endTol) {
                hint = "从灰色笔画的头写到尾"
            } else if (startGap > endTol) {
                hint = "起笔位置不对：从灰色笔画的头开始"
            } else {
                reason = StrokeFailReason.INCOMPLETE
                hint = "这一笔没写完整：写到灰色笔画的尾"
            }
            return ScoreResult(false, min(rawScore, 55), avg, hint, reason, false)
        }
        if (coverage < COVER_MIN) {
            return ScoreResult(
                false, min(rawScore, 55), avg, "这一笔没写完整，跟着灰色笔画走完",
                StrokeFailReason.INCOMPLETE, false,
            )
        }
        if (p95 > p95Tol || maxDist > maxTol) {
            return ScoreResult(
                false, min(rawScore, 55), avg, "贴得有点远，对着灰色笔画再写一次",
                StrokeFailReason.OFF_TRACK, false,
            )
        }
        if (ratio > PASS_RATIO) {
            return ScoreResult(
                false, min(rawScore, 55), avg, "还不太贴，对着灰色笔画再试一次",
                StrokeFailReason.NOT_CLOSE, false,
            )
        }
        val praise = rawScore >= 85 && p95 <= GLYPH * 0.075f && lenRatio <= 1.25f && backtrack <= 0.08f
        val hint = if (praise) "这一笔很漂亮" else "写对了，继续"
        return ScoreResult(true, rawScore, avg, hint, StrokeFailReason.NONE, praise)
    }

    fun isDot(median: List<GPt>): Boolean = PolylineLength(median) < DOT_LEN

    fun medianLength(median: List<GPt>): Float = PolylineLength(median)

    fun isReversed(userPts: List<GPt>, median: List<GPt>): Boolean {
        val mStart = median.first()
        val mEnd = median.last()
        val span = dist(mStart, mEnd)
        if (span < DIRECTION_MIN_SPAN) return false
        val uStart = userPts.first()
        val uEnd = userPts.last()
        val dStartStart = dist(uStart, mStart)
        val dStartEnd = dist(uStart, mEnd)
        val ux = uEnd.x - uStart.x
        val uy = uEnd.y - uStart.y
        val uLen = sqrt(ux * ux + uy * uy)
        if (uLen < 1f) return false
        val mx = mEnd.x - mStart.x
        val my = mEnd.y - mStart.y
        val cos = (ux * mx + uy * my) / (uLen * span)
        return dStartEnd < dStartStart * DIRECTION_START_RATIO && cos < DIRECTION_COS
    }

    fun meanPointToPolyline(pts: List<GPt>, poly: List<GPt>): Float {
        if (pts.isEmpty() || poly.isEmpty()) return GLYPH
        var sum = 0f
        for (p in pts) sum += distToPolyline(p, poly)
        return sum / pts.size
    }

    private fun coverage(median: List<GPt>, userPts: List<GPt>, tol: Float): Float {
        val samples = resample(median, COVER_STEP)
        if (samples.isEmpty()) return 1f
        var covered = 0
        for (p in samples) {
            if (distToPolyline(p, userPts) <= tol) covered++
        }
        return covered.toFloat() / samples.size
    }

    private fun backtrackRatio(userSmooth: List<GPt>, median: List<GPt>, medianLen: Float): Float {
        if (userSmooth.size < 2 || medianLen <= 0f) return 0f
        var prevS = projectS(userSmooth.first(), median)
        val firstS = prevS
        var totalVariation = 0f
        for (i in 1 until userSmooth.size) {
            val s = projectS(userSmooth[i], median)
            totalVariation += abs(s - prevS)
            prevS = s
        }
        val net = abs(prevS - firstS)
        return max(0f, totalVariation - net) / 2f / medianLen
    }

    private fun projectS(p: GPt, poly: List<GPt>): Float {
        if (poly.size == 1) return 0f
        var best = Float.MAX_VALUE
        var bestS = 0f
        var acc = 0f
        for (i in 1 until poly.size) {
            val a = poly[i - 1]
            val b = poly[i]
            val dx = b.x - a.x
            val dy = b.y - a.y
            val len2 = dx * dx + dy * dy
            val seg = sqrt(len2)
            var t = 0f
            if (len2 > 0f) {
                t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2
                t = max(0f, min(1f, t))
            }
            val q = GPt(a.x + dx * t, a.y + dy * t)
            val d = dist(p, q)
            if (d < best) {
                best = d
                bestS = acc + t * seg
            }
            acc += seg
        }
        return bestS
    }

    private fun smoothWindow(medianLen: Float): Int {
        var w = (medianLen / 18f).toInt()
        if (w < SMOOTH_WINDOW_MIN) w = SMOOTH_WINDOW_MIN
        if (w > SMOOTH_WINDOW_MAX) w = SMOOTH_WINDOW_MAX
        if (w % 2 == 0) w += 1
        return w
    }

    private fun smooth(poly: List<GPt>, window: Int): List<GPt> {
        if (poly.size < 3 || window < 3) return poly
        val half = window / 2
        val out = ArrayList<GPt>(poly.size)
        for (i in poly.indices) {
            if (i == 0 || i == poly.size - 1) {
                out.add(poly[i])
                continue
            }
            val from = max(0, i - half)
            val to = min(poly.size - 1, i + half)
            var sx = 0f
            var sy = 0f
            var n = 0
            for (j in from..to) {
                sx += poly[j].x
                sy += poly[j].y
                n++
            }
            out.add(GPt(sx / n, sy / n))
        }
        return out
    }

    private fun percentile(values: List<Float>, p: Float): Float {
        if (values.isEmpty()) return GLYPH
        val sorted = values.sorted()
        val idx = min(sorted.size - 1, ceil(p * (sorted.size - 1)).toInt())
        return sorted[idx]
    }

    fun resample(poly: List<GPt>, step: Float): List<GPt> {
        val out = ArrayList<GPt>()
        if (poly.isEmpty()) return out
        out.add(poly.first())
        if (poly.size == 1) return out
        var since = 0f
        for (i in 1 until poly.size) {
            val ax = poly[i - 1].x
            val ay = poly[i - 1].y
            val dx = poly[i].x - ax
            val dy = poly[i].y - ay
            val seg = sqrt(dx * dx + dy * dy)
            if (seg <= 1e-6f) continue
            var d = 0f
            while (since + (seg - d) >= step) {
                d += step - since
                val t = d / seg
                out.add(GPt(ax + dx * t, ay + dy * t))
                since = 0f
            }
            since += seg - d
        }
        val last = out.last()
        val ep = poly.last()
        if (dist(last, ep) > 1f) out.add(ep)
        return out
    }

    private fun distToPolyline(p: GPt, poly: List<GPt>): Float {
        if (poly.size == 1) return dist(p, poly[0])
        var best = Float.MAX_VALUE
        for (i in 1 until poly.size) {
            val d = distToSegment(p, poly[i - 1], poly[i])
            if (d < best) best = d
        }
        return best
    }

    private fun distToSegment(p: GPt, a: GPt, b: GPt): Float {
        val dx = b.x - a.x
        val dy = b.y - a.y
        val len2 = dx * dx + dy * dy
        var t = 0f
        if (len2 > 0f) {
            t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2
            t = max(0f, min(1f, t))
        }
        return dist(p, GPt(a.x + dx * t, a.y + dy * t))
    }

    private fun dist(a: GPt, b: GPt): Float {
        val dx = a.x - b.x
        val dy = a.y - b.y
        return sqrt(dx * dx + dy * dy)
    }
}
