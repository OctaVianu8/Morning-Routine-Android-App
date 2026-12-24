package com.octavianu.morning_glory

import java.util.Calendar
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TodayWidgetTest {
    // December 2026; the 24th is a Thursday.
    private fun at(day: Int, hour: Int = 0, minute: Int = 0) = Calendar.getInstance().apply {
        clear()
        set(2026, Calendar.DECEMBER, day, hour, minute)
    }.timeInMillis

    private fun day(d: Int, streak: Int, left: Int) = JSONObject()
        .put("from", at(d)).put("streak", streak).put("total", 3).put("left", left).put("pause", false)

    private val plan = JSONObject()
        .put("rings", JSONArray(listOf(at(25, 7, 30), at(28, 7, 30))))
        .put("days", JSONArray(listOf(day(24, 5, 1), day(25, 4, 3), day(26, 0, 3))))

    @Test fun `the new day starts at midnight by itself`() {
        val before = WidgetState.at(plan, at(24, 23, 59))
        assertEquals(listOf(5, 1), listOf(before.streak, before.left))
        assertEquals(at(25), before.until)
        val after = WidgetState.at(plan, at(25))
        assertEquals(listOf(4, 3), listOf(after.streak, after.left))
        assertEquals(at(25, 7, 30), after.until)
    }

    @Test fun `the next alarm follows once one has rung`() {
        assertEquals(at(25, 7, 30), WidgetState.at(plan, at(25, 7, 29)).ring)
        assertEquals(at(28, 7, 30), WidgetState.at(plan, at(25, 7, 30)).ring)
    }

    @Test fun `past the plan it stays on the last day`() {
        val s = WidgetState.at(plan, at(30))
        assertEquals(0, s.streak)
        assertNull(s.ring)
        assertNull(s.until)
        // The clock was set back.
        assertEquals(5, WidgetState.at(plan, at(20)).streak)
    }

    @Test fun `days in words`() {
        val now = at(24, 12)
        assertEquals(
            listOf("today", "tomorrow", "Sat", "Wed", "31 Dec"),
            listOf(24, 25, 26, 30, 31).map { WidgetState.dayText(at(it, 23), now) }
        )
    }
}
