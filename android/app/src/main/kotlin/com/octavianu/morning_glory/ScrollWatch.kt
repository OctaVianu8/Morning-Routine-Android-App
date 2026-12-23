package com.octavianu.morning_glory

// Tells steady scrolling from reading, watching or chatting. `now` is a monotonic clock in ms.
class ScrollWatch {
    private var start: Long? = null
    private var last = 0L

    // True when it is time to ask. If the scrolling goes on, it is true again MORE_MS later.
    fun scrolled(now: Long): Boolean {
        val since = start?.takeIf { now - last <= PAUSE_MS } ?: now
        last = now
        val due = now - since >= DUE_MS
        start = if (due) now - (DUE_MS - MORE_MS) else since
        return due
    }

    fun reset() {
        start = null
    }

    companion object {
        const val DUE_MS = 5 * 60_000L
        const val MORE_MS = 3 * 60_000L
        const val PAUSE_MS = 2 * 60_000L // longer than most Reels and Shorts

        // Apps with an endless feed. YouTube's patched builds have their own names.
        val apps = setOf(
            "com.instagram.android", "com.instagram.barcelona", "com.facebook.katana",
            "com.zhiliaoapp.musically", "com.ss.android.ugc.trill", "com.twitter.android",
            "com.reddit.frontpage", "com.snapchat.android", "com.pinterest",
            "com.linkedin.android", "com.ninegag.android.app", "com.google.android.youtube",
            "app.morphe.android.youtube", "app.revanced.android.youtube",
        )
    }
}
