package com.octavianu.morning_glory

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class ScrollWatchTest {
    private val watch = ScrollWatch()
    private var now = 1_000L

    // Scrolls every `every` seconds; returns the seconds until it asks, or null.
    private fun scroll(forSeconds: Int, every: Int = 20): Int? {
        for (s in 0..forSeconds step every) {
            if (watch.scrolled(now)) return s
            now += every * 1000L
        }
        return null
    }

    @Test
    fun asksAfterFiveMinutesThenEveryThree() {
        assertEquals(300, scroll(3600))
        assertEquals(180, scroll(3600))
    }

    @Test
    fun aPauseStartsOver() {
        assertNull(scroll(280))
        now += ScrollWatch.PAUSE_MS
        assertEquals(300, scroll(3600))
    }

    @Test
    fun aLongVideoBetweenSwipesIsNotSteady() = assertNull(scroll(3600, every = 130))

    @Test
    fun resetStartsOver() {
        assertNull(scroll(280))
        watch.reset()
        assertFalse(watch.scrolled(now))
        assertEquals(300, scroll(3600))
    }
}
