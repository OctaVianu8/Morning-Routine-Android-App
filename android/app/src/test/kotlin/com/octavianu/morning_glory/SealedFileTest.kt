package com.octavianu.morning_glory

import java.time.LocalDateTime
import java.time.ZoneId
import javax.crypto.AEADBadTagException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test

class SealedFileTest {
    private val text = """{"a":"ăîș 😀","b":[1,2]}"""

    @Test
    fun opensOnlyWithItsPassword() {
        val file = SealedFile.seal(text, "parolă lungă")
        assertEquals(text, SealedFile.open(file, "parolă lungă"))
        assertThrows(AEADBadTagException::class.java) { SealedFile.open(file, "parola lunga") }
        assertFalse(String(file, Charsets.ISO_8859_1).contains("\"b\""))
    }

    @Test
    fun noticesDamageAndOtherFiles() {
        val file = SealedFile.seal(text, "password")
        val changed = file.copyOf().also { it[file.size / 2 + 10] = (it[file.size / 2 + 10] + 1).toByte() }
        assertThrows(AEADBadTagException::class.java) { SealedFile.open(changed, "password") }
        assertThrows(AEADBadTagException::class.java) { SealedFile.open(file.copyOf(file.size - 1), "password") }
        for (other in listOf(ByteArray(0), "MGSAVE1\n".toByteArray(), ByteArray(500))) {
            assertThrows(SealedFile.NotOurs::class.java) { SealedFile.open(other, "password") }
        }
    }

    // Saved by the first version that could. It must open forever.
    @Test
    fun opensTheFirstFormat() {
        val file = java.util.Base64.getDecoder().decode(FIRST)
        assertEquals("first", SealedFile.open(file, "correct horse"))
    }

    private val zone = ZoneId.of("Europe/Bucharest")
    private val wall = LocalDateTime.of(2026, 12, 24, 12, 0).atZone(zone).toInstant().toEpochMilli()

    private fun day(ms: Long, opens: Int, passUntil: Long = 0) = Day().apply {
        apps["insta"] = ms
        limits["a"] = Counters(ms, opens, passUntil, 1, false)
    }

    @Test
    fun loadedDaysNeverGiveTimeBack() {
        val clock = UsageClock { zone }
        clock.days["2026-12-24"] = day(60_000, 5)
        val saved = mapOf(
            "2026-12-24" to day(20_000, 9, passUntil = Long.MAX_VALUE),
            "2026-12-23" to day(7_000, 1),
            "2026-12-25" to day(1, 1),
        )
        repeat(2) { clock.add(saved, wall) } // twice changes nothing more
        val today = clock.days["2026-12-24"]!!
        assertEquals(60_000L, today.apps["insta"])
        assertEquals(60_000L, today.counters("a").usedMs)
        assertEquals(9, today.counters("a").opens)
        assertEquals(1, today.counters("a").earns)
        assertEquals(0L, today.counters("a").passUntil)
        assertEquals(7_000L, clock.days["2026-12-23"]!!.apps["insta"])
        assertEquals(setOf("2026-12-24", "2026-12-23"), clock.days.keys.toSet())
    }

    private companion object {
        const val FIRST = "TUdTQVZFMQoAAQIDBAUGBwgJCgsMDQ4PAAECAwQFBgcICQoLLU4zTU32yMqkq1FRFlWw+RZ1FgF/"
    }
}
