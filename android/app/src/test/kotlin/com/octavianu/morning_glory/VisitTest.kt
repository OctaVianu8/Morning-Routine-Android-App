package com.octavianu.morning_glory

import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

// Drives the clock the way the service does: MorningGlory in front is `screen()`.
class VisitTest {
    private val zone = ZoneId.of("Europe/Bucharest")
    private var wall = at(21, 12, 0)
    private var elapsed = 1_000L
    private val clock = UsageClock { zone }

    private val insta = Target("insta")
    private val reddit = Target("chrome", "old.reddit.com")

    private fun at(day: Int, hour: Int, minute: Int) =
        LocalDateTime.of(2026, 12, day, hour, minute).atZone(zone).toInstant().toEpochMilli()

    private fun limit(
        id: String = "a", minutes: Int? = null, opens: Int? = null, asks: Boolean = true,
    ) = Limit(id, id, setOf("insta"), setOf("reddit.com"), minutes, opens, null, asks)

    private fun use(vararg l: Limit) = l.also { clock.limits = it.toList() }.first()

    private fun pass(seconds: Long) {
        wall += seconds * 1000
        elapsed += seconds * 1000
    }

    private fun go(t: Target?, afterSeconds: Long = 0, own: Boolean = false) {
        pass(afterSeconds)
        clock.switchTo(t, wall, elapsed, own)
    }

    private fun screen(afterSeconds: Long = 0) = go(null, afterSeconds, own = true)

    private fun stay(seconds: Long) {
        pass(seconds)
        clock.settle(wall, elapsed)
    }

    private fun status(l: Limit) = clock.status(l, wall, elapsed)
    private fun question(t: Target = insta) = clock.question(t, elapsed)?.id
    private fun checkIn(t: Target = insta) = clock.checkIn(t, elapsed)?.id
    private fun answer(l: Limit, reason: String = "reply") = clock.answer(l, reason, wall, elapsed)

    // Opens the target, answers on our screen after `think` seconds and comes back.
    private fun enter(l: Limit, t: Target = insta, think: Long = 5) {
        go(t)
        screen(1)
        pass(think)
        assertTrue(answer(l))
        go(t, 2)
    }

    private fun counters(id: String = "a", date: String = "2026-12-21") = clock.days[date]!!.limits[id]!!

    @Test
    fun unansweredQuestionCountsNothingAndAsksAgain() {
        val l = use(limit(minutes = 10, opens = 3))
        go(insta)
        assertEquals("a", question())
        stay(20)
        screen()
        go(null, 5) // Never mind
        go(insta, 2)
        assertEquals("a", question())
        stay(20)
        assertEquals(0, status(l).usedSeconds)
        assertEquals(0, status(l).opens)
        assertTrue(clock.usage(1, wall).first.isEmpty())
    }

    @Test
    fun answerCountsOneOpenAndItsReason() {
        val l = use(limit(minutes = 10))
        enter(l, think = 600) // the question screen is neither use nor away
        assertNull(question())
        assertTrue(answer(l)) // tapped twice
        stay(60)
        assertEquals(1, status(l).opens)
        assertEquals(60, status(l).usedSeconds)
        assertEquals(mapOf("reply" to 1), counters().reasons)
    }

    @Test
    fun badAnswersAreRefused() {
        val l = use(limit())
        assertFalse(answer(l, "other"))
        assertFalse(answer(limit(asks = false)))
        assertFalse(answer(limit(minutes = 0)))
    }

    @Test
    fun quickReturnContinuesAndALongOneAsksAgain() {
        val l = use(limit())
        enter(l)
        go(null, 10)
        go(insta, 30)
        assertNull(question())
        go(null, 10)
        go(insta, 31)
        assertEquals("a", question())
        assertEquals(1, status(l).opens)
    }

    @Test
    fun checkInAfterFiveMinutesOfUseThenExtendOrLeave() {
        val l = use(limit())
        enter(l)
        stay(200)
        go(null)
        go(insta, 20) // away time is not use
        stay(99)
        assertNull(checkIn())
        assertEquals(1_000L, clock.msToCheckIn(insta, elapsed))
        stay(1)
        assertEquals("a", checkIn())
        screen()
        screen(900) // a long look at "Done?" is not away
        assertTrue(clock.extend(l, elapsed))
        go(insta, 3)
        assertNull(question())
        assertNull(checkIn())
        stay(299)
        assertNull(checkIn())
        stay(1)
        assertEquals("a", checkIn())
        screen()
        clock.endVisit(l)
        go(insta, 2) // even within 30 s
        assertEquals("a", question())
        assertFalse(clock.extend(l, elapsed))
    }

    @Test
    fun unansweredCheckInStaysUntilTheVisitIsOver() {
        val l = use(limit())
        enter(l)
        stay(300)
        screen()
        go(null, 40) // Home from the check-in screen, then 40 s there
        go(insta, 40)
        assertEquals("a", question())
        answer(l)
        go(insta, 1)
        stay(300)
        screen()
        go(null, 5)
        go(insta, 5)
        assertEquals("a", checkIn())
        assertNull(question())
    }

    @Test
    fun leavingOurScreenForHomeEndsTheVisitAfter30Seconds() {
        val l = use(limit())
        enter(l)
        screen(5) // just opened MorningGlory
        go(insta, 40)
        assertEquals("a", question())
    }

    @Test
    fun lastOpenCanBeAnsweredAndIsNotBlocked() {
        val l = use(limit(opens = 1))
        go(insta)
        assertNull(status(l).blocked)
        assertEquals("a", question())
        screen()
        assertTrue(answer(l))
        assertNull(status(l).blocked)
        go(insta, 3)
        stay(600)
        assertNull(status(l).blocked)
        go(null, 5)
        go(insta, 10)
        assertNull(status(l).blocked)
        go(null, 5)
        go(insta, 60)
        assertEquals(Reason.OPENS, status(l).blocked) // the block wins over the question
        assertFalse(answer(l))
    }

    @Test
    fun earningKeepsTheVisit() {
        val l = use(limit(minutes = 1))
        enter(l)
        stay(60)
        assertEquals(Reason.MINUTES, status(l).blocked)
        screen()
        screen(200) // pushups
        assertTrue(clock.earn(l, wall, elapsed))
        go(insta, 3)
        assertNull(question())
        stay(240) // 300 s of use in the visit
        assertEquals("a", checkIn())
        assertNull(status(l).blocked)
        stay(60)
        assertEquals(Reason.MINUTES, status(l).blocked)
        assertEquals(1, status(l).opens)
    }

    @Test
    fun earningAfterTheOpensRunOutNeedsNoQuestionAndStillEnds() {
        val l = use(limit(opens = 1))
        enter(l)
        go(null, 5)
        go(insta, 60)
        assertEquals(Reason.OPENS, status(l).blocked)
        screen()
        assertTrue(clock.earn(l, wall, elapsed))
        go(null, 100)
        go(insta, 5)
        assertNull(question())
        stay(299)
        assertNull(status(l).blocked)
        stay(1)
        assertEquals(Reason.OPENS, status(l).blocked)
    }

    @Test
    fun earningWithoutAnAskedVisitNeverChecksIn() {
        val l = use(limit(opens = 0))
        screen()
        assertTrue(clock.earn(l, wall, elapsed))
        go(insta, 3)
        assertNull(question())
        assertNull(clock.msToCheckIn(insta, elapsed))
        stay(299)
        assertNull(checkIn())
    }

    @Test
    fun twoLimitsAskOneAtATimeAndCountTogether() {
        val a = use(limit("a"), limit("b"), limit("c", opens = 1, asks = false))
        val (b, c) = clock.limits.drop(1)
        go(insta)
        assertEquals("a", question())
        screen()
        assertTrue(answer(a))
        go(insta, 2)
        assertEquals("b", question())
        stay(10)
        screen()
        screen(100) // thinking about the second one must not end the first
        assertTrue(answer(b))
        go(insta, 2)
        assertNull(question())
        stay(10)
        assertEquals(10, status(a).usedSeconds)
        assertEquals(10, status(c).usedSeconds)
        assertEquals(1, status(c).opens)
        assertNull(status(c).blocked)
    }

    @Test
    fun checkInIsNotANewOpenForTheOtherLimit() {
        val a = use(limit("a"), limit("c", opens = 1, asks = false))
        val c = clock.limits[1]
        enter(a)
        stay(300)
        screen()
        screen(100)
        assertTrue(clock.extend(a, elapsed))
        go(insta, 2)
        assertNull(status(c).blocked)
        assertEquals(1, status(c).opens)
    }

    @Test
    fun sitesAreAskedAndCheckedInToo() {
        val l = use(limit())
        go(Target("chrome"))
        go(reddit, 5)
        assertEquals("a", question(reddit))
        screen()
        assertTrue(answer(l))
        go(Target("chrome"), 2) // the address is not read yet
        go(reddit, 1)
        assertNull(question(reddit))
        stay(300)
        assertEquals("a", checkIn(reddit))
    }

    @Test
    fun exemptAppsAreNeverAsked() {
        val l = use(limit())
        clock.exempt = setOf("insta")
        go(insta)
        stay(600)
        assertNull(question())
        assertNull(checkIn())
        assertEquals(600, status(l).usedSeconds)
    }

    @Test
    fun midnightNeitherEndsTheVisitNorAsksAgain() {
        val l = use(limit(minutes = 30, opens = 1))
        wall = at(21, 23, 58)
        enter(l, think = 0)
        stay(200)
        assertNull(question())
        assertNull(status(l).blocked)
        assertNull(checkIn())
        stay(100)
        assertEquals("a", checkIn())
        go(null, 5)
        go(insta, 5)
        assertNull(question())
        assertEquals(0, status(l).opens) // today's
    }

    @Test
    fun weeklySumsAndBoundaries() {
        val a = use(limit(minutes = 1))
        // 7 days ago (week 1), 6 days ago and today (week 0), 14 days ago (neither).
        for (day in listOf(7, 14, 15, 21)) {
            wall = at(day, 12, 0)
            enter(a)
            stay(60)
            assertTrue(clock.earn(a, wall, elapsed))
            go(null)
            elapsed += 3_600_000
        }
        clock.today(wall - 86_400_000).counters("a") // only looked at: not a day with data
        val now = clock.week(0, wall)
        assertEquals(2, now.getInt("days"))
        assertEquals(120, now.getJSONObject("apps").getInt("insta"))
        assertEquals(2, now.getInt("earns"))
        assertEquals(2, now.getJSONObject("reasons").getJSONObject("a").getInt("reply"))
        val before = clock.week(1, wall)
        assertEquals(1, before.getInt("days"))
        assertEquals(60, before.getJSONObject("apps").getInt("insta"))
        val perDay = now.getJSONArray("perDay")
        assertEquals(7, perDay.length())
        assertEquals(2, (0..6).count { !perDay.isNull(it) })
        assertEquals(120, (0..6).filter { !perDay.isNull(it) }.sumOf { perDay.getInt(it) })
        assertEquals(1, before.getInt("earns"))
    }

    @Test
    fun weekWithoutDataSaysZeroDays() {
        val week = clock.week(1, wall)
        assertEquals(0, week.getInt("days"))
        assertEquals(0, week.getJSONObject("reasons").length())
    }

    @Test
    fun deleteUsageClearsReasonsButKeepsCounters() {
        val l = use(limit())
        enter(l)
        stay(60)
        clock.deleteUsage()
        assertTrue(counters().reasons.isEmpty())
        assertEquals(60, status(l).usedSeconds)
        assertEquals(1, status(l).opens)
    }

    @Test
    fun reasonsAreSaved() {
        enter(use(limit()))
        val json = clock.days["2026-12-21"]!!.toJson()
        assertEquals(1, Day.parse(json).limits["a"]!!.reasons["reply"])
    }

    @Test
    fun dataFrom120Loads() {
        val day = Day.parse(
            """{"apps":{"com.instagram.android":754000},"sites":{"reddit.com":2460000},
            "limits":{"1734":{"usedMs":754000,"opens":4,"passUntil":900,"earns":1,"warned":true}}}""",
        )
        val c = day.limits["1734"]!!
        assertEquals(754_000L, c.usedMs)
        assertEquals(4, c.opens)
        assertEquals(900L, c.passUntil)
        assertEquals(1, c.earns)
        assertTrue(c.warned)
        assertTrue(c.reasons.isEmpty())
        assertEquals(754_000L, day.apps["com.instagram.android"])
        assertEquals(2_460_000L, day.sites["reddit.com"])
        val old = LimitRules.parseLimits(
            """[{"id":"1734","name":"Instagram","packages":["com.instagram.android"],"sites":[],
            "minutes":30,"opens":null,"hours":null}]""",
        ) { throw it }
        assertFalse(old.single().asksWhy)
        val new = """[{"id":"x","name":"X","packages":[],"sites":[],"asksWhy":true,"preset":"balanced"}]"""
        assertTrue(LimitRules.parseLimits(new) { throw it }.single().asksWhy)
    }

    @Test
    fun badNotesAreRejected() {
        checkNotes("[]")
        checkNotes("""[{"id":"1","text":"Go to bed","spoken":false}]""")
        for (bad in listOf(
            "nope", "{}", "[1]", """[{"id":"1","text":"x"}]""", """[{"id":"","text":"x","spoken":true}]""",
            """[{"id":"1","text":5,"spoken":true}]""", """[{"id":"1","text":"${"x".repeat(2001)}","spoken":true}]""",
        )) {
            assertThrows(bad, Exception::class.java) { checkNotes(bad) }
        }
    }
}
