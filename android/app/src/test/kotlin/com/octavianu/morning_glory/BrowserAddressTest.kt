package com.octavianu.morning_glory

import org.junit.Assert.assertEquals
import org.junit.Test

class BrowserAddressTest {
    @Test
    fun siteOf() {
        val table = mapOf(
            "example.com/some/path" to "example.com",
            "https://www.Reddit.com/r/x?q=1#a" to "reddit.com",
            "http://user:pw@m.youtube.com:8080/watch" to "youtube.com",
            "old.reddit.com" to "old.reddit.com",
            "m.me" to "m.me",
            "example.com." to "example.com",
            "192.168.0.1/admin" to "192.168.0.1",
            "bücher.de" to "bücher.de",
            "" to null,
            "reddit" to null,
            "3.14" to null,
            "how to sleep.com" to null,
            "Search or type web address" to null,
            "about:blank" to null,
            "chrome://flags" to null,
            "chrome:version" to null,
            "file:///sdcard/a.html" to null,
        )
        for ((text, site) in table) assertEquals(text, site, BrowserAddress.siteOf(text))
    }

    @Test
    fun matches() {
        assertEquals(true, BrowserAddress.matches("reddit.com", "reddit.com"))
        assertEquals(true, BrowserAddress.matches("old.reddit.com", "reddit.com"))
        assertEquals(false, BrowserAddress.matches("notreddit.com", "reddit.com"))
        assertEquals(false, BrowserAddress.matches("reddit.com", "old.reddit.com"))
    }
}
