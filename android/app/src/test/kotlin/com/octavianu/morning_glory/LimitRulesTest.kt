package com.octavianu.morning_glory

import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import org.json.JSONObject

private val zone = ZoneId.of("Europe/Bucharest")

// 2026-12-21 is a Monday.
private fun at(day: Int, hour: Int, minute: Int = 0) =
    LocalDateTime.of(2026, 12, day, hour, minute).atZone(zone).toInstant().toEpochMilli()

private fun limit(minutes: Int? = null, opens: Int? = null, hours: Hours? = null) =
    Limit("a", "A", setOf("app"), setOf("reddit.com"), minutes, opens, hours)

class LimitRulesTest {
    private fun status(l: Limit, c: Counters, now: Long = at(21, 12), inSession: Boolean = false) =
        LimitRules.status(l, c, now, zone, inSession)

    @Test
    fun reasonsInOrder() {
        val spent = Counters(usedMs = 600_000, opens = 3)
        val noon = Hours(setOf(1), 0, 1440)
        assertEquals(Reason.ALWAYS, status(limit(0, 1, noon), spent).blocked)
        assertNull(status(limit(0), spent).blockedUntil)
        assertEquals(Reason.HOURS, status(limit(10, 3, noon), spent).blocked)
        assertEquals(Reason.MINUTES, status(limit(10, 3), spent).blocked)
        assertEquals(Reason.OPENS, status(limit(20, 3), spent).blocked)
        assertNull(status(limit(20, 4), spent).blocked)
        assertNull(status(limit(20, 3), spent, inSession = true).blocked)
        assertEquals(at(22, 0), status(limit(10), spent).blockedUntil)
        assertEquals(600L, status(limit(20), spent).msLeft!! / 1000)
        assertNull(status(limit(opens = 5), spent).msLeft)
    }

    @Test
    fun hoursPastMidnightAndStartDays() {
        val night = limit(hours = Hours(setOf(1), 22 * 60, 6 * 60)) // starts Monday
        fun reason(now: Long) = status(night, Counters(), now).blocked
        assertNull(reason(at(21, 21, 59)))
        assertEquals(Reason.HOURS, reason(at(21, 22)))
        assertEquals(Reason.HOURS, reason(at(22, 5, 59))) // Tuesday morning
        assertNull(reason(at(22, 6)))
        assertNull(reason(at(22, 23))) // Tuesday is not a start day
        assertNull(reason(at(21, 3))) // nor is Sunday
        assertEquals(at(22, 6), status(night, Counters(), at(21, 23)).blockedUntil)
        assertEquals(at(21, 22), LimitRules.nextHoursStart(night.hours!!, at(21, 12), zone))
        assertEquals(at(28, 22), LimitRules.nextHoursStart(night.hours, at(21, 22), zone))
    }

    @Test
    fun earnOnlyWhenOutOfMinutesOrOpens() {
        assertTrue(status(limit(10), Counters(usedMs = 600_000)).canEarn)
        assertTrue(status(limit(opens = 1), Counters(opens = 1)).canEarn)
        assertEquals(false, status(limit(10).copy(locked = true), Counters(usedMs = 600_000)).canEarn)
        assertEquals(false, status(limit(10), Counters()).canEarn)
        assertEquals(false, status(limit(0), Counters()).canEarn)
        val hours = limit(10, hours = Hours(setOf(1), 0, 1440))
        assertEquals(false, status(hours, Counters(usedMs = 600_000)).canEarn)
        val used = status(limit(10), Counters(usedMs = 600_000, earns = 2))
        assertEquals(false, used.canEarn)
        assertEquals(0, used.earnsLeft)
    }

    @Test
    fun parsingAndDamagedJson() {
        val ok = """{"id":"a","name":"News","packages":["p"],"sites":["WWW.Reddit.com"],
            "minutes":null,"opens":3,"hours":{"days":[1,7],"from":60,"to":30}}"""
        var bad = 0
        val parsed = LimitRules.parseLimits("""[$ok, {"id":"b"}, 5]""") { bad++ }
        assertEquals(listOf("a"), parsed.map { it.id })
        assertEquals(setOf("reddit.com"), parsed[0].sites)
        assertNull(parsed[0].minutes)
        assertEquals(2, bad)
        assertTrue(LimitRules.parseLimits("{garbage") {}.isEmpty())
        assertThrows(Exception::class.java) {
            LimitRules.parseLimit(JSONObject(ok.replace("\"opens\":3", "\"opens\":-1")))
        }
        assertThrows(Exception::class.java) { Day.parse("{garbage") }
    }
}
