package com.octavianu.morning_glory

import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UsageClockTest {
    private val zone = ZoneId.of("Europe/Bucharest")
    private val start = LocalDateTime.of(2026, 12, 21, 12, 0).atZone(zone).toInstant().toEpochMilli()
    private var wall = start
    private var elapsed = 1_000L
    private val clock = UsageClock { zone }

    private fun limit(minutes: Int? = null, opens: Int? = null) =
        Limit("a", "A", setOf("insta"), setOf("reddit.com"), minutes, opens, null)
            .also { clock.limits = listOf(it) }

    private fun pass(seconds: Long) {
        wall += seconds * 1000
        elapsed += seconds * 1000
    }

    private fun go(t: Target?, afterSeconds: Long = 0) {
        pass(afterSeconds)
        clock.switchTo(t, wall, elapsed)
    }

    private fun status(l: Limit) = clock.status(l, wall, elapsed)

    private val insta = Target("insta")
    private val reddit = Target("chrome", "old.reddit.com")

    @Test
    fun countsAppSiteAndLimit() {
        val l = limit(minutes = 10)
        go(reddit)
        go(insta, 60)
        go(null, 30)
        val (apps, sites) = clock.usage(1, wall)
        assertEquals(mapOf("chrome" to 60L, "insta" to 30L), apps)
        assertEquals(mapOf("old.reddit.com" to 60L), sites)
        assertEquals(90, status(l).usedSeconds)
    }

    @Test
    fun screenOffStopsCounting() {
        val l = limit(minutes = 10)
        go(insta)
        go(null, 10) // screen off
        go(insta, 3600)
        pass(5)
        clock.settle(wall, elapsed)
        assertEquals(15, status(l).usedSeconds)
    }

    @Test
    fun splitsAtMidnight() {
        limit(minutes = 100)
        wall = LocalDateTime.of(2026, 12, 21, 23, 59, 0).atZone(zone).toInstant().toEpochMilli()
        go(insta)
        go(null, 90)
        assertEquals(60_000L, clock.days["2026-12-21"]!!.limits["a"]!!.usedMs)
        assertEquals(30_000L, clock.days["2026-12-22"]!!.apps["insta"])
        assertEquals(mapOf("insta" to 90L), clock.usage(7, wall).first)
        assertEquals(mapOf("insta" to 30L), clock.usage(1, wall).first)
    }

    @Test
    fun changingTheWallClockAddsNothing() {
        val l = limit(minutes = 10)
        go(insta)
        wall += 5 * 3_600_000
        elapsed += 10_000
        clock.settle(wall, elapsed)
        wall -= 9 * 3_600_000
        elapsed += 10_000
        clock.settle(wall, elapsed)
        assertEquals(20, status(l).usedSeconds)
    }

    @Test
    fun quickReturnIsNotANewOpen() {
        val l = limit(opens = 5)
        go(insta)
        go(null, 5)
        go(insta, 30)
        assertEquals(1, status(l).opens)
        go(reddit, 5) // same group, still one open
        assertEquals(1, status(l).opens)
        go(null, 5)
        go(insta, 31)
        assertEquals(2, status(l).opens)
    }

    @Test
    fun lastOpenIsAllowedTheNextOneIsNot() {
        val l = limit(opens = 1)
        go(insta)
        assertNull(status(l).blocked)
        go(null, 5)
        go(insta, 10) // quick return
        assertNull(status(l).blocked)
        go(null, 5)
        go(insta, 60)
        assertEquals(Reason.OPENS, status(l).blocked)
        go(null)
        go(insta, 2) // a blocked attempt is neither an open nor a grace period
        assertEquals(Reason.OPENS, status(l).blocked)
        assertEquals(1, status(l).opens)
    }

    @Test
    fun earnedMinutesAllowAnyNumberOfOpensThenBlockAgain() {
        val l = limit(minutes = 60, opens = 1)
        go(insta)
        go(null, 5)
        pass(60)
        assertTrue(clock.earn(l, wall, elapsed))
        assertEquals(300L, status(l).msLeft!! / 1000)
        go(insta)
        go(null, 100)
        go(insta, 60)
        assertNull(status(l).blocked)
        go(insta, 201)
        clock.settle(wall, elapsed)
        assertEquals(Reason.OPENS, status(l).blocked)
    }

    @Test
    fun twoEarnsADayAfterAnOvershootAndAgainTomorrow() {
        val l = limit(minutes = 1)
        assertFalse(clock.earn(l, wall, elapsed))
        go(insta)
        go(null, 100) // 40 s over
        assertTrue(clock.earn(l, wall, elapsed))
        assertEquals(300L, status(l).msLeft!! / 1000)
        assertFalse(clock.earn(l, wall, elapsed)) // not blocked right now
        go(insta)
        go(null, 300)
        assertEquals(Reason.MINUTES, status(l).blocked)
        assertTrue(clock.earn(l, wall, elapsed))
        go(insta)
        go(null, 300)
        assertFalse(clock.earn(l, wall, elapsed))
        pass(24 * 3600)
        assertNull(status(l).blocked)
        assertEquals(2, status(l).earnsLeft)
    }

    @Test
    fun earnedMinutesEndWithTheDay() {
        val l = limit(minutes = 30)
        go(insta)
        go(null, 30 * 60)
        assertTrue(clock.earn(l, wall, elapsed))
        go(insta)
        go(null, 60) // 4 earned minutes left unused
        pass(24 * 3600)
        assertEquals(30 * 60_000L, status(l).msLeft)
        go(insta)
        go(null, 30 * 60)
        assertEquals(Reason.MINUTES, status(l).blocked)
    }

    @Test
    fun deleteUsageKeepsLimitCounters() {
        val l = limit(minutes = 10)
        go(reddit)
        go(null, 60)
        clock.deleteUsage()
        assertTrue(clock.usage(7, wall).first.isEmpty())
        assertTrue(clock.usage(7, wall).second.isEmpty())
        assertEquals(60, status(l).usedSeconds)
        assertEquals(1, status(l).opens)
    }

    @Test
    fun historyOffRecordsOnlyLimitedTargets() {
        limit(minutes = 10)
        clock.history = false
        go(Target("maps"))
        go(Target("chrome", "bank.com"), 10)
        go(reddit, 10)
        go(insta, 10)
        go(null, 10)
        val (apps, sites) = clock.usage(1, wall)
        assertEquals(setOf("insta"), apps.keys)
        assertEquals(setOf("old.reddit.com"), sites.keys)
    }

    @Test
    fun savedDayReadsBackAndOldDaysGo() {
        val l = limit(minutes = 1)
        go(reddit)
        go(null, 90)
        clock.earn(l, wall, elapsed)
        val json = clock.days["2026-12-21"]!!.toJson()
        assertEquals(json, Day.parse(json).toJson())
        assertTrue(clock.prune(wall + 29 * 86_400_000L).isEmpty())
        assertEquals(listOf("2026-12-21"), clock.prune(wall + 30 * 86_400_000L))
    }
}
