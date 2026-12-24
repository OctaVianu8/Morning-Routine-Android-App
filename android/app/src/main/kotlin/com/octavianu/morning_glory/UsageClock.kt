package com.octavianu.morning_glory

import java.time.LocalDate
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject

// What is being used: an app, and the site shown if it is a browser.
data class Target(val pkg: String, val site: String? = null)

class Day {
    val apps = mutableMapOf<String, Long>() // ms
    val sites = mutableMapOf<String, Long>()
    val limits = mutableMapOf<String, Counters>()

    fun counters(id: String) = limits.getOrPut(id) { Counters() }

    // Whichever is more, so loading a saved file never gives time back.
    fun raiseTo(o: Day) {
        for ((k, v) in o.apps) apps.merge(k, v, ::maxOf)
        for ((k, v) in o.sites) sites.merge(k, v, ::maxOf)
        for ((id, c) in o.limits) counters(id).let {
            it.usedMs = maxOf(it.usedMs, c.usedMs)
            it.opens = maxOf(it.opens, c.opens)
            it.earns = maxOf(it.earns, c.earns)
            it.warned = it.warned || c.warned
            for ((reason, n) in c.reasons) it.reasons.merge(reason, n, ::maxOf)
        }
    }

    fun toJson(): String = JSONObject()
        .put("apps", JSONObject(apps as Map<*, *>))
        .put("sites", JSONObject(sites as Map<*, *>))
        .put("limits", JSONObject().also { all ->
            for ((id, c) in limits) {
                all.put(
                    id,
                    JSONObject().put("usedMs", c.usedMs).put("opens", c.opens)
                        .put("passUntil", c.passUntil).put("earns", c.earns).put("warned", c.warned)
                        .put("reasons", JSONObject(c.reasons as Map<*, *>)),
                )
            }
        })
        .toString()

    companion object {
        fun parse(json: String): Day {
            val o = JSONObject(json)
            val day = Day()
            for ((key, into) in listOf("apps" to day.apps, "sites" to day.sites)) {
                val m = o.getJSONObject(key)
                for (name in m.keys()) into[name] = m.getLong(name)
            }
            val limits = o.getJSONObject("limits")
            for (id in limits.keys()) {
                val c = limits.getJSONObject(id)
                val counters = Counters(
                    c.getLong("usedMs"), c.getInt("opens"), c.getLong("passUntil"),
                    c.getInt("earns"), c.getBoolean("warned"),
                )
                // Not there in data saved by 1.2.
                c.optJSONObject("reasons")?.let { r ->
                    for (reason in r.keys()) counters.reasons[reason] = r.getInt(reason)
                }
                day.limits[id] = counters
            }
            return day
        }
    }
}

// One stay in a limit's apps and sites; it is over after QUICK_RETURN_MS away. In memory
// only: after a restart, asking once more is fine.
private class Visit(
    var counted: Boolean, // its open was within budget, so the opens budget does not end it
    var dueAt: Long? = null, // used ms at which to check in; null if it was not asked
) {
    var used = 0L
    var awaySince: Long? = null
    var hold = false // on our own screen about this visit, which is not time away

    fun live(elapsed: Long) = awaySince?.let { elapsed - it <= UsageClock.QUICK_RETURN_MS } ?: true

    val due get() = dueAt?.let { used >= it } ?: false
}

// Adds up foreground time and opens. `elapsed` is a monotonic clock (durations), `wall` picks
// the day, so moving the phone's clock cannot add hours.
class UsageClock(private val zone: () -> ZoneId = ZoneId::systemDefault) {
    val days = mutableMapOf<String, Day>() // key: yyyy-MM-dd
    val dirty = mutableSetOf<String>()
    var limits: List<Limit> = emptyList()
    var history = true
    var target: Target? = null
        private set
    var exempt: Set<String> = emptySet() // never asked
    private var last = 0L
    private val visits = mutableMapOf<String, Visit>() // by limit id
    private var inside = emptySet<String>() // limits being counted now
    private var held = false // a question is pending for the target: nothing is counted

    private fun day(date: LocalDate): Day {
        dirty.add(date.toString())
        return days.getOrPut(date.toString()) { Day() }
    }

    fun today(wall: Long) = day(LimitRules.date(wall, zone()))

    private fun covering(t: Target?) =
        if (t == null) emptyList() else limits.filter { it.covers(t) }

    private fun live(id: String, elapsed: Long) = visits[id]?.takeIf { it.live(elapsed) }

    fun settle(wall: Long, elapsed: Long) {
        val t = target
        val ms = elapsed - last
        last = elapsed
        if (t == null || held || ms <= 0) return
        val date = LimitRules.date(wall, zone())
        val sinceMidnight = wall - date.atStartOfDay(zone()).toInstant().toEpochMilli()
        val after = minOf(ms, sinceMidnight)
        add(day(date), t, after)
        if (ms > after) add(day(date.minusDays(1)), t, ms - after)
        for (limit in covering(t)) visits[limit.id]?.let { it.used += ms }
    }

    private fun add(day: Day, t: Target, ms: Long) {
        if (ms <= 0) return
        if (history || limits.any { t.pkg in it.packages }) day.apps.merge(t.pkg, ms, Long::plus)
        val site = t.site
        if (site != null && (history || limits.any { l -> l.sites.any { BrowserAddress.matches(site, it) } })) {
            day.sites.merge(site, ms, Long::plus)
        }
        for (limit in covering(t)) day.counters(limit.id).usedMs += ms
    }

    // ownScreen: MorningGlory itself is in front.
    fun switchTo(next: Target?, wall: Long, elapsed: Long, ownScreen: Boolean = false) {
        settle(wall, elapsed)
        val before = covering(target)
        // We came from the target to show a question, a check-in or a block.
        val holds = ownScreen && before.isNotEmpty() && (held || before.any {
            live(it.id, elapsed)?.due == true || status(it, wall, elapsed).blocked != null
        })
        val after = covering(next)
        for ((id, v) in visits) {
            if (after.any { it.id == id }) continue
            if (ownScreen && v.live(elapsed) && (v.hold || (holds && before.any { it.id == id }))) {
                v.hold = true
                v.awaySince = null
            } else {
                v.hold = false
                if (v.awaySince == null) v.awaySince = elapsed
            }
        }
        for (limit in after) {
            val v = visits[limit.id] ?: continue
            if (!v.live(elapsed)) visits.remove(limit.id) else {
                v.hold = false
                v.awaySince = null
            }
        }
        target = next
        held = next != null && question(next, elapsed) != null
        val now = if (held) emptyList() else after
        for (limit in now) {
            // A limit that asks counts its open when the question is answered.
            if (limit.asksWhy || limit.id in inside || visits[limit.id]?.counted == true) continue
            val c = today(wall).counters(limit.id)
            // A blocked attempt is not an open.
            if (LimitRules.status(limit, c, wall, zone(), false).blocked != null) continue
            c.opens++
            if (limit.opens == null || c.opens <= limit.opens) visits[limit.id] = Visit(true)
        }
        inside = now.map { it.id }.toSet()
    }

    // The limit whose "why am I here" is still unanswered. Blocks are the caller's to check first.
    fun question(t: Target, elapsed: Long): Limit? =
        if (t.pkg in exempt) null else covering(t).find { it.asksWhy && live(it.id, elapsed) == null }

    // The limit whose check-in is due.
    fun checkIn(t: Target, elapsed: Long): Limit? =
        if (t.pkg in exempt) null else covering(t).find { it.asksWhy && live(it.id, elapsed)?.due == true }

    // Used ms until the next check-in of the running visits, or null.
    fun msToCheckIn(t: Target, elapsed: Long): Long? = covering(t).filter { it.asksWhy }
        .mapNotNull { l -> live(l.id, elapsed)?.let { v -> v.dueAt?.let { it - v.used } } }
        .minOrNull()

    fun answer(limit: Limit, reason: String, wall: Long, elapsed: Long): Boolean {
        if (!limit.asksWhy || reason !in WHY_REASONS) return false
        if (live(limit.id, elapsed) != null) return true // tapped twice
        if (status(limit, wall, elapsed).blocked != null) return false
        val c = today(wall).counters(limit.id)
        c.opens++
        c.reasons.merge(reason, 1, Int::plus)
        visits[limit.id] = Visit(limit.opens == null || c.opens <= limit.opens, CHECK_IN_MS)
            .also { it.awaySince = elapsed } // time to get back to the app
        return true
    }

    fun extend(limit: Limit, elapsed: Long): Boolean {
        val v = live(limit.id, elapsed)?.takeIf { it.dueAt != null } ?: return false
        v.dueAt = v.used + CHECK_IN_MS
        v.hold = false
        v.awaySince = elapsed
        return true
    }

    fun endVisit(limit: Limit) {
        visits.remove(limit.id)
    }

    // Call settle() first to include the time being counted now.
    fun status(limit: Limit, wall: Long, elapsed: Long): Status {
        val c = days[LimitRules.date(wall, zone()).toString()]?.limits?.get(limit.id) ?: Counters()
        return LimitRules.status(limit, c, wall, zone(), live(limit.id, elapsed)?.counted == true)
    }

    fun earn(limit: Limit, wall: Long, elapsed: Long): Boolean {
        if (!status(limit, wall, elapsed).canEarn) return false
        val c = today(wall).counters(limit.id)
        c.passUntil = c.usedMs / 1000 + LimitRules.EARN_SECONDS
        c.earns++
        // The earned time ends by its own rule, not inside an open that is still "going on".
        visits[limit.id]?.counted = false
        // Straight after earning there is no new question.
        if (limit.asksWhy) visits.getOrPut(limit.id) { Visit(false) }.apply {
            hold = true
            awaySince = null
        }
        return true
    }

    private fun sum(wanted: List<Day>, pick: (Day) -> Map<String, Long>): Map<String, Long> {
        val total = mutableMapOf<String, Long>()
        for (d in wanted) for ((k, v) in pick(d)) total.merge(k, v, Long::plus)
        return total.mapValues { it.value / 1000 }.filterValues { it > 0 }
    }

    // The saved days among `count` days ending `ago` days before today.
    private fun window(count: Int, ago: Int, wall: Long): List<Day> {
        val end = LimitRules.date(wall, zone()).minusDays(ago.toLong())
        return (0 until count).mapNotNull { days[end.minusDays(it.toLong()).toString()] }
    }

    // A day that was only looked at has zeroed counters: that is not data.
    private fun hasData(d: Day) = d.apps.isNotEmpty() || d.sites.isNotEmpty() || d.limits.values.any {
        it.usedMs > 0 || it.opens > 0 || it.earns > 0 || it.reasons.isNotEmpty()
    }

    // Seconds in apps on each of the seven days, oldest first; null = no data.
    private fun perDay(weeksAgo: Int, wall: Long): JSONArray {
        val end = LimitRules.date(wall, zone()).minusDays(7L * weeksAgo)
        return JSONArray((6L downTo 0L).map { ago ->
            days[end.minusDays(ago).toString()]?.takeIf(::hasData)?.let { it.apps.values.sum() / 1000 } ?: JSONObject.NULL
        })
    }

    // Seven days of totals; week 0 ends today.
    fun week(weeksAgo: Int, wall: Long): JSONObject {
        val wanted = window(7, 7 * weeksAgo, wall).filter(::hasData)
        val reasons = mutableMapOf<String, MutableMap<String, Int>>()
        var earns = 0
        for (d in wanted) for ((id, c) in d.limits) {
            earns += c.earns
            for ((reason, n) in c.reasons) reasons.getOrPut(id) { mutableMapOf() }.merge(reason, n, Int::plus)
        }
        return JSONObject()
            .put("days", wanted.size)
            .put("perDay", perDay(weeksAgo, wall))
            .put("apps", JSONObject(sum(wanted) { it.apps } as Map<*, *>))
            .put("sites", JSONObject(sum(wanted) { it.sites } as Map<*, *>))
            .put("earns", earns)
            .put("reasons", JSONObject().also { all ->
                for ((id, r) in reasons) all.put(id, JSONObject(r as Map<*, *>))
            })
    }

    // Seconds per app and per site over the last `count` days, today included.
    fun usage(count: Int, wall: Long): Pair<Map<String, Long>, Map<String, Long>> {
        val wanted = window(count, 0, wall)
        return sum(wanted) { it.apps } to sum(wanted) { it.sites }
    }

    fun deleteUsage() {
        for ((date, d) in days) {
            d.apps.clear()
            d.sites.clear()
            d.limits.values.forEach { it.reasons.clear() }
            dirty.add(date)
        }
    }

    // Days from a saved file, on top of what is here.
    fun add(saved: Map<String, Day>, wall: Long) {
        val today = LimitRules.date(wall, zone()).toString()
        for ((date, day) in saved) {
            if (date > today) continue
            days.getOrPut(date) { Day() }.raiseTo(day)
            dirty.add(date)
        }
    }

    // Returns the dates dropped: everything older than KEEP_DAYS.
    fun prune(wall: Long): List<String> {
        val oldest = LimitRules.date(wall, zone()).minusDays(KEEP_DAYS - 1L).toString()
        val old = days.keys.filter { it < oldest }
        for (date in old) {
            days.remove(date)
            dirty.remove(date)
        }
        return old
    }

    companion object {
        const val QUICK_RETURN_MS = 30_000L
        const val CHECK_IN_MS = 5 * 60_000L
        const val KEEP_DAYS = 30
        const val WEEKS = 4 // full ones within KEEP_DAYS
        val WHY_REASONS = setOf("reply", "post", "lookup", "bored")
    }
}
