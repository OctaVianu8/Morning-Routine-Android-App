package com.octavianu.morning_glory

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.view.accessibility.AccessibilityEvent

// Sends the user back to MorningGlory when a chosen app opens during a focus block.
class AppBlockerService : AccessibilityService() {
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        try {
            if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
            val pkg = event.packageName?.toString() ?: return
            // Read on every event (no cache) so stopFocus applies immediately.
            val prefs = getSharedPreferences("habit_blocker", MODE_PRIVATE)
            val packages = prefs.getStringSet("packages", emptySet()) ?: return
            if (pkg !in packages || System.currentTimeMillis() >= prefs.getLong("endsAt", 0L)) return
            performGlobalAction(GLOBAL_ACTION_HOME)
            startActivity(
                Intent(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            )
        } catch (e: Exception) {
            android.util.Log.w("AppBlocker", "event failed", e)
        }
    }

    override fun onInterrupt() {}
}
