package com.octavianu.morning_glory

import android.accessibilityservice.AccessibilityService
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Browser
import android.provider.Settings
import android.telecom.TelecomManager
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import java.time.ZoneId

// Sends the user back to MorningGlory when a chosen app opens during a focus block, and
// counts time in apps and websites against the daily limits.
class AppBlockerService : AccessibilityService() {
    private val handler = Handler(Looper.getMainLooper())
    private val store by lazy { LimitStore.get(this) }
    private val shield by lazy { ShieldStore.get(this) }
    private var appPkg: String? = null // last app window seen, to know when a browser is left
    private var site: String? = null
    private var shieldHit = false // the page shown is one Shield blocks
    private var unreadable = false // the app in front is a browser whose address can't be read
    private var exempt: Set<String> = emptySet()
    private var launcher: String? = null
    private var readAt = 0L
    private var trailing = false
    private var receiving = false
    private val scroll = ScrollWatch()
    private val lastBlock = mutableMapOf<String, Long>()

    private val refreshTask = Runnable { refresh() }
    private val trailingRead = Runnable { refresh() }

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_SCREEN_OFF) {
                stopCounting()
            } else {
                exempt = findExempt()
                shield.refreshList()
                refresh()
            }
        }
    }

    override fun onServiceConnected() {
        try {
            exempt = findExempt()
            if (!receiving) {
                registerReceiver(screenReceiver, IntentFilter().apply {
                    addAction(Intent.ACTION_SCREEN_OFF)
                    addAction(Intent.ACTION_SCREEN_ON)
                    addAction(Intent.ACTION_USER_PRESENT)
                })
                receiving = true
            }
            store.onChange = { refresh() }
            refresh()
        } catch (e: Exception) {
            Log.w(TAG, "connect failed", e)
        }
    }

    override fun onUnbind(intent: Intent?): Boolean {
        stop()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        stop()
        super.onDestroy()
    }

    private fun stop() {
        if (!receiving) return
        receiving = false
        unregisterReceiver(screenReceiver)
        store.onChange = null
        stopCounting()
    }

    private fun stopCounting() {
        handler.removeCallbacksAndMessages(null)
        trailing = false
        store.switchTo(null)
        store.save()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        try {
            if (event == null) return
            val pkg = event.packageName?.toString()
            when (event.eventType) {
                AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> {
                    if (pkg != null && focusBlock(pkg)) return
                    refresh()
                }
                AccessibilityEvent.TYPE_WINDOWS_CHANGED -> refresh()
                AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED ->
                    if (pkg in BrowserAddress.barIds || (pkg in GuardPages.packages && shield.guards(store.limits))) {
                        readSoon()
                    }
                AccessibilityEvent.TYPE_VIEW_SCROLLED -> if (pkg in ScrollWatch.apps) scrolled(pkg!!)
            }
        } catch (e: Exception) {
            Log.w(TAG, "event failed", e)
        }
    }

    override fun onInterrupt() {}

    private fun scrolled(pkg: String) {
        if (!store.scrollCheck || store.target?.pkg != pkg) return
        if (!scroll.scrolled(SystemClock.elapsedRealtime())) return
        store.setBlocked("", pkg, null, "scroll")
        openMorningGlory()
    }

    // Focus blocks are read on every event (no cache) so stopFocus applies immediately.
    private fun focusBlock(pkg: String): Boolean {
        if (!store.focusBlocks(pkg)) return false
        store.clearBlocked()
        openMorningGlory()
        return true
    }

    // Opens over the blocked app. Never send Home first: Home then ends up covering this screen.
    private fun openMorningGlory() {
        startActivity(
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        )
    }

    // At most one address read per READ_MS, and always one after the last change.
    private fun readSoon() {
        val wait = readAt + READ_MS - SystemClock.uptimeMillis()
        if (wait <= 0) {
            refresh()
        } else if (!trailing) {
            trailing = true
            handler.postDelayed(trailingRead, wait)
        }
    }

    private fun counting() =
        (getSystemService(Context.POWER_SERVICE) as PowerManager).isInteractive &&
            !(getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked

    // Looks at what is in front, counts it, blocks it if needed and schedules the next look.
    private fun refresh() {
        try {
            handler.removeCallbacks(refreshTask)
            handler.removeCallbacks(trailingRead)
            trailing = false
            if (!counting()) {
                store.switchTo(null)
                return
            }
            readAt = SystemClock.uptimeMillis()
            // Typing is not doomscrolling.
            if (windows.any { it.type == AccessibilityWindowInfo.TYPE_INPUT_METHOD }) scroll.reset()
            // Keyboards, system panels and overlays are not application windows: keep the last app.
            val root = windows.firstOrNull {
                it.type == AccessibilityWindowInfo.TYPE_APPLICATION && (it.isActive || it.isFocused)
            }?.root
            val pkg = root?.packageName?.toString()
            if (pkg != null && pkg != SYSTEM_UI) {
                if (pkg != appPkg) {
                    site = null
                    shieldHit = false
                    unreadable = isUnreadableBrowser(pkg)
                }
                appPkg = pkg
                readSite(root, pkg)
                guard(root, pkg)
            }
            val current = appPkg
            val counted = current != null && current != packageName && current != launcher
            store.switchTo(if (counted) Target(current, site) else null, current == packageName)
            val next = evaluate()
            handler.postDelayed(refreshTask, next.coerceIn(50, LimitStore.SAVE_MS))
        } catch (e: Exception) {
            Log.w(TAG, "refresh failed", e)
            handler.postDelayed(refreshTask, LimitStore.SAVE_MS)
        }
    }

    private fun readSite(root: AccessibilityNodeInfo, pkg: String) {
        val id = BrowserAddress.barIds[pkg] ?: return
        val bar = root.findAccessibilityNodeInfosByViewId(id).firstOrNull()
        if (bar == null) {
            // Full-screen video hides the bar but is still the page. The tab switcher and
            // the new-tab page have no page at all.
            if (!showsPage(root)) {
                site = null
                shieldHit = false
            }
        } else if (!bar.isFocused) { // focused: being typed in
            val address = bar.text?.toString() ?: ""
            shieldHit = shield.blocks(address)
            // A site Shield blocks is never written to the history.
            site = if (shieldHit) null else BrowserAddress.siteOf(address)
        }
    }

    // Looks only at view types, nearest first, and stops at the page itself.
    private fun showsPage(root: AccessibilityNodeInfo): Boolean {
        val queue = ArrayDeque(listOf(root))
        repeat(MAX_NODES) {
            val node = queue.removeFirstOrNull() ?: return false
            if (node.className == "android.webkit.WebView") return true
            for (i in 0 until node.childCount) node.getChild(i)?.let(queue::add)
        }
        return false
    }

    // Blocks, asks or warns for the current target; returns the ms until something can change.
    private fun evaluate(): Long {
        val target = store.target ?: return LimitStore.SAVE_MS
        // Also here, in case the window event that normally triggers it never came.
        if (focusBlock(target.pkg)) return BLOCK_PAUSE_MS
        shieldBlock(target)?.let { return it }
        val covering = store.limits.filter { it.covers(target) }.map { it to store.status(it) }
        val block = covering.filter { it.second.blocked != null }.minByOrNull { it.second.blocked!! }
        if (block != null) return if (target.pkg in exempt) LimitStore.SAVE_MS else show(block.first, target, "block")
        if (target.pkg !in exempt) store.dontFor(target)?.let { return show(it.limit, target, "dont") }
        store.question(target)?.let { return show(it, target, "why") }
        store.checkIn(target)?.let { return show(it, target, "checkin") }

        var next = LimitStore.SAVE_MS
        val now = System.currentTimeMillis()
        store.msToCheckIn(target)?.let { if (it > 0) next = minOf(next, it) }
        for ((limit, status) in covering) {
            status.msLeft?.let { next = minOf(next, it) }
            limit.hours?.let { h ->
                LimitRules.nextHoursStart(h, now, ZoneId.systemDefault())?.let { next = minOf(next, it - now) }
            }
            val budget = (limit.minutes ?: continue) * 60_000L
            if (budget <= WARN_MS) continue
            val counters = store.counters(limit)
            val left = budget - counters.usedMs
            if (counters.warned || left <= 0) continue
            if (left > WARN_MS) next = minOf(next, left - WARN_MS) else if (warn(limit, left)) {
                counters.warned = true
                store.save()
            }
        }
        return next
    }

    // Opens the screen of this kind over the target. Only a block leaves the web page.
    private fun show(limit: Limit, target: Target, kind: String): Long {
        // A limit on the app wins; otherwise only the page has to go.
        val site = target.site.takeIf { target.pkg !in limit.packages }
        val key = site ?: target.pkg
        waitFor(key).let { if (it > 0) return it }
        scroll.reset()
        store.setBlocked(limit.id, target.pkg, site, kind)
        openOver(target.pkg, leave = kind == "block" && site != null)
        return BLOCK_PAUSE_MS
    }

    // Events keep arriving while a block takes effect: ms until `key` may be blocked again.
    private fun waitFor(key: String): Long {
        val now = SystemClock.elapsedRealtime()
        val wait = (lastBlock[key] ?: -BLOCK_PAUSE_MS) + BLOCK_PAUSE_MS - now
        if (wait <= 0) lastBlock[key] = now
        return wait
    }

    private fun openOver(pkg: String, leave: Boolean) {
        if (!leave || !leavePage(pkg)) return openMorningGlory()
        site = null
        shieldHit = false
        handler.postDelayed({ openMorningGlory() }, LEAVE_PAGE_MS)
    }

    // Null when Shield has nothing against what is in front.
    private fun shieldBlock(target: Target): Long? {
        if (!shield.rules.on || target.pkg in exempt) return null
        val hit = shieldHit
        val kind = when {
            hit || (target.pkg in BrowserAddress.barIds && shield.paused) -> "shield"
            unreadable && shield.rules.blockBrowsers -> "browser"
            else -> return null
        }
        waitFor(kind).let { if (it > 0) return it }
        if (hit) shield.attempt()
        store.setBlocked("", target.pkg, null, kind)
        openOver(target.pkg, leave = hit)
        return BLOCK_PAUSE_MS
    }

    // Covers the pages that can switch MorningGlory off while something is Locked.
    private fun guard(root: AccessibilityNodeInfo, pkg: String) {
        if (pkg !in GuardPages.packages || !shield.guards(store.limits)) return
        val label = applicationInfo.loadLabel(packageManager).toString()
        if (!GuardPages.covers(root, label) || waitFor("guard") > 0) return
        store.setBlocked("", pkg, null, "guard")
        // Back first: it also closes the "Force stop?" question at once.
        performGlobalAction(GLOBAL_ACTION_BACK)
        openMorningGlory()
    }

    private fun isUnreadableBrowser(pkg: String) =
        pkg != packageName && pkg !in BrowserAddress.verified && pkg in BrowserAddress.browsers(this, pkg)

    // Sends the same tab to a blank page, or the browser would stay blocked.
    private fun leavePage(browser: String) = try {
        startActivity(
            Intent(Intent.ACTION_VIEW, Uri.parse("about:blank"))
                .setPackage(browser)
                .putExtra(Browser.EXTRA_APPLICATION_ID, packageName)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        true
    } catch (e: Exception) {
        Log.w(TAG, "could not leave page", e)
        false
    }

    private fun warn(limit: Limit, left: Long): Boolean {
        val minutes = (left + 59_999) / 60_000 // under 5 if the limit was just lowered
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!manager.areNotificationsEnabled()) return false
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Time limits", NotificationManager.IMPORTANCE_DEFAULT)
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        manager.notify(
            WARN_ID,
            builder.setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(limit.name)
                .setContentText("$minutes ${if (minutes == 1L) "minute" else "minutes"} left today.")
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
        return true
    }

    private fun resolve(intent: Intent) = packageManager.resolveActivity(intent, 0)?.activityInfo?.packageName

    // Never blocked. The launcher is not counted either.
    private fun findExempt(): Set<String> {
        val telecom = getSystemService(Context.TELECOM_SERVICE) as TelecomManager
        launcher = resolve(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME))
        return setOfNotNull(
            packageName, launcher, telecom.defaultDialerPackage, resolve(Intent(Settings.ACTION_SETTINGS)),
            SYSTEM_UI, "com.android.settings", "com.android.phone", "com.android.server.telecom",
            "com.android.dialer", "com.google.android.dialer", "com.samsung.android.dialer",
            "com.android.incallui", "com.samsung.android.incallui",
            "com.android.packageinstaller", "com.google.android.packageinstaller",
            "com.samsung.android.packageinstaller", "com.android.permissioncontroller",
            "com.google.android.permissioncontroller",
        ).also { store.exempt = it }
    }

    private companion object {
        const val TAG = "AppBlocker"
        const val SYSTEM_UI = "com.android.systemui"
        const val READ_MS = 500L
        const val MAX_NODES = 300
        const val BLOCK_PAUSE_MS = 1500L
        const val LEAVE_PAGE_MS = 600L
        const val WARN_MS = 5 * 60_000L
        const val WARN_ID = 61000
        const val CHANNEL = "limits"
    }
}
