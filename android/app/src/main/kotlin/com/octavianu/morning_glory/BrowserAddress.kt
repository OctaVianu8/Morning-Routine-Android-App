package com.octavianu.morning_glory

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri

// Which view holds the address in each supported browser, and what site it shows.
object BrowserAddress {
    // Only Chrome's id is verified on a real phone; a wrong id means that browser's sites are not counted.
    val barIds = mapOf(
        "com.android.chrome" to "com.android.chrome:id/url_bar",
        "com.sec.android.app.sbrowser" to "com.sec.android.app.sbrowser:id/location_bar_edit_text",
        "org.mozilla.firefox" to "org.mozilla.firefox:id/mozac_browser_toolbar_url_view",
        "com.microsoft.emmx" to "com.microsoft.emmx:id/url_bar",
        "com.brave.browser" to "com.brave.browser:id/url_bar",
        "com.opera.browser" to "com.opera.browser:id/url_field",
    )

    // The ones Shield trusts; it can keep the others closed.
    val verified = setOf("com.android.chrome")

    // Installed apps that open any web page, or only `pkg` if it is one.
    fun browsers(context: Context, pkg: String? = null): Set<String> =
        context.packageManager.queryIntentActivities(
            Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com"))
                .addCategory(Intent.CATEGORY_BROWSABLE).setPackage(pkg),
            PackageManager.MATCH_ALL,
        ).map { it.activityInfo.packageName }.toSet()

    private val scheme = Regex("^([a-z][a-z0-9+.-]*)://")
    private val hostChars = Regex("^[\\p{L}\\p{M}\\p{N}_-]+(\\.[\\p{L}\\p{M}\\p{N}_-]+)+$")
    private val ipv4 = Regex("^\\d{1,3}(\\.\\d{1,3}){3}$")

    fun siteOf(text: String): String? {
        var s = text.replace("\u200e", "").replace("\u200f", "").trim().lowercase()
        if (s.isEmpty() || s.any { it.isWhitespace() }) return null
        scheme.find(s)?.let {
            if (it.groupValues[1] != "http" && it.groupValues[1] != "https") return null
            s = s.substring(it.value.length)
        }
        s = s.takeWhile { it != '/' && it != '?' && it != '#' }.substringAfterLast('@')
        val colon = s.indexOf(':')
        if (colon >= 0) {
            // "about:blank", "chrome:flags" have letters where a port would be.
            if (!s.substring(colon + 1).all { it.isDigit() }) return null
            s = s.substring(0, colon)
        }
        s = s.removeSuffix(".")
        if (!hostChars.matches(s)) return null
        // "3.14" is a search, not a site.
        if (!ipv4.matches(s) && s.substringAfterLast('.').none { it.isLetter() }) return null
        // Keep "m.me": only strip a prefix if a domain is left.
        for (prefix in listOf("www.", "m.")) {
            if (s.startsWith(prefix) && s.removePrefix(prefix).contains('.')) s = s.removePrefix(prefix)
        }
        return s
    }

    fun matches(site: String, limitSite: String) = site == limitSite || site.endsWith(".$limitSite")
}
