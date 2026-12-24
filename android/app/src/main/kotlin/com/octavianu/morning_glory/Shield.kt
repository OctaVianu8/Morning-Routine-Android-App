package com.octavianu.morning_glory

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import java.io.File
import java.net.URL
import java.net.URLDecoder
import javax.net.ssl.HttpsURLConnection
import kotlin.concurrent.thread
import org.json.JSONArray
import org.json.JSONObject

// Shield, the ready-made website blocker. Dart owns the rules and when they may get easier;
// this only applies them.
data class ShieldRules(
    val on: Boolean = false,
    val keywords: List<String> = emptyList(),
    val allowed: List<String> = emptyList(),
    val blockBrowsers: Boolean = true,
) {
    // `listed` says whether a domain is on the downloaded list.
    fun blocks(address: String, listed: (String) -> Boolean): Boolean {
        if (!on) return false
        val site = BrowserAddress.siteOf(address)
        if (site != null) {
            if (allowed.any { BrowserAddress.matches(site, it) }) return false
            // "a.b.com" is also covered by an entry for "b.com".
            val domains = generateSequence(site) { it.substringAfter('.', "") }.takeWhile { '.' in it }
            if (domains.any(listed)) return true
        }
        val text = readable(address)
        return keywords.any { it in text } || text.split(notWord).any { it in WORDS }
    }

    companion object {
        // Whole words only, so that names and health pages containing them still open.
        private val WORDS = setOf("porn", "porno", "xxx", "hentai", "nsfw", "rule34", "nudes", "onlyfans")
        private val notWord = Regex("[^\\p{L}\\p{N}]+")

        private fun readable(address: String): String {
            val text = address.take(4000)
            return try { URLDecoder.decode(text, "UTF-8") } catch (e: IllegalArgumentException) { text }.lowercase()
        }

        fun parse(json: String): ShieldRules {
            val o = JSONObject(json)
            fun strings(key: String) = o.getJSONArray(key).let { a ->
                (0 until a.length()).map { (a.get(it) as String).trim().lowercase() }.filter { it.isNotEmpty() }
            }
            return ShieldRules(
                o.getBoolean("on"), strings("keywords"), strings("allowed"), o.getBoolean("blockBrowsers"),
            )
        }
    }
}

// Hundreds of thousands of domains as sorted 64-bit hashes: a few MB instead of tens.
class SiteList(lines: Sequence<String>) {
    private val hashes = lines.map { it.trim() }
        .filter { it.isNotEmpty() && it[0] != '#' && '.' in it && ' ' !in it }
        .map(::hash).toList().toLongArray().also { it.sort() }
    val size get() = hashes.size

    operator fun contains(site: String) = hashes.binarySearch(hash(site)) >= 0

    private fun hash(s: String) = s.fold(-3750763034362895579L) { h, c -> (h xor c.code.toLong()) * 1099511628211L } // FNV-1a
}

// Files: prefs `shield` (excluded from backups in res/xml) and the list in noBackupFilesDir.
class ShieldStore private constructor(private val context: Context) {
    private val prefs = context.getSharedPreferences("shield", Context.MODE_PRIVATE)
    private val file = File(context.noBackupFilesDir, "shield_sites.txt")
    private val main = Handler(Looper.getMainLooper())
    private var list: SiteList? = null
    private var loading = false
    private var triedAt: Long? = null
    private var passUntil = 0L // elapsed ms

    var rules = ShieldRules()
        private set

    init {
        try {
            prefs.getString("json", null)?.let { rules = ShieldRules.parse(it) }
        } catch (e: Exception) {
            Log.w(TAG, "damaged rules ignored: ${e.javaClass.simpleName}")
        }
        refreshList()
    }

    // Throws on invalid input and then keeps the old rules.
    fun save(json: String) {
        rules = ShieldRules.parse(json)
        prefs.edit().putString("json", json).apply()
        refreshList()
    }

    fun blocks(address: String) = rules.blocks(address) { list?.contains(it) == true }

    // ---- the pause after an attempt ----

    val paused get() = System.currentTimeMillis() < prefs.getLong("pausedUntil", 0)

    // Only the time is kept, never the address.
    fun attempt() {
        if (paused) return // still the same attempt
        val now = System.currentTimeMillis()
        prefs.edit().putLong("pausedUntil", now + PAUSE_MS)
            .putString("attempts", (attempts() + now).takeLast(MAX_ATTEMPTS).joinToString(",")).apply()
    }

    fun endPause() = prefs.edit().remove("pausedUntil").apply()

    private fun attempts() =
        prefs.getString("attempts", "")!!.split(',').mapNotNull { it.toLongOrNull() }

    fun addAttempts(saved: List<Long>) = prefs.edit()
        .putString("attempts", (attempts() + saved).distinct().sorted().takeLast(MAX_ATTEMPTS).joinToString(",")).apply()

    // ---- the guard over the pages that can switch PushBack off ----

    val autoTime get() = Settings.Global.getInt(context.contentResolver, Settings.Global.AUTO_TIME, 1) == 1

    // The guard waits until everything the alarm needs was allowed once: Android may only offer
    // that on the very page it covers. For good, or taking a permission away would open it.
    fun checkSetup() {
        if (prefs.getBoolean("setUp", false)) return
        fun has(p: String) = context.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
        val all = has(Manifest.permission.CAMERA) &&
            (Build.VERSION.SDK_INT < 33 || has(Manifest.permission.POST_NOTIFICATIONS)) &&
            context.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(context.packageName)
        if (all) prefs.edit().putBoolean("setUp", true).apply()
    }

    fun guards(limits: List<Limit>): Boolean {
        if (!prefs.getBoolean("setUp", false)) return false
        if (!rules.on && limits.none { it.locked }) return false
        if (SystemClock.elapsedRealtime() < passUntil) return false
        val from = prefs.getLong("guardFrom", 0)
        // Moving the clock by hand must not end the wait.
        val waited = from > 0 && autoTime && System.currentTimeMillis() in from..from + GUARD_OPEN_MS
        return !waited
    }

    fun passGuard() {
        passUntil = SystemClock.elapsedRealtime() + PASS_MS
    }

    // Returns when the pages open. Asking again does not restart the wait.
    fun waitForGuard(): Long {
        val now = System.currentTimeMillis()
        val old = prefs.getLong("guardFrom", 0)
        if (now < old + GUARD_OPEN_MS) return old
        return (now + GUARD_WAIT_MS).also { prefs.edit().putLong("guardFrom", it).apply() }
    }

    fun stateJson(browsers: List<String>): String {
        refreshList()
        return JSONObject()
            .put("rules", prefs.getString("json", null)?.let { JSONObject(it) } ?: JSONObject.NULL)
            .put("attempts", JSONArray(attempts()))
            .put("pausedUntil", prefs.getLong("pausedUntil", 0))
            .put("guardFrom", prefs.getLong("guardFrom", 0))
            .put("guardTested", GuardPages.tested)
            .put("sites", list?.size ?: 0)
            .put("updatedAt", file.lastModified())
            .put("loading", loading)
            .put("browsers", JSONArray(browsers))
            .toString()
    }

    // ---- the list ----

    // Reads the saved list, and downloads a new one weekly. A failed download keeps the old one.
    fun refreshList(now: Boolean = false) {
        if (!rules.on || loading) return
        val old = System.currentTimeMillis() - file.lastModified() > LIST_AGE_MS
        val mayTry = now || triedAt?.let { SystemClock.elapsedRealtime() - it > RETRY_MS } ?: true
        val download = (old || now) && mayTry
        if (list != null && !download) return
        if (list == null && !file.exists() && !download) return
        loading = true
        if (download) triedAt = SystemClock.elapsedRealtime()
        val read = list == null
        thread {
            if (read && file.exists()) load(file)?.let { main.post { list = it } }
            val fresh = if (download) download() else null
            main.post {
                fresh?.let { list = it }
                loading = false
            }
        }
    }

    private fun load(f: File) = try {
        f.useLines { SiteList(it) }.takeIf { it.size >= MIN_SITES }
    } catch (e: Exception) {
        Log.w(TAG, "list not readable", e)
        null
    }

    private fun download(): SiteList? {
        val part = File(file.path + ".part")
        try {
            val c = URL(LIST_URL).openConnection() as HttpsURLConnection
            c.connectTimeout = 20_000
            c.readTimeout = 20_000
            try {
                check(c.responseCode == 200) { "HTTP ${c.responseCode}" }
                c.inputStream.use { from ->
                    part.outputStream().use { to ->
                        val buffer = ByteArray(64 * 1024)
                        var total = 0L
                        while (true) {
                            val n = from.read(buffer)
                            if (n < 0) break
                            total += n
                            check(total <= MAX_BYTES) { "list too big" }
                            to.write(buffer, 0, n)
                        }
                    }
                }
            } finally {
                c.disconnect()
            }
            // Checked before it replaces the old one.
            val fresh = load(part) ?: return null
            return fresh.takeIf { part.renameTo(file) }
        } catch (e: Exception) {
            Log.w(TAG, "list download failed", e)
            return null
        } finally {
            part.delete()
        }
    }

    companion object {
        private const val TAG = "Shield"
        private const val LIST_URL =
            "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/nsfw-onlydomains.txt"
        private const val DAY_MS = 24 * 60 * 60_000L
        private const val LIST_AGE_MS = 7 * DAY_MS
        private const val RETRY_MS = 60 * 60_000L
        private const val MAX_BYTES = 40_000_000L
        private const val MIN_SITES = 10_000 // less than this is an error page, not the list
        private const val MAX_ATTEMPTS = 200
        private const val PAUSE_MS = 10 * 60_000L
        private const val PASS_MS = 10 * 60_000L
        private const val GUARD_WAIT_MS = 3 * DAY_MS
        private const val GUARD_OPEN_MS = DAY_MS
        private var instance: ShieldStore? = null

        fun get(context: Context) =
            instance ?: ShieldStore(context.applicationContext).also { instance = it }
    }
}
