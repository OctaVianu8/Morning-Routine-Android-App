package com.octavianu.morning_glory

import android.app.Application

class App : Application() {
    // Runs after Crashlytics has set its own handler, so this one is asked first.
    override fun onCreate() {
        super.onCreate()
        val next = Thread.getDefaultUncaughtExceptionHandler() ?: return
        Thread.setDefaultUncaughtExceptionHandler { thread, e -> next.uncaughtException(thread, withoutMessage(e)) }
    }
}

/** An error's type and place, without its message: that can quote a habit, an app or a website. */
class Crash(type: String, cause: Throwable?) : Throwable(type, cause)

// A cause can point back at its own error, so not deeper than this.
fun withoutMessage(e: Throwable, depth: Int = 5): Throwable =
    Crash(e.javaClass.name, e.cause?.takeIf { depth > 0 }?.let { withoutMessage(it, depth - 1) })
        .apply { stackTrace = e.stackTrace }
