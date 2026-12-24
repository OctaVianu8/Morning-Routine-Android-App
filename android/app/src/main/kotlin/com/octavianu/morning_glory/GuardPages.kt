package com.octavianu.morning_glory

import android.os.Build
import android.view.accessibility.AccessibilityNodeInfo

// The pages that can switch PushBack off. Read from a Samsung with One UI
// (Android 17); a page that looks different is simply not covered.
object GuardPages {
    private const val SETTINGS = "com.android.settings"
    private const val DEVICE_CARE = "com.samsung.android.lool"
    private val installers = setOf(
        "com.google.android.packageinstaller", "com.android.packageinstaller", "com.samsung.android.packageinstaller",
    )
    // Whether the pages were read on this make of phone.
    val tested = Build.MANUFACTURER.equals("samsung", ignoreCase = true)

    val packages = installers + SETTINGS + DEVICE_CARE

    fun covers(root: AccessibilityNodeInfo, label: String): Boolean {
        val pkg = root.packageName?.toString() ?: return false
        // Google's installer keeps the ids of the Android one it is built from.
        val owner = if (pkg in installers) "com.android.packageinstaller" else pkg
        fun ids(name: String) = listOf(pkg, owner).distinct()
            .flatMap { root.findAccessibilityNodeInfosByViewId("$it:id/$name") }
        fun List<AccessibilityNodeInfo>.named() =
            any { it.text?.toString() == label || it.contentDescription?.toString() == label }
        return when (pkg) {
            SETTINGS ->
                // App info. The header alone is also on other pages about the app.
                (ids("entity_header_title").named() && ids("forcestop_button").isNotEmpty()) ||
                    // Its accessibility switch.
                    ids("sesl_switchbar_container").named()
            // Battery usage for app: Force stop, Uninstall and deep sleep.
            DEVICE_CARE -> ids("app_usage_label").named()
            // The same window also installs updates, which must work.
            // shortcut: knows English and Romanian, add the word if the phone's language changes
            in installers -> ids("app_label").named() &&
                listOf("uninstall", "dezinstal").any { root.findAccessibilityNodeInfosByText(it).isNotEmpty() }
            else -> false
        }
    }
}
