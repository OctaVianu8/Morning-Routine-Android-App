package com.octavianu.morning_glory

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import org.json.JSONArray
import org.json.JSONObject

// Pure rules: limit + today's counters + time -> blocked or not, and why.
data class Hours(val days: Set<Int>, val from: Int, val to: Int)

data class Limit(
    val id: String,
    val name: String,
    val packages: Set<String>,
    val sites: Set<String>,
    val minutes: Int?,
    val opens: Int?,
    val hours: Hours?,
    val asksWhy: Boolean = false,
    val locked: Boolean = false, // no extra minutes
) {
    fun covers(t: Target) =
        t.pkg in packages || (t.site != null && sites.any { BrowserAddress.matches(t.site, it) })
}

// A "don't" habit whose time is running; of the limit only its targets matter.
data class Dont(val limit: Limit, val endsAt: Long) {
    companion object {
        fun parse(o: JSONObject) = Dont(LimitRules.parseLimit(o), o.getLong("endsAt"))

        // `started` joins what is still running, and replaces the same habit.
        fun merge(old: JSONArray, started: JSONArray, now: Long): JSONArray {
            val new = (0 until started.length()).map { started.getJSONObject(it) }.onEach(::parse)
            val ids = new.map { it.getString("id") }.toSet()
            val kept = (0 until old.length()).map { old.getJSONObject(it) }
                .filter { it.getLong("endsAt") > now && it.getString("id") !in ids }
            return JSONArray(kept + new)
        }

        fun find(donts: List<Dont>, t: Target, now: Long) = donts.find { now < it.endsAt && it.limit.covers(t) }
    }
}

class Counters(
    var usedMs: Long = 0,
    var opens: Int = 0,
    var passUntil: Long = 0, // in used seconds
    var earns: Int = 0,
    var warned: Boolean = false,
    val reasons: MutableMap<String, Int> = mutableMapOf(), // "why am I here" answers
)

// Declared in priority order.
enum class Reason { ALWAYS, HOURS, MINUTES, OPENS }

data class Status(
    val usedSeconds: Long,
    val opens: Int,
    val earnsLeft: Int,
    val msLeft: Long?,
    val blocked: Reason?,
    val blockedUntil: Long?,
    val canEarn: Boolean,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("usedSeconds", usedSeconds)
        .put("opens", opens)
        .put("earnsLeft", earnsLeft)
        .put("secondsLeft", msLeft?.let { (it + 999) / 1000 } ?: JSONObject.NULL)
        .put("blocked", blocked?.name?.lowercase() ?: JSONObject.NULL)
        .put("blockedUntil", blockedUntil ?: JSONObject.NULL)
        .put("canEarn", canEarn)
}

object LimitRules {
    const val MAX_EARNS = 2
    const val EARN_SECONDS = 300L

    // inSession: an open that was allowed is still going on, so the opens budget does not end it.
    fun status(limit: Limit, c: Counters, now: Long, zone: ZoneId, inSession: Boolean): Status {
        val passLeft = (c.passUntil * 1000 - c.usedMs).coerceAtLeast(0)
        val budgetLeft = limit.minutes?.let { (it * 60_000L - c.usedMs).coerceAtLeast(0) }
        val opensOut = limit.opens != null && c.opens >= limit.opens && !inSession
        val hoursEnd = limit.hours?.let { hoursEnd(it, now, zone) }
        val reason = when {
            limit.minutes == 0 -> Reason.ALWAYS
            hoursEnd != null -> Reason.HOURS
            passLeft > 0 -> null
            budgetLeft == 0L -> Reason.MINUTES
            opensOut -> Reason.OPENS
            else -> null
        }
        val msLeft = when {
            passLeft == 0L -> budgetLeft
            opensOut -> passLeft
            else -> maxOf(passLeft, budgetLeft ?: 0)
        }
        val until = when (reason) {
            null, Reason.ALWAYS -> null
            Reason.HOURS -> hoursEnd
            else -> date(now, zone).plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
        }
        return Status(
            c.usedMs / 1000, c.opens, (MAX_EARNS - c.earns).coerceAtLeast(0), msLeft, reason, until,
            !limit.locked && (reason == Reason.MINUTES || reason == Reason.OPENS) && c.earns < MAX_EARNS,
        )
    }

    fun date(now: Long, zone: ZoneId): LocalDate = Instant.ofEpochMilli(now).atZone(zone).toLocalDate()

    private fun at(day: LocalDate, minute: Int, zone: ZoneId): ZonedDateTime =
        day.plusDays((minute / 1440).toLong()).atTime(minute % 1440 / 60, minute % 60).atZone(zone)

    // End of the window starting on `day`, if days include it. `to <= from` ends the next day.
    private fun window(h: Hours, day: LocalDate, zone: ZoneId): Pair<Long, Long>? {
        if (day.dayOfWeek.value !in h.days) return null
        val end = at(if (h.to <= h.from) day.plusDays(1) else day, h.to, zone)
        return at(day, h.from, zone).toInstant().toEpochMilli() to end.toInstant().toEpochMilli()
    }

    private fun windowAt(h: Hours, now: Long, zone: ZoneId): Pair<Long, Long>? {
        val today = date(now, zone)
        return listOf(today.minusDays(1), today)
            .mapNotNull { window(h, it, zone) }
            .filter { now >= it.first && now < it.second }
            .maxByOrNull { it.second }
    }

    // When the current blocked stretch ends, following back-to-back windows; null outside hours.
    fun hoursEnd(h: Hours, now: Long, zone: ZoneId): Long? {
        var end = windowAt(h, now, zone)?.second ?: return null
        repeat(7) { end = windowAt(h, end, zone)?.second ?: return end }
        return end
    }

    fun nextHoursStart(h: Hours, now: Long, zone: ZoneId): Long? {
        val today = date(now, zone)
        return (0L..7L).firstNotNullOfOrNull { d ->
            window(h, today.plusDays(d), zone)?.first?.takeIf { it > now }
        }
    }

    fun parseLimit(o: JSONObject): Limit {
        fun strings(key: String): Set<String> {
            val a = o.getJSONArray(key)
            return (0 until a.length()).map { a.get(it) as String }.filter { it.isNotBlank() }.toSet()
        }
        fun count(key: String): Int? =
            if (o.isNull(key)) null else o.getInt(key).also { require(it >= 0) { "negative $key" } }
        val hours = if (o.isNull("hours")) null else o.getJSONObject("hours").let { h ->
            val days: JSONArray = h.getJSONArray("days")
            Hours(
                (0 until days.length()).map { days.getInt(it) }.toSet(),
                h.getInt("from"),
                h.getInt("to"),
            ).also {
                require(it.days.all { d -> d in 1..7 } && it.from in 0..1439 && it.to in 0..1440) { "bad hours" }
            }
        }
        val id = o.getString("id")
        require(id.isNotEmpty()) { "empty id" }
        return Limit(
            id, o.optString("name"), strings("packages"),
            strings("sites").map { BrowserAddress.siteOf(it) ?: it.lowercase() }.toSet(),
            count("minutes"), count("opens"), hours, o.optBoolean("asksWhy", false),
            o.optString("strictness") == "locked",
        )
    }

    // A damaged entry means "no limit" for it, never a crash.
    fun parseLimits(json: String, onBad: (Exception) -> Unit): List<Limit> {
        val a = try { JSONArray(json) } catch (e: Exception) { onBad(e); return emptyList() }
        return (0 until a.length()).mapNotNull {
            try { parseLimit(a.getJSONObject(it)) } catch (e: Exception) { onBad(e); null }
        }
    }
}
