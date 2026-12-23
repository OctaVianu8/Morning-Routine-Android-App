package com.octavianu.morning_glory

import java.time.LocalDate
import java.time.ZoneId
import org.json.JSONObject

// What is being used: an app, and the site shown if it is a browser.
data class Target(val pkg: String, val site: String? = null)

class Day {
    val apps = mutableMapOf<String, Long>() // ms
    val sites = mutableMapOf<String, Long>()
    val limits = mutableMapOf<String, Counters>()

    fun counters(id: String) = limits.getOrPut(id) { Counters() }

    fun toJson(): String = JSONObject()
        .put("apps", JSONObject(apps as Map<*, *>))
        .put("sites", JSONObject(sites as Map<*, *>))
        .put("limits", JSONObject().also { all ->
            for ((id, c) in limits) {
                all.put(
                    id,
                    JSONObject().put("usedMs", c.usedMs).put("opens", c.opens)
                        .put("passUntil", c.passUntil).put("earns", c.earns).put("warned", c.warned),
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
                day.limits[id] = Counters(
                    c.getLong("usedMs"), c.getInt("opens"), c.getLong("passUntil"),
                    c.getInt("earns"), c.getBoolean("warned"),
                )
            }
            return day
        }
    }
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
    private var last = 0L
    private val granted = mutableSetOf<String>() // limits whose current open was within budget
    private val leftAt = mutableMapOf<String, Long>()

    private fun day(date: LocalDate): Day {
        dirty.add(date.toString())
        return days.getOrPut(date.toString()) { Day() }
    }

    fun today(wall: Long) = day(LimitRules.date(wall, zone()))

    private fun covering(t: Target?) =
        if (t == null) emptyList() else limits.filter { it.covers(t) }

    fun settle(wall: Long, elapsed: Long) {
        val t = target
        val ms = elapsed - last
        last = elapsed
        if (t == null || ms <= 0) return
        val date = LimitRules.date(wall, zone())
        val sinceMidnight = wall - date.atStartOfDay(zone()).toInstant().toEpochMilli()
        val after = minOf(ms, sinceMidnight)
        add(day(date), t, after)
        if (ms > after) add(day(date.minusDays(1)), t, ms - after)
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

    fun switchTo(next: Target?, wall: Long, elapsed: Long) {
        settle(wall, elapsed)
        if (next == target) return
        val before = covering(target).map { it.id }
        val after = covering(next)
        for (id in before) if (id in granted && after.none { it.id == id }) leftAt[id] = elapsed
        for (limit in after) {
            if (limit.id in before) continue
            val left = leftAt[limit.id]
            if (limit.id in granted && left != null && elapsed - left <= QUICK_RETURN_MS) continue
            granted.remove(limit.id)
            val c = today(wall).counters(limit.id)
            // A blocked attempt is not an open.
            if (LimitRules.status(limit, c, wall, zone(), false).blocked != null) continue
            c.opens++
            if (limit.opens == null || c.opens <= limit.opens) granted.add(limit.id)
        }
        target = next
    }

    private fun inSession(id: String, elapsed: Long): Boolean {
        if (id !in granted) return false
        if (covering(target).any { it.id == id }) return true
        return leftAt[id]?.let { elapsed - it <= QUICK_RETURN_MS } ?: false
    }

    // Call settle() first to include the time being counted now.
    fun status(limit: Limit, wall: Long, elapsed: Long): Status {
        val c = days[LimitRules.date(wall, zone()).toString()]?.limits?.get(limit.id) ?: Counters()
        return LimitRules.status(limit, c, wall, zone(), inSession(limit.id, elapsed))
    }

    fun earn(limit: Limit, wall: Long, elapsed: Long): Boolean {
        if (!status(limit, wall, elapsed).canEarn) return false
        val c = today(wall).counters(limit.id)
        c.passUntil = c.usedMs / 1000 + LimitRules.EARN_SECONDS
        c.earns++
        return true
    }

    // Seconds per app and per site over the last `count` days, today included.
    fun usage(count: Int, wall: Long): Pair<Map<String, Long>, Map<String, Long>> {
        val today = LimitRules.date(wall, zone())
        val wanted = (0 until count).mapNotNull { days[today.minusDays(it.toLong()).toString()] }
        fun sum(pick: (Day) -> Map<String, Long>): Map<String, Long> {
            val total = mutableMapOf<String, Long>()
            for (d in wanted) for ((k, v) in pick(d)) total.merge(k, v, Long::plus)
            return total.mapValues { it.value / 1000 }.filterValues { it > 0 }
        }
        return sum { it.apps } to sum { it.sites }
    }

    fun deleteUsage() {
        for ((date, d) in days) {
            d.apps.clear()
            d.sites.clear()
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
        const val KEEP_DAYS = 30
    }
}
