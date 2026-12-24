package com.octavianu.morning_glory

import android.content.Context
import android.os.SystemClock
import android.util.Log
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

// The one in-memory copy of rules and counters, shared by the service and the channel
// (same process, main thread). Files: `limits` (rules), `usage` (one entry per day;
// excluded from backups in res/xml).
class LimitStore private constructor(private val context: Context) {
    private val rules = context.getSharedPreferences("limits", Context.MODE_PRIVATE)
    private val usage = context.getSharedPreferences("usage", Context.MODE_PRIVATE)
    private val clock = UsageClock()
    private var blocked: Map<String, String?>? = null // the screen MorningGlory should show
    private var blockedAt = 0L
    private var savedAt = 0L

    // Set by the service so that earn / new limits apply at once.
    var onChange: (() -> Unit)? = null

    val limits get() = clock.limits
    val target get() = clock.target

    var exempt
        get() = clock.exempt
        set(value) {
            clock.exempt = value
        }

    private val notePrefs = context.getSharedPreferences("notes", Context.MODE_PRIVATE)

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

    fun switchTo(next: Target?, ownScreen: Boolean = false) {
        val changed = next != clock.target
        clock.switchTo(next, wall(), elapsed(), ownScreen)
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

    fun question(t: Target) = clock.question(t, elapsed())

    fun checkIn(t: Target) = clock.checkIn(t, elapsed())

    fun msToCheckIn(t: Target) = clock.msToCheckIn(t, elapsed())

    fun answerWhy(id: String, reason: String): Boolean {
        tick()
        val limit = limits.find { it.id == id } ?: return false
        if (!clock.answer(limit, reason, wall(), elapsed())) return false
        clearBlocked()
        save()
        return true
    }

    fun extendVisit(id: String): Boolean {
        tick()
        val limit = limits.find { it.id == id } ?: return false
        return clock.extend(limit, elapsed()).also { if (it) clearBlocked() }
    }

    fun endVisit(id: String): Boolean {
        tick()
        val limit = limits.find { it.id == id } ?: return false
        clock.endVisit(limit)
        clearBlocked()
        return true
    }

    fun weeklyJson(weeksAgo: Int): String {
        tick()
        return clock.week(weeksAgo, wall()).toString()
    }

    fun notes(): String = notePrefs.getString("json", "[]")!!

    // Throws on invalid input and then keeps the old notes.
    fun saveNotes(json: String) {
        checkNotes(json)
        notePrefs.edit().putString("json", json).apply()
    }

    // Kept here from the alarm on, so editing the habit doesn't open anything early.
    private var donts: List<Dont> = readDonts()

    private fun readDonts() = try {
        val a = JSONArray(rules.getString("donts", "[]")!!)
        (0 until a.length()).map { Dont.parse(a.getJSONObject(it)) }
    } catch (e: Exception) {
        damaged(e)
        emptyList()
    }

    private fun saveDonts(a: JSONArray) {
        rules.edit().putString("donts", a.toString()).apply()
        donts = readDonts()
        onChange?.invoke()
    }

    private fun savedDonts() = try {
        JSONArray(rules.getString("donts", "[]")!!)
    } catch (e: Exception) {
        JSONArray()
    }

    // Throws on invalid input and then keeps what was running.
    fun startDonts(json: String) = saveDonts(Dont.merge(savedDonts(), JSONArray(json), wall()))

    fun endDont(id: String) {
        val a = savedDonts()
        saveDonts(JSONArray((0 until a.length()).map { a.getJSONObject(it) }.filter { it.getString("id") != id }))
    }

    fun dontFor(t: Target) = Dont.find(donts, t, wall())

    var historyEnabled
        get() = clock.history
        set(value) {
            tick()
            clock.history = value
            rules.edit().putBoolean("history", value).apply()
        }

    var scrollCheck
        get() = rules.getBoolean("scrollCheck", true)
        set(value) = rules.edit().putBoolean("scrollCheck", value).apply()

    fun deleteUsage() {
        tick()
        clock.deleteUsage()
        save()
    }

    // ---- the file with everything in it ----

    fun savedJson(): JSONObject {
        tick()
        return JSONObject()
            .put("days", JSONObject().also { all ->
                for ((date, day) in clock.days) all.put(date, JSONObject(day.toJson()))
            })
            .put("history", historyEnabled)
            .put("scrollCheck", scrollCheck)
    }

    // Throws on invalid input, before anything changes.
    fun addSaved(o: JSONObject) {
        val saved = o.getJSONObject("days")
        val days = saved.keys().asSequence().associate {
            LocalDate.parse(it).toString() to Day.parse(saved.getJSONObject(it).toString())
        }
        val history = o.getBoolean("history")
        val scroll = o.getBoolean("scrollCheck")
        tick()
        clock.add(days, wall())
        save()
        historyEnabled = history
        scrollCheck = scroll
        onChange?.invoke()
    }

    // After the rules of Shield or the guard changed.
    fun recheck() = onChange?.invoke()

    fun setBlocked(limitId: String, pkg: String, site: String?, kind: String) {
        blocked = mapOf("limitId" to limitId, "package" to pkg, "site" to site, "kind" to kind)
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

private const val MAX_NOTES = 200
private const val MAX_NOTE_CHARS = 2000

// The notes are written by Dart; this only keeps something unreadable or huge from replacing them.
fun checkNotes(json: String) {
    require(json.length <= 2 * MAX_NOTES * MAX_NOTE_CHARS) { "notes too long" }
    val a = JSONArray(json)
    require(a.length() <= MAX_NOTES) { "too many notes" }
    for (i in 0 until a.length()) {
        val note = a.getJSONObject(i)
        val id = note.get("id")
        val text = note.get("text")
        require(id is String && id.isNotEmpty() && id.length <= 100) { "bad note id" }
        require(text is String && text.length <= MAX_NOTE_CHARS) { "bad note text" }
        require(note.get("spoken") is Boolean) { "bad note" }
    }
}
