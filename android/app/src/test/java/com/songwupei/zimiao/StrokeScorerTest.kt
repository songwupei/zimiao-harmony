package com.songwupei.zimiao

import com.songwupei.zimiao.domain.AnimTiming
import com.songwupei.zimiao.domain.GPt
import com.songwupei.zimiao.domain.StrokeFailReason
import com.songwupei.zimiao.domain.StrokeScorer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StrokeScorerTest {
    private fun line(x0: Float, x1: Float, y: Float, n: Int = 9): List<GPt> =
        (0..n).map { GPt(x0 + (x1 - x0) * it / n, y) }

    @Test
    fun straightLinePasses() {
        val median = line(100f, 900f, 300f)
        val user = line(105f, 895f, 305f, 20)
        val r = StrokeScorer.evaluate(user, median)
        assertTrue(r.hint, r.pass)
        assertEquals(StrokeFailReason.NONE, r.reason)
    }

    @Test
    fun reversedStrokeFails() {
        val median = line(100f, 900f, 300f)
        val user = line(900f, 100f, 300f, 20)
        val r = StrokeScorer.evaluate(user, median)
        assertFalse(r.pass)
        assertEquals(StrokeFailReason.REVERSED, r.reason)
    }

    @Test
    fun scribbleFails() {
        val median = line(100f, 900f, 300f)
        val user = ArrayList<GPt>()
        repeat(3) {
            user.addAll(line(100f, 900f, 300f, 10))
            user.addAll(line(900f, 100f, 300f, 10))
        }
        val r = StrokeScorer.evaluate(user, median)
        assertFalse(r.pass)
        assertEquals(StrokeFailReason.SCRIBBLE, r.reason)
    }

    @Test
    fun halfStrokeIsIncomplete() {
        val median = line(100f, 900f, 300f)
        val user = line(100f, 500f, 300f, 8)
        val r = StrokeScorer.evaluate(user, median)
        assertFalse(r.pass)
        assertTrue(
            "expected endpoint/incomplete, got ${r.reason}",
            r.reason == StrokeFailReason.INCOMPLETE || r.reason == StrokeFailReason.ENDPOINT,
        )
    }

    @Test
    fun farOffStrokeFails() {
        val median = line(100f, 900f, 300f)
        val user = line(100f, 900f, 650f, 20)
        val r = StrokeScorer.evaluate(user, median)
        assertFalse(r.pass)
        assertTrue(
            "expected endpoint/off-track, got ${r.reason}",
            r.reason == StrokeFailReason.OFF_TRACK || r.reason == StrokeFailReason.ENDPOINT,
        )
    }

    @Test
    fun shortStrokeOnLongMedianFails() {
        val median = line(100f, 900f, 300f)
        val r = StrokeScorer.evaluate(listOf(GPt(500f, 300f)), median)
        assertFalse(r.pass)
        assertEquals(StrokeFailReason.TOO_SHORT, r.reason)
    }

    @Test
    fun dotTapPasses() {
        val median = listOf(GPt(500f, 500f), GPt(520f, 500f))
        assertTrue(StrokeScorer.isDot(median))
        val r = StrokeScorer.evaluate(listOf(GPt(510f, 500f)), median)
        assertTrue(r.hint, r.pass)
    }

    @Test
    fun dotTapFarFails() {
        val median = listOf(GPt(500f, 500f), GPt(520f, 500f))
        val r = StrokeScorer.evaluate(listOf(GPt(800f, 800f)), median)
        assertFalse(r.pass)
        assertEquals(StrokeFailReason.OFF_TRACK, r.reason)
    }

    @Test
    fun animationTimingFollowsSpeed() {
        assertEquals(1100L, AnimTiming.strokeDuration(1000f, 1f))
        assertEquals(550L, AnimTiming.strokeDuration(1000f, 2f))
        assertEquals(2200L, AnimTiming.strokeDuration(3000f, 0.5f))
        assertEquals(200L, AnimTiming.strokeDuration(10f, 2f))
    }
}
