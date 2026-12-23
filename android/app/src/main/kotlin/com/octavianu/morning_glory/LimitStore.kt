package com.octavianu.morning_glory

import android.content.Context
import android.os.SystemClock
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

// The one in-memory copy of rules and counters, shared by the service and the channel
// (same process, main thread). Files: `limits` (rules), `usage` (one entry per day;
// excluded from backups in res/xml).
class LimitStore private constructor(private val context: Context) {
    private val rules = context.getSharedPreferences("limits", Context.MODE_PRIVATE)
    private val usage = context.getSharedPreferences("usage", Context.MODE_PRIVATE)
    private val clock = UsageClock()
    private var blocked: Map<String, String?>? = null
    private var blockedAt = 0L
    private var savedAt = 0L

    // Set by the service so that earn / new limits apply at once.
    var onChange: (() -> Unit)? = null

    val limits get() = clock.limits
    val target get() = clock.target

    init {
        try {
            clock.history = rules.getBoolean("history", true)
            clock.limits = LimitRules.parseLimits(rules.getString("json", "[]")!!, ::damaged)
        } catch (e: Exception) {
            damaged(e)
        }
        for ((date, json) in usage.all) {
            try {
                clock.days[date] = Day.parse(json as String)
            } catch (e: Exception) {
                damaged(e)
            }
        }
    }

    // The message could quote a site name, so only the type is logged.
    private fun damaged(e: Exception) {
        Log.w("LimitStore", "damaged data ignored: ${e.javaClass.simpleName}")
    }

    private fun wall() = System.currentTimeMillis()
    private fun elapsed() = SystemClock.elapsedRealtime()

    fun switchTo(next: Target?) {
        val changed = next != clock.target
        clock.switchTo(next, wall(), elapsed())
        if (changed || elapsed() - savedAt >= SAVE_MS) save()
    }

    fun tick() = clock.settle(wall(), elapsed())

    fun save() {
        savedAt = elapsed()
        val edit = usage.edit()
        for (date in clock.prune(wall())) edit.remove(date)
        for (date in clock.dirty) clock.days[date]?.let { edit.putString(date, it.toJson()) }
        clock.dirty.clear()
        edit.apply()
    }

    fun status(limit: Limit): Status {
        val s = clock.status(limit, wall(), elapsed())
        return if (s.canEarn && limit.packages.any(::focusBlocks)) s.copy(canEarn = false) else s
    }

    fun counters(limit: Limit) = clock.today(wall()).counters(limit.id)

    fun focusBlocks(pkg: String): Boolean {
        val prefs = context.getSharedPreferences("habit_blocker", Context.MODE_PRIVATE)
        return wall() < prefs.getLong("endsAt", 0L) &&
            prefs.getStringSet("packages", emptySet())?.contains(pkg) == true
    }

    // Throws on invalid input and then keeps the old limits.
    fun setLimits(json: String) {
        val a = JSONArray(json)
        val parsed = (0 until a.length()).map { LimitRules.parseLimit(a.getJSONObject(it)) }
        tick()
        clock.limits = parsed
        rules.edit().putString("json", json).apply()
        onChange?.invoke()
    }

    fun statusJson(): String {
        tick()
        return JSONObject().also { all ->
            for (l in limits) all.put(l.id, status(l).toJson())
        }.toString()
    }

    fun usageJson(days: Int): String {
        tick()
        val (apps, sites) = clock.usage(days, wall())
        return JSONObject()
            .put("apps", JSONObject(apps as Map<*, *>))
            .put("sites", JSONObject(sites as Map<*, *>))
            .toString()
    }

    fun earn(id: String): Boolean {
        tick()
        val limit = limits.find { it.id == id } ?: return false
        if (!status(limit).canEarn || !clock.earn(limit, wall(), elapsed())) return false
        save()
        onChange?.invoke()
        return true
    }

    var historyEnabled
        get() = clock.history
        set(value) {
            tick()
            clock.history = value
            rules.edit().putBoolean("history", value).apply()
        }

    fun deleteUsage() {
        tick()
        clock.deleteUsage()
        save()
    }

    fun setBlocked(limitId: String, pkg: String, site: String?) {
        blocked = mapOf("limitId" to limitId, "package" to pkg, "site" to site)
        blockedAt = elapsed()
    }

    fun clearBlocked() {
        blocked = null
    }

    fun takeBlocked(): Map<String, String?>? {
        val result = blocked?.takeIf { elapsed() - blockedAt <= BLOCKED_TTL_MS }
        blocked = null
        return result
    }

    companion object {
        const val SAVE_MS = 15_000L
        private const val BLOCKED_TTL_MS = 60_000L
        private var instance: LimitStore? = null

        fun get(context: Context) =
            instance ?: LimitStore(context.applicationContext).also { instance = it }
    }
}
